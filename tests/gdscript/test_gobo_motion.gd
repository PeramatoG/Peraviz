extends "res://tests/gdscript/test_native_shutter.gd"

func run() -> void:
	source = ProjectSettings.globalize_path("user://motion_lab.mvr")
	test.check(OS.execute("python3",[ProjectSettings.globalize_path("res://tests/integration/generate_gobo_motion.py"),source])==0,"Generate mask lab")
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
	var data := packet()
	data.fill(0)
	for i in 12: data[i] = [255,128,0,16,0,0,128,0,128,128,0,255][i]
	send({0:data},0.0)
	var frame := send({},.25)
	test.check(frame.descriptors.size()==5 and frame.descriptors[0]==17 and frame.descriptors[1]==2,"WheelSpin under held input")
	test.check(registry._pairs.size()==2,"Both head instances installed")
	var meshes := {}
	var before: Dictionary = registry.counters()
	for id in registry._pairs:
		var pair = registry._pairs[id]
		var light = targets[id].emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		var surface = light.get_meta(&"peraviz_custom_footprint").material_override
		meshes[id]=[beam.mesh,beam.material_override,pair]
		test.check_close(registry._selections_by_target[id][1].fraction,.375,.0001,"180 degrees/s on three slots")
		test.check(pair.texture_a==registry._open and pair.neighbor_a!=registry._open,"First aperture open and second patterned")
		test.check(beam.material_override.get_shader_parameter("centers_a")==pair.centers_a and surface.get_shader_parameter("centers_a")==pair.centers_a,"Identical aperture centres")
		test.check(surface.get_shader_parameter("wheel_a0").w==.5 or surface.get_shader_parameter("wheel_a1").w==.5,"Color split retained")
	send({0:data},.75)
	for id in registry._pairs:
		var pair = registry._pairs[id]
		var beam = app._get_beam_resource_for_light(targets[id].emitter_anchors[0])
		test.check(pair.texture_a!=registry._open and pair==meshes[id][2],"Crossing rebinds artwork in place")
		test.check(beam.mesh==meshes[id][0] and beam.material_override==meshes[id][1],"Stable envelope and material")
	test.check(registry.counters().topology_resource_updates==before.topology_resource_updates,"No topology work across boundary")
	data[1]=112
	send({0:data},1.0)
	test.check(send({},1.5).descriptors.is_empty(),"Spin zero holds")
	data[1]=63
	data[3]=96
	send({0:data},2.0)
	send({},2.25)
	for id in registry._pairs:
		var stages: Dictionary = registry._selections_by_target[id]
		test.check_close(stages[1].fraction,.5,.0001,"Explicit half")
		test.check(stages[1].slot_index==2 and stages[2].slot_index==1,"Reverse cyclic passage")
		test.check(stages[1].placement==0 and stages[2].placement==90,"Main attribute placement")
		test.check(registry._pairs[id].carrier_b!=Vector4.ZERO,"Second carrier active")
	data[1]=129
	data[3]=145
	send({0:data},3.0)
	for pair in registry._pairs.values():
		test.check(pair.first.angular_velocity_dps==90 and pair.second.angular_velocity_dps==-90,"SelectSpin uses signed slot ranges")
	data[1]=161
	data[3]=16
	data[12]=85
	send({0:data},4.0)
	send({},4.25)
	for id in registry._pairs:
		var stage: Dictionary = registry._selections_by_target[id][1]
		test.check_close(Vector2(registry._pairs[id].centers_a.x,registry._pairs[id].centers_a.y).length(),.4,.0001,"SelectShake 20 percent of diameter")
		test.check_close(stage.shake,.2,.0001,"PosShake subunit override")
		test.check(registry._pairs[id].first.angular_velocity_dps==0,"Leaving SelectSpin stops spin")
	data[1]=224
	data[12]=0
	data[7]=144
	data[8]=165
	data[9]=85
	data[11]=0
	send({0:data},4.5)
	var gates: PackedFloat32Array = adapter._native.shutter_values()
	test.check(gates.size()==2 and gates[0]==0 and gates[1]==0,"Both shutters black out while transport continues")
	send({},4.5+1.0/12)
	for id in registry._pairs:
		var wheel: Vector4 = registry._pairs[id].centers_a
		test.check_close(minf(Vector2(wheel.x,wheel.y).length(),Vector2(wheel.z,wheel.w).length()),.4,.0001,"WheelShake around selected slot")
	data[11]=255
	data[0]=0
	send({0:data},4.75)
	data[0]=255
	send({0:data},5.0)
	gates = adapter._native.shutter_values()
	test.check(gates.size()==2 and gates[0]==1 and gates[1]==1,"Reopening preserves transport")
	registry.rehydrate_renderer_state(targets)
	for id in registry._pairs:
		var stage: Dictionary = registry._selections_by_target[id][1]
		test.check_close(stage.shake,0,.0001,"Stopped PosShake")
		test.check(registry._pairs[id].materials.size()>=2,"Rehydrated both consumers")
	data[1]=255
	send({0:data},6.0)
	send({},6000.0)
	for id in registry._selections_by_target:
		test.check(registry._selections_by_target[id][1].slot_index in [1,2,3],"Random catch-up stays in wheel")
	data[1]=16
	data[3]=16
	data[5]=128
	data[2]=158
	data[4]=68
	send({0:data},6001)
	for pair in registry._pairs.values():
		test.check(pair.first.angular_velocity_dps==30 and pair.second.angular_velocity_dps==-60,"WheelMode enables linked PosRotate")
	data[5]=0
	send({0:data},6002)
	for pair in registry._pairs.values(): test.check(pair.first.mode==1 and pair.second.mode==1,"Master alone returns to indexing")
	# Vary placement without touching either Pan/Tilt or the selected angle.
	var probe = preload("res://scripts/runtime/optical_mask_pair.gd").new({},{},registry._open,registry._open)
	probe.first_index=1
	var sample := {"fraction":.25,"count":4,"placement":0.0,"shake":0.0}
	probe.passage(1,sample,registry._open,registry._opaque)
	var base := Vector2(probe.centers_a.x,probe.centers_a.y)
	for angle in [90,270]:
		sample.placement=angle
		probe.passage(1,sample,registry._open,registry._opaque)
		test.check(Vector2(probe.centers_a.x,probe.centers_a.y).is_equal_approx(base.rotated(-deg_to_rad(angle))),"Placement rotates trajectory")
	var id: int = registry._pairs.keys()[0]
	registry.apply_passage(PackedInt32Array([1,id,1,1,1,-1,0,1,3]),0,PackedFloat32Array([.5,270,0]),0,targets[id])
	test.check(registry._pairs[id].texture_a==registry._opaque and registry._pairs[id].neighbor_a==registry._open,"Missing and open use distinct transmission")
	await close_scene()
	test.finish(self)
