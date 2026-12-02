extends SceneTree

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const Snapshot = preload("res://scripts/rendering/appearance_snapshot.gd")
const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")

var test = TestCase.new()
var app: Node3D
var state: RefCounted

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var path := UserPreferences.SETTINGS_FILE_PATH
	var existed := FileAccess.file_exists(path)
	var original := FileAccess.get_file_as_bytes(path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.set_value("unrelated", "value", "keep")
	config.set_value(UserPreferences.APPEARANCES, "custom_3", '{"version":"unsupported"}')
	config.set_value(UserPreferences.APPEARANCES, "custom_4", "{ corrupted")
	config.save(path)
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	state = app._appearance
	var choices: Array = state.choices()
	test.check(choices.size() == 8, "Four factory entries and four Custom entries")
	for index in range(4):
		test.check(choices[index + 4].id == Profiles.CUSTOM_IDS[index] and not choices[index + 4].populated,
			"Missing or malformed slots load as empty with stable IDs")
	state.select_profile("custom_4")
	test.check(state.profile == Profiles.STANDARD, "Empty slot leaves the active appearance alone")
	var untouched := FileAccess.get_sha256(path)
	state.set_gain(state.gain(Profiles.LENS_GAIN), Profiles.LENS_GAIN)
	state.set_haze(state.haze_ratio())
	state.set_ambient(state.ambient())
	test.check(not state.is_modified(), "Setting the current effective values is a no-op")
	state.set_gain(2.5, Profiles.LENS_GAIN)
	test.check_close(app._project_visual_settings.lens_emission_multiplier, 1.0, 0.001, "Quick gain preserves project base")
	test.check(FileAccess.get_sha256(path) == untouched, "Changing controls never writes preferences")
	state.reset_adjustments()
	test.check(not state.is_modified() and state.gain(Profiles.LENS_GAIN) == 1.0, "Factory reset releases the gain")

	var factory := Profiles.FACTORY.duplicate(true)
	for index in range(Profiles.factory_ids().size()):
		_exercise_slot(Profiles.factory_ids()[index], Profiles.CUSTOM_IDS[index], index)
	test.check(Profiles.FACTORY == factory, "Slot workflows preserve factory calibration")
	test.check(config.load(path) == OK and config.get_value("unrelated", "value") == "keep",
		"Explicit saves preserve unrelated preferences")
	var reload := UserPreferences.new()
	reload.load_from_disk()
	test.check(reload.custom_profile("custom_2") == state.slot("custom_2"), "A new preference owner restores saved slots")
	reload._settings_path = "user://missing-%d/profile.cfg" % OS.get_process_id()
	var replacement: Dictionary = state.slot("custom_2")
	replacement.name = "Unpublished"
	test.check(reload.write_custom_profile("custom_2", replacement) != OK
		and reload.custom_profile("custom_2") == state.slot("custom_2"),
		"Failed writes keep the previously published slot visible")
	_exercise_clock()
	_exercise_controls()
	await _exercise_project()
	app._clear_scene()
	app.free()
	if existed:
		var backup := FileAccess.open(path, FileAccess.WRITE)
		backup.store_buffer(original)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	test.finish(self)

func _exercise_slot(factory: String, id: String, index: int) -> void:
	state.select_profile(factory)
	state.set_ambient(0.24 + index * 0.04)
	state.set_haze(0.16 + index * 0.04)
	state.set_gain(1.7 + index, Profiles.LENS_GAIN)
	state.set_gain(14.0 + index, Profiles.BEAM_GAIN)
	state.set_gain(0.8 + index * 0.1, Profiles.FOOTPRINT_GAIN)
	var environment: Environment = app.world_environment.environment
	var sky: Sky = environment.sky
	var ground: Material = app.get_node("Ground").material_override
	var style: Vector2 = state._beam_style
	var signature := [state.ambient(), state.haze_ratio(), state.gain(Profiles.LENS_GAIN), state.gain(Profiles.BEAM_GAIN),
		state.gain(Profiles.FOOTPRINT_GAIN)]
	test.check(state.save_custom(id, "Théâtre %d" % index) == OK and state.profile == id and not state.is_modified(),
		"Saving captures and selects " + id)
	test.check([state.ambient(), state.haze_ratio(), state.gain(Profiles.LENS_GAIN), state.gain(Profiles.BEAM_GAIN),
		state.gain(Profiles.FOOTPRINT_GAIN)] == signature, "Saving does not alter supported effective values")
	test.check(environment.sky == sky and app.get_node("Ground").material_override == ground and state._beam_style == style,
		"Saving keeps sky, ground and beam style")
	var saved: Dictionary = state.slot(id)
	var decoded := Snapshot.read(JSON.parse_string(JSON.stringify(saved, "", true, true)))
	test.check(decoded == saved, "Primitive JSON restores the complete snapshot")
	decoded.gains[Profiles.BEAM_GAIN] = -1
	test.check(Snapshot.read(decoded).is_empty() and state.slot(id) == saved,
		"Invalid gains are rejected and snapshots are isolated")
	state.set_gain(0, Profiles.BEAM_GAIN)
	state.select_profile(id)
	test.check(state.is_modified() and state.gain(Profiles.BEAM_GAIN) == 0.0 and state.slot(id) == saved,
		"Reselecting retains temporary zero without mutating slot")
	state.reset_adjustments()
	test.check(not state.is_modified() and state.gain(Profiles.BEAM_GAIN) == signature[3], "Custom reset restores its baseline")
	state.select_profile(Profiles.STANDARD)
	state.select_profile(id)
	test.check(environment.sky == sky and app.get_node("Ground").material_override == ground and state._beam_style == style,
		"Recall restores the exact factory-derived style")

func _exercise_clock() -> void:
	state.select_profile(Profiles.STANDARD)
	app._apply_visual_settings({"environment_use_continuous_cycle": true, "environment_auto_advance": true,
		"environment_cycle_speed": 0.08, "environment_time_of_day": 0.66, "environment_horizon_intensity": 1.5})
	var clock: DayNightEnvironmentController = app.day_night_environment_controller
	test.check(state.save_custom("custom_1", "Touring day") == OK and state.has_custom_cycle() and clock.auto_advance,
		"Standard-derived Custom keeps its live clock policy")
	app._apply_visual_settings({"environment_time_of_day": 0.37, "environment_auto_advance": false, "environment_horizon_intensity": 0.7})
	clock._process(0.5)
	var time := clock.time_of_day
	test.check(time > 0.66 and is_equal_approx(clock.horizon_intensity, 1.5) and not state.is_modified(),
		"Underlying project edits preserve the Custom cycle and advancing time does not modify it")
	state.set_ambient(0.9)
	state.reset_adjustments()
	test.check(time == clock.time_of_day and state.ambient() < 0.9, "Reset releases explicit ambient without rewinding the clock")
	state.select_profile(Profiles.STANDARD)
	test.check(is_equal_approx(clock.time_of_day, 0.37) and not clock.auto_advance and is_equal_approx(clock.horizon_intensity, 0.7),
		"Leaving Custom restores the project cycle rather than mutating it")

func _exercise_controls() -> void:
	var toolbar: Control = app.app_shell._toolbar
	var anchor: Button = toolbar.get_node("Appearance")
	var popup: PopupPanel = anchor.get_child(0)
	anchor.pressed.emit()
	test.check(popup.visible and popup._options.size() == 8, "The quick popup exposes all available slots")
	var optical: VisualSettingsWindow = app.visual_settings_window
	popup._gains[Profiles.LENS_GAIN].value = 2.85
	test.check_close(optical._renderer_panel._controls[Profiles.LENS_GAIN].value, 2.85, 0.001, "Quick gain syncs Advanced")
	optical._on_panel_setting_changed(Profiles.LENS_GAIN, 2.4)
	test.check_close(popup._gains[Profiles.LENS_GAIN].value, 2.4, 0.001, "Advanced edits the same working override")
	state.select_profile("custom_2")
	optical._apply_quick_preset(optical.BeamPresentationOptionsScript.PRESET_NAMES[0])
	test.check(state.profile == "custom_2" and state.gain(Profiles.LENS_GAIN) == state.slot("custom_2").gains[Profiles.LENS_GAIN],
		"Optical preset edits keep Custom overlays")
	app._apply_visual_settings({"beam_presentation": 2})
	test.check(state.footprint_gain_key() == Profiles.SPOT_GAIN and not popup._gains[Profiles.BEAM_GAIN].editable,
		"Native shadow controls the realtime gain and advertises the lack of an independent shaft gain")
	var footprint: float = state.gain(Profiles.FOOTPRINT_GAIN)
	popup._footprint.value = 0.32
	test.check_close(state.gain(Profiles.SPOT_GAIN), 0.32, 0.001, "Quick footprint writes only the applicable gain")
	test.check(state.gain(Profiles.FOOTPRINT_GAIN) == footprint, "Native spot and Vector Prism gains stay independent")
	if state.haze_key() == Profiles.SHARED_HAZE:
		state.set_haze(0.5)
		app._apply_visual_settings({"beam_presentation": 1})
		var captured: Dictionary = state._capture("Cross-renderer haze")
		test.check_close(captured.haze[Profiles.SHARED_HAZE], 0.04, 0.001,
			"Capturing in Vector Prism retains the separately edited fog density")
	app._apply_visual_settings({"beam_presentation": 3, "enable_realtime_spotlights": false})
	test.check(not popup._footprint.editable and not popup._haze.editable, "Unavailable controls are disabled")
	var destination: Dictionary = state.slot("custom_3")
	popup._save_buttons["custom_3"].pressed.emit()
	test.check(popup.visible and not popup._dialog.visible and state.profile == "custom_3"
		and state.slot("custom_3").name == destination.name and not state.is_modified(),
		"Save overwrites directly and retains the slot name")
	popup._rename_buttons["custom_3"].pressed.emit()
	test.check(popup._dialog.visible and popup._dialog.title == "Rename appearance", "Rename opens the name field")
	popup._dialog._entry.text = "Balcony"
	popup._dialog.confirmed.emit()
	test.check(state.slot("custom_3").name == "Balcony" and not popup._dialog.visible, "Rename publishes the new name")
	state.clear_custom("custom_4")
	anchor.pressed.emit()
	test.check(popup._options["custom_4"].disabled and popup._rename_buttons["custom_4"].disabled,
		"An empty slot can be saved before it can be selected or renamed")
	popup._save_buttons["custom_4"].pressed.emit()
	test.check(state.profile == "custom_4" and state.slot("custom_4").name == "Custom 4" and not popup._dialog.visible,
		"Saving an empty slot uses its default name")
	popup._options["custom_3"].pressed.emit()
	test.check(state.profile == "custom_3" and popup._options["custom_3"].button_pressed, "Clicking a saved slot activates it")
	popup.hide()

func _exercise_project() -> void:
	var source := ProjectSettings.globalize_path("user://custom-profiles-%d.mvr" % OS.get_process_id())
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source])) == 0, "Generate canonical source")
	var imported: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(imported.ok, "Import production fixture scene")
	if not imported.ok: return
	state.select_profile("custom_2")
	var saved: Dictionary = state.slot("custom_2")
	state.set_gain(0.0, Profiles.LENS_GAIN)
	state.set_haze(0)
	var archive := source.get_basename() + ".pvz"
	app._on_save_project_selected(archive)
	test.check(state.rename_custom("custom_2", "Renamed globally") == OK, "Rename persists")
	var preferences := UserPreferences.new()
	preferences.load_from_disk()
	test.check(preferences.custom_profile("custom_2").name == "Renamed globally", "Reload reads the renamed preset")
	state.select_profile("programming")
	test.check(state.save_custom("custom_2", "Replacement") == OK, "Overwrite installs a different source snapshot")
	await app._open_project(archive)
	test.check(state.profile == "custom_2" and state.is_detached() and state.display_name().ends_with(" (Project)"),
		"PVZ tracks its embedded snapshot even when the global slot differs")
	test.check(state.gain(Profiles.LENS_GAIN) == 0 and state.haze_ratio() == 0.0 and state.is_modified(),
		"PVZ restores explicit working zeros")
	test.check(app._project_visual_settings.lens_emission_multiplier == 1.0, "Effective gains never leak into project base")
	var revision: int = app._active_beam_renderer._resource_revision
	var counters := Updates.counters(app)
	state.reset_adjustments()
	test.check(state.gain(Profiles.LENS_GAIN) == saved.gains[Profiles.LENS_GAIN] and state.profile == "custom_2",
		"Reset restores embedded values rather than the replacement global slot")
	test.check(revision == app._active_beam_renderer._resource_revision and Updates.counters(app) == counters,
		"Resetting nonstructural gains retains renderer resources")
	var anchor: Button = app.app_shell._toolbar.get_node("Appearance")
	anchor.pressed.emit()
	var popup: PopupPanel = anchor.get_child(0)
	popup._options["custom_2"].pressed.emit()
	test.check(state.display_name() == "Replacement" and not state.is_detached(),
		"Clicking the global slot replaces the distinct active project snapshot")
	popup._rename_buttons["custom_2"].pressed.emit()
	popup._dialog._clear_button.pressed.emit()
	test.check(popup._dialog.title == "Clear appearance" and not state.slot("custom_2").is_empty(), "Clear waits for confirmation")
	popup._dialog.confirmed.emit()
	test.check(state.slot("custom_2").is_empty() and state.is_detached() and state.display_name() == "Replacement (Detached)",
		"Clearing the active global slot retains the working appearance")
	preferences.load_from_disk()
	test.check(preferences.custom_profile("custom_2").is_empty(), "Clear persists")
	await app._open_project(archive)
	test.check(state.display_name() == saved.name + " (Project)" and state.gain(Profiles.LENS_GAIN) == 0,
		"PVZ opens independently on an installation without the slot")
	var exported := source.get_basename() + "-export.mvr"
	test.check(app.app_shell.document.export_mvr(exported) and FileAccess.get_sha256(source) == FileAccess.get_sha256(exported),
		"Custom appearance never modifies canonical MVR bytes")
	var plain: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(plain.ok and state.profile == Profiles.STANDARD and not state.is_modified() and state.gain(Profiles.LENS_GAIN) == 1.0,
		"New MVR resets project-owned presentation")
