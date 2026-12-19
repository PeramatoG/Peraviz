extends SceneTree

const Settings = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const Extinction = preload("res://scripts/runtime/atmospheric_extinction.gd")
const Migration = preload("res://scripts/visual_settings_migration.gd")
const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const Renderer = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")

var test := TestCase.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_check_data()
	if "--local-atmosphere-graphics" in OS.get_cmdline_user_args(): await _check_graphics()
	test.finish(self)

func _check_data() -> void:
	var box := Settings.create(0, AABB())
	var old := _settings([box.duplicate(true)])
	old.version = 1
	for key in Settings.FIELD: old.regions[0].erase(key)
	var upgraded := Settings.read(JSON.parse_string(JSON.stringify(old)))
	test.check(upgraded.version == 2 and upgraded.regions[0].id == box.id and upgraded.regions[0].variation == 0.0,
		"Version one preserves identity and has no additional field")
	_check_handles()
	var ground := Settings.create(2, AABB(Vector3(-10, 4, -5), Vector3(20, 6, 10)))
	box.shaft_density = 0.0
	box.extinction_coefficient = 0.0
	box.enabled = false
	var invalid := box.duplicate()
	invalid.id = Settings.new_id()
	invalid.size_m = [INF, 3.0, 0.0]
	var unknown := ground.duplicate()
	unknown.id = Settings.new_id()
	unknown.shape = "mesh"
	var settings := _settings([box, ground, box, invalid, unknown])
	var clean := Settings.read(settings)
	_test_round_trip(clean)
	test.check(clean.regions.size() == 2, "Malformed transforms, unknown shapes and duplicate identities are removed")
	test.check(clean.regions[0].id == box.id and clean.regions[1].id == ground.id and box.id != ground.id, "Round trip preserves distinct stable identities")
	test.check(clean.regions[0].shaft_density == 0.0 and clean.regions[0].extinction_coefficient == 0.0 and not clean.regions[0].enabled,
		"Explicit zeros and disabled regions survive")
	test.check_close(Settings.transform(ground).origin.y, 4.5, 0.0001, "Ground Fog uses a scene-aware base plus half its height")
	var converted := Settings.transform(Settings.read(_settings([box.merged({"position_m": [1.0, 2.0, 3.0]}, true)])).regions[0])
	test.check(converted.origin.is_equal_approx(Vector3(1.0, 3.0, -2.0)), "MVR Z elevation maps to Godot world Y")
	test.check(Settings.effective_regions(clean).size() == 1, "Only nonzero enabled media consume slots")
	test.check(not Migration.migrate_saved({})[Settings.KEY].enabled and not Updates.structural({Settings.KEY: clean}), "Older projects preserve PR3 and local edits stay value-only")

func _check_handles() -> void:
	var handles := preload("res://scripts/ui/atmosphere_handles.gd")
	var session := preload("res://scripts/ui/transform_tools/drag.gd").new()
	var row := Settings.create(2, AABB())
	session.axes = Settings.MVR_TO_WORLD
	session.handle = 2
	session.delta = Vector3.UP * 0.25
	var top := handles.candidate(row, session, 1)
	var bottom := handles.candidate(row, session, -1)
	test.check(top.position_m == row.position_m and top.size_m[2] == 1.25, "Upper face leaves base fixed")
	test.check(bottom.position_m[2] == 0.25 and bottom.size_m[2] == 0.75, "Base face leaves top fixed")
	session.delta = Vector3(2, 0, -3)
	test.check(handles.candidate(row, session, 0).position_m == [2.0, 3.0, 0.0], "Plane movement maps to MVR")
	session.rotating = true
	session.normal = Vector3.UP
	session.angle = PI / 2.0
	test.check_close(handles.candidate(row, session, 0).rotation_deg[2], 90.0, 0.001, "World Y rotates MVR Z")

func _test_round_trip(settings: Dictionary) -> void:
	test.check(Settings.read(JSON.parse_string(JSON.stringify(settings, "", true, true))) == settings,
		"Serialized presentation settings preserve accepted state")

func _settings(regions: Array) -> Dictionary:
	return Settings.DEFAULTS.merged({"enabled": true, "surface_extinction": true, "background_shaft": 0.0, "regions": regions}, true)

func _check_graphics() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 220)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	var stage := Node3D.new()
	viewport.add_child(stage)
	var camera := Camera3D.new()
	stage.add_child(camera)
	camera.current = true
	var world := WorldEnvironment.new()
	var environment := Environment.new()
	world.environment = environment
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_energy = 0.0
	stage.add_child(world)
	var panel := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(26.0, 16.0)
	panel.mesh = quad
	panel.position.z = -20.0
	var matte := StandardMaterial3D.new()
	matte.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	matte.albedo_color = Color(0.55, 0.55, 0.55)
	panel.material_override = matte
	stage.add_child(panel)
	var controller := Extinction.new()
	var fog := Settings.create(0, AABB())
	fog.position_m = [0.0, 9.0, 0.0]
	fog.size_m = [12.0, 5.0, 10.0]
	fog.edge_feather_m = 0.0
	fog.shaft_density = 1.0
	fog.extinction_coefficient = 0.02
	var active := {Settings.KEY: _settings([fog]), "volumetric_fog_length": 28.0}
	var reference := await _frame(viewport)
	test.check(controller.apply(environment, active, stage) and controller.is_local(), "Forward+ activates the local volume")
	var media := await _frame(viewport)
	var center := Vector2i(160, 110)
	var ratio := media.get_pixelv(center).srgb_to_linear().r / reference.get_pixelv(center).srgb_to_linear().r
	print("LOCAL_FOG_OPAQUE ", ratio)
	test.check_close(ratio, exp(-0.02 * 5.0), 0.045, "Native material crosses five metres of bounded fog")
	var glass := MeshInstance3D.new()
	glass.mesh = QuadMesh.new()
	var glass_material := matte.duplicate() as StandardMaterial3D
	glass_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass_material.albedo_color = Color(0.75, 0.3, 0.2, 0.65)
	glass.material_override = glass_material
	glass.position.z = -4.0
	stage.add_child(glass)
	panel.hide()
	var clear_glass := await _frame(viewport)
	controller.apply(environment, {}, stage)
	var unfiltered_glass := await _frame(viewport)
	test.check(absf((clear_glass.get_pixelv(center) - unfiltered_glass.get_pixelv(center)).r) < 0.006,
		"Foreground glass retains own depth before the volume")
	glass.free()
	panel.show()
	controller.apply(environment, {}, stage)
	test.check((await _frame(viewport)).get_data() == reference.get_data(), "Deactivation restores the exact clear reference")
	await _ground_case(stage, viewport, camera, environment, controller, active, panel)
	await _shaft_cases(stage, viewport, camera, environment, controller, active, panel)
	await _shader_math(viewport, controller, stage, environment, active)
	controller.release()
	viewport.free()

func _ground_case(stage: Node3D, viewport: SubViewport, camera: Camera3D, environment: Environment,
		controller: RefCounted, active: Dictionary, panel: MeshInstance3D) -> void:
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 10.0
	panel.show()
	controller.apply(environment, {}, stage)
	var base := await _frame(viewport)
	var ground := Settings.create(2, AABB())
	ground.position_m = [0.0, 9.0, -2.0]
	ground.size_m = [12.0, 5.0, 2.0]
	ground.extinction_coefficient = 0.075
	var foggy := active.merged({Settings.KEY: _settings([ground])}, true)
	controller.apply(environment, foggy, stage)
	var fog := await _frame(viewport)
	var low := Vector2i(160, 143)
	var high := Vector2i(160, 95)
	test.check(fog.get_pixelv(low).r < base.get_pixelv(low).r - 0.01
		and absf(fog.get_pixelv(high).r - base.get_pixelv(high).r) < 0.008,
		"Native Ground Fog attenuates only the low layer about its authored base")
	var excess := foggy.duplicate(true)
	for index in Settings.MAX_ACTIVE:
		var region := ground.duplicate()
		region.id = Settings.new_id()
		excess[Settings.KEY].regions.append(region)
	controller.apply(environment, excess, stage)
	test.check(not controller.is_local() and controller.diagnostics().local_atmosphere_fallback_reason == "active_limit",
		"An oversized active set falls back without dropping authored volume definitions")
	controller.apply(environment, {}, stage)
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE

func _shaft_cases(stage: Node3D, viewport: SubViewport, camera: Camera3D, environment: Environment,
		controller: RefCounted, active: Dictionary, panel: MeshInstance3D) -> void:
	panel.hide()
	var renderer := Renderer.new()
	renderer.configure(camera, {"beam_presentation": 1})
	var light := SpotLight3D.new()
	light.light_energy = 0.0
	stage.add_child(light)
	light.position = Vector3(-3.0, 0.0, -9.0)
	light.rotation_degrees.y = -90.0
	renderer.update_beam(light, {"beam_type": "Spot", "beam_angle": 30.0, "field_angle": 44.0, "beam_range": 8.0,
		"beam_visual_length_m": 8.0, "lens_radius": 0.10, "scaled_intensity": 8.0, "beam_color": Color.WHITE, "haze_density": 0.45})
	var shaft: MeshInstance3D = renderer.get_beam_resource(light)
	var material := shaft.material_override
	var baseline := await _frame(viewport)
	controller.apply(environment, active, stage)
	var inside := await _frame(viewport)
	test.check(inside.get_pixel(160, 110).r > 0.03, "Shaft is visible where it crosses local-only atmosphere")
	var moved: Dictionary = active.duplicate(true)
	moved[Settings.KEY].regions[0].position_m = [0.0, 18.0, 0.0]
	controller.apply(environment, moved, stage)
	var outside := await _frame(viewport)
	test.check(outside.get_pixel(160, 110).r == 0.0, "The same shaft disappears outside the atmosphere")
	test.check(shaft.material_override == material, "A transform preserves the existing shaft material")
	controller.apply(environment, {}, stage)
	test.check((await _frame(viewport)).get_data() == baseline.get_data(), "Disabling volumes restores exact shaft pixels")
	test.check(shaft.material_override == material, "Local toggles retain the live shaft material")
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--local-atmosphere-output="): continue
		var folder := argument.trim_prefix("--local-atmosphere-output=")
		DirAccess.make_dir_recursive_absolute(folder)
		baseline.save_png(folder.path_join("global.png"))
		inside.save_png(folder.path_join("local.png"))
		outside.save_png(folder.path_join("outside.png"))
	await _preset_images(light, viewport, controller, environment, stage, active)
	light.free()

func _preset_images(light: SpotLight3D, viewport: SubViewport, controller: RefCounted, environment: Environment,
		stage: Node3D, active: Dictionary) -> void:
	var smoke := preload("res://scripts/runtime/shared_fake_smoke.gd").new()
	smoke.set_diagnostic_motion_hold(true)
	var folder := ""
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--local-atmosphere-output="): folder = argument.trim_prefix("--local-atmosphere-output=")
	for direction in [0, 45, 90]:
		light.position = Vector3(-3.0, 0.0, -9.0) if direction < 90 else Vector3(0, -3, -9)
		if direction == 45: light.position.y = -2.0
		light.basis = Basis(Vector3.BACK, deg_to_rad(direction)) * Basis(Vector3.UP, -PI / 2.0)
		var previous := PackedByteArray()
		for preset in 3:
			var row := Settings.create(preset, AABB())
			row.position_m = [0.0, 9.0, -0.5 if preset == 2 else 0.0]
			var settings := active.merged({Settings.KEY: _settings([row]), "fake_smoke_enabled": false}, true)
			smoke.apply(settings)
			controller.apply(environment, settings, stage)
			var image := await _frame(viewport)
			test.check(image.get_data() != previous and image.get_used_rect().has_area(), "Distinct preset " + row.name)
			previous = image.get_data()
			if not folder.is_empty(): image.save_png(folder.path_join("%d-%d.png" % [preset, direction]))
	smoke.set_diagnostic_motion_hold(false)
	smoke.release()

func _shader_math(viewport: SubViewport, controller: RefCounted, stage: Node3D, environment: Environment, active: Dictionary) -> void:
	controller.apply(environment, active, stage)
	var patch := ColorRect.new()
	patch.size = Vector2(320, 220)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = """
shader_type canvas_item;
#include "res://scripts/shaders/local_atmosphere.gdshaderinc"
uniform int reference_case;
void fragment() {
	float path = local_optical_depth(vec3(0), vec3(0,0,-20));
	vec2 moments = local_moments(vec3(0,-0.025,0), vec3(0,0.05,0), vec2(0,1), vec4(1,0.025,1,0), vec2(2,0));
	bool ok = abs(moments.x - 1.0/3.0) < 0.00002 && abs(moments.y - 0.25) < 0.00002
		&& local_atmosphere_weight(vec3(0,-1,0),vec3(1),0.2,2.0,0.4) == 1.0
		&& abs(path - 0.10) < 0.00002
		&& abs(local_optical_depth(vec3(0,0,-8), vec3(0,0,-9)) - 0.02) < 0.00002
		&& local_optical_depth(vec3(0), vec3(0)) == 0.0
		&& local_optical_depth(vec3(9,0,0), vec3(9,0,-20)) == 0.0
		&& abs(local_optical_depth(vec3(0,0,-9), vec3(0)) - 0.05) < 0.00002
		&& local_box_segment(vec3(-2,3,0), vec3(4,0,0), vec3(1)).y == 0.0
		&& local_atmosphere_weight(vec3(0,-0.75,0),vec3(1),0.2,2.0,0.4)
			> local_atmosphere_weight(vec3(0,0.75,0),vec3(1),0.2,2.0,0.4);
	if (reference_case == 1) { ok = abs(path - 0.24) < 0.00002; }
	if (reference_case == 2) { ok = abs(path - 0.20) < 0.00002; }
	COLOR = vec4(ok ? vec3(0,1,0) : vec3(1,0,0), 1.0);
}
"""
	patch.material = material
	viewport.add_child(patch)
	test.check((await _frame(viewport)).get_pixel(15, 15).g > 0.9, "Actual shader computes exact hard-box paths and smooth ground falloff")
	var first: Dictionary = active[Settings.KEY].regions[0]
	var rotated := first.merged({"rotation_deg": [0.0, 0.0, 90.0]}, true)
	controller.apply(environment, active.merged({Settings.KEY: _settings([rotated])}, true), stage)
	material.set_shader_parameter(&"reference_case", 1)
	test.check((await _frame(viewport)).get_pixel(15, 15).g > 0.9, "Rotated box clips its transformed path length")
	var overlap := first.merged({"id": Settings.new_id()}, true)
	controller.apply(environment, active.merged({Settings.KEY: _settings([overlap, first])}, true), stage)
	material.set_shader_parameter(&"reference_case", 2)
	test.check((await _frame(viewport)).get_pixel(15, 15).g > 0.9, "Overlapping regions add optical depth")
	patch.free()

func _frame(viewport: SubViewport) -> Image:
	for frame in 5: await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image()
