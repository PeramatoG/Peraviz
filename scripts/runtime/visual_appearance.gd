extends RefCounted

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")

signal changed

var profile := Profiles.STANDARD
var ambient_override: Variant
var haze_override: Variant
var _viewer: Node3D
var _published_shaft := -1.0
var _beam_style := Vector2.ONE
var _surfaces := preload("res://scripts/rendering/appearance_surfaces.gd").new()
var _surface_style := ""

func configure(viewer: Node3D) -> void:
	_viewer = viewer
	RenderingServer.global_shader_parameter_set(&"peraviz_appearance_shaft_density", -1.0)
	RenderingServer.global_shader_parameter_set(&"peraviz_presentation_beams", Vector2.ONE)
	RenderingServer.global_shader_parameter_set(&"peraviz_clay_surfaces", false)

func select_profile(id: String) -> void:
	id = Profiles.resolve(id)
	if profile == id: return
	restore({"version": Profiles.VERSION, "profile": id})

func restore(value: Variant) -> void:
	var saved := Profiles.read_saved(value)
	profile = saved.get("profile", Profiles.STANDARD)
	ambient_override = saved.get("ambient")
	haze_override = saved.get("haze")
	var factory: Dictionary = Profiles.FACTORY[profile]
	_viewer.day_night_environment_controller.set_appearance(factory if profile != Profiles.STANDARD else {}, ambient_override)
	var style: Vector2 = Profiles.PRESENTATION_BEAMS if factory.get("presentation_beams", false) else Vector2.ONE
	if style != _beam_style:
		_beam_style = style
		RenderingServer.global_shader_parameter_set(&"peraviz_presentation_beams", style)
	var surface_style: String = factory.get("surface_style", "")
	if surface_style != _surface_style:
		_surface_style = surface_style
		RenderingServer.global_shader_parameter_set(&"peraviz_clay_surfaces", _surface_style == "clay")
		apply_scene_surfaces(_viewer.proxies_root)
	apply_haze()
	changed.emit()

func apply_scene_surfaces(root: Node) -> void:
	_surfaces.apply(root, _surface_style)

func clear_scene_surfaces() -> void:
	_surfaces.clear()

func open_plain_scene(previous_was_project: bool) -> void:
	restore({})
	if not previous_was_project: return
	var defaults := VisualSettingsWindow.DEFAULT_SETTINGS
	var reset := {}
	for key: String in defaults:
		if key.begins_with("environment_") or key in [
			Profiles.SHAFT_HAZE, Profiles.SHARED_HAZE, "shared_haze_margin", "beam_haze_density",
			"ambient_multiplier", "ambient_fog_density", "background_color", "volumetric_fog_density",
			"volumetric_fog_length", "volumetric_fog_fade"]:
			reset[key] = defaults[key]
	_viewer._apply_visual_settings(reset)

func with_saved_appearance(base: Dictionary) -> Dictionary:
	var result := base.duplicate()
	var environment: DayNightEnvironmentController = _viewer.day_night_environment_controller
	if is_instance_valid(environment) and environment.use_continuous_cycle:
		result["environment_time_of_day"] = environment.time_of_day
	var saved := {"version": Profiles.VERSION, "profile": profile}
	if ambient_override != null: saved["ambient"] = ambient_override
	if haze_override != null: saved["haze"] = haze_override
	result["appearance"] = saved
	return result

func reset_adjustments() -> void:
	if is_modified(): restore({"version": Profiles.VERSION, "profile": profile})

func is_modified() -> bool:
	return ambient_override != null or haze_override != null

func set_ambient(value: float) -> void:
	var next: Variant = Profiles.finite_value(value, 1.0)
	if next == null or next == ambient_override: return
	ambient_override = next
	_viewer.day_night_environment_controller.set_ambient_override(next)
	changed.emit()

func set_haze(value: float) -> void:
	var next: Variant = Profiles.finite_value(value, 1.0)
	if next == null or next == haze_override or haze_key().is_empty(): return
	haze_override = next
	apply_haze()
	changed.emit()

func ambient() -> float:
	return _viewer.world_environment.environment.ambient_light_energy

func haze_key() -> String:
	var settings: Dictionary = _viewer._visual_settings
	if int(settings.get("beam_render_mode", 0)) != 0: return ""
	match int(settings.get("beam_presentation", 1)):
		1: return Profiles.SHAFT_HAZE
		0, 2:
			if RenderingServer.get_current_rendering_method() == "forward_plus" and float(settings.get("volumetric_fog_density", 0.0)) <= 0.0:
				return Profiles.SHARED_HAZE
	return ""

func has_haze_override() -> bool:
	return haze_override != null or Profiles.FACTORY[profile].has("haze")

func haze_ratio() -> float:
	var key := haze_key()
	return haze_value(key) / Profiles.haze_max(key) if not key.is_empty() else 0.0

func haze_value(key: String) -> float:
	var saved: float = float(_viewer._visual_settings.get(key, 0.0))
	if key != haze_key(): return saved
	if haze_override != null: return float(haze_override) * Profiles.haze_max(key)
	return float(Profiles.FACTORY[profile].get("haze", {}).get(key, saved))

func notify_settings_changed() -> void:
	changed.emit()

func apply_haze() -> void:
	var key := haze_key()
	var shaft := haze_value(key) if key == Profiles.SHAFT_HAZE and has_haze_override() else -1.0
	if _published_shaft != shaft:
		RenderingServer.global_shader_parameter_set(&"peraviz_appearance_shaft_density", shaft)
		_published_shaft = shaft
	var shared: SharedHazeController = _viewer._shared_haze_controller
	if shared != null: shared.set_density(haze_value(Profiles.SHARED_HAZE))
