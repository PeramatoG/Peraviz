extends RefCounted

const Smoke = preload("res://scripts/runtime/shared_fake_smoke.gd")

# Reuses the established six-shaft/opaque receiver probe. No FPS acceptance gates.
static func run(probe: RefCounted, tree: SceneTree, test: RefCounted, viewport: SubViewport, loader: Node, service: RefCounted, directory: String) -> void:
	var smoke := Smoke.new()
	if "--atmospheric-benchmark" in OS.get_cmdline_user_args():
		await _benchmark(viewport, smoke, loader.anchors.size(), directory)
		if loader.anchors.size() == 20:
			var blackout: Dictionary = loader.frame(0.0, 0.0)
			service.compose_dense_snapshot(blackout.descriptors, blackout.integers, blackout.floats)
			service.end_visual_snapshot()
			await _benchmark(viewport, smoke, 0, directory)
		smoke.release()
		service.reset_scene_state()
		viewport.free()
		await tree.process_frame
		return
	var shafts: Array[MeshInstance3D] = []
	var shaders: Array[Shader] = []
	var baseline_shaders: Dictionary = {}
	for anchor in loader.anchors:
		var beam: MeshInstance3D = loader.renderer.get_beam_resource(anchor)
		shafts.append(beam)
		var shader: Shader = beam.material_override.shader
		shaders.append(shader)
		if not baseline_shaders.has(shader):
			var baseline := Shader.new()
			var start: int = shader.code.find("\tif (peraviz_fake_smoke_enabled)")
			var end: int = shader.code.find("\n\t}",start)+3
			baseline.code = shader.code.substr(0,start)+shader.code.substr(end)
			baseline_shaders[shader] = baseline
	var images: Array[Image] = []
	var reports: Array = []
	for mode in ["existing_vector_prism","fake_smoke_modest","disabled_after_use","uniform_field_diagnostic"]:
		for index in range(shafts.size()): shafts[index].material_override.shader = baseline_shaders[shaders[index]] if mode == "existing_vector_prism" else shaders[index]
		smoke.apply({"fake_smoke_enabled":mode in ["fake_smoke_modest","uniform_field_diagnostic"],"fake_smoke_variation":0.0 if mode == "uniform_field_diagnostic" else 0.35})
		var stats: Dictionary = await probe._capture(tree,viewport,directory.path_join(mode+".png"))
		stats["case"] = mode
		stats["footprints"] = service._dense_adapter._footprints.volumes.size()
		reports.append(stats)
		images.append(viewport.get_texture().get_image())
	var disabled: Dictionary = probe._difference(images[0],images[2])
	var enabled: Dictionary = probe._difference(images[0],images[1])
	test.check(disabled.max_pixel_error == 0,"Disabled smoke reproduces the original shader's actual pixels")
	test.check(enabled.changed_pixels > 100,"Modest shared smoke visibly changes the lit shafts")
	test.check(reports[0].draw_calls == reports[1].draw_calls and reports[0].primitives == reports[1].primitives and reports[1].draw_calls == reports[2].draw_calls,"Smoke adds no draws or geometry and keeps full fixture coverage")
	for index in range(shafts.size()): shafts[index].material_override.shader = shaders[index]
	# Frozen, uniform-density modulation must equal the existing appearance too.
	smoke.apply({"fake_smoke_enabled":true,"fake_smoke_variation":0.0,"fake_smoke_density":1.0})
	await probe._capture(tree,viewport,directory.path_join("zero_variation.png"))
	test.check(probe._difference(images[0],viewport.get_texture().get_image()).max_pixel_error == 0,"Unit uniform atmosphere preserves masking, profiles, Color and attenuation")
	var frozen_settings := {"fake_smoke_enabled": true, "fake_smoke_wind_speed": 0.0, "fake_smoke_animation_speed": 0.0,
		"fake_smoke_turbulence": 0.0, "fake_smoke_variation": 0.72, "fake_smoke_scale_m": 5.0}
	for mode in [Smoke.FieldMode.LEGACY, Smoke.FieldMode.PERFORMANCE, Smoke.FieldMode.ENHANCED]:
		frozen_settings["fake_smoke_field_mode"] = mode
		smoke.apply(frozen_settings)
		var filename: String = ["legacy", "performance", "enhanced"][mode]
		var stats: Dictionary = await probe._capture(tree, viewport, directory.path_join(filename + "_static.png"))
		stats["case"] = filename
		stats.merge(smoke.diagnostics())
		reports.append(stats)
		var lit: Image = viewport.get_texture().get_image()
		test.check(probe._difference(images[0], lit).changed_pixels > 100, "Each field visibly modulates the actual shafts: " + filename)
		await RenderingServer.frame_post_draw
		test.check(probe._difference(lit, viewport.get_texture().get_image()).max_pixel_error == 0, "Zero motion yields an identical image: " + filename)

	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--legacy-reference-shader="): continue
		var old_source := FileAccess.get_file_as_string(argument.trim_prefix("--legacy-reference-shader="))
		test.check(not old_source.is_empty(), "Prior production shader is available for pixel comparison")
		if old_source.is_empty(): continue
		frozen_settings["fake_smoke_field_mode"] = Smoke.FieldMode.LEGACY
		smoke.apply(frozen_settings)
		var reference_shaders: Dictionary = {}
		for index in range(shafts.size()):
			var current := shaders[index]
			if not reference_shaders.has(current):
				var source := Shader.new()
				source.code = old_source if "#ifdef PERAVIZ_WASH_DEPTH" in current.code else old_source.replace("#ifdef PERAVIZ_WASH_DEPTH", "").replace("#endif // PERAVIZ_WASH_DEPTH", "")
				reference_shaders[current] = source
			shafts[index].material_override.shader = reference_shaders[current]
		await probe._capture(tree, viewport, directory.path_join("legacy_previous_shader.png"))
		var reference := Image.load_from_file(directory.path_join("legacy_static.png"))
		test.check(probe._difference(reference, viewport.get_texture().get_image()).max_pixel_error == 0,
			"Legacy preserves the previous production shader's frozen pixels")
		for index in range(shafts.size()): shafts[index].material_override.shader = shaders[index]
	frozen_settings["fake_smoke_field_mode"] = Smoke.FieldMode.ENHANCED
	# Compare the actual shader at both ends of a TIME rollover. The test clock
	# exists only on these private copies of the ordinary and depth variants.
	var clock_shaders: Dictionary = {}
	for index in range(shafts.size()):
		var source: Shader = shaders[index]
		if not clock_shaders.has(source):
			var clock := Shader.new()
			clock.code = source.code.replace("TIME", "smoke_probe_time").replace("shader_type spatial;", "shader_type spatial;
uniform float smoke_probe_time;")
			clock_shaders[source] = clock
		shafts[index].material_override.shader = clock_shaders[source]
	var period := float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0))
	frozen_settings.merge({"fake_smoke_turbulence": 0.65, "fake_smoke_wind_speed": 0.24, "fake_smoke_animation_speed": 0.08}, true)
	smoke.apply(frozen_settings)
	var start := await _clock_capture(probe, tree, viewport, shafts, directory.path_join("rollover_start.png"), 0.0)
	var end := await _clock_capture(probe, tree, viewport, shafts, directory.path_join("rollover_end.png"), period)
	var rollover: Dictionary = probe._difference(start, end)
	test.check(rollover.max_pixel_error < 0.009, "Enhanced wind and turbulence are continuous at a shader TIME rollover")
	frozen_settings.merge({"fake_smoke_wind_speed": 0.0, "fake_smoke_animation_speed": 0.0}, true)
	smoke.apply(frozen_settings)
	start = await _clock_capture(probe, tree, viewport, shafts, directory.path_join("turbulence_start.png"), 0.0)
	end = await _clock_capture(probe, tree, viewport, shafts, directory.path_join("turbulence_evolved.png"), 5.2)
	test.check(probe._difference(start, end).changed_pixels > 100, "Turbulence evolves in still air on the actual shader")
	for index in range(shafts.size()): shafts[index].material_override.shader = shaders[index]
	# Moving the whole fixture/receiver/camera setup preserves beam-local coordinates,
	# but a world-anchored frozen field must change. Returning restores the field.
	smoke.apply({"fake_smoke_enabled":true,"fake_smoke_animation_speed":0.0,"fake_smoke_wind_speed":0.0})
	await probe._capture(tree,viewport,directory.path_join("world_field_original.png"))
	var frozen: Image = viewport.get_texture().get_image()
	var stage: Node3D = viewport.get_node("FootprintStage")
	stage.position.x += 3.0
	var moved_bounds: AABB = loader._loaded_bounds
	moved_bounds.position.x += 3.0
	for volume in service._dense_adapter._footprints.volumes: volume.set_receiver_bounds(moved_bounds,true); volume.sync()
	await probe._capture(tree,viewport,directory.path_join("world_field_translated.png"))
	test.check(probe._difference(frozen,viewport.get_texture().get_image()).changed_pixels > 100,"Field is anchored in world space rather than fixture coordinates")
	stage.position.x -= 3.0
	for volume in service._dense_adapter._footprints.volumes: volume.set_receiver_bounds(loader._loaded_bounds,true); volume.sync()
	await probe._capture(tree,viewport,directory.path_join("world_field_return.png"))
	test.check(probe._difference(frozen,viewport.get_texture().get_image()).max_pixel_error == 0,"Frozen shared field returns exactly across all fixtures")
	smoke.apply({"fake_smoke_enabled":true})
	for anchor in loader.anchors:
		anchor.get_parent().rotate_y(0.15)
		loader._fixture_gobo_projector.set_presentation_rotation(anchor,67.0)
	for volume in service._dense_adapter._footprints.volumes: volume.sync()
	await probe._capture(tree,viewport,directory.path_join("moving_pan_tilt_gobo.png"))
	var camera := viewport.get_camera_3d()
	var camera_before := camera.global_transform
	camera.global_position += Vector3(3.0, 1.5, -2.0)
	camera.look_at(Vector3(0, 2, 0))
	await probe._capture(tree, viewport, directory.path_join("camera_orbit.png"))
	camera.global_transform = camera_before
	# Existing native snapshots still control blackout and immediate reactivation.
	var blackout: Dictionary = loader.frame(0.0, 1.0)
	service.compose_dense_snapshot(blackout.descriptors, blackout.integers, blackout.floats)
	service.end_visual_snapshot()
	test.check(shafts.all(func(shaft: MeshInstance3D) -> bool: return not shaft.visible), "Smoke adds no tail or ghosting to a blackout")
	var relight: Dictionary = loader.frame(1.0, 1.0)
	service.compose_dense_snapshot(relight.descriptors, relight.integers, relight.floats)
	service.end_visual_snapshot()
	test.check(shafts.all(func(shaft: MeshInstance3D) -> bool: return shaft.visible), "Shafts return immediately under held atmospheric settings")
	# Footprints alone remain byte-equivalent with smoke on/off.
	for shaft in shafts: shaft.visible = false
	smoke.apply({"fake_smoke_enabled":false})
	await probe._capture(tree,viewport,directory.path_join("surfaces_off.png"))
	var surfaces: Image = viewport.get_texture().get_image()
	smoke.apply({"fake_smoke_enabled":true})
	await probe._capture(tree,viewport,directory.path_join("surfaces_on.png"))
	test.check(probe._difference(surfaces,viewport.get_texture().get_image()).max_pixel_error == 0,"Shared smoke never changes the actual Custom Footprint pixels")
	var report := {"adapter":RenderingServer.get_video_adapter_name(),"resolution":viewport.size,"cases":reports,"disabled_difference":disabled,"enabled_difference":enabled,"rollover_difference":rollover,"note":"Real Forward+ frames. Software-device times are not physical GPU/FPS claims; compare on owner hardware."}
	FileAccess.open(directory.path_join("fake_smoke.json"),FileAccess.WRITE).store_string(JSON.stringify(report,"  "))
	print("SHARED_FAKE_SMOKE_GRAPHICS ",JSON.stringify(report))
	smoke.apply({"fake_smoke_enabled":false})
	smoke.release()
	service.reset_scene_state()
	viewport.free()
	await tree.process_frame

static func _clock_capture(probe: RefCounted, tree: SceneTree, viewport: SubViewport, shafts: Array[MeshInstance3D], path: String, sample_time: float) -> Image:
	for shaft in shafts: shaft.material_override.set_shader_parameter("smoke_probe_time", sample_time)
	await probe._capture(tree, viewport, path, Callable(), 3, 2)
	return viewport.get_texture().get_image()

static func _benchmark(viewport: SubViewport, smoke: RefCounted, emitters: int, directory: String) -> void:
	var cases: Array[Dictionary] = []
	var viewport_rid := viewport.get_viewport_rid()
	for mode in [-1, Smoke.FieldMode.LEGACY, Smoke.FieldMode.PERFORMANCE, Smoke.FieldMode.ENHANCED]:
		var start := Time.get_ticks_usec()
		smoke.apply({"fake_smoke_enabled": mode >= 0, "fake_smoke_field_mode": maxi(mode, 0), "fake_smoke_turbulence": 0.55})
		var first_apply_ms := (Time.get_ticks_usec() - start) / 1000.0
		start = Time.get_ticks_usec()
		smoke.apply({"fake_smoke_enabled": mode >= 0, "fake_smoke_field_mode": maxi(mode, 0), "fake_smoke_turbulence": 0.55})
		var warm_apply_ms := (Time.get_ticks_usec() - start) / 1000.0
		for i in 12: await RenderingServer.frame_post_draw
		var render_cpu := 0.0
		var render_gpu := 0.0
		var wall := 0.0
		var wall_square := 0.0
		var previous := Time.get_ticks_usec()
		const SAMPLES := 18
		for i in SAMPLES:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			var duration := (now - previous) / 1000.0
			previous = now
			wall += duration
			wall_square += duration * duration
			render_cpu += RenderingServer.viewport_get_measured_render_time_cpu(viewport_rid)
			render_gpu += RenderingServer.viewport_get_measured_render_time_gpu(viewport_rid)
		var mean := wall / SAMPLES
		var row := {"mode": mode, "emitters": emitters, "viewport": str(viewport.size),
			"adapter": RenderingServer.get_video_adapter_name(), "draw_calls": viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			"cpu_render_ms": render_cpu / SAMPLES, "gpu_timer_ms": render_gpu / SAMPLES, "frame_ms": mean,
			"fps": 1000.0 / mean, "frame_stddev_ms": sqrt(maxf(0.0, wall_square / SAMPLES - mean * mean)),
			"first_apply_ms": first_apply_ms, "warm_apply_ms": warm_apply_ms}
		row.merge(smoke.diagnostics())
		cases.append(row)
		print("ATMOSPHERIC_BENCHMARK ", JSON.stringify(row))
	FileAccess.open(directory.path_join("atmospheric_benchmark_%d.json" % emitters), FileAccess.WRITE).store_string(JSON.stringify(cases, "  "))
