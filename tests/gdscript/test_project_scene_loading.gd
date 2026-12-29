extends SceneTree

const Local = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const Extinction = preload("res://scripts/runtime/atmospheric_extinction.gd")
const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")
var test = TestCase.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var path := ProjectSettings.globalize_path("user://generated_project_loading.mvr")
	var project_path := ProjectSettings.globalize_path("user://generated_project_loading.pvz")
	test.check(OS.execute("python3", PackedStringArray([ProjectSettings.globalize_path("res://tests/integration/generate_render_group_fixture.py"), path, "--instances=2"])) == 0, "Generate generic repeated fixtures for the real PVZ opening route")
	var app: Node = load("res://test.tscn").instantiate()
	root.add_child(app)
	app._user_preferences.auto_load_last_file = false
	await process_frame
	var preferred: Dictionary = preload("res://scripts/visual_settings_window.gd").QUICK_PRESETS["Vector Prism + Custom Footprints"]
	for key in preferred: test.check(app._visual_settings[key] == preferred[key], "Application defaults agree with preferred preset: " + key)
	var settings: Dictionary = app._visual_settings.duplicate(true)
	settings["beam_softness"] = 0.37
	settings["beam_multiplier"] = 7.0
	settings["beam_presentation"] = 1
	settings["footprint_backend"] = "custom"
	settings["beam_render_mode"] = 0
	settings["wash_intersection_width_m"] = 0.0
	settings["lens_emission_multiplier"] = 0.0
	settings["fake_smoke_enabled"] = true
	settings["fake_smoke_field_mode"] = 2
	settings["fake_smoke_turbulence"] = 0.0
	settings["fake_smoke_sampling_quality"] = 2
	settings["fake_smoke_directional_scattering_enabled"] = true
	settings["fake_smoke_anisotropy"] = 0.0
	settings[Extinction.ENABLED] = true
	settings[Extinction.COEFFICIENT] = 0.037
	settings[Extinction.AMBIENT] = 0.0
	var saved: Dictionary = app._project_archive.save_project(project_path, path, "test", settings, {"universe_offset": 2, "auto_start_dmx": false}, {})
	var round_trip: Dictionary = app._project_archive.open_project(project_path)
	test.check(round_trip.visual_settings.footprint_backend == "custom", "PVZ preserves explicit custom backend")
	var legacy_settings: Dictionary = settings.duplicate()
	legacy_settings.erase("footprint_backend")
	legacy_settings.erase("fake_smoke_field_mode")
	legacy_settings.erase("fake_smoke_turbulence")
	legacy_settings.erase("fake_smoke_sampling_quality")
	legacy_settings.erase("fake_smoke_directional_scattering_enabled")
	legacy_settings.erase("fake_smoke_anisotropy")
	for key in Extinction.DEFAULTS: legacy_settings.erase(key)
	legacy_settings["ambient_fog_density"] = 0.009
	var legacy_path := ProjectSettings.globalize_path("user://generated_legacy_footprint.pvz")
	app._project_archive.save_project(legacy_path, path, "test", legacy_settings, {}, {})
	var legacy: Dictionary = app._project_archive.open_project(legacy_path)
	test.check(legacy.visual_settings.footprint_backend == "custom" and legacy.visual_settings.beam_presentation == 1, "PVZ missing backend adopts production defaults without changing its explicit renderer ID")
	test.check(round_trip.visual_settings.wash_intersection_width_m == 0.0 and round_trip.visual_settings.lens_emission_multiplier == 0.0, "PVZ round trip preserves explicit zero intersection and lens emission")
	test.check(legacy.visual_settings.fake_smoke_field_mode == 0 and round_trip.visual_settings.fake_smoke_field_mode == 2
		and round_trip.visual_settings.fake_smoke_turbulence == 0.0, "Old PVZ opts into Legacy and new PVZ preserves Enhanced with zero turbulence")
	test.check(saved.get("ok", false), "Save a generic PVZ with non-default visual and patch settings")
	test.check(round_trip.visual_settings.fake_smoke_sampling_quality == 2 and round_trip.visual_settings.fake_smoke_anisotropy == 0.0
		and legacy.visual_settings.fake_smoke_sampling_quality == 0 and not legacy.visual_settings.fake_smoke_directional_scattering_enabled,
		"PVZ round trip preserves sampling quality and explicit zero anisotropy, with older archives using Single")
	test.check(round_trip.visual_settings[Extinction.ENABLED] and round_trip.visual_settings[Extinction.COEFFICIENT] == 0.037
		and round_trip.visual_settings[Extinction.AMBIENT] == 0.0 and not legacy.visual_settings[Extinction.ENABLED],
		"PVZ persists extinction, including explicit zero ambient, and migrates older archives disabled")
	var phases: Array[String] = []
	var observed: Array[Dictionary] = []
	var sample: Callable = func() -> void:
		for child in app.get_children():
			if child.get_script() == preload("res://scripts/scene_loading/scene_loading_overlay.gd"):
				phases.append(child._phase_label.text)
		if app._fixture_light_apply_service.is_dense_presentation_active():
			observed.append({"softness": app._visual_settings["beam_softness"], "offset": app._dmx_controller.get_universe_offset()})
	process_frame.connect(sample)
	await app._open_project(project_path)
	process_frame.disconnect(sample)
	test.check(not app._scene_loading and not app._scene_load_failed, "Real PVZ opening completes inside the scene-loading generation")
	test.check(phases.has("Restoring project settings…"), "PVZ restoration receives loading feedback before renderer construction")
	test.check(not observed.is_empty(), "Observe the installed production renderer during readiness")
	for item in observed:
		test.check(is_equal_approx(item.softness, 0.37) and item.offset == 2, "Every installed renderer already uses saved settings and patch offset")
	test.check(app.last_loaded_file_type == "pvz" and app._user_preferences.last_file_path == project_path, "Publication remembers the original PVZ rather than its extracted MVR")
	test.check(app._visual_settings.wash_intersection_width_m == 0.0 and app._visual_settings.lens_emission_multiplier == 0.0, "Installed PVZ renderer retains explicit saved zeros")
	var adapter: RefCounted = app._fixture_light_apply_service._dense_adapter
	app._fixture_light_apply_service.set_performance_trace_enabled(true)
	# Seed nonzero native state without a live receiver, then verify replay preserves it.
	var runtime: RefCounted = app._dmx_controller._dmx_fixture_runtime
	var dmx := PackedByteArray()
	dmx.resize(512)
	dmx.fill(160)
	runtime._native_visual_runtime.submit_universe_frame(3, dmx)
	var frame: Dictionary = runtime._native_visual_runtime.consume_latest_visual_frame()
	runtime._sectioned_visual_frame_applier.apply_snapshot(frame, app, app._fixture_light_apply_service, 0.016, runtime, runtime._native_fixture_uuids_by_id, runtime._fixture_nodes)
	app._fixture_light_apply_service.set_performance_trace_enabled(true)
	var before: Dictionary = adapter.diagnostics()
	var physical: Array[PackedFloat32Array] = []
	for index in range(adapter._outputs.size()): physical.append(adapter._native.physical_values(index))
	test.check(not physical.is_empty() and physical[0][0] > 0.0, "Saved patch offset routes nonzero held DMX state to the native fixture")
	var resources_before: Array = []
	for row in adapter._render_bindings.rows:
		for handle in row.output.lights:
			if is_instance_valid(handle.beam): resources_before.append([handle.beam, handle.beam.mesh, handle.beam.material_override])
	var revision_before: int = app._active_beam_renderer._resource_revision
	var started := Time.get_ticks_usec()
	var atmosphere_texture: ImageTexture3D = app._fake_smoke._improved
	app._apply_visual_settings({"fake_smoke_field_mode": 1, "fake_smoke_sampling_quality": 0,
		"fake_smoke_directional_scattering_enabled": true, "fake_smoke_anisotropy": 0.5})
	test.check(app._fake_smoke._bound_texture == atmosphere_texture and app._fake_smoke.diagnostics().atmosphere_sampling_budget == 1,
		"Live field switching reuses shared texture and selects the Performance budget")
	app._apply_visual_settings({"beam_softness": 0.51, "beam_multiplier": 9.0})
	var environment: Environment = app.world_environment.environment
	app._apply_visual_settings({"ambient_fog_density": 0.018, "volumetric_fog_density": 0.002})
	for profile in Profiles.factory_ids():
		app._appearance.select_profile(profile)
		test.check(app._visual_settings[Extinction.ENABLED] and app._visual_settings[Extinction.COEFFICIENT] == 0.037,
			"Factory profiles preserve project extinction")
	app._appearance.select_profile(Profiles.STANDARD)
	app._apply_visual_settings({Extinction.COEFFICIENT: 0.0})
	test.check(environment.fog_enabled and is_equal_approx(environment.fog_density, 0.018) and environment.volumetric_fog_enabled,
		"Zero coefficient restores the most recently configured legacy fog and volumetric state")
	app._apply_visual_settings({Extinction.COEFFICIENT: 0.037})
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		test.check(environment.fog_enabled and is_equal_approx(environment.fog_density, 0.037) and not environment.volumetric_fog_enabled,
			"Native exponential fog is the sole active atmosphere")

	var elapsed_ms := (Time.get_ticks_usec() - started) / 1000.0
	var after: Dictionary = adapter.diagnostics()
	test.check(int(after["forced_replays"]) == int(before["forced_replays"]), "Combined gain/profile edits perform zero structural group rebuilds")
	test.check(app._active_beam_renderer._resource_revision == revision_before, "Uniform edits preserve renderer compatibility revisions")
	for item in resources_before:
		test.check(is_instance_valid(item[0]) and item[0].mesh == item[1] and item[0].material_override == item[2], "PVZ live settings retain actual shaft and material identities")
	test.check(after["physical_outputs"] == 102 and after["aggregate_shaft_resources"] == 2 and after["final_render_rows"] == 4, "Bulk settings updates preserve physical identities and aggregate resource counts")
	for index in range(physical.size()): test.check(adapter._native.physical_values(index) == physical[index], "Live settings replay preserves exact held native physical state")
	print("PROJECT_SETTINGS_BATCH ", JSON.stringify({"physical_outputs": after["physical_outputs"], "global_rebuilds": int(after["forced_replays"]) - int(before["forced_replays"]), "wall_ms": elapsed_ms}))
	var original_renderer: BeamRendererBase = app._active_beam_renderer
	app._apply_visual_settings({"beam_render_mode": 1})
	test.check(int(adapter.diagnostics()["forced_replays"]) - int(after["forced_replays"]) == 1, "A genuine renderer replacement still performs one controlled structural replay")
	for preset in ["Vector Prism + Native Footprints", "Vector Prism + Custom Footprints"]:
		app._apply_visual_settings(preload("res://scripts/visual_settings_window.gd").QUICK_PRESETS[preset])
		test.check(app._active_beam_renderer == original_renderer and app._visual_settings.beam_presentation == 1, "Preset changes preserve the atmospheric renderer")
		for index in range(physical.size()): test.check(adapter._native.physical_values(index) == physical[index], "Preset switching preserves exact held native DMX")
	test.check(app._visual_settings.footprint_backend == "custom" and not app._visual_settings.enable_realtime_spotlights, "Preferred preset resolves independent backend policy")
	# A second opening must retire the previous generation and avoid late settings work.
	var old_generation: int = adapter._generation
	await app._open_project(project_path)
	adapter = app._fixture_light_apply_service._dense_adapter
	test.check(adapter._generation != old_generation and not app._scene_loading, "PVZ reload retires the old generation and completes readiness")
	test.check(app._fake_smoke._improved == atmosphere_texture and app._visual_settings.fake_smoke_field_mode == 2,
		"Reopen restores saved Enhanced and reuses the atmosphere texture")
	await app._open_project(legacy_path)
	test.check(app._fake_smoke._mode == 0 and app._fake_smoke._legacy != null, "Old PVZ restores Legacy after loading Enhanced")
	test.check(not app._visual_settings[Extinction.ENABLED] and is_equal_approx(environment.fog_density, 0.009),
		"Opening an older PVZ restores its legacy fog after active extinction")
	app._apply_visual_settings({Extinction.ENABLED: true, "footprint_backend": "native", "wash_intersection_width_m": 0.0, "lens_emission_multiplier": 0.0})
	await app._load_mvr_scene(path, "mvr", false)
	test.check(app._visual_settings.footprint_backend == "custom" and app._visual_settings.beam_presentation == 1 and not app._visual_settings.enable_realtime_spotlights, "New MVR document does not inherit the prior project's native backend")
	test.check(app._visual_settings.wash_intersection_width_m == 0.5 and app._visual_settings.lens_emission_multiplier == 1.0, "New MVR resets intersection and lens gain to production values")
	test.check(app._visual_settings.fake_smoke_enabled and app._visual_settings.fake_smoke_field_mode == 2,
		"New MVR resets smoke to Enhanced after reopening an older PVZ")
	test.check(not app._visual_settings[Extinction.ENABLED] and app._visual_settings[Extinction.COEFFICIENT] == 0.012,
		"New MVR resets extinction to project defaults")
	var canonical_path := ProjectSettings.globalize_path("user://local_project_source.mvr")
	test.check(OS.execute("python3", PackedStringArray([ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py"), canonical_path])) == 0,
		"Generate a source with a canonical XML document for atmosphere editing")
	await app._load_mvr_scene(canonical_path, "mvr", false)
	await _check_atmosphere(app, canonical_path)
	app._clear_scene()
	app.queue_free()
	await process_frame
	test.finish(self)


func _check_atmosphere(app: Node, source: String) -> void:
	var doc: RefCounted = app.app_shell.document
	var panel: VBoxContainer = app.app_shell._atmosphere_panel
	panel._add_region()
	var id: String = panel._selected
	test.check(not id.is_empty() and doc.local_atmosphere().regions.size() == 1, "Atmosphere editor creates and selects a stable volume")
	panel._presets.select(2)
	panel._add_region()
	var ground: String = panel._selected
	app.app_shell._show_atmosphere()
	await process_frame
	test.check(doc.local_atmosphere().enabled and not doc.local_atmosphere().surface_extinction
		and doc.local_atmosphere().regions[1].ground_layer, "Add enables visible Ground Fog without native fog")
	_type(panel._fields.bank_margin_m.input, "2,5")
	_type(panel._fields.bank_density.input, "4,5")
	_type(panel._fields.light_pickup.input, "0")
	var bank: Dictionary = doc.local_atmosphere().regions[1]
	test.check(bank.bank_margin_m == 2.5 and bank.bank_density == 4.5 and bank.light_pickup == 0.0, "Immediate independent bank controls")
	panel._fields.ground_layer.button_pressed = false
	test.check(not panel._fields.bank_density.get_parent().visible, "Shaft-only hides bank controls")
	panel._fields.ground_layer.button_pressed = true
	test.check(panel._fields.light_pickup.get_parent().visible, "Lightweight layer exposes bank controls")
	panel._fields.enabled.button_pressed = false
	test.check(not doc.local_atmosphere().regions[1].enabled and panel._status.text.contains("Disabled"), "Immediate region toggle")
	panel._fields.enabled.button_pressed = true
	panel._fields.shape.select(0)
	panel._fields.shape.item_selected.emit(0)
	test.check(doc.local_atmosphere().regions[1].shape == "box", "Immediate shape edit")
	panel._fields.shape.select(1)
	panel._fields.shape.item_selected.emit(1)
	_type(panel._fields.name, "Deck haze")
	_type(panel._fields.position_m[2].input, "1,25")
	var height: Control = panel._fields.size_m[2]
	height.input.grab_focus()
	for invalid in ["bad", "1,", "-", "1e", "1e999", "0", "999"]:
		_type(height.input, invalid)
		test.check(doc.local_atmosphere().regions[1].size_m[2] == 1.5, "Invalid height does not publish: " + invalid)
	_type(height.input, "3")
	_type(height.input, "3,271")
	test.check(height.input.has_focus() and height.input.text == "3,271" and height.input.caret_column == 2,
		"Live updates preserve focus, text and caret")
	test.check(await doc.history(false) and doc.local_atmosphere().regions[1].size_m[2] == 1.5, "One Undo for continuous typing")
	test.check(await doc.history(true) and height.value == 3.271, "Redo restores exact height")
	_type(panel._fields.variation.input, "0,738")
	_type(panel._fields.extinction_coefficient.input, "0")
	panel._fields.shaft_density._increment(1)
	var edited: Dictionary = doc.local_atmosphere().regions[1]
	test.check(edited.id == ground and edited.name == "Deck haze" and edited.size_m[2] == 3.271 and edited.position_m[2] == 1.25
		and edited.variation == 0.738 and edited.extinction_coefficient == 0.0 and is_equal_approx(edited.shaft_density, 2.61),
		"Live values preserve decimal precision, zeros and immediate steps")
	app.visual_settings_window._settings[Local.KEY] = Local.DEFAULTS
	app.visual_settings_window._emit_settings_changed()
	test.check(doc.local_atmosphere().regions.size() == 2, "Visual settings cannot publish stale regions")
	await _drag_atmosphere(app, panel, doc)
	panel._duplicate_region()
	var duplicate: String = panel._selected
	test.check(duplicate != ground and not doc.local_atmosphere().regions[2].enabled, "Duplication creates a disabled region with a new UUID")
	panel._delete_region()
	test.check(await doc.history(false) and doc.local_atmosphere().regions[2].id == duplicate, "Undo restores deletion and original identity")
	test.check(await doc.history(true) and doc.local_atmosphere().regions.size() == 2, "Redo removes the same authored region")
	panel._set_setting("enabled", true)
	_type(panel._background.input, "0")
	test.check(doc.local_atmosphere().background_shaft == 0.0, "Immediate background edit")
	var stored: Dictionary = doc.local_atmosphere().duplicate(true)
	test.check(doc.state().dirty and not doc.native.state().dirty, "Presentation edits dirty only the PVZ state")
	var mvr := ProjectSettings.globalize_path("user://local_unchanged-%d.mvr" % OS.get_process_id())
	test.check(doc.native.export_mvr(mvr) and FileAccess.get_sha256(mvr) == FileAccess.get_sha256(source),
		"Local atmosphere leaves the canonical MVR byte-identical")
	var pvz := ProjectSettings.globalize_path("user://local_regions-%d.pvz" % OS.get_process_id())
	app._on_save_project_selected(pvz)
	test.check(not doc.state().dirty, "Saving PVZ records the local atmosphere save point")
	await app._open_project(pvz)
	test.check(doc.local_atmosphere() == stored and not doc.state().dirty and stored.regions.size() == 2 and doc.local_atmosphere().regions[1].position_m[2] == 1.25,
		"Reopen restores local settings, transforms, names, zeros and identities")
	await app._load_mvr_scene(source, "mvr", false)
	test.check(doc.local_atmosphere().regions.is_empty() and not doc.local_atmosphere().enabled, "New MVR starts clear of saved local regions")

func _drag_atmosphere(app: Node, panel: VBoxContainer, doc: RefCounted) -> void:
	root.size = Vector2i(1600, 900)
	app.app_shell._show_atmosphere()
	panel._show_bounds.button_pressed = true
	app.camera.set_view_direction(Vector3(1, 1, 2))
	await process_frame
	panel._frame()
	await process_frame
	await process_frame
	var gizmo: Control = panel._handles
	var shaft: PackedVector2Array = gizmo._handles.get(0, PackedVector2Array())
	test.check(shaft.size() == 2, "Atmosphere Move projects the selected local X axis")
	if shaft.size() != 2: return
	var initial: Dictionary = doc.local_atmosphere().duplicate(true)
	var local: RefCounted = app._extinction._local
	var published: Dictionary = local._published_rows.duplicate(true)
	var start := shaft[0].lerp(shaft[1], 0.75)
	var motion := InputEventMouseMotion.new()
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	motion.position = start + (shaft[1] - shaft[0]) * 0.3
	test.check(gizmo.try_begin(start), "Begin atmosphere drag on the projected axis")
	gizmo._input(motion)
	test.check(doc.local_atmosphere() == initial and panel._fields.position_m[0].value != initial.regions[1].position_m[0],
		"Drag updates the draft while leaving the authored region unchanged")
	if local.active_count > 0:
		test.check(local._published_rows != published, "Drag publishes the live shader transform")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	gizmo._input(escape)
	test.check(local._published_rows == published, "Escape restores the shader transform")
	test.check(panel._fields.position_m[0].value == initial.regions[1].position_m[0], "Cancel restores the authored transform")
	test.check(gizmo.try_begin(start), "Start another drag after cancellation")
	var release := InputEventMouseButton.new()
	release.position = motion.position
	release.button_index = MOUSE_BUTTON_LEFT
	gizmo._input(release)
	var moved: Dictionary = doc.local_atmosphere().duplicate(true)
	test.check(moved != initial and moved.regions[1].id == panel._selected, "Release commits the same UUID")
	test.check(await doc.history(false) and doc.local_atmosphere() == initial, "One Undo restores the whole drag")
	test.check(await doc.history(true) and doc.local_atmosphere() == moved, "Redo restores the translated region")
	panel._show_bounds.button_pressed = false

func _type(field: LineEdit, token: String) -> void:
	field.text = token
	field.caret_column = mini(2, token.length())
	field.text_changed.emit(token)
