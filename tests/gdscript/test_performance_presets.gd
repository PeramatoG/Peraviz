extends SceneTree

const Parameters = preload("res://scripts/runtime/performance_parameters.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")
var test := TestCase.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	if "--performance-graphics" in OS.get_cmdline_user_args():
		await _graphical()
		test.finish(self)
		return
	var prefix := ProjectSettings.globalize_path("user://performance-%d" % OS.get_process_id())
	var preference_path := UserPreferences.SETTINGS_FILE_PATH
	var existed := FileAccess.file_exists(preference_path)
	var saved := FileAccess.get_file_as_bytes(preference_path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.set_value("ui", "fps_limit", 120)
	config.save(preference_path)
	var app: Node = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var service: RefCounted = app._performance
	var menu: PopupMenu = app.app_shell._toolbar_menus.get_node("ViewMenu").get_popup().get_node("FrameRateLimit")
	test.check(Engine.max_fps == 120 and service.snapshot().profile == "custom", "Upgrade follows the saved legacy cap")
	for profile in Parameters.PROFILES:
		for key in Parameters.FACTORY[profile]:
			test.check(Parameters.valid(key, Parameters.FACTORY[profile][key]), "Factory choices pass the same validator")
	var invalid := Parameters.read({"version": 1, "profile": "missing", "edits": {"custom": {"smoke": false, "fps": 0, "aa": "2", "other": 1}}})
	test.check(invalid.profile == "custom" and invalid.edits.custom == {"smoke": false, "fps": 0}, "Explicit false/zero survive without admitting invalid choices")
	service.select_profile("low_power")
	test.check(Engine.max_fps == 30 and menu.is_item_checked(menu.get_item_index(30)), "Preset updates the shared FPS authority and the View menu")
	menu.id_pressed.emit(0)
	service.edit("samples", 1)
	service.select_profile("high_quality")
	service.edit("scale", 85)
	service.select_profile("low_power")
	test.check(Engine.max_fps == 0 and service.snapshot().parameters.samples.requested == 1, "Profiles retain independent edits")
	var disk := UserPreferences.new()
	disk.load_from_disk()
	test.check(disk.performance.edits.high_quality.scale == 85 and disk.fps_limit == 120, "Round trip retains both profiles and the underlying cap")
	service.reset_profile()
	service.reset_profile()
	test.check(Engine.max_fps == 30 and not service.snapshot().modified, "Reset is idempotent and restores only the selected preset")

	var source := prefix + ".mvr"
	var pvz := prefix + ".pvz"
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", [generator, source]) == 0, "Generate canonical MVR fixture")
	await app._load_mvr_scene(source, "mvr", false)
	app._apply_visual_settings({"fake_smoke_enabled": true, "fake_smoke_sampling_quality": 2, "atmospheric_extinction_enabled": true})
	var revision: int = app._active_beam_renderer._resource_revision
	var base: Dictionary = app._project_visual_settings.duplicate(true)
	test.check(app._visual_settings.fake_smoke_enabled == false and base.fake_smoke_enabled, "Preset limits the composed value")
	test.check(not app.app_shell.document.state().dirty, "Performance leaves the document save point alone")
	var saved_preferences: Dictionary = app._user_preferences.performance.duplicate(true)
	test.check(service.apply_temporary("diagnostics", {"smoke": true, "samples": 1}), "Acquire a temporary diagnostic lease")
	test.check(not service.apply_temporary("adaptive", {"scale": 70}), "A different owner cannot replace the lease")
	app._apply_visual_settings({"fake_smoke_enabled": false})
	test.check(not app._visual_settings.fake_smoke_enabled and service.release_temporary("diagnostics"),
		"Permission cannot enable a disabled effect and release restores the latest authored state")
	test.check(app._user_preferences.performance == saved_preferences, "Temporary values remain outside preferences")
	service.select_profile("custom")
	test.check(Engine.max_fps == 120 and app._visual_settings.fake_smoke_sampling_quality == 2, "Custom restores authored quality and inherited FPS")
	service.set_auto_configuration({"target_fps": 2400, "locks": {"scale": true}})
	test.check(not service.apply_temporary("adaptive", {"scale": 80}), "Future adaptive owner cannot edit a locked parameter")
	service.edit("scale", 85)
	test.check(service.snapshot().auto.target_fps == 240 and service.snapshot().parameters.scale.requested == 85, "Locks allow manual editing and the target is bounded")
	var authored: Dictionary = app._project_visual_settings.duplicate(true)
	var dry_run: Dictionary = service.resolve(authored, {"samples": 1})
	test.check(dry_run.visual.fake_smoke_sampling_quality == 1 and authored.fake_smoke_sampling_quality == 2,
		"Resolving an override batch does not mutate the source")
	var exported: Dictionary = service.snapshot()
	exported.parameters.scale.requested = 50
	test.check(service.snapshot().parameters.scale.requested == 85, "Snapshot copies cannot change runtime state")

	service.select_profile("low_power")
	app._apply_visual_settings({"fake_smoke_enabled": true})
	app._on_save_project_selected(pvz)
	var saved_project: Dictionary = app._project_archive.open_project(pvz)
	test.check(saved_project.get("ok", false) and saved_project.visual_settings.fake_smoke_enabled
		and saved_project.visual_settings.fake_smoke_sampling_quality == 2
		and not saved_project.visual_settings.has("performance"), "PVZ saves authored values under a restrictive local profile")
	await app._open_project(pvz)
	test.check(app._project_visual_settings.fake_smoke_enabled and not app._visual_settings.fake_smoke_enabled, "PVZ restore recomposes the local profile")
	test.check(app._active_beam_renderer._resource_revision == revision and not app.app_shell.document.state().dirty,
		"Supported performance changes leave structural renderer revision and project dirty state alone")
	app.free()
	if existed:
		FileAccess.open(preference_path, FileAccess.WRITE).store_buffer(saved)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(preference_path))
	test.finish(self)

func _graphical() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 220)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	var cube := MeshInstance3D.new()
	cube.mesh = BoxMesh.new()
	viewport.add_child(cube)
	cube.position.z = -2.0
	cube.rotation_degrees = Vector3(15, 25, 30)
	var white := StandardMaterial3D.new()
	white.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cube.material_override = white
	var overlay := ColorRect.new()
	overlay.color = Color(0.9, 0.1, 0.4)
	overlay.position = Vector2(11, 14)
	overlay.size = Vector2(37, 24)
	viewport.add_child(overlay)
	var prefs := UserPreferences.new("user://render-probe-performance.cfg")
	var service := preload("res://scripts/runtime/performance_settings.gd").new()
	service.configure(prefs, viewport)
	service.edit("aa", 2)
	service.compose({})
	var aa := service.snapshot().parameters.aa as Dictionary
	var compatible := RenderingServer.get_current_rendering_method() == "gl_compatibility"
	test.check(aa.requested == 2 and (aa.effective == 0 if compatible else aa.effective == 2), "Screen-space AA keeps the request and reports the backend fallback")
	service.edit("aa", 0)
	for projection in [Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		camera.projection = projection as Camera3D.ProjectionType
		camera.size = 3.0
		service.edit("scale", 100)
		service.compose({})
		var full := await _frame(viewport)
		var ray := camera.project_ray_normal(Vector2(160, 110))
		service.edit("scale", 60)
		service.compose({})
		var reduced := await _frame(viewport)
		test.check(is_equal_approx(viewport.scaling_3d_scale, 0.6) and reduced.get_size() == full.get_size(), "Internal scale retains native viewport dimensions")
		test.check(reduced.get_data() != full.get_data(), "3D raster changes when internal scale changes")
		var marker := Rect2i(10, 13, 39, 26)
		test.check(reduced.get_region(marker).get_data() == full.get_region(marker).get_data(), "2D overlay stays pixel identical")
		test.check(camera.project_ray_normal(Vector2(160, 110)).is_equal_approx(ray), "Picking ray retains its native pixel coordinates")
	viewport.free()

func _frame(viewport: SubViewport) -> Image:
	for frame in 4: await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()
