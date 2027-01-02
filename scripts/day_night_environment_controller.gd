@tool
class_name DayNightEnvironmentController
extends Node3D

enum EnvironmentPreset {
	DAWN,
	DAY,
	DUSK,
	NIGHT,
	BLACKOUT_NIGHT,
}

const CYCLE_KEYFRAMES := [
	{"time": 0.00, "preset": EnvironmentPreset.BLACKOUT_NIGHT},
	{"time": 0.18, "preset": EnvironmentPreset.DAWN},
	{"time": 0.40, "preset": EnvironmentPreset.DAY},
	{"time": 0.68, "preset": EnvironmentPreset.DUSK},
	{"time": 0.86, "preset": EnvironmentPreset.NIGHT},
	{"time": 1.00, "preset": EnvironmentPreset.BLACKOUT_NIGHT},
]

@export var enabled: bool = true:
	set(value):
		enabled = value
		_apply_environment_state()

@export var use_continuous_cycle: bool = false:
	set(value):
		use_continuous_cycle = value
		_apply_environment_state()

@export var current_preset: EnvironmentPreset = EnvironmentPreset.DAY:
	set(value):
		current_preset = value
		_apply_environment_state()

# The sky material and the sun can each invalidate radiance. Publish both
# together at most 30 times per second while keeping the clock continuous.
const AUTO_INTERVAL := 1.0 / 30.0
var _cycle_elapsed := 0.0
var _clock_time := 0.40

@export_range(0.0, 1.0, 0.001) var time_of_day: float = 0.40:
	set(value):
		_clock_time = clampf(value, 0.0, 1.0)
		_cycle_elapsed = 0.0
		if use_continuous_cycle:
			_apply_environment_state()
	get: return _clock_time

var diagnostic_time_hold := false

@export var auto_advance: bool = false
@export_range(0.0, 1.0, 0.0001) var cycle_speed: float = 0.02

@export_group("Light")
@export var day_light_intensity: float = 0.70
@export var dusk_light_intensity: float = 0.18
@export var night_light_intensity: float = 0.02
@export var moon_light_intensity: float = 0.012

@export_group("Ambient")
@export var ambient_energy_day: float = 0.08
@export var ambient_energy_night: float = 0.008

@export_group("Sky")
@export_range(0.0, 1.0, 0.01) var horizon_warmth: float = 0.60
@export_range(0.0, 2.0, 0.01) var horizon_intensity: float = 1.0

@export_group("Behavior")
@export var allow_blackout_night: bool = true
@export var force_editor_preview: bool = true
@export_node_path("WorldEnvironment") var world_environment_path: NodePath = NodePath("../WorldEnvironment")
@export_node_path("DirectionalLight3D") var directional_light_path: NodePath = NodePath("../DirectionalLight3D")

var _world_environment: WorldEnvironment
var _directional_light: DirectionalLight3D
var _ground: MeshInstance3D
var _runtime_environment: Environment
var _runtime_sky: Sky
var _runtime_sky_material: ProceduralSkyMaterial

const STUDIO_SKY := preload("res://scripts/shaders/studio_sky.gdshader")
const TECHNICAL_GROUND := preload("res://scripts/shaders/technical_ground.gdshader")
const TECHNICAL_EDGES := preload("res://scripts/shaders/technical_edges.gdshader")
const SATIN_GROUND := preload("res://scripts/shaders/satin_ground.gdshader")
const GROUND_UNIFORMS := ["horizon_enabled", "stage_min", "stage_max"]

signal ambient_changed

var _fixed: Dictionary = {}
var _ambient_override: Variant
var _updating := false
var _standard_surface: Dictionary = {}
var _matte: ShaderMaterial
var _satin: ShaderMaterial
var _studio_sky: Sky
var _studio_gradient := {}
var _technical_ground: ShaderMaterial
var _technical_edges: MeshInstance3D
var _standard_ground_color: Color
var _project_background := Color(0.129412, 0.137255, 0.156863, 1.0)

func apply_project_settings(settings: Dictionary, changed: Dictionary, initialize: bool) -> void:
	_updating = true
	enabled = bool(settings.get("environment_enabled", true))
	use_continuous_cycle = bool(settings.get("environment_use_continuous_cycle", false))
	current_preset = clampi(int(settings.get("environment_current_preset", 1)), 0, 4) as EnvironmentPreset
	if initialize or changed.has("environment_time_of_day"):
		time_of_day = float(settings.get("environment_time_of_day", 0.4))
	auto_advance = bool(settings.get("environment_auto_advance", false))
	cycle_speed = maxf(float(settings.get("environment_cycle_speed", 0.02)), 0.0)
	allow_blackout_night = bool(settings.get("environment_allow_blackout_night", true))
	day_light_intensity = maxf(float(settings.get("environment_day_light_intensity", 0.7)), 0.0)
	dusk_light_intensity = maxf(float(settings.get("environment_dusk_light_intensity", 0.18)), 0.0)
	night_light_intensity = maxf(float(settings.get("environment_night_light_intensity", 0.02)), 0.0)
	moon_light_intensity = maxf(float(settings.get("environment_moon_light_intensity", 0.012)), 0.0)
	ambient_energy_day = maxf(float(settings.get("environment_ambient_energy_day", 0.08)), 0.0)
	ambient_energy_night = maxf(float(settings.get("environment_ambient_energy_night", 0.008)), 0.0)
	horizon_warmth = clampf(float(settings.get("environment_horizon_warmth", 0.6)), 0.0, 1.0)
	horizon_intensity = clampf(float(settings.get("environment_horizon_intensity", 1.0)), 0.0, 2.0)
	_updating = false
	if _fixed.is_empty(): apply_now()

func set_ambient_override(value: Variant) -> void:
	_ambient_override = value
	if value != null:
		_apply_ambient_energy(0.0)
		return
	_apply_ambient_energy(baseline_ambient())

func baseline_ambient() -> float:
	if not _fixed.is_empty(): return _fixed.ambient_energy
	return _compute_target_state().ambient_energy if enabled else ambient_energy_day

func set_appearance(fixed: Dictionary, ambient: Variant) -> void:
	if _fixed == fixed:
		if _ambient_override != ambient: set_ambient_override(ambient)
		return
	if _fixed.is_empty():
		_standard_surface = {"reflection": _runtime_environment.reflected_light_source,
			"contrast": _runtime_environment.adjustment_contrast, "saturation": _runtime_environment.adjustment_saturation,
			"adjustments": _runtime_environment.adjustment_enabled, "background_energy": _runtime_environment.background_energy_multiplier,
			"ssr": _runtime_environment.ssr_enabled, "ssao": _runtime_environment.ssao_enabled,
			"ao_radius": _runtime_environment.ssao_radius, "ao_intensity": _runtime_environment.ssao_intensity,
			"ao_direct": _runtime_environment.ssao_light_affect}
	_fixed = fixed
	_ambient_override = ambient
	_runtime_environment.reflected_light_source = (
		Environment.REFLECTION_SOURCE_SKY if fixed.get("reflected_sky", false) else
		(Environment.REFLECTION_SOURCE_DISABLED if not fixed.is_empty() else _standard_surface.reflection))
	_runtime_environment.adjustment_contrast = fixed.get("contrast", _standard_surface.contrast)
	_runtime_environment.adjustment_saturation = fixed.get("saturation", _standard_surface.saturation)
	_runtime_environment.adjustment_enabled = fixed.get("adjustments", _standard_surface.adjustments)
	_runtime_environment.background_energy_multiplier = fixed.get("background_energy", _standard_surface.background_energy)
	var forward: bool = RenderingServer.get_current_rendering_method() == "forward_plus"
	var technical_ao: bool = forward and fixed.get("ambient_occlusion", false)
	_runtime_environment.ssr_enabled = (forward and fixed.get("reflections", false)) or _standard_surface.ssr
	_runtime_environment.ssao_enabled = technical_ao or _standard_surface.ssao
	_runtime_environment.ssao_radius = 0.75 if technical_ao else _standard_surface.ao_radius
	_runtime_environment.ssao_intensity = 0.9 if technical_ao else _standard_surface.ao_intensity
	_runtime_environment.ssao_light_affect = 0.18 if technical_ao else _standard_surface.ao_direct
	_apply_ground()
	_apply_sky()
	_set_technical_edges(fixed.get("technical_edges", false))
	_apply_environment_state()

func _apply_ground() -> void:
	var current := _ground.material_override as ShaderMaterial if _ground != null else null
	if current == null: return
	if _matte == null:
		_matte = current
		_standard_ground_color = current.get_shader_parameter("ground_color")
	var target := _matte
	if _fixed.has("roughness"):
		if _satin == null:
			_satin = ShaderMaterial.new()
			_satin.shader = SATIN_GROUND
		target = _satin
		target.set_shader_parameter("ground_roughness", _fixed.roughness)
		target.set_shader_parameter("ground_specular", _fixed.specular)
	elif _fixed.get("technical_edges", false):
		if _technical_ground == null:
			_technical_ground = ShaderMaterial.new()
			_technical_ground.shader = TECHNICAL_GROUND
		target = _technical_ground
	if target != current:
		for key: String in GROUND_UNIFORMS: target.set_shader_parameter(key, current.get_shader_parameter(key))
		_ground.material_override = target
	target.set_shader_parameter("ground_color", _fixed.get("ground_color", _standard_ground_color))

func _apply_sky() -> void:
	if not _fixed.has("studio_gradient"):
		_runtime_environment.sky = _runtime_sky
		return
	if _studio_sky == null:
		var material := ShaderMaterial.new()
		material.shader = STUDIO_SKY
		_studio_sky = Sky.new()
		_studio_sky.process_mode = Sky.PROCESS_MODE_QUALITY
		_studio_sky.sky_material = material
	if _studio_gradient != _fixed.studio_gradient:
		_studio_gradient = _fixed.studio_gradient
		for parameter: String in _studio_gradient:
			_studio_sky.sky_material.set_shader_parameter(parameter, _studio_gradient[parameter])
			if _satin != null: _satin.set_shader_parameter(parameter, _studio_gradient[parameter])
	_runtime_environment.sky = _studio_sky

func _set_technical_edges(active: bool) -> void:
	if active and RenderingServer.get_current_rendering_method() == "forward_plus" and _technical_edges == null:
		var quad := QuadMesh.new()
		quad.size = Vector2(2.0, 2.0)
		var material := ShaderMaterial.new()
		material.shader = TECHNICAL_EDGES
		# Composite the graphite lines before the additive fixture passes.
		material.render_priority = -2
		_technical_edges = MeshInstance3D.new()
		_technical_edges.name = "TechnicalEdges"
		_technical_edges.mesh = quad
		_technical_edges.material_override = material
		_technical_edges.extra_cull_margin = 16384.0
		_technical_edges.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_technical_edges.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		add_child(_technical_edges)
	if _technical_edges != null: _technical_edges.visible = active

func set_project_background(color: Color) -> void:
	_project_background = color
	if enabled or not _fixed.is_empty():
		if not _fixed.has("background_color"): _runtime_environment.background_color = color

func _apply_ambient_energy(default_energy: float) -> void:
	var value: float = default_energy if _ambient_override == null else float(_ambient_override)
	value = maxf(value, 0.0)
	if not is_equal_approx(_runtime_environment.ambient_light_energy, value):
		_runtime_environment.ambient_light_energy = value
		ambient_changed.emit()


func _ready() -> void:
	_resolve_nodes()
	_prepare_environment_resources()
	_apply_environment_state()


func _process(delta: float) -> void:
	if not enabled or not _fixed.is_empty():
		return
	if not _can_run_runtime_updates():
		return
	if use_continuous_cycle and auto_advance and not diagnostic_time_hold:
		_clock_time = wrapf(_clock_time + delta * cycle_speed, 0.0, 1.0)
		_cycle_elapsed += delta
		if _cycle_elapsed >= AUTO_INTERVAL:
			_cycle_elapsed = fmod(_cycle_elapsed, AUTO_INTERVAL)
			_apply_environment_state()


func apply_now() -> void:
	_resolve_nodes()
	_prepare_environment_resources()
	_apply_environment_state()


func _can_run_runtime_updates() -> bool:
	if Engine.is_editor_hint():
		return force_editor_preview
	return true


func _resolve_nodes() -> void:
	_world_environment = get_node_or_null(world_environment_path) as WorldEnvironment
	_directional_light = get_node_or_null(directional_light_path) as DirectionalLight3D
	_ground = get_node_or_null("../Ground") as MeshInstance3D


func _prepare_environment_resources() -> void:
	if _world_environment == null:
		return
	if _world_environment.environment == null:
		_world_environment.environment = Environment.new()
	_runtime_environment = _world_environment.environment
	if _runtime_environment.sky == _studio_sky and _studio_sky != null: return
	if _runtime_environment.sky == null:
		_runtime_sky = Sky.new()
		_runtime_environment.sky = _runtime_sky
	else:
		_runtime_sky = _runtime_environment.sky
	if _runtime_sky.sky_material == null or not (_runtime_sky.sky_material is ProceduralSkyMaterial):
		_runtime_sky_material = ProceduralSkyMaterial.new()
		_runtime_sky.sky_material = _runtime_sky_material
	else:
		_runtime_sky_material = _runtime_sky.sky_material as ProceduralSkyMaterial


func _apply_environment_state() -> void:
	if _updating or _world_environment == null or _runtime_environment == null or _runtime_sky_material == null:
		return

	if not _fixed.is_empty():
		_runtime_environment.background_mode = Environment.BG_COLOR if _fixed.has("background_color") else Environment.BG_SKY
		_runtime_environment.background_color = _fixed.get("background_color", _project_background)
		_apply_ambient_energy(_fixed.ambient_energy)
		_sync_ground_horizon()
		_apply_directional(_fixed)
		return
	if not enabled:
		_apply_disabled_fallback()
		return

	var target_state: Dictionary = _compute_target_state()
	_apply_environment_dict(target_state)


func _apply_disabled_fallback() -> void:
	_runtime_environment.background_mode = Environment.BG_COLOR
	_runtime_environment.background_color = Color(0.1294, 0.1373, 0.1569, 1.0)
	_sync_ground_horizon()
	_runtime_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_runtime_environment.ambient_light_color = Color(1.0, 1.0, 1.0, 1.0)
	_apply_ambient_energy(ambient_energy_day)
	_runtime_environment.ambient_light_sky_contribution = 0.0
	if _directional_light != null:
		_directional_light.visible = false
		_directional_light.light_energy = 0.0


func _compute_target_state() -> Dictionary:
	if use_continuous_cycle:
		return _state_from_time(time_of_day)
	return _state_for_preset(current_preset)


func _state_from_time(normalized_time: float) -> Dictionary:
	var t := clampf(normalized_time, 0.0, 1.0)
	for index in range(CYCLE_KEYFRAMES.size() - 1):
		var current: Dictionary = CYCLE_KEYFRAMES[index]
		var next: Dictionary = CYCLE_KEYFRAMES[index + 1]
		var start_time: float = float(current["time"])
		var end_time: float = float(next["time"])
		if t >= start_time and t <= end_time:
			var span: float = max(end_time - start_time, 0.0001)
			var local_t: float = clampf((t - start_time) / span, 0.0, 1.0)
			return _lerp_states(_state_for_preset(int(current["preset"])), _state_for_preset(int(next["preset"])), local_t)
	return _state_for_preset(EnvironmentPreset.BLACKOUT_NIGHT)


func _state_for_preset(preset: EnvironmentPreset) -> Dictionary:
	match preset:
		EnvironmentPreset.DAWN:
			return {
				"sky_top_color": Color(0.12, 0.18, 0.30, 1.0),
				"sky_horizon_color": _warm_horizon_color(0.52, 0.40),
				"ground_bottom_color": Color(0.10, 0.10, 0.10, 1.0),
				"sky_energy": 0.38,
				"ambient_energy": lerpf(ambient_energy_night, ambient_energy_day, 0.35),
				"directional_energy": dusk_light_intensity,
				"directional_color": Color(1.00, 0.83, 0.69, 1.0),
				"sun_elevation_deg": 8.0,
				"moon_mode": false,
			}
		EnvironmentPreset.DAY:
			return {
				"sky_top_color": Color(0.30, 0.52, 0.83, 1.0),
				"sky_horizon_color": Color(0.70, 0.82, 0.98, 1.0),
				"ground_bottom_color": Color(0.30, 0.30, 0.30, 1.0),
				"sky_energy": 1.0,
				"ambient_energy": ambient_energy_day,
				"directional_energy": day_light_intensity,
				"directional_color": Color(1.0, 0.98, 0.95, 1.0),
				"sun_elevation_deg": 52.0,
				"moon_mode": false,
			}
		EnvironmentPreset.DUSK:
			return {
				"sky_top_color": Color(0.12, 0.16, 0.32, 1.0),
				"sky_horizon_color": _warm_horizon_color(0.60, 0.62),
				"ground_bottom_color": Color(0.10, 0.10, 0.10, 1.0),
				"sky_energy": 0.32,
				"ambient_energy": lerpf(ambient_energy_day, ambient_energy_night, 0.55),
				"directional_energy": dusk_light_intensity,
				"directional_color": Color(1.0, 0.76, 0.62, 1.0),
				"sun_elevation_deg": 4.0,
				"moon_mode": false,
			}
		EnvironmentPreset.NIGHT:
			return {
				"sky_top_color": Color(0.01, 0.02, 0.05, 1.0),
				"sky_horizon_color": Color(0.03, 0.04, 0.06, 1.0),
				"ground_bottom_color": Color(0.0, 0.0, 0.0, 1.0),
				"sky_energy": 0.06,
				"ambient_energy": ambient_energy_night,
				"directional_energy": moon_light_intensity,
				"directional_color": Color(0.70, 0.76, 0.95, 1.0),
				"sun_elevation_deg": -42.0,
				"moon_mode": true,
			}
		_:
			var blackout_enabled: bool = allow_blackout_night
			return {
				"sky_top_color": Color.BLACK,
				"sky_horizon_color": Color.BLACK,
				"ground_bottom_color": Color.BLACK,
				"sky_energy": 0.0 if blackout_enabled else 0.03,
				"ambient_energy": 0.0 if blackout_enabled else ambient_energy_night * 0.5,
				"directional_energy": 0.0 if blackout_enabled else night_light_intensity,
				"directional_color": Color(0.55, 0.60, 0.82, 1.0),
				"sun_elevation_deg": -68.0,
				"moon_mode": true,
			}


func _lerp_states(start: Dictionary, target: Dictionary, t: float) -> Dictionary:
	var result := {}
	for key in [
		"sky_top_color",
		"sky_horizon_color",
		"ground_bottom_color",
		"sky_energy",
		"ambient_energy",
		"directional_energy",
		"directional_color",
		"sun_elevation_deg",
	]:
		if start[key] is Color:
			result[key] = (start[key] as Color).lerp(target[key] as Color, t)
		else:
			result[key] = lerpf(float(start[key]), float(target[key]), t)
	result["moon_mode"] = bool(start["moon_mode"]) if t < 0.5 else bool(target["moon_mode"])
	return result


func _apply_environment_dict(state: Dictionary) -> void:
	_runtime_environment.background_mode = Environment.BG_SKY
	if _runtime_environment.background_color != _project_background: _runtime_environment.background_color = _project_background
	_runtime_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_runtime_environment.ambient_light_color = Color(1.0, 1.0, 1.0, 1.0)
	_apply_ambient_energy(state["ambient_energy"])
	_runtime_environment.ambient_light_sky_contribution = 0.0

	var lower_horizon: Color = state.get("ground_horizon_color", state["ground_bottom_color"])
	if _runtime_sky_material.sky_top_color != state.sky_top_color:
		_runtime_sky_material.sky_top_color = state.sky_top_color
	if _runtime_sky_material.sky_horizon_color != state.sky_horizon_color:
		_runtime_sky_material.sky_horizon_color = state.sky_horizon_color
	if _runtime_sky_material.ground_bottom_color != state.ground_bottom_color:
		_runtime_sky_material.ground_bottom_color = state.ground_bottom_color
	if _runtime_sky_material.ground_horizon_color != lower_horizon:
		_runtime_sky_material.ground_horizon_color = lower_horizon
	var sky_curve: float = state.get("sky_curve", 0.18)
	var ground_curve: float = state.get("ground_curve", 0.20)
	var energy := maxf(state.sky_energy, 0.0)
	if not is_equal_approx(_runtime_sky_material.sky_curve, sky_curve): _runtime_sky_material.sky_curve = sky_curve
	if not is_equal_approx(_runtime_sky_material.ground_curve, ground_curve): _runtime_sky_material.ground_curve = ground_curve
	if not is_equal_approx(_runtime_sky_material.sun_curve, 0.015): _runtime_sky_material.sun_curve = 0.015
	if _runtime_sky_material.use_debanding: _runtime_sky_material.use_debanding = false
	if not is_equal_approx(_runtime_sky_material.energy_multiplier, energy): _runtime_sky_material.energy_multiplier = energy
	_sync_ground_horizon()

	_apply_directional(state)

func _apply_directional(state: Dictionary) -> void:
	if _directional_light != null:
		var directional_energy: float = max(float(state["directional_energy"]), 0.0)
		_directional_light.visible = directional_energy > 0.0005
		_directional_light.light_energy = directional_energy
		if state.has("directional_color"): _directional_light.light_color = state.directional_color
		if state.has("sun_elevation_deg"): _directional_light.rotation_degrees = Vector3(-float(state.sun_elevation_deg), -45.0, 0.0)


func _warm_horizon_color(base_intensity: float, dusk_factor: float) -> Color:
	var warm := Color(1.0, 0.56, 0.31, 1.0)
	var cool := Color(0.40, 0.52, 0.78, 1.0)
	var blend: Color = cool.lerp(warm, clampf(horizon_warmth + dusk_factor * 0.2, 0.0, 1.0))
	return Color(
		clampf(blend.r * base_intensity * horizon_intensity, 0.0, 1.0),
		clampf(blend.g * base_intensity * horizon_intensity, 0.0, 1.0),
		clampf(blend.b * base_intensity * horizon_intensity, 0.0, 1.0),
		1.0
	)


# Match the distant opaque receiver to the lower sky in linear HDR, before tonemapping.
func _sync_ground_horizon() -> void:
	if _fixed.has("studio_gradient") or _ground == null or not (_ground.material_override is ShaderMaterial):
		return
	var material := _ground.material_override as ShaderMaterial
	if _runtime_environment.background_mode == Environment.BG_COLOR:
		material.set_shader_parameter("horizon_color", _runtime_environment.background_color)
		material.set_shader_parameter("horizon_energy", _runtime_environment.background_energy_multiplier)
		return
	material.set_shader_parameter("horizon_color", _runtime_sky_material.ground_horizon_color)
	material.set_shader_parameter("horizon_energy", _runtime_sky_material.energy_multiplier * _runtime_sky_material.ground_energy_multiplier)
