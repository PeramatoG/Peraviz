extends SceneTree

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const Migration = preload("res://scripts/visual_settings_migration.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")

var test = TestCase.new()

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var prefs_path := UserPreferences.SETTINGS_FILE_PATH
	var prefs_exist := FileAccess.file_exists(prefs_path)
	var prefs_before := FileAccess.get_file_as_bytes(prefs_path) if prefs_exist else PackedByteArray()
	var prefs := ConfigFile.new()
	prefs.set_value("session", "auto_load_last_file", false)
	prefs.save(prefs_path)
	var app: Node3D = load("res://test.tscn").instantiate()
	root.add_child(app)
	var state: RefCounted = app._appearance
	var clock: DayNightEnvironmentController = app.day_night_environment_controller
	var environment: Environment = app.world_environment.environment
	var sky: ProceduralSkyMaterial = environment.sky.sky_material
	var ground: MeshInstance3D = app.get_node("Ground")
	var light: DirectionalLight3D = app.get_node("DirectionalLight3D")
	var matte: ShaderMaterial = ground.material_override
	var factory := Profiles.FACTORY.duplicate(true)
	var reflection := environment.reflected_light_source
	test.check(state.profile == "standard" and Profiles.resolve("invalid") == "standard", "Standard is the safe default")
	test.check_close(state.ambient(), 0.08, 0.0001, "Standard retains the authored Day environment")
	test.check(Migration.migrate_saved({"ambient_multiplier": 0.18}).environment_ambient_energy_day == 0.18,
		"Legacy ambient migrates only where a current Day value is absent")
	app._apply_visual_settings({"environment_current_preset": 4})
	test.check(environment.ambient_light_energy == 0 and not light.visible, "Standard BlackoutNight remains dark")
	var sky_before := sky.ground_horizon_color
	state.set_ambient(0.61)
	app._apply_visual_settings({"bloom_multiplier": 0.25})
	test.check_close(environment.ambient_light_energy, 0.61, 0.0001, "Intentional inspection ambient survives unrelated optics")
	test.check(sky.ground_horizon_color == sky_before and ground.material_override == matte and not light.visible,
		"Ambient slider keeps the sky, ground and directional light")
	state.reset_adjustments()
	test.check(environment.ambient_light_energy == 0, "Reset restores BlackoutNight energy")
	app._apply_visual_settings({"environment_use_continuous_cycle": true, "environment_auto_advance": true, "environment_time_of_day": 0.4,
		"haze_density_multiplier": 0.31, "beam_multiplier": 12.0})
	var sky_changes := 0
	var sun_changes := 0
	var initial := clock.time_of_day
	for tick in 120:
		var color := sky.sky_top_color
		var direction := light.rotation
		clock._process(1.0/120.0)
		if sky.sky_top_color != color: sky_changes += 1
		if light.rotation != direction: sun_changes += 1
		test.check(sky_changes == sun_changes, "Sun and procedural sky publish together")
	test.check(sky_changes == 30, "Automatic daylight bounds radiance updates")
	test.check_close(clock.time_of_day,initial+clock.cycle_speed,0.00001,"Automatic clock retains elapsed time")
	clock.diagnostic_time_hold = true
	var held := clock.time_of_day
	clock._process(1.0)
	test.check(clock.time_of_day == held,"Hold daylight cycle freezes time")
	var prior := light.rotation
	var old_color := sky.sky_top_color
	clock.time_of_day = initial
	test.check(light.rotation != prior and sky.sky_top_color != old_color,"Manual time is immediate even during a diagnostic hold")
	clock.diagnostic_time_hold = false
	state.select_profile("studio")
	var satin: ShaderMaterial = ground.material_override
	test.check(satin != matte and is_equal_approx(float(satin.get_shader_parameter("ground_roughness")), 0.14)
		and environment.reflected_light_source == Environment.REFLECTION_SOURCE_SKY and is_equal_approx(state.ambient(), 0.18),
		"Studio installs an opaque satin receiver and sky reflections")
	var paused_time := clock.time_of_day
	await process_frame
	await process_frame
	test.check(paused_time == clock.time_of_day and clock.auto_advance, "Fixed profiles suspend the existing clock")
	preload("res://scripts/rendering/ambient_ground.gd").fit(ground, AABB(Vector3(-20,-2,10), Vector3(80,10,90)), true)
	var stage_bounds: Vector2 = satin.get_shader_parameter("stage_max")
	state.set_ambient(0.55)
	state.select_profile("studio")
	test.check(state.is_modified() and is_equal_approx(state.ambient(), 0.55), "Reselecting Studio leaves adjustments intact")
	var studio_sky := environment.sky
	clock.apply_now()
	test.check(environment.sky == studio_sky and studio_sky.sky_material is ShaderMaterial,
		"Studio uses its cached directional sky after explicit refresh")
	state.select_profile("technical_neutral")
	var edges := clock.get_node_or_null("TechnicalEdges") as MeshInstance3D
	var supported := RenderingServer.get_current_rendering_method() == "forward_plus"
	test.check((edges != null and edges.visible) == supported, "Technical outlines follow renderer capability")
	test.check(not state.is_modified() and ground.material_override.shader.resource_path.ends_with("technical_ground.gdshader")
		and is_equal_approx(state.ambient(), 0.35),
		"Technical uses the opaque matte ground and clears outgoing edits")
	test.check(environment.background_mode == Environment.BG_COLOR and is_equal_approx(environment.background_energy_multiplier, 2.4)
		and environment.adjustment_enabled and is_equal_approx(environment.adjustment_saturation, 1.10) and light.visible,
		"Technical geometry can be gray while the scene keeps color for beams")
	test.check_close(state.haze_value(Profiles.SHAFT_HAZE), 0.31, 0.0001, "Technical shares the Studio haze base")
	test.check(state._beam_style == Profiles.PRESENTATION_BEAMS and environment.ssao_enabled == supported,
		"Technical uses the shared beam style and Forward+ ambient occlusion")
	state.set_haze(0.25)
	state.reset_adjustments()
	test.check_close(state.haze_value(Profiles.SHAFT_HAZE), 0.31, 0.0001, "Technical reset restores the common haze base")
	state.select_profile("studio")
	test.check(environment.sky == studio_sky and ground.material_override == satin and (edges == null or not edges.visible)
		and state._beam_style == Profiles.PRESENTATION_BEAMS and environment.ssr_enabled == supported and not environment.ssao_enabled,
		"Studio shares beam presentation and restores the gradient and Forward+ reflections")
	state.select_profile("technical_neutral")
	test.check(clock.get_node_or_null("TechnicalEdges") == edges, "Repeated Technical switches reuse the edge mesh")
	state.select_profile("programming")
	test.check(ground.material_override == matte and matte.get_shader_parameter("stage_max") == stage_bounds,
		"Switching ground shaders preserves stage protection")
	test.check(not light.visible and environment.background_mode == Environment.BG_COLOR and is_equal_approx(state.ambient(), 0.02)
		and environment.reflected_light_source == Environment.REFLECTION_SOURCE_DISABLED,
		"Programming is dark with a small inspection fill")
	test.check_close(state.haze_value(Profiles.SHAFT_HAZE), 0.22, 0.0001, "Programming overlays only vector haze")
	test.check(app._visual_settings.haze_density_multiplier == 0.31 and app._visual_settings.beam_multiplier == 12.0
		and not environment.volumetric_fog_enabled, "Appearance preserves authored optical values and fog activation")
	var scenery := MeshInstance3D.new()
	var shape := BoxMesh.new()
	var authored := StandardMaterial3D.new()
	authored.albedo_color = Color.RED
	authored.albedo_texture = GradientTexture2D.new()
	authored.roughness = 0.8
	shape.material = authored
	scenery.mesh = shape
	app.proxies_root.add_child(scenery)
	state.select_profile("studio")
	var gloss := scenery.get_active_material(0) as BaseMaterial3D
	test.check(gloss != authored and gloss.roughness < authored.roughness
		and gloss.albedo_texture == authored.albedo_texture and is_equal_approx(authored.roughness, 0.8),
		"Studio keeps imported texture material resources intact")
	state.select_profile("technical_neutral")
	test.check(scenery.get_active_material(0) is ShaderMaterial and scenery.mesh == shape
		and state._beam_style == Profiles.PRESENTATION_BEAMS,
		"Technical shades mesh facets without changing the source mesh or shared beam presentation")
	state.select_profile("programming")
	test.check(scenery.get_active_material(0) == authored and state._beam_style == Vector2.ONE,
		"Leaving presentation modes restores the original material and optical style")
	scenery.free()
	var optical: VisualSettingsWindow = app.visual_settings_window
	optical._on_panel_setting_changed(Profiles.SHAFT_HAZE, 0.10)
	test.check_close(state.haze_value(Profiles.SHAFT_HAZE), 0.10, 0.0001, "Editing inherited haze in Advanced changes its temporary override")
	optical._apply_quick_preset(optical.BeamPresentationOptionsScript.PRESET_NAMES[0])
	test.check(state.profile == "programming" and state.haze_override != null and clock.time_of_day == paused_time,
		"Optical presets preserve profile, clock and temporary adjustments")
	state.select_profile("technical_neutral")
	state.select_profile("programming")
	test.check(environment.background_energy_multiplier == 1.0 and not light.visible and (edges == null or not edges.visible),
		"Programming restores its dark background without Technical edges")
	state.select_profile("standard")
	test.check(environment.sky.sky_material == sky and environment.background_mode == Environment.BG_SKY and environment.reflected_light_source == reflection
		and is_equal_approx(environment.adjustment_contrast, 1.05) and clock.time_of_day == paused_time
		and not environment.ssao_enabled and not environment.ssr_enabled and state._beam_style == Vector2.ONE,
		"Returning restores Standard contrast, reflection, sky and clock")
	test.check(Profiles.FACTORY == factory, "Factory settings stay immutable")
	var invalid := Profiles.read_saved({"version": 1, "profile": "studio", "ambient": NAN, "haze": "invalid"})
	test.check(invalid == {"version": 1, "profile": "studio"}, "Malformed or nonfinite appearance numbers are discarded")
	var toolbar: Control = app.app_shell._toolbar
	var popup: PopupPanel = toolbar.get_node("Appearance").get_child(0)
	toolbar.get_node("Appearance").pressed.emit()
	test.check(popup.visible, "Toolbar opens the visual appearance popup")
	popup._ambient.value = 0.37
	test.check(popup.visible and state.is_modified(), "Slider updates appearance while popup stays open")
	test.check_close(optical._environment_panel._controls.appearance_ambient.value, 0.37, 0.0001, "Quick and advanced ambient remain synchronized")
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	popup.window_input.emit(escape)
	test.check(not popup.visible, "Popup handles Escape")
	await _project_round_trip(app)
	app._clear_scene()
	app.free()
	if prefs_exist:
		var file := FileAccess.open(prefs_path, FileAccess.WRITE)
		file.store_buffer(prefs_before)
	else:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(prefs_path))
	test.finish(self)

func _project_round_trip(app: Node3D) -> void:
	var source := ProjectSettings.globalize_path("user://appearance-%d.mvr" % OS.get_process_id())
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source])) == 0, "Generate canonical source")
	var imported: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(imported.ok and app._appearance.profile == "standard" and not app._appearance.is_modified(),
		"Opening a plain MVR clears appearance overrides")
	if not imported.ok: return
	app._apply_visual_settings({"haze_density_multiplier": 0.34})
	var renderer: BeamRendererBase = app._active_beam_renderer
	var counters := Updates.counters(app)
	var runtime: RefCounted = app._dmx_controller._dmx_fixture_runtime
	var generation: int = runtime._runtime_generation
	app._appearance.select_profile("programming")
	app._appearance.set_haze(0.0)
	app._appearance.set_ambient(0.23)
	test.check(app._active_beam_renderer == renderer and runtime._runtime_generation == generation
		and Updates.counters(app) == counters, "Shaft or ambient adjustments do not rebuild optics or alter native bindings")
	var archive := source.get_basename() + ".pvz"
	app._on_save_project_selected(archive)
	app._appearance.select_profile("studio")
	await app._open_project(archive)
	var state: RefCounted = app._appearance
	test.check(state.profile == "programming" and is_equal_approx(state.ambient(), 0.23) and state.haze_override == 0.0,
		"PVZ reopens selected appearance and explicit zero haze")
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		app._apply_visual_settings({"beam_presentation": 2})
		var shared: FogVolume = app._shared_haze_controller.get_volume()
		test.check(state.haze_key() == Profiles.SHARED_HAZE and shared != null and not shared.visible,
			"Native shadow uses the existing shared volume and honors zero haze")
		if shared != null:
			state.set_haze(0.25)
			test.check(app._shared_haze_controller.get_volume() == shared and shared.visible
				and is_equal_approx((shared.material as FogMaterial).density, 0.02), "Shared slider updates one existing fog material")
		app._apply_visual_settings({"volumetric_fog_density": 0.001})
		test.check(state.haze_key().is_empty(), "An independent global density disables the shared quick slider")
	app._apply_visual_settings({"beam_presentation": 3})
	test.check(state.haze_key().is_empty(), "Shader proxy declares quick haze unavailable")
	app._apply_visual_settings({"beam_presentation": 1, "volumetric_fog_density": 0.0})
	state.reset_adjustments()
	state.select_profile("standard")
	test.check_close(state.haze_value(Profiles.SHAFT_HAZE), 0.34, 0.0001, "Saved factory haze override never becomes the base value")
	var exported := source.get_basename() + "-export.mvr"
	test.check(app.app_shell.document.export_mvr(exported) and FileAccess.get_sha256(source) == FileAccess.get_sha256(exported),
		"Appearance-only project export retains canonical MVR bytes")
	state.select_profile("studio")
	var plain: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(plain.ok and state.profile == "standard" and not state.is_modified()
		and is_equal_approx(state.haze_value(Profiles.SHAFT_HAZE), 0.22),
		"A new MVR does not inherit the previous project's appearance or haze base")
