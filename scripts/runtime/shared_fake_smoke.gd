extends RefCounted

# One application-wide field. Only a sampled mode acquires a texture.
enum FieldMode { LEGACY, PERFORMANCE, ENHANCED }
enum SamplingQuality { SINGLE, BALANCED, HIGH }

const DEFAULTS := {
	"fake_smoke_enabled": false, "fake_smoke_density": 1.0, "fake_smoke_variation": 0.35,
	"fake_smoke_scale_m": 12.0, "fake_smoke_animation_speed": 0.03,
	"fake_smoke_wind_direction_deg": 35.0, "fake_smoke_wind_speed": 0.12,
	"fake_smoke_field_mode": FieldMode.PERFORMANCE, "fake_smoke_turbulence": 0.30,
	"fake_smoke_sampling_quality": SamplingQuality.SINGLE,
	"fake_smoke_directional_scattering_enabled": false, "fake_smoke_anisotropy": 0.35,
}
const KEYS := ["fake_smoke_enabled", "fake_smoke_density", "fake_smoke_variation", "fake_smoke_scale_m",
	"fake_smoke_animation_speed", "fake_smoke_wind_direction_deg", "fake_smoke_wind_speed",
	"fake_smoke_field_mode", "fake_smoke_turbulence", "fake_smoke_sampling_quality",
	"fake_smoke_directional_scattering_enabled", "fake_smoke_anisotropy"]
const VOLUME: Image = preload("res://resources/fake_smoke_density.res")
const IMPROVED_PATH := "res://resources/atmospheric_density.res"
const IMPROVED_SIZE := 64
const IMPROVED_ATLAS_HEIGHT := 4682

var _legacy: ImageTexture3D
var _improved: ImageTexture3D
var _bound_texture: ImageTexture3D
var _legacy_failed := false
var _improved_failed := false
var _mode := FieldMode.PERFORMANCE
var _quality := SamplingQuality.SINGLE
var _positions := 0
var _anisotropy := 0.0
var _budget := 0
var _enabled := false
var _animated := false
var diagnostic_motion_hold := false
var _turbulence := 0.0

static func mode_value(value: Variant) -> FieldMode:
	return _choice(value, FieldMode.ENHANCED) as FieldMode

static func quality_value(value: Variant) -> SamplingQuality:
	return _choice(value, SamplingQuality.HIGH) as SamplingQuality

static func anisotropy_value(value: Variant) -> float:
	return bounded_value(value, DEFAULTS.fake_smoke_anisotropy, 0.0, 0.6)

static func scattering_enabled(value: Variant) -> bool:
	return value is bool and value

static func _choice(value: Variant, max_index: int) -> int:
	if typeof(value) in [TYPE_INT, TYPE_FLOAT]:
		var numerical := float(value)
		if numerical >= 0.0 and numerical <= max_index and numerical == floorf(numerical):
			return int(numerical)
	return 0

static func turbulence_value(value: Variant) -> float:
	return bounded_value(value, DEFAULTS.fake_smoke_turbulence, 0.0, 1.0)

static func bounded_value(value: Variant, fallback: float, lower: float, upper: float) -> float:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return fallback
	return clampf(float(value), lower, upper)

# Travel by an integer number of texture tiles over TIME's period. The repeat
# sampler then sees the same field on either side of the engine rollover.
static func periodic_rate(tiles_per_second: Vector3, period: float) -> Vector3:
	return (tiles_per_second * period).round() / period

func apply_changed(settings: Dictionary, changes: Dictionary, initialize: bool = false, trace: bool = false) -> void:
	var relevant := initialize
	if not relevant:
		for key in changes:
			if key in KEYS:
				relevant = true
				break
	if not relevant: return
	apply(settings)
	if trace: print("[PeravizAtmosphere] ", JSON.stringify(diagnostics()))

func apply(settings: Dictionary) -> void:
	var enabled_value: Variant = settings.get("fake_smoke_enabled", DEFAULTS.fake_smoke_enabled)
	_enabled = enabled_value is bool and enabled_value
	_mode = mode_value(settings.get("fake_smoke_field_mode", DEFAULTS.fake_smoke_field_mode))
	var density := bounded_value(settings.get("fake_smoke_density"), DEFAULTS.fake_smoke_density, 0.0, 2.0)
	var variation := bounded_value(settings.get("fake_smoke_variation"), DEFAULTS.fake_smoke_variation, 0.0, 1.0) if density > 0.0 else 0.0
	var inverse_scale := 1.0 / bounded_value(settings.get("fake_smoke_scale_m"), DEFAULTS.fake_smoke_scale_m, 2.0, 40.0)
	if _enabled and variation > 0.0: _select_texture()
	_quality = quality_value(settings.get("fake_smoke_sampling_quality"))
	_positions = int(_quality) + 1 if _enabled and variation > 0.0 else 0
	_budget = _positions * (2 if _mode == FieldMode.ENHANCED else 1)
	_anisotropy = anisotropy_value(settings.get("fake_smoke_anisotropy")) if scattering_enabled(
		settings.get("fake_smoke_directional_scattering_enabled")) else 0.0

	var direction_value: Variant = settings.get("fake_smoke_wind_direction_deg")
	var direction := deg_to_rad(float(direction_value) if direction_value is float or direction_value is int else DEFAULTS.fake_smoke_wind_direction_deg)
	if not is_finite(direction): direction = deg_to_rad(DEFAULTS.fake_smoke_wind_direction_deg)
	var wind := bounded_value(settings.get("fake_smoke_wind_speed"), DEFAULTS.fake_smoke_wind_speed, 0.0, 2.0)
	var rise := bounded_value(settings.get("fake_smoke_animation_speed"), DEFAULTS.fake_smoke_animation_speed, 0.0, 0.5)
	var velocity := Vector3(cos(direction) * wind, rise, sin(direction) * wind)
	var period := maxf(float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0)), 1.0)
	var primary := periodic_rate(velocity * inverse_scale, period)
	var crosswind := Vector3(-velocity.z, 0.0, velocity.x)
	var detail := periodic_rate((velocity * 1.33 + crosswind * 0.26) * inverse_scale, period)
	_turbulence = turbulence_value(settings.get("fake_smoke_turbulence")) if _mode == FieldMode.ENHANCED else 0.0
	_animated = _budget > 0 and (velocity != Vector3.ZERO if _mode == FieldMode.LEGACY else
		(primary != Vector3.ZERO or (_mode == FieldMode.ENHANCED and (detail != Vector3.ZERO or _turbulence > 0.0))))

	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_shape", Vector3(density, variation, inverse_scale))
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_velocity", velocity)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_field_mode", _mode)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_primary_rate", primary)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_detail_rate", detail)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_warp", Vector3(_turbulence, roundf(period / 19.0) / period, roundf(period / 31.0) / period))
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_sampling_quality", _quality)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_scattering_g", _anisotropy)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_enabled", _enabled)

# Hold the GPU field at its deterministic zero-time phase. Release resumes renderer TIME.
func set_diagnostic_motion_hold(held: bool) -> void:
	if diagnostic_motion_hold == held: return
	diagnostic_motion_hold = held
	RenderingServer.global_shader_parameter_set(&"peraviz_fake_smoke_hold", held)

func _select_texture() -> void:
	var selected: ImageTexture3D
	if _mode != FieldMode.LEGACY:
		if _improved == null and not _improved_failed:
			_improved = _build_texture(_load_improved_field(), IMPROVED_SIZE, true)
			_improved_failed = _improved == null
			if _improved_failed: push_warning("Atmospheric density volume unavailable. Using Legacy smoke.")
		selected = _improved
		if selected == null: _mode = FieldMode.LEGACY
	if _mode == FieldMode.LEGACY:
		if _legacy == null and not _legacy_failed:
			_legacy = _build_texture(VOLUME, 32, false)
			_legacy_failed = _legacy == null
			if _legacy_failed: push_warning("Legacy atmospheric density volume unavailable. Smoke disabled.")
		selected = _legacy
	if _bound_texture != selected:
		_bound_texture = selected
		RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_noise", selected)
	_enabled = selected != null

func _load_improved_field() -> Image:
	return load(IMPROVED_PATH) as Image if ResourceLoader.exists(IMPROVED_PATH) else null

static func _build_texture(atlas: Image, size: int, mipmaps: bool) -> ImageTexture3D:
	var height := IMPROVED_ATLAS_HEIGHT if mipmaps else size * size
	if atlas == null or atlas.get_size() != Vector2i(size, height) or atlas.get_format() != Image.FORMAT_L8:
		return null
	var data := atlas.get_data()
	var slices: Array[Image] = []
	var width := size
	var offset := 0
	while width > 0:
		var area := width * width
		for z in width:
			slices.append(Image.create_from_data(width, width, false, Image.FORMAT_L8, data.slice(offset, offset + area)))
			offset += area
		if not mipmaps: break
		width >>= 1
	var texture := ImageTexture3D.new()
	return texture if texture.create(Image.FORMAT_L8, size, size, size, mipmaps, slices) == OK else null

func diagnostics() -> Dictionary:
	return {
		"atmosphere_enabled": _enabled, "atmosphere_field_mode": _mode, "atmosphere_animation_active": _animated and not diagnostic_motion_hold, "atmosphere_diagnostic_phase_hold": diagnostic_motion_hold,
		"atmosphere_sampling_budget": _budget, "atmosphere_turbulence": _turbulence,
		"atmosphere_sampling_quality": _quality, "atmosphere_max_sample_positions": _positions,
		"atmosphere_adaptive_sampling_enabled": _positions > 1, "atmosphere_max_density_lookups": _budget,
		"atmosphere_directional_scattering_enabled": _enabled and _anisotropy > 0.0, "atmosphere_anisotropy": _anisotropy,
		"atmosphere_sampling_fallback_policy": "single_for_artwork_or_degenerate_interval",
		"atmosphere_texture_count": int(_legacy != null) + int(_improved != null),
		"atmosphere_texture_dimensions": _bound_texture.get_width() if _bound_texture != null else 0,
		"atmosphere_texture_memory_bytes": (32768 if _legacy != null else 0) + (299593 if _improved != null else 0),
		"atmosphere_fallback_reason": "volume_unavailable" if _improved_failed or _legacy_failed else "",
	}

# The application owns the textures across scene reloads.
func release() -> void:
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_enabled", false)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_noise", null)
	_enabled = false
	_animated = false
	_budget = 0
	_positions = 0
	_bound_texture = null
	_legacy = null
	_improved = null
