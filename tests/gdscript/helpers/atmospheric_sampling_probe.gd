extends RefCounted

const MATH_SHADER := """
shader_type canvas_item;
#include "res://scripts/shaders/atmospheric_sampling.gdshaderinc"

bool endpoints(vec2 actual, vec2 expected) {
	return all(lessThan(abs(actual - expected), vec2(0.0002)));
}

void fragment() {
	vec3 side = vec3(-1.0, 0.0, 0.0);
	vec3 axial = vec3(0.0, 1.0, 0.0);
	vec2 window = vec2(-5.0, 15.0);
	vec2 cylindrical = vec2(1.0);
	bool ok = false;
	switch (int(FRAGCOORD.x)) {
		case 0: // Diverging side ray, shell origin can be between both contacts.
			ok = endpoints(atmosphere_interval(vec3(1,2,0), side, window, vec2(1,3), 4.0, vec2(0)), vec2(-1,3));
			break;
		case 1: // Nearly cylindrical limit.
			ok = endpoints(atmosphere_interval(vec3(1,2,0), side, window, vec2(1,1.00002), 4.0, vec2(0)), vec2(0,2));
			break;
		case 2: // Offset orthographic ray.
			ok = endpoints(atmosphere_interval(vec3(0.8,2,0.6), side, window, cylindrical, 4.0, vec2(0)), vec2(0,1.6));
			break;
		case 3: // Camera plane already inside an axial chord.
			ok = endpoints(atmosphere_interval(vec3(0,2,0), axial, vec2(-0.5,15), cylindrical, 4.0, vec2(0)), vec2(-0.5,2));
			break;
		case 4: // Outside, crosses the finite aperture and terminal plane.
			ok = endpoints(atmosphere_interval(vec3(0.8,-1,0), axial, vec2(0,15), cylindrical, 4.0, vec2(0)), vec2(1,5));
			break;
		case 5: // Negative quadratic coefficient, crosses the expanding shoulder.
			ok = endpoints(atmosphere_interval(vec3(0.5,-0.3,0), axial, vec2(0,15), vec2(0.2,4), 4.0, vec2(0)), vec2(0.6157895,4.3));
			break;
		case 6: // Rectangular boundaries.
			ok = endpoints(atmosphere_interval(vec3(1,2,0.25), side, window, cylindrical, 4.0, vec2(0.5,0.25)), vec2(0.5,1.5));
			break;
		case 7: // Opaque surface clips the far part of the interval.
			ok = endpoints(atmosphere_interval(vec3(1,2,0), side, vec2(-3,0.5), cylindrical, 4.0, vec2(0)), vec2(0,0.5));
			break;
		case 8: // Tangent ray.
			ok = endpoints(atmosphere_interval(vec3(0,2,1), side, window, cylindrical, 4.0, vec2(0)), vec2(0));
			break;
		case 9: // Degenerate zero ray.
			ok = endpoints(atmosphere_interval(vec3(0,2,0), vec3(0), window, cylindrical, 4.0, vec2(0)), vec2(0));
			break;
		case 10: // Nearly parallel to a rectangle plane.
			ok = endpoints(atmosphere_interval(vec3(0.1,2,0), vec3(1e-8,1,0), window, cylindrical, 4.0, vec2(0.5,0.25)), vec2(-2,2));
			break;
		case 11: // Entire beam behind an opaque surface.
			vec2 blocked = atmosphere_interval(vec3(1,2,0), side, vec2(-3,-0.1), cylindrical, 4.0, vec2(0));
			ok = blocked.y <= blocked.x;
			break;
		case 12:
			ok = abs(atmosphere_phase_gain(1.0,0.0) - 1.0) < 1e-6;
			break;
		case 13: // Incident and outgoing vectors coincide for forward scatter.
			ok = atmosphere_phase_gain(1.0,0.6) > atmosphere_phase_gain(0.707107,0.6)
				&& atmosphere_phase_gain(0.707107,0.6) > atmosphere_phase_gain(0.0,0.6);
			break;
		case 14:
			ok = atmosphere_phase_gain(0.0,0.6) > atmosphere_phase_gain(-0.707107,0.6)
				&& atmosphere_phase_gain(-0.707107,0.6) > atmosphere_phase_gain(-1.0,0.6);
			break;
		case 15:
			ok = atmosphere_phase_gain(1.0,0.6) < 1.65 && atmosphere_phase_gain(-1.0,0.6) > 0.675
				&& abs(atmosphere_phase_gain(0.1,0.6) - atmosphere_phase_gain(0.1001,0.6)) < 0.001;
			break;
	}
	COLOR = vec4(ok ? vec3(0,1,0) : vec3(1,0,0), 1.0);
}
"""

static func check_math(tree: SceneTree, test: RefCounted) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(16, 2)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(viewport)
	var display := ColorRect.new()
	display.size = Vector2(16, 2)
	var material := ShaderMaterial.new()
	material.shader = Shader.new()
	material.shader.code = MATH_SHADER
	display.material = material
	viewport.add_child(display)
	for frame in 4: await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	for index in 16:
		test.check(image.get_pixel(index, 0).g > 0.9 and image.get_pixel(index, 0).r < 0.1,
			"Production shader interval/scattering math case %d" % index)
	viewport.free()

static func run(probe: RefCounted, tree: SceneTree, test: RefCounted, viewport: SubViewport, shafts: Array[MeshInstance3D],
		smoke: RefCounted, settings: Dictionary, directory: String) -> void:
	await check_math(tree, test)
	var frozen := settings.merged({"fake_smoke_scale_m": 2.0, "fake_smoke_field_mode": 2}, true)
	var mesh_ids: Array[Mesh] = []
	for shaft in shafts: mesh_ids.append(shaft.mesh)
	var single := await _capture(probe, tree, viewport, smoke, frozen, "single", directory)
	var balanced := await _capture(probe, tree, viewport, smoke, frozen.merged({"fake_smoke_sampling_quality": 1}), "balanced", directory)
	var high := await _capture(probe, tree, viewport, smoke, frozen.merged({"fake_smoke_sampling_quality": 2}), "high", directory)
	test.check(probe._difference(single, balanced).changed_pixels > 100, "Balanced uses a visible optical interval")
	test.check(probe._difference(high, balanced).changed_pixels > 100, "High and Balanced resolve different optical averages")

	# Constant data exercise the actual quadrature weights with Variation on.
	var slice := Image.create_empty(2, 2, false, Image.FORMAT_L8)
	slice.fill(Color(0.5, 0.5, 0.5))
	var constant_texture := ImageTexture3D.new()
	test.check(constant_texture.create(Image.FORMAT_L8, 2, 2, 2, false, [slice, slice]) == OK,
		"Create a small constant volume for the integration regression")
	var original_texture: ImageTexture3D = smoke._bound_texture
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_noise", constant_texture)
	var constant_single := await _capture(probe, tree, viewport, smoke, frozen, "constant_single", directory)
	var constant_high := await _capture(probe, tree, viewport, smoke, frozen.merged({"fake_smoke_sampling_quality": 2}), "constant_high", directory)
	RenderingServer.global_shader_parameter_set("peraviz_fake_smoke_noise", original_texture)
	test.check(probe._difference(constant_single, constant_high).max_pixel_error <= 0.004,
		"Normalized quadrature preserves a constant sampled density")

	var uniform := frozen.merged({"fake_smoke_variation": 0.0}, true)
	var bypass := await _capture(probe, tree, viewport, smoke, uniform, "uniform_single", directory)
	var bypass_high := await _capture(probe, tree, viewport, smoke, uniform.merged({"fake_smoke_sampling_quality": 2}), "uniform_high", directory)
	test.check(probe._difference(bypass, bypass_high).max_pixel_error == 0, "Zero Variation bypasses even High sampling")
	var scatter := uniform.merged({"fake_smoke_directional_scattering_enabled": true, "fake_smoke_anisotropy": 0.55})
	var directional := await _capture(probe, tree, viewport, smoke, scatter, "scatter", directory)
	test.check(probe._difference(bypass, directional).changed_pixels > 100, "Scattering varies actual shaft pixels without density lookups")
	var isotropic := await _capture(probe, tree, viewport, smoke, scatter.merged({"fake_smoke_anisotropy": 0.0}, true), "scatter_zero", directory)
	test.check(probe._difference(bypass, isotropic).max_pixel_error == 0, "Enabled zero anisotropy preserves isotropic shaft pixels")

	var camera := viewport.get_camera_3d()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 17.0
	single = await _capture(probe, tree, viewport, smoke, frozen, "ortho_single", directory)
	high = await _capture(probe, tree, viewport, smoke, frozen.merged({"fake_smoke_sampling_quality": 2}), "ortho_high", directory)
	test.check(probe._difference(single, high).changed_pixels > 100, "Orthographic rays use a visible optical interval")
	await _capture(probe, tree, viewport, smoke, scatter, "ortho_scatter", directory)
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE

	for index in range(shafts.size()):
		var shaft := shafts[index]
		test.check(shaft.mesh == mesh_ids[index], "Atmospheric options preserve normalized topology")
		shaft.visible = shaft.material_override.get_shader_parameter("has_gobo_energy") == true
	single = await _capture(probe, tree, viewport, smoke, frozen, "gobo_single", directory)
	high = await _capture(probe, tree, viewport, smoke, frozen.merged({"fake_smoke_sampling_quality": 2}), "gobo_high", directory)
	test.check(probe._difference(single, high).max_pixel_error == 0, "Complex gobos retain the reference sample and exact coverage")
	for shaft in shafts: shaft.show()

	# Five angular views on a single white shaft, away from any receiver.
	await _scattering_views(probe, tree, test, smoke, directory)

static func _scattering_views(probe: RefCounted, tree: SceneTree, test: RefCounted, smoke: RefCounted, directory: String) -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 220)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(viewport)
	var scene := WorldEnvironment.new()
	scene.environment = Environment.new()
	scene.environment.background_mode = Environment.BG_COLOR
	scene.environment.background_color = Color.BLACK
	viewport.add_child(scene)
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.current = true
	var emitter := SpotLight3D.new()
	emitter.light_energy = 0.0
	viewport.add_child(emitter)
	var renderer := VolumetricBeamRenderer.new()
	renderer.configure(camera, {"beam_presentation": 1})
	renderer.update_beam(emitter, {"beam_type": "Spot", "beam_angle": 24.0, "field_angle": 32.0,
		"lens_radius": 0.08, "beam_range": 8.0, "beam_visual_length_m": 8.0, "scaled_intensity": 20.0,
		"beam_color": Color.WHITE, "haze_density": 0.35})
	var iso := {"fake_smoke_enabled": true, "fake_smoke_variation": 0.0}
	var forward := iso.merged({"fake_smoke_directional_scattering_enabled": true, "fake_smoke_anisotropy": 0.55})
	var ratios := PackedFloat32Array()
	for angle in [0, 45, 90, 135, 180]:
		var aim := Vector3(0, 0, -2.0)
		var heading := deg_to_rad(angle)
		camera.position = aim + Vector3(sin(heading), 0.02, -cos(heading)) * 4.0
		camera.look_at(aim)
		var neutral := await _capture(probe, tree, viewport, smoke, iso, "phase_%d_iso" % angle, directory)
		var scattered := await _capture(probe, tree, viewport, smoke, forward, "phase_%d" % angle, directory)
		var luminance := _luminance(neutral)
		ratios.append(_luminance(scattered) / luminance if luminance > 0.0 else 0.0)
	# These are image averages over many different fragment angles. At the
	# axial back view the cap-free mesh can have no visible entry wall.
	# Compatibility's additive blend has a different screen-space response.
	var lateral_floor := 0.60 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else 0.67
	test.check(ratios[0] > 1.05 and ratios[1] > ratios[3] + 0.1 and ratios[2] > lateral_floor,
		"Forward views are stronger than backward views and the lateral shaft remains visible")
	print("ATMOSPHERIC_SCATTERING_VIEWS ", ratios)
	camera.position = Vector3(0, 0.02, -1.5)
	camera.look_at(Vector3(0.35, 0, -3.0))
	await _capture(probe, tree, viewport, smoke, forward, "phase_inside", directory)
	camera.position = Vector3(3.2, 1.0, -0.5)
	camera.look_at(Vector3(0, 0, -2.0))
	var field := {"fake_smoke_enabled": true, "fake_smoke_scale_m": 2.0, "fake_smoke_variation": 0.8,
		"fake_smoke_wind_speed": 0.0, "fake_smoke_animation_speed": 0.0, "fake_smoke_sampling_quality": 2}
	for shape in [["very_narrow", "Spot", 2.0], ["wide_wash", "Wash", 68.0], ["rectangle", "Rectangle", 35.0]]:
		renderer.update_beam(emitter, {"beam_type": shape[1], "beam_angle": shape[2], "rectangle_ratio": 2.0,
			"lens_radius": 0.08, "beam_range": 8.0, "beam_visual_length_m": 8.0, "scaled_intensity": 20.0,
			"beam_color": Color.WHITE, "haze_density": 0.35})
		var rendered := await _capture(probe, tree, viewport, smoke, field, shape[0], directory)
		test.check(_luminance(rendered) > 0.0, "High quality renders the actual " + shape[0] + " shaft")
	viewport.free()

static func _luminance(image: Image) -> float:
	var total := 0.0
	for y in range(image.get_height()):
		for x in range(image.get_width()):
			var c := image.get_pixel(x, y).srgb_to_linear()
			total += c.r * 0.2126 + c.g * 0.7152 + c.b * 0.0722
	return total / (image.get_width() * image.get_height())

static func _capture(probe: RefCounted, tree: SceneTree, viewport: SubViewport, smoke: RefCounted, settings: Dictionary,
		case_name: String, directory: String) -> Image:
	smoke.apply(settings)
	await probe._capture(tree, viewport, directory.path_join(case_name + ".png"), Callable(), 4, 3)
	return viewport.get_texture().get_image()
