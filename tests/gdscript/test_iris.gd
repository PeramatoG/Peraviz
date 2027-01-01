extends "res://tests/gdscript/test_native_shutter.gd"

func load_lab(address: String, variant: String) -> void:
	source = ProjectSettings.globalize_path("user://iris_%s.mvr" % variant)
	test.check(OS.execute("python3",[ProjectSettings.globalize_path("res://tests/integration/generate_iris.py"),source,address,variant])==0,"Generate Iris Lab")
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

func run() -> void:
	await load_lab("1.1","standard")
	var targets: Dictionary = app._native_target_registry._beam_output_records_by_id
	test.check(targets.size()==2,"Both GeometryReferences receive iris")
	var data := packet()
	data[0]=255
	data[11]=255
	data[8]=128
	data[9]=128
	var first := send({0:data},0.0)
	test.check(first.descriptors.has(18),"First snapshot includes aperture")
	var meshes := []
	for record in targets.values():
		var beam = app._get_beam_resource_for_light(record.emitter_anchors[0])
		meshes.append([beam.mesh,beam.material_override])
	for value in [0,64,96,128,64]:
		data[14]=value
		var frame := send({0:data},1.0)
		if value!=0:
			test.check(frame.descriptors.size()==5 and frame.descriptors[0]==18 and frame.descriptors[1]==2,"Two typed iris samples")
		check_opening(1.0-value/128.0)
		test.check(send({},1.0).descriptors.is_empty(),"Idle aperture")
	var index := 0
	for record in targets.values():
		var beam = app._get_beam_resource_for_light(record.emitter_anchors[0])
		test.check(meshes[index]==[beam.mesh,beam.material_override],"Stable shaft resources")
		index+=1
	data[16]=255
	send({0:data},1.1)
	check_opening(16384.0/65535.0)
	data[16]=0
	data[14]=152
	send({0:data},2.0)
	check_opening(.25)
	send({},2.25)
	check_opening(.625)
	data[11]=0
	data[0]=0
	send({0:data},2.375)
	check_opening(.8125)
	data[11]=255
	data[0]=255
	data[1]=128
	data[3]=96
	data[6]=128
	send({0:data},2.5)
	send({},2.75)
	check_opening(.625)
	data[14]=160
	send({0:data},3.0)
	check_opening(0)
	send({},3.1875)
	check_opening(.75)
	data[14]=136
	send({0:data},4.0)
	check_opening(.25)
	send({},4.4375)
	check_opening(1)
	for value in [144,168,176]:
		data[14]=value
		send({0:data},float(value))
		var changes := 0
		for i in 12:
			var frame := send({},float(value)+.1*i)
			for j in range(0,frame.descriptors.size(),5):
				if frame.descriptors[j]==18: changes+=1
		test.check(changes>0,"Random effect under held DMX")
	data[1]=0
	data[3]=0
	data[14]=0
	send({0:data},199.0)
	for record in targets.values():
		test.check(record.beam_instances[0].mesh!=null,"Moving pair returns to an open shaft")
		var anchor = record.emitter_anchors[0]
		var optics = anchor.get_meta(&"peraviz_optical_projection_state")
		test.check(not anchor.has_meta("peraviz_gobo_texture") and optics.pattern_texture == null and optics.masks == null,"Open wheels release both masks")
	data[14]=64
	runtime._sectioned_visual_frame_applier.set_render_diagnostic_mode("no-beams")
	app._fixture_light_apply_service.set_render_diagnostic_mode("no-beams")
	send({0:data},200.0)
	runtime._sectioned_visual_frame_applier.set_render_diagnostic_mode("full")
	app._fixture_light_apply_service.set_render_diagnostic_mode("full")
	check_opening(.5)
	adapter.refresh_renderer()
	check_opening(.5)
	for record in targets.values():
		var light = record.emitter_anchors[0]
		var state = light.get_meta(&"peraviz_optical_projection_state")
		var angle: float = state.half_angle_deg
		var radius: float = state.lens_radius
		data[14]=128
		send({0:data},201.0)
		test.check(state.half_angle_deg==angle and state.lens_radius==radius,"Blackout leaves geometry unchanged")
		break
	check_opening(0)
	var fallback := SpotLight3D.new()
	var projection = preload("res://scripts/runtime/optical_projection_state.gd").resolve(fallback)
	projection.configure({"beam_angle":30.0},null)
	projection.apply_iris(fallback,.5)
	test.check_close(tan(deg_to_rad(fallback.spot_angle)),.5*tan(deg_to_rad(15)),.0001,"Native Spot approximation")
	var mask := fallback.light_cull_mask
	projection.apply_iris(fallback,0.0)
	test.check(fallback.light_cull_mask==0,"Native blackout")
	projection.apply_iris(fallback,1.0)
	test.check(fallback.light_cull_mask==mask,"Restore native culling")
	fallback.free()
	await close_scene()
	await load_lab("1.497","span")
	var primary := packet()
	primary[496]=255
	primary[507]=255
	primary[510]=64
	var master := packet()
	send({0:primary,1:master},0.0)
	check_opening(.5)
	master[0]=255
	send({1:master},.5)
	check_opening(16384.0/65535.0)
	await close_scene()
	for variant in ["invalid","none"]:
		await load_lab("1.1",variant)
		data[14]=64
		var frame := send({0:data},0.0)
		if variant=="invalid": check_opening(1)
		else:
			for j in range(0,frame.descriptors.size(),5):
				test.check(frame.descriptors[j]!=18,"No Iris function has no rows")
		await close_scene()
	test.finish(self)

func check_opening(expected: float) -> void:
	for record in app._native_target_registry._beam_output_records_by_id.values():
		var light = record.emitter_anchors[0]
		var beam = app._get_beam_resource_for_light(light)
		var surface = light.get_meta(&"peraviz_custom_footprint").material_override
		var opening = beam.get_instance_shader_parameter(&"iris_opening")
		test.check(opening!=null,"Shaft iris present")
		if opening!=null: test.check_close(opening,expected,.0001,"Shaft")
		var receiver = surface.get_shader_parameter(&"iris_opening")
		test.check(receiver!=null,"Receiver iris present")
		if receiver!=null: test.check_close(receiver,expected,.0001,"Receiver")
		test.check((light.light_cull_mask==0)==(expected==0),"Native blackout")
