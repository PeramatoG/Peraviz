extends SceneTree

const Extinction = preload("res://scripts/runtime/atmospheric_extinction.gd")
const Migration = preload("res://scripts/visual_settings_migration.gd")
const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const Renderer = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd")
const Volume = preload("res://scripts/beam_renderers/custom_footprint_volume.gd")
const TEST_DISTANCES := [5.0, 10.0, 20.0, 35.0, 50.0]
const EXPECTED := [0.9048, 0.8187, 0.6703, 0.4966, 0.3679]
const SETTINGS := {Extinction.ENABLED: true, Extinction.COEFFICIENT: 0.02, Extinction.AMBIENT: 0.0}

var _test = preload("res://tests/gdscript/headless_test_case.gd").new()
var _extinction := Extinction.new()
var _viewport: SubViewport
var _camera: Camera3D
var _environment: Environment
var _output := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_settings()
	await _check_panel()
	if "--extinction-graphics" in OS.get_cmdline_user_args():
		for argument in OS.get_cmdline_user_args():
			if argument.begins_with("--extinction-output="):
				_output = argument.trim_prefix("--extinction-output=")
				DirAccess.make_dir_recursive_absolute(_output)
		await _check_graphics()
	_test.finish(self)

func _check_settings() -> void:
	var previous := 1.0
	for index in TEST_DISTANCES.size():
		var transmission := Extinction.transmission(0.02, TEST_DISTANCES[index])
		_test.check(absf(transmission - EXPECTED[index]) < 0.00006 and transmission < previous,
			"Beer–Lambert is bounded and monotonic at %s m" % TEST_DISTANCES[index])
		previous = transmission
	_test.check(Extinction.transmission(0.0, 50.0) == 1.0 and Extinction.transmission(0.02, 0.0) == 1.0,
		"Zero coefficient or distance passes full transmission")
	_test.check(is_inf(Extinction.half_transmission_distance(0.0)) and
		is_equal_approx(Extinction.transmission(0.02, Extinction.half_transmission_distance(0.02)), 0.5),
		"Half-transmission distance is defined for positive extinction")
	var restored := Migration.migrate_saved({"ambient_fog_density": 0.01, "future": true})
	_test.check(not restored[Extinction.ENABLED] and restored.ambient_fog_density == 0.01 and restored.future,
		"Older projects keep legacy fog and tolerate future settings")
	var explicit := Migration.migrate_saved({Extinction.ENABLED: true, Extinction.COEFFICIENT: 0.0, Extinction.AMBIENT: 0.0})
	_test.check(explicit[Extinction.ENABLED] and explicit[Extinction.COEFFICIENT] == 0.0 and explicit[Extinction.AMBIENT] == 0.0,
		"Explicit zero settings survive migration")
	var malformed := Migration.migrate({Extinction.ENABLED: "true", Extinction.COEFFICIENT: NAN, Extinction.AMBIENT: INF})
	_test.check(malformed == Extinction.DEFAULTS and Extinction.normalize(50, Extinction.COEFFICIENT) == 0.08,
		"Invalid numeric and enabled values normalize safely")
	for key in Extinction.DEFAULTS:
		var change := {key: Extinction.DEFAULTS[key]}
		_test.check(VisualSettingsWindow.DEFAULT_SETTINGS[key] == change[key] and Updates.environment_changed(change)
			and not Updates.structural(change) and not Updates.refresh_shaft_optics(change),
			"Extinction routes through environment without replacing fixture resources")
	_test.check(Extinction.fallback_reason(SETTINGS, "gl_compatibility") == "requires_forward_plus"
		and Extinction.fallback_reason({"beam_presentation": 0}, "forward_plus") == "requires_vector_prism",
		"Experimental or unsupported render paths keep legacy fog")

func _check_panel() -> void:
	var window := VisualSettingsWindow.new()
	root.add_child(window)
	await process_frame
	window.configure(SETTINGS)
	var panel = window._fake_smoke_panel
	_test.check(panel._controls[Extinction.ENABLED].selected == 1
		and is_equal_approx(panel._controls[Extinction.COEFFICIENT].value, 0.02),
		"Panel reflects the saved project controls")
	window._on_reset_pressed()
	_test.check(panel._controls[Extinction.ENABLED].selected == 0
		and is_equal_approx(panel._controls[Extinction.COEFFICIENT].value, 0.012),
		"Reset restores disabled extinction and the default coefficient")
	window.free()

func _check_graphics() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(128, 96)
	_viewport.own_world_3d = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(_viewport)
	var world := WorldEnvironment.new()
	_environment = Environment.new()
	_environment.background_mode = Environment.BG_COLOR
	_environment.background_color = Color.BLACK
	_environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_environment.ambient_light_energy = 0.0
	world.environment = _environment
	_viewport.add_child(world)
	_camera = Camera3D.new()
	_viewport.add_child(_camera)
	_camera.current = true
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(6.0, 6.0)
	panel.mesh = quad
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = Color(0.48, 0.48, 0.48)
	panel.material_override = material
	_viewport.add_child(panel)
	for projection in [Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		_camera.projection = projection as Camera3D.ProjectionType
		for index in TEST_DISTANCES.size():
			panel.position.z = -TEST_DISTANCES[index]
			quad.size = Vector2.ONE * TEST_DISTANCES[index]
			_extinction.apply(_environment, {})
			var before := await _frame()
			_extinction.apply(_environment, SETTINGS)
			var after := await _frame()
			var ratio := _center(after).r / _center(before).r
			print("EXTINCTION_RATIO ", projection, " ", TEST_DISTANCES[index], " ", ratio)
			_test.check(absf(ratio - EXPECTED[index]) < 0.025, "Rendered linear transmission matches the distance reference")
			if index == 4:
				_save(before, "reference_%d_disabled" % projection)
				_save(after, "reference_%d_enabled" % projection)
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	quad.size = Vector2(100.0, 100.0)
	material.albedo_color = Color.BLACK
	await _shaft_cases(panel)
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.size = 8.0
	await _shaft_cases(panel, "_orthographic")
	_camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	await _footprint_case(panel)
	await _transparent_case(panel, material)
	await _lens_case()
	_extinction.release()
	_viewport.free()

func _shaft_cases(panel: MeshInstance3D, capture_suffix: String = "") -> void:
	panel.position.z = -50.0
	var renderer := Renderer.new()
	renderer.configure(_camera, {"beam_presentation": 1, "wash_intersection_width_m": 0.35})
	var light := SpotLight3D.new()
	light.light_energy = 0.0
	_viewport.add_child(light)
	light.position = Vector3(-2.2, 0.0, -5.0)
	light.rotation_degrees.y = -90.0
	var parameters := {"beam_angle": 30.0, "field_angle": 45.0, "beam_range": 6.0,
		"beam_visual_length_m": 6.0, "lens_radius": 0.10, "scaled_intensity": 6.0,
		"beam_color": Color.WHITE, "haze_density": 0.45}
	for kind in ["Spot", "Wash"]:
		parameters["beam_type"] = kind
		renderer.update_beam(light, parameters)
		var shaft: MeshInstance3D = renderer.get_beam_resource(light)
		var shader: Shader = shaft.material_override.shader
		var mesh := shaft.mesh
		_extinction.apply(_environment, {})
		var baseline := await _frame()
		_extinction.apply(_environment, SETTINGS)
		var enabled := await _frame()
		panel.position.z = -35.0
		var moved_wall := await _frame()
		panel.position.z = -50.0
		var source := _center(baseline).r
		var ratio := _center(enabled).r / maxf(source, 0.0001)
		print("EXTINCTION_SHAFT ", kind, " ", ratio)
		_test.check(source > 0.02 and absf(ratio - EXPECTED[0]) < 0.045,
			"Foreground %s uses one transmission at its optical sample" % kind)
		_test.check(enabled.get_data() == moved_wall.get_data(), "The black background wall cannot set the shaft transmission distance")
		_test.check(shader == shaft.material_override.shader and mesh == shaft.mesh, "The cold shader toggle preserves shaft resources")
		_save(baseline, kind.to_lower() + "_disabled" + capture_suffix)
		_save(enabled, kind.to_lower() + "_enabled" + capture_suffix)
		_extinction.apply(_environment, {})
		_test.check((await _frame()).get_data() == baseline.get_data(), "Disabling extinction restores exact shaft pixels")
	if capture_suffix.is_empty():
		await _shaft_overlap(renderer, light, parameters)
	light.free()

func _shaft_overlap(renderer: RefCounted, first: SpotLight3D, settings: Dictionary) -> void:
	var second := SpotLight3D.new()
	second.light_energy = 0.0
	_viewport.add_child(second)
	second.position = Vector3(0.0, 2.2, -5.0)
	second.look_at(Vector3(0.0, 0.0, -5.0), Vector3.FORWARD)
	renderer.update_beam(first, settings.merged({"beam_color": Color.WHITE, "scaled_intensity": 2.0}, true))
	renderer.update_beam(second, settings.merged({"beam_color": Color(0.9, 0.12, 0.45), "scaled_intensity": 2.0}, true))
	var white: MeshInstance3D = renderer.get_beam_resource(first)
	var colored: MeshInstance3D = renderer.get_beam_resource(second)
	var airlight: Array[float] = []
	_environment.ambient_light_energy = 0.2
	for count in 3:
		white.visible = count > 0
		colored.visible = count > 1
		_extinction.apply(_environment, SETTINGS)
		var dark := _center(await _frame())
		_extinction.apply(_environment, SETTINGS.merged({Extinction.AMBIENT: 0.25}, true))
		airlight.append(_center(await _frame()).r - dark.r)
	_test.check(airlight[0] > 0.02 and absf(airlight[1] - airlight[0]) < 0.008 and absf(airlight[2] - airlight[0]) < 0.008,
		"Overlapping white and colored shafts preserve the existing atmospheric ambient contribution")
	_environment.ambient_light_energy = 0.0
	_extinction.refresh_ambient()
	second.free()

func _footprint_case(panel: MeshInstance3D) -> void:
	panel.position.z = -10.0
	var renderer := Renderer.new()
	renderer.configure(_camera, {"beam_presentation": 1})
	var light := SpotLight3D.new()
	light.light_energy = 0.0
	_viewport.add_child(light)
	light.position.z = -1.0
	renderer.update_beam(light, {"beam_type": "Spot", "beam_angle": 28.0, "field_angle": 42.0,
		"beam_range": 12.0, "beam_visual_length_m": 12.0, "lens_radius": 0.08,
		"scaled_intensity": 1.0, "beam_color": Color.WHITE, "haze_density": 0.45})
	renderer.get_beam_resource(light).hide()
	var footprint := Volume.new()
	light.add_child(footprint)
	footprint.configure(light.get_meta(&"peraviz_optical_projection_state"), 12.0)
	footprint.material_override.set_shader_parameter("emission_energy", 2.0)
	_extinction.apply(_environment, {})
	var before := await _frame()
	_extinction.apply(_environment, SETTINGS)
	var after := await _frame()
	var source := _center(before).r
	var ratio := _center(after).r / maxf(source, 0.0001)
	print("EXTINCTION_FOOTPRINT ", ratio)
	_test.check(source > 0.01 and absf(ratio - EXPECTED[1]) < 0.065, "Footprint uses the existing receiver depth exactly once")
	_save(before, "footprint_disabled")
	_save(after, "footprint_enabled")
	light.free()

func _transparent_case(panel: MeshInstance3D, material: StandardMaterial3D) -> void:
	panel.position.z = -50.0
	var glass := MeshInstance3D.new()
	glass.mesh = QuadMesh.new()
	glass.position.z = -5.0
	var glass_material := material.duplicate() as StandardMaterial3D
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.albedo_color = Color(0.65, 0.55, 0.45, 0.55)
	glass.material_override = glass_material
	_viewport.add_child(glass)
	_extinction.apply(_environment, {})
	var original := _center(await _frame()).r
	_extinction.apply(_environment, SETTINGS)
	var filtered := _center(await _frame()).r
	_test.check(original > 0.02 and absf(filtered / original - EXPECTED[0]) < 0.05, "Native glass uses its own distance instead of opaque depth")
	glass.hide()
	_extinction.apply(_environment, SETTINGS.merged({Extinction.AMBIENT: 0.6}, true))
	_test.check(_center(await _frame()).r == 0.0, "Blackout stays black with no ambient energy")
	_environment.ambient_light_energy = 0.2
	_extinction.refresh_ambient()
	_test.check(_center(await _frame()).r > 0.04, "Ambient radiance follows the environment energy")
	_environment.ambient_light_energy = 0.0
	_extinction.refresh_ambient()
	_test.check(_center(await _frame()).r == 0.0, "Airlight clears immediately with blackout")

func _lens_case() -> void:
	var individual := MeshInstance3D.new()
	individual.mesh = QuadMesh.new()
	var lens := StandardMaterial3D.new()
	lens.emission_enabled = true
	lens.emission = Color(0.55, 0.55, 0.55)
	lens.emission_energy_multiplier = 1.0
	individual.material_override = lens
	individual.position.z = -5.0
	_viewport.add_child(individual)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = MultiMesh.new()
	batch.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	batch.multimesh.use_custom_data = true
	batch.multimesh.mesh = individual.mesh
	batch.multimesh.instance_count = 1
	batch.multimesh.set_instance_transform(0, individual.transform)
	batch.multimesh.set_instance_custom_data(0, Color(0.55, 0.55, 0.55, 1.0))
	var batched := ShaderMaterial.new()
	batched.shader = load("res://scripts/shaders/instanced_simple_lens.gdshader")
	batch.material_override = batched
	_viewport.add_child(batch)
	for geometry in [individual, batch]:
		individual.visible = geometry == individual
		batch.visible = geometry == batch
		_extinction.apply(_environment, {})
		var baseline := _center(await _frame()).r
		_extinction.apply(_environment, SETTINGS)
		var rendered := _center(await _frame()).r
		_test.check(baseline > 0.05 and absf(rendered / baseline - EXPECTED[0]) < 0.03,
			"Lens emission receives native fog once in both individual and batched rendering")
	individual.free()
	batch.free()

func _frame() -> Image:
	for frame in 4: await RenderingServer.frame_post_draw
	return _viewport.get_texture().get_image()

func _center(image: Image) -> Color:
	return image.get_pixelv(_viewport.size / 2).srgb_to_linear()

func _save(image: Image, label: String) -> void:
	if not _output.is_empty(): image.save_png(_output.path_join(label + ".png"))
