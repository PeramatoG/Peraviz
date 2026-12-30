extends SceneTree
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")
var test = TestCase.new()

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var app = load("res://test.tscn").instantiate()
	root.add_child(app)
	app._user_preferences.auto_load_last_file = false
	test.check(root.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA, "Root viewport inherits SMAA")
	test.check(root.msaa_3d == Viewport.MSAA_DISABLED and not root.use_taa, "No stacked AA")
	test.check(root.scaling_3d_scale == 1.0 and root.scaling_3d_mode == Viewport.SCALING_3D_MODE_BILINEAR, "Native 3D resolution")
	test.check(not root.use_debanding, "Viewport debanding disabled")
	var light: DirectionalLight3D = app.get_node("DirectionalLight3D")
	test.check(light.shadow_enabled and light.light_angular_distance == 0.0, "Directional shadows retained without PCSS")
	test.check(light.directional_shadow_max_distance == 72.0 and light.directional_shadow_mode == DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS, "Shadow range and cascades preserved")
	test.check_close(light.shadow_bias, 0.1, 0.00001, "Engine bias restored")
	test.check_close(light.shadow_normal_bias, 2.0, 0.00001, "Engine normal bias restored")
	test.check(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality") == 3, "Soft Medium")
	test.check(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size") == 4096 and ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits"), "4096 16-bit shadow atlas")
	var environment: Environment = app.world_environment.environment
	for preset in ["low", "medium", "high", "invalid"]:
		ProjectSettings.set_setting(app.ENV_QUALITY_PRESET_SETTING, preset)
		app._apply_environment_quality_preset()
		test.check(not environment.ssao_enabled, "Preset cannot silently enable SSAO: " + preset)
	ProjectSettings.set_setting(app.ENV_QUALITY_PRESET_SETTING, null)
	app._restore_visual_project_settings({"environment_current_preset": 2, "ssao_enabled": true, "screen_space_aa": 0})
	test.check(not environment.ssao_enabled and root.screen_space_aa == Viewport.SCREEN_SPACE_AA_SMAA, "PVZ optical settings cannot own graphics settings")
	var ground: MeshInstance3D = app.get_node("Ground")
	test.check(ground.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Ground receives without casting shadows")
	test.check((ground.mesh as PlaneMesh).size == Vector2(20000, 20000), "Empty ground is bounded")
	var material := ground.material_override as ShaderMaterial
	test.check(material != null, "Dedicated ground horizon material")
	test.check(material.get_shader_parameter("ground_color").is_equal_approx(Color(0.4, 0.4, 0.4)), "Accepted grey receiver preserved")
	test.check(material.get_shader_parameter("horizon_begin") == 600.0 and material.get_shader_parameter("horizon_end") == 1800.0, "Transition beyond stage and before far clip")
	test.check(not material.shader.code.contains("ALPHA =") and not material.shader.code.contains("DEPTH =") and not material.shader.code.contains("NORMAL ="), "Opaque unchanged receiver depth and normals")
	test.check(environment.background_mode == Environment.BG_SKY, "Original sky survives restoration with missing keys")
	# A saved value from the temporary studio implementation must not suppress the sky.
	app._restore_visual_project_settings({"environment_use_sky_background": false, "environment_current_preset": 3})
	test.check(environment.background_mode == Environment.BG_SKY and app.day_night_environment_controller.current_preset == 3, "Old studio flag cannot suppress night sky")
	app._restore_visual_project_settings({"environment_current_preset": 1})
	test.check(environment.background_mode == Environment.BG_SKY and app.day_night_environment_controller.current_preset == 1, "Day sky remains functional")
	var sky_material := environment.sky.sky_material as ProceduralSkyMaterial
	test.check(sky_material.ground_horizon_color.is_equal_approx(Color(0.3, 0.3, 0.3)), "Day lower sky is neutral grey")
	for preset in range(5):
		app.day_night_environment_controller.current_preset = preset
		test.check(material.get_shader_parameter("horizon_color").is_equal_approx(sky_material.ground_horizon_color), "Receiver tracks lower sky color")
		test.check_close(material.get_shader_parameter("horizon_energy"), sky_material.energy_multiplier * sky_material.ground_energy_multiplier, 0.00001, "Receiver tracks sky energy")
		test.check(sky_material.ground_horizon_color.is_equal_approx(sky_material.ground_bottom_color), "No fixed dark horizon strip for preset " + str(preset))
	app.day_night_environment_controller.current_preset = 1
	var imported := MeshInstance3D.new()
	imported.mesh = BoxMesh.new()
	app.proxies_root.add_child(imported)
	imported.transform = Transform3D(Basis.from_euler(Vector3(0.0, 0.4, 0.0)), Vector3(10000, -2, -8000))
	var original := imported.transform
	app._rebuild_loaded_bounds()
	test.check(imported.transform == original, "Bounds/ground fitting preserves imported local transform")
	test.check(absf(ground.global_position.x - imported.global_position.x) < 1.0, "Ground follows off-origin scene")
	test.check(material.get_shader_parameter("stage_min").x < imported.global_position.x and material.get_shader_parameter("stage_max").x > imported.global_position.x, "Off-origin imported show protected from horizon tint")
	test.check(is_zero_approx(ground.global_position.y), "Ground remains at MVR Z zero despite underground geometry")
	preload("res://scripts/rendering/ambient_ground.gd").fit(ground, AABB(Vector3(-3000, 0, 8000), Vector3(30000, 10, 40000)), true)
	test.check((ground.mesh as PlaneMesh).size == Vector2(30040, 40040), "Large stages are covered without size cap")
	app._set_has_loaded_bounds(false)
	test.check(ground.position == Vector3.ZERO and (ground.mesh as PlaneMesh).size == Vector2(20000, 20000), "Retirement restores empty ground")
	test.check_close(app.camera.near, 0.05, 0.000001, "Established camera near plane preserved")
	test.check(app.camera.far == 4000.0, "Established camera far plane preserved")
	app.free()
	test.finish(self)
