extends RefCounted

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const Snapshot = preload("res://scripts/rendering/appearance_snapshot.gd")
const SurfacePolicy = preload("res://scripts/runtime/surface_light_policy.gd")

signal changed
signal catalog_changed

var profile := Profiles.STANDARD
var ambient_override: Variant
var haze_override: Variant
var _haze_overrides := {}
var _gain_overrides := {}
var _selected := {}
var _project_selection := false
var _cycle_start: Variant
var _prefs: UserPreferences
var _viewer: Node3D
var _published_shaft := -1.0
var _beam_style := Vector2.ONE
var _surfaces := preload("res://scripts/rendering/appearance_surfaces.gd").new()
var _surface_style := ""

func configure(viewer: Node3D) -> void:
	_viewer = viewer
	_prefs = viewer._user_preferences
	RenderingServer.global_shader_parameter_set(&"peraviz_appearance_shaft_density", -1.0)
	RenderingServer.global_shader_parameter_set(&"peraviz_presentation_beams", Vector2.ONE)
	RenderingServer.global_shader_parameter_set(&"peraviz_clay_surfaces", false)

func choices() -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for id: String in Profiles.factory_ids():
		rows.append({"id": id, "name": Profiles.label(id), "factory": true, "populated": true})
	for id: String in Profiles.CUSTOM_IDS:
		var snapshot := _prefs.custom_profile(id)
		rows.append({"id": id, "name": snapshot.get("name", Profiles.label(id)), "factory": false, "populated": not snapshot.is_empty()})
	return rows

func slot(id: String) -> Dictionary:
	return _prefs.custom_profile(id)

func display_name() -> String:
	if _selected.is_empty(): return Profiles.label(profile)
	if not is_detached(): return _selected.name
	return _selected.name + (" (Project)" if _project_selection else " (Detached)")

func is_detached() -> bool:
	return not _selected.is_empty() and not _prefs.matches_custom_profile(profile, _selected)

func select_profile(id: String, recall_global: bool = false) -> void:
	id = Profiles.resolve(id)
	if profile == id and not recall_global: return
	var saved := {"version": Profiles.VERSION, "profile": id}
	if id in Profiles.CUSTOM_IDS:
		var snapshot := _prefs.custom_profile(id)
		if snapshot.is_empty(): return
		saved["snapshot"] = snapshot
	restore(saved)

# Project loading supplies its base settings next, while the scene is hidden.
func restore(value: Variant, recompose: bool = true) -> void:
	var saved := Snapshot.read_project(value)
	var previous_live := has_custom_cycle()
	var previous_clock: float = _viewer.day_night_environment_controller.time_of_day
	profile = saved.get("profile", Profiles.STANDARD)
	_selected = saved.get("snapshot", {})
	_project_selection = not recompose and not _selected.is_empty()
	_cycle_start = saved.get("playhead", _selected.get("cycle", {}).get("environment_time_of_day"))
	if recompose and has_custom_cycle() and not previous_live:
		_viewer._project_visual_settings["environment_time_of_day"] = previous_clock
	ambient_override = saved.get("ambient")
	haze_override = saved.get("haze") if _selected.is_empty() else null
	_haze_overrides = saved.get("haze", {}) if not _selected.is_empty() else {}
	_gain_overrides = saved.get("gains", {})
	_apply_style()
	if not recompose: return
	_viewer._apply_visual_settings({}, false, false)
	if previous_live or has_custom_cycle():
		_viewer.day_night_environment_controller.time_of_day = _viewer._visual_settings.environment_time_of_day
	apply_haze()
	changed.emit()

func save_custom(id: String, label: String) -> Error:
	var captured := _capture(label)
	if captured.is_empty(): return ERR_INVALID_DATA
	var result := _prefs.write_custom_profile(id, captured)
	if result == OK:
		restore({"version": Profiles.VERSION, "profile": id, "snapshot": captured})
		catalog_changed.emit()
	return result

func rename_custom(id: String, label: String) -> Error:
	var snapshot := slot(id)
	if snapshot.is_empty(): return ERR_DOES_NOT_EXIST
	var rename_active := profile == id and not _project_selection and not is_detached()
	snapshot.name = label
	var result := _prefs.write_custom_profile(id, snapshot)
	if result == OK:
		if rename_active: _selected = slot(id)
		catalog_changed.emit()
		changed.emit()
	return result

func clear_custom(id: String) -> Error:
	var result := _prefs.write_custom_profile(id, {})
	if result == OK:
		catalog_changed.emit()
		changed.emit()
	return result

func _capture(label: String) -> Dictionary:
	var source: String = _selected.get("source", profile)
	var environment := _fixed_settings()
	var gains := {}
	for key in Profiles.GAINS: gains[key] = gain(key)
	var snapshot := {"version": Profiles.VERSION, "name": label, "source": source, "fixed": Snapshot.encode(environment),
		"beams": [_beam_style.x, _beam_style.y], "gains": gains,
		"haze": {Profiles.SHAFT_HAZE: haze_value(Profiles.SHAFT_HAZE), Profiles.SHARED_HAZE: haze_value(Profiles.SHARED_HAZE)}}
	var explicit: Variant = _effective_ambient_override()
	if explicit != null: snapshot["ambient"] = explicit
	if source == Profiles.STANDARD:
		var cycle := {}
		for key in Snapshot.CYCLE_FIELDS: cycle[key] = _viewer._visual_settings[key]
		cycle.environment_time_of_day = _viewer.day_night_environment_controller.time_of_day
		var color: Color = _viewer._visual_settings.background_color
		snapshot["background"] = [color.r, color.g, color.b, color.a]
		snapshot["cycle"] = cycle
	return Snapshot.read(snapshot)

func _fixed_settings() -> Dictionary:
	if not _selected.is_empty(): return Snapshot.decode_fixed(_selected)
	var fixed := Profiles.factory_settings(profile)
	fixed.erase("haze")
	return fixed

func _apply_style() -> void:
	var fixed := _fixed_settings()
	_viewer.day_night_environment_controller.set_appearance(fixed, _effective_ambient_override())
	var style: Vector2 = Profiles.PRESENTATION_BEAMS if fixed.get("presentation_beams", false) else Vector2.ONE
	if not _selected.is_empty(): style = Vector2(_selected.beams[0], _selected.beams[1])
	if style != _beam_style:
		_beam_style = style
		RenderingServer.global_shader_parameter_set(&"peraviz_presentation_beams", style)
	var surface_style: String = fixed.get("surface_style", "")
	if surface_style != _surface_style:
		_surface_style = surface_style
		RenderingServer.global_shader_parameter_set(&"peraviz_clay_surfaces", _surface_style == "clay")
		apply_scene_surfaces(_viewer.proxies_root)

func apply_scene_surfaces(root: Node) -> void:
	_surfaces.apply(root, _surface_style)

func clear_scene_surfaces() -> void:
	_surfaces.clear()

func has_custom_cycle() -> bool:
	return _selected.has("cycle")

# Only cold visual settings updates compose this copy. The native and script
# presentation paths both continue to read the same effective configuration.
func compose(base: Dictionary, effective: Dictionary) -> void:
	for key in base: effective[key] = base[key]
	if has_custom_cycle():
		effective.merge(_selected.cycle, true)
		effective["environment_time_of_day"] = _cycle_start
		var color: Array = _selected.background
		effective["background_color"] = Color(color[0], color[1], color[2], color[3])
	effective.merge(_selected.get("gains", {}), true)
	effective.merge(_gain_overrides, true)

func open_plain_scene(previous_was_project: bool) -> void:
	restore({})
	if not previous_was_project: return
	var defaults := VisualSettingsWindow.DEFAULT_SETTINGS
	var reset := {}
	for key: String in defaults:
		if key.begins_with("environment_") or Profiles.GAINS.has(key) or key in [
			Profiles.SHAFT_HAZE, Profiles.SHARED_HAZE, "shared_haze_margin", "beam_haze_density",
			"ambient_multiplier", "ambient_fog_density", "background_color", "volumetric_fog_density",
			"volumetric_fog_length", "volumetric_fog_fade"]:
			reset[key] = defaults[key]
	_viewer._apply_visual_settings(reset)

func with_saved_appearance(base: Dictionary) -> Dictionary:
	var result := base.duplicate()
	var environment: DayNightEnvironmentController = _viewer.day_night_environment_controller
	var saved := {"version": Profiles.VERSION, "profile": profile}
	if has_custom_cycle():
		saved["playhead"] = environment.time_of_day
	elif environment.use_continuous_cycle:
		result["environment_time_of_day"] = environment.time_of_day
	if not _selected.is_empty(): saved["snapshot"] = _selected.duplicate(true)
	if ambient_override != null: saved["ambient"] = ambient_override
	if haze_override != null: saved["haze"] = haze_override
	if not _haze_overrides.is_empty(): saved["haze"] = _haze_overrides.duplicate()
	if not _gain_overrides.is_empty(): saved["gains"] = _gain_overrides.duplicate()
	result["appearance"] = saved
	return result

func reset_adjustments() -> void:
	if not is_modified(): return
	ambient_override = null
	haze_override = null
	_haze_overrides.clear()
	_gain_overrides.clear()
	_viewer.day_night_environment_controller.set_ambient_override(_effective_ambient_override())
	_viewer._apply_visual_settings({}, false, false)
	apply_haze()
	changed.emit()

func is_modified() -> bool:
	return ambient_override != null or haze_override != null or not _haze_overrides.is_empty() or not _gain_overrides.is_empty()

func _effective_ambient_override() -> Variant:
	return ambient_override if ambient_override != null else _selected.get("ambient")

func set_ambient(value: float) -> void:
	var next: Variant = Profiles.finite_value(value, 1.0)
	if next == null or is_equal_approx(next, ambient()): return
	var baseline: float = _selected.get("ambient", _viewer.day_night_environment_controller.baseline_ambient())
	ambient_override = null if is_equal_approx(next, baseline) else next
	_viewer.day_night_environment_controller.set_ambient_override(_effective_ambient_override())
	changed.emit()

func ambient() -> float:
	return _viewer.world_environment.environment.ambient_light_energy

func set_haze(value: float) -> void:
	var key := haze_key()
	var next: Variant = Profiles.finite_value(value, 1.0)
	if next == null or key.is_empty() or is_equal_approx(next, haze_ratio()): return
	var density: float = next * Profiles.haze_max(key)
	var matches := is_equal_approx(density, _base_haze(key))
	if _selected.is_empty():
		haze_override = null if matches else next
	elif matches: _haze_overrides.erase(key)
	else: _haze_overrides[key] = density
	apply_haze()
	changed.emit()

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
	return haze_override != null or not _selected.is_empty() or Profiles.factory_settings(profile).has("haze")

func haze_ratio() -> float:
	var key := haze_key()
	return haze_value(key) / Profiles.haze_max(key) if not key.is_empty() else 0.0

func _base_haze(key: String) -> float:
	var defaults: Dictionary = _selected.get("haze", {})
	if _selected.is_empty(): defaults = Profiles.factory_settings(profile).get("haze", {})
	return float(defaults.get(key, _viewer._visual_settings.get(key, 0.0)))

func haze_value(key: String) -> float:
	if key == haze_key() and haze_override != null: return float(haze_override) * Profiles.haze_max(key)
	return float(_haze_overrides.get(key, _base_haze(key)))

func gain(key: String) -> float:
	return float(_viewer._visual_settings.get(key, 0.0))

func has_gain_override(key: String) -> bool:
	return _gain_overrides.has(key) or _selected.get("gains", {}).has(key)

func set_gain(value: float, key: String) -> void:
	if not Profiles.GAINS.has(key): return
	var next: Variant = Profiles.finite_value(value, Profiles.GAINS[key])
	if next == null or is_equal_approx(gain(key), next): return
	var base: Dictionary = _viewer._project_visual_settings
	var baseline: float = _selected.get("gains", {}).get(key, base.get(key, 0.0))
	if is_equal_approx(baseline, next): _gain_overrides.erase(key)
	else: _gain_overrides[key] = next
	_viewer._apply_visual_settings({})

func has_independent_beam_gain() -> bool:
	var settings: Dictionary = _viewer._visual_settings
	return int(settings.get("beam_render_mode", 0)) != 0 or int(settings.get("beam_presentation", 1)) not in [0, 2]

func footprint_gain_key() -> String:
	var settings: Dictionary = _viewer._visual_settings
	var presentation: int = int(settings.get("beam_presentation", 1))
	var realtime: bool = bool(settings.get("enable_realtime_spotlights", false))
	if presentation in [0, 2] or (presentation == 3 and realtime): return Profiles.SPOT_GAIN
	if presentation != 1: return ""
	if realtime or not SurfacePolicy.custom(settings): return Profiles.FOOTPRINT_GAIN
	if int(settings.get("beam_render_mode", 0)) == 0 and RenderingServer.get_current_rendering_method() == "forward_plus":
		return Profiles.FOOTPRINT_GAIN
	return ""

func notify_settings_changed() -> void:
	changed.emit()

func apply_haze() -> void:
	var key := haze_key()
	var shaft := haze_value(key) if key == Profiles.SHAFT_HAZE and has_haze_override() else -1.0
	if _published_shaft != shaft:
		RenderingServer.global_shader_parameter_set(&"peraviz_appearance_shaft_density", shaft)
		_published_shaft = shaft
	var shared: SharedHazeController = _viewer._shared_haze_controller
	if shared != null:
		var density: float = haze_value(Profiles.SHARED_HAZE) if key == Profiles.SHARED_HAZE else float(_viewer._visual_settings.get(Profiles.SHARED_HAZE, 0.0))
		shared.set_density(density)
