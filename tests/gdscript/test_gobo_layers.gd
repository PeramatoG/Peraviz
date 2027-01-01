extends "res://tests/gdscript/test_native_shutter.gd"

func run() -> void:
	source = ProjectSettings.globalize_path("user://mask_lab.mvr")
	test.check(OS.execute("python3",[ProjectSettings.globalize_path("res://tests/integration/generate_gobo_layers.py"),source])==0,"Generate mask lab")
	source_hash = FileAccess.get_sha256(source)
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app._dmx_controller.set_universe_offset(-1,false)
	app._apply_visual_settings({"beam_presentation":1,"footprint_backend":"custom"})
	var loaded: Dictionary = await app._load_mvr_scene(source,"mvr",false)
	test.check(loaded.ok,"Import original dual-wheel GDTF")
	adapter = app._fixture_light_apply_service._dense_adapter
	runtime = app._dmx_controller._dmx_fixture_runtime
	var registry = app._native_target_registry._gobo_resources
	var targets: Dictionary = app._native_target_registry._beam_output_records_by_id
	var uuid: String = targets.values()[0].fixture_uuid
	test.check(runtime._gobo_vectorization_cache._cache_by_image_path.is_empty(),"Native setup skips legacy vectorization")
	var controls: Dictionary = runtime.get_static_gobo_controls_for_fixture(uuid)
	test.check(controls.has_gobo and runtime.get_live_visual_gobo_controls_for_fixture(uuid).has_gobo,"Compatibility controls remain available on demand")
	var data := packet()
	data.fill(0)
	for i in 12: data[i] = [255,64,158,64,68,0,128,0,128,128,0,255][i]
	send({0:data},0.0)
	print("INDEX ",registry.counters())
	test.check(registry._pairs.size()==2,"Each GeometryReference has an optical pair")
	for pair in registry._pairs.values():
		test.check(pair.first.mode==1 and pair.second.mode==1,"Indexed positions")
		test.check_close(pair.first.phase_at_local_reference,158.0*360/255,.01,"Index A")
		test.check_close(pair.second.phase_at_local_reference,68.0*360/255,.01,"Index B")
	data[5] = 128
	send({0:data},1.0)
	print("ROTATE ",registry.counters())
	var now := Time.get_ticks_usec()
	var before: Dictionary = registry.counters()
	var saved := {}
	for id in registry._pairs:
		var pair = registry._pairs[id]
		var beam = app._get_beam_resource_for_light(targets[id].emitter_anchors[0])
		saved[id] = [pair.pose,beam.mesh,beam.material_override]
	registry.advance_motion_at_usec(now+1000000,targets)
	for id in registry._pairs:
		var pair = registry._pairs[id]
		test.check(pair.first.angular_velocity_dps==30 and pair.second.angular_velocity_dps==-60,"Master alone selects opposite speeds")
		var light = targets[id].emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		var surface = light.get_meta(&"peraviz_custom_footprint").material_override
		var material = beam.material_override
		test.check(beam.mesh == preload("res://scripts/beam_renderers/volumetric_gobo_prism_shape_provider.gd").mask_envelope(),"Closed envelope installed")
		test.check(material in pair.materials and surface in pair.materials,"Bind actual shaft and footprint")
		test.check(material.get_shader_parameter("has_gobo_energy")!=true,"No static coverage on moving pair")
		test.check(pair.pose!=saved[id][0],"Advance both heads without DMX")
		test.check(material.get_shader_parameter("mask_pose")==pair.pose and surface.get_shader_parameter("mask_pose")==pair.pose,"Shared pose")
		test.check(beam.mesh==saved[id][1] and material==saved[id][2],"Motion retains shaft resources")
		test.check(material.get_shader_parameter("wheel_a0").w==.5 or material.get_shader_parameter("wheel_a1").w==.5,"Color split survives gobo binding")
	registry.set_presentation_enabled(false,targets,now+1000000)
	for id in registry._pairs: saved[id] = registry._pairs[id].pose
	registry.advance_motion_at_usec(now+2000000,targets)
	for id in registry._pairs: test.check(saved[id]==registry._pairs[id].pose,"Hold suppresses writes")
	registry.set_presentation_enabled(true,targets,now+2000000)
	for id in registry._pairs: test.check(saved[id]!=registry._pairs[id].pose,"Resume samples elapsed time")
	for id in registry._pairs:
		var light = targets[id].emitter_anchors[0]
		app._active_beam_renderer.cleanup_beam(light)
		app._active_beam_renderer.ensure_beam(light)
	adapter.refresh_renderer()
	registry.rehydrate_renderer_state(targets,now+2000000)
	for id in registry._pairs:
		var beam = app._get_beam_resource_for_light(targets[id].emitter_anchors[0])
		test.check(beam.material_override in registry._pairs[id].materials,"New renderer receives held layers")
	test.check(registry.counters().composed_png_generations==before.composed_png_generations,"No motion composition")
	data[2] = 128
	send({0:data},2.0)
	for pair in registry._pairs.values():
		test.check(pair.first.angular_velocity_dps==0 and pair.second.angular_velocity_dps==-60,"Stop one mask")
	data[2] = 98
	send({0:data},2.5)
	for pair in registry._pairs.values():
		test.check(pair.first.angular_velocity_dps==-30,"Reverse from zero")
		test.check_close(pair.first.phase_at_local_reference,158.0*360/255+30,.01,"Zero-speed stop keeps prior phase")
	data[7] = 120
	data[8] = 150
	data[9] = 110
	data[10] = 33
	data[11] = 0
	send({0:data},3.0)
	data[11] = 255
	data[1] = 192
	send({0:data},4.0)
	test.check(registry._pairs.size()==2,"Blackout and selection preserve both heads")
	for pair in registry._pairs.values():
		test.check_close(pair.second.phase_at_local_reference,68.0*360/255,.01,"Other command retained through selection")
	data[1] = 0
	send({0:data},5.0)
	test.check(registry._pairs.is_empty() and registry.counters().active_continuous_layers==4,"Opening one wheel preserves the other")
	for id in targets:
		var light = targets[id].emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		test.check(beam.material_override.get_shader_parameter("gobo_mask") != null,"Remaining seated gobo installed")
	data[3] = 0
	send({0:data},6.0)
	# Exercise the selection boundary alone. A later dimmer or Zoom replay
	# could otherwise conceal a stale mesh in the same frame.
	for id in targets:
		var record = targets[id]
		var light = record.emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		var surface = light.get_meta(&"peraviz_custom_footprint").material_override
		var wheel = registry._selections_by_target[id][2].wheel_id
		var assets: Array = registry._assets.keys()
		var open_mesh = beam.mesh
		for slot in [2,3,1]:
			var asset: int = assets[slot-2] if slot > 1 else 0
			var previous = beam.mesh
			registry.apply_selection(id,wheel,2,slot,asset,0,record)
			var expected = registry._assets[asset].texture if asset else null
			test.check(beam.material_override.get_shader_parameter("gobo_mask") == expected,"Shaft follows seated selection")
			test.check(surface.get_shader_parameter("pattern_texture") == expected,"Footprint follows seated selection")
			test.check(beam.mesh != previous,"Shaft changes topology on selection")
			if asset: test.check(beam.mesh == registry._assets[asset].mesh,"Reuse selected geometry and coverage")
		test.check(beam.mesh == open_mesh,"Open restores the original shaft")
	for id in targets:
		var light = targets[id].emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		var surface = light.get_meta(&"peraviz_custom_footprint").material_override
		test.check(beam.mesh != null and beam.material_override.get_shader_parameter("gobo_mask") == null,"Last seated gobo clears from shaft")
		test.check(not surface.get_shader_parameter("has_artwork"),"Last seated gobo clears from footprint")
		test.check(not beam.material_override.get_shader_parameter("mask_pair"),"No stale pair")
	await close_scene()
	test.finish(self)
