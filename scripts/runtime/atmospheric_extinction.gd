extends RefCounted

signal local_effective_changed

const ENABLED := "atmospheric_extinction_enabled"
const COEFFICIENT := "atmospheric_extinction_coefficient"
const AMBIENT := "atmospheric_ambient_contribution"
const MAX_COEFFICIENT := 0.080
const DEFAULTS := {ENABLED: false, COEFFICIENT: 0.012, AMBIENT: 0.08}
const BEAM_RENDERER_PATH := "res://scripts/beam_renderers/volumetric_beam_renderer.gd"
const FOG_PROPERTIES := [&"fog_mode", &"fog_light_color", &"fog_light_energy",
	&"fog_sun_scatter", &"fog_sky_affect", &"fog_aerial_perspective", &"fog_height_density", &"fog_enabled", &"fog_density", &"volumetric_fog_enabled"]

var _local := preload("res://scripts/runtime/local_atmosphere_rendering.gd").new()
var _explicit := false
var _local_shader := false
var _environment: Environment
var _legacy_fog: Dictionary = {}
var _requested := false
var _configured_coefficient := 0.0
var _effective_coefficient := 0.0
var _ambient := 0.0
var _fallback := ""

static func normalize(value: Variant, key: String) -> Variant:
	if key == ENABLED:
		return value is bool and value
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)):
		return DEFAULTS[key]
	return clampf(float(value), 0.0, MAX_COEFFICIENT if key == COEFFICIENT else 1.0)

static func transmission(coefficient: float, distance_m: float) -> float:
	return exp(-maxf(coefficient, 0.0) * maxf(distance_m, 0.0))

static func half_transmission_distance(coefficient: float) -> float:
	return log(2.0) / coefficient if coefficient > 0.0 else INF

static func fallback_reason(settings: Dictionary, method: String) -> String:
	if method != "forward_plus":
		return "requires_forward_plus"
	if int(settings.get("beam_render_mode", 0)) != 0 or int(settings.get("beam_presentation", 1)) != 1:
		return "requires_vector_prism"
	return ""

func is_active() -> bool:
	return _effective_coefficient > 0.0 or is_local()

func is_local() -> bool:
	return _local.active_count > 0

# Returns whether this mode owns conventional and volumetric fog enablement.
func apply(environment: Environment, settings: Dictionary, owner: Node3D = null) -> bool:
	_requested = bool(normalize(settings.get(ENABLED), ENABLED))
	_configured_coefficient = float(normalize(settings.get(COEFFICIENT), COEFFICIENT))
	_ambient = float(normalize(settings.get(AMBIENT), AMBIENT))
	var capability := fallback_reason(settings, RenderingServer.get_current_rendering_method())
	_fallback = capability if _requested and _configured_coefficient > 0.0 else ""
	if _requested and _configured_coefficient > 0.0 and environment == null:
		_fallback = "missing_environment"
	var coefficient := _configured_coefficient if _requested and _fallback.is_empty() else 0.0
	if _environment != environment:
		_restore_fog()
		_environment = environment
	_local.sync(settings, environment, owner, capability)
	local_effective_changed.emit()
	_sync_shaders(coefficient > 0.0 or is_local(), is_local())
	if coefficient != _effective_coefficient:
		RenderingServer.global_shader_parameter_set(&"peraviz_extinction_coefficient", coefficient)
		_effective_coefficient = coefficient
	if not is_active():
		_restore_fog()
		return false
	if _legacy_fog.is_empty():
		for property in FOG_PROPERTIES:
			_legacy_fog[property] = environment.get(property)
		environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
		environment.fog_light_color = Color.WHITE
		environment.fog_sun_scatter = 0.0
		environment.fog_sky_affect = 0.0
		environment.fog_aerial_perspective = 0.0
		environment.fog_height_density = 0.0
	if environment.fog_enabled != (coefficient > 0.0): environment.fog_enabled = coefficient > 0.0
	if environment.volumetric_fog_enabled != _local.has_fog(): environment.volumetric_fog_enabled = _local.has_fog()
	# Forward+ multiplies ambient injection by live ambient energy. Avoid quantized
	# per-cell emission and material updates as the daylight clock changes.
	if _local.has_fog() and not is_equal_approx(environment.volumetric_fog_ambient_inject, _ambient):
		environment.volumetric_fog_ambient_inject = _ambient
	if coefficient > 0.0 and environment.fog_density != coefficient: environment.fog_density = coefficient
	refresh_ambient()
	return true

func refresh_ambient() -> void:
	if not is_active() or not is_instance_valid(_environment): return
	var energy := _ambient * _environment.ambient_light_energy
	# The unlit layer uses the default atmosphere contribution as unity gain.
	var tint := _environment.ambient_light_color.srgb_to_linear()
	_local.set_layer_ambient(Vector3(tint.r, tint.g, tint.b) * (energy / float(DEFAULTS[AMBIENT])))
	if not is_equal_approx(_environment.fog_light_energy, energy):
		_environment.fog_light_energy = energy

func _restore_fog() -> void:
	if is_instance_valid(_environment):
		for property in _legacy_fog:
			_environment.set(property, _legacy_fog[property])
	_legacy_fog.clear()

# Migration and the editor settings panel use the static settings helpers.
# Acquire the renderer script only when a live shader ownership change needs it.
func _sync_shaders(explicit: bool, local: bool) -> void:
	if _explicit == explicit and _local_shader == local: return
	var renderer: Script = load(BEAM_RENDERER_PATH)
	renderer.set_explicit_extinction(explicit, local)
	_explicit = explicit
	_local_shader = local

func release() -> void:
	_local.release()
	_restore_fog()
	_environment = null
	_sync_shaders(false, false)
	if _effective_coefficient > 0.0:
		RenderingServer.global_shader_parameter_set(&"peraviz_extinction_coefficient", 0.0)
		_effective_coefficient = 0.0

func diagnostics() -> Dictionary:
	return _local.diagnostics().merged({
		"atmospheric_extinction_enabled": _requested,
		"atmospheric_extinction_backend": "native_exponential" if _effective_coefficient > 0.0 else "legacy",
		"atmospheric_extinction_coefficient": _configured_coefficient,
		"atmospheric_extinction_effective_coefficient": _effective_coefficient,
		"atmospheric_transmission_20m": transmission(_effective_coefficient, 20.0),
		"atmospheric_ambient_contribution": _ambient,
		"atmospheric_extinction_fallback_reason": _fallback,
	})
