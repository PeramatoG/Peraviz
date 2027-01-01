extends SceneTree
# Use identical instance counts, transforms, shaders and update streams on both revisions.
func _initialize() -> void: run.call_deferred()

func run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z=12
	var registry = preload("res://scripts/runtime/native_renderer_target_registry.gd").new()
	var supported: bool = registry.has_method("apply_iris")
	var mesh := preload("res://scripts/beam_renderers/volumetric_gobo_prism_shape_provider.gd").mask_envelope()
	var shader := preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd").mask_depth_shader()
	var image := Image.create(32,32,false,Image.FORMAT_RGBA8)
	image.fill(Color.BLACK)
	image.fill_rect(Rect2i(0,0,20,22),Color.WHITE)
	var texture := ImageTexture.create_from_image(image)
	var command := {"phase_at_local_reference":0,"angular_velocity_dps":90,"local_reference_usec":0}
	var second := command.duplicate()
	second.angular_velocity_dps=-60
	for scenario in 5:
		var count: int = [1000,100,100,100,50][scenario]
		var parent := Node3D.new()
		root.add_child(parent)
		var pairs := []
		var state := {"count":4,"fraction":0.0,"placement":90,"shake":0.0}
		for id in count:
			var beam := MeshInstance3D.new()
			var mat := ShaderMaterial.new()
			mat.shader=shader
			beam.mesh=mesh
			beam.material_override=mat
			var light := SpotLight3D.new()
			light.light_energy=0
			parent.add_child(light)
			light.add_child(beam)
			var cols := 40 if count==1000 else 10
			var pitch := 16.0/cols
			light.position=Vector3((id%cols-cols*.5)*pitch,(id/cols-count/cols*.5)*pitch,0)
			beam.set_instance_shader_parameter("beam_dynamic_state",Color(1,1,1,5))
			beam.set_instance_shader_parameter("cone_height",1)
			beam.set_instance_shader_parameter("use_normalized_gobo_topology",true)
			beam.set_instance_shader_parameter("topology_near_radius",pitch*.1)
			beam.set_instance_shader_parameter("topology_far_radius",pitch*.28)
			var receiver := MeshInstance3D.new()
			receiver.material_override=ShaderMaterial.new()
			receiver.material_override.shader=preload("res://scripts/shaders/custom_footprint.gdshader")
			light.add_child(receiver)
			light.set_meta(&"peraviz_custom_footprint",receiver)
			registry._beam_output_records_by_id[id]={"emitter_anchors":[light],"beam_instances":[beam]}
			if scenario==4:
				mat.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
				mat.set_shader_parameter("wheel_b0",Vector4(0,0,2,0))
				var pair = preload("res://scripts/runtime/optical_mask_pair.gd").new(command,second,texture,texture)
				pair.first_index=1
				pair.second_index=2
				pair.bind(mat)
				pair.bind(receiver.material_override)
				pairs.append(pair)
			if supported and scenario>0: registry.apply_iris(id,1.0 if scenario==1 else .5)
		for frame in 6: await RenderingServer.frame_post_draw
		var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
		var memory := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)
		var resources := Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)
		var start := Time.get_ticks_usec()
		var cpu := 0
		for frame in 60:
			var begin := Time.get_ticks_usec()
			if supported and scenario>=3:
				for id in count: registry.apply_iris(id,.5+.45*sin(frame*.2))
			for pair in pairs:
				pair.sample(frame*16667)
				state.fraction=frame/60.0
				pair.passage(1,state,texture,texture)
				state.fraction=1.0-frame/60.0
				pair.passage(2,state,texture,texture)
			cpu+=Time.get_ticks_usec()-begin
			await RenderingServer.frame_post_draw
		print("BENCH ",scenario," cpu_us ",cpu/60.0," frame_ms ",(Time.get_ticks_usec()-start)/60000.0," draws ",calls," resources_delta ",Performance.get_monitor(Performance.OBJECT_RESOURCE_COUNT)-resources," texture_delta ",RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)-memory)
		registry._beam_output_records_by_id.clear()
		parent.free()
	quit()
