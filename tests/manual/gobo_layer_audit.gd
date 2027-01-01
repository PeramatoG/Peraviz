extends SceneTree
# Fixed camera and neutral receiver, using the shipping Forward+ shaders.
func _initialize() -> void: run.call_deferred()

func half_plane(horizontal: bool) -> ImageTexture:
	var image := Image.create(64,64,false,Image.FORMAT_RGBA8)
	image.fill(Color.BLACK if horizontal else Color.TRANSPARENT)
	image.fill_rect(Rect2i(0,0,64 if horizontal else 32,32 if horizontal else 64),Color.WHITE)
	return ImageTexture.create_from_image(image)

func capture(label: String) -> Image:
	for i in 4: await RenderingServer.frame_post_draw
	report(label)
	var image := root.get_texture().get_image()
	image.save_png("user://gobo_" + label + ".png")
	return image

func pixels(image: Image) -> Vector4:
	var w := image.get_width()
	var h := image.get_height()
	var v := Vector4.ZERO
	for i in 4:
		v[i] = image.get_pixel(int(w*(.46 if i%2==0 else .54)),int(h*(.46 if i<2 else .54))).v
	print("quadrants ",v)
	return v

func report(label: String) -> void:
	print(label, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" primitives ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		" texture bytes ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))

# Import the synthetic GDTF with real DMX, then isolate the resulting optical
# resources in the fixed camera rig. No hand-authored wheel pose is used.
var imported_opening := 1.0

func imported_passage(iris := false) -> RefCounted:
	var path := ProjectSettings.globalize_path("user://motion_audit.mvr")
	if OS.execute("python3",[ProjectSettings.globalize_path("res://tests/integration/%s" % ("generate_iris.py" if iris else "generate_gobo_motion.py")),path])!=0: return null
	var app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	app._dmx_controller.set_universe_offset(-1,false)
	app._apply_visual_settings({"beam_presentation":1,"footprint_backend":"custom"})
	var loaded: Dictionary = await app._load_mvr_scene(path,"mvr",false)
	if not loaded.ok: return null
	var runtime = app._dmx_controller._dmx_fixture_runtime
	var data := PackedByteArray([255,128,0,0,0,0,0,0,128,128,0,255,0,0])
	data.resize(512)
	if iris: data[14]=152
	for now in [0.0,1.0/3.0]:
		runtime._native_visual_runtime.set_runtime_now_seconds_for_testing(now)
		if now==0: runtime._native_visual_runtime.submit_universe_frame(0,data)
		var frame: Dictionary = runtime._native_visual_runtime.consume_latest_visual_frame()
		runtime._sectioned_visual_frame_applier.apply_snapshot(frame,app,app._fixture_light_apply_service,.016,runtime,runtime._native_fixture_uuids_by_id,runtime._fixture_nodes)
	if iris:
		var record = app._native_target_registry._beam_output_records_by_id.values()[0]
		imported_opening = record.beam_instances[0].get_instance_shader_parameter(&"iris_opening")
	var pairs: Dictionary = app._native_target_registry._gobo_resources._pairs
	var result: RefCounted = pairs.values()[0] if pairs.size()==2 else null
	app.queue_free()
	await process_frame
	await process_frame
	if result != null: result.release()
	return result

# Require a dark carrier centre and transmitted power on both sides.
func carrier(image: Image) -> bool:
	var w := image.get_width()
	var h := image.get_height()
	var center := image.get_pixel(w/2,h/2).v
	var left := 0.0
	var right := 0.0
	for y in range(int(.25*h),int(.75*h),3):
		for x in range(int(.35*w),int(.65*w),3):
			var value := image.get_pixel(x,y).v
			if x<w/2: left=maxf(left,value)
			else: right=maxf(right,value)
	print("carrier centre / left / right ",center," ",left," ",right)
	return center<.02 and left>.04 and right>.04

func run() -> void:
	var transport = await imported_passage()
	if transport==null:
		quit(1)
		return
	var rig_nodes := setup_optics()
	var camera: Camera3D = rig_nodes[0]
	var wall: MeshInstance3D = rig_nodes[1]
	var column: MeshInstance3D = rig_nodes[2]
	var volume: MeshInstance3D = rig_nodes[3]
	var shaft: ShaderMaterial = column.material_override
	var surface: ShaderMaterial = volume.material_override
	for i in 4: await RenderingServer.frame_post_draw
	report("shaft seated")
	var a := half_plane(false)
	var b := half_plane(true)
	var pair := preload("res://scripts/runtime/optical_mask_pair.gd").new(
		{"phase_at_local_reference":0,"angular_velocity_dps":180,"local_reference_usec":0},
		{"phase_at_local_reference":0,"angular_velocity_dps":-90,"local_reference_usec":0},a,b)
	pair.bind(shaft)
	pair.bind(surface)
	var side := pixels(await capture("side"))
	var passed := side.x>.04 and side.y<.02 and side.z>.04 and side.w<.02
	column.mesh = preload("res://scripts/beam_renderers/volumetric_gobo_prism_shape_provider.gd").mask_envelope()
	column.rotation.x = PI * .5
	column.scale.y = 10.0
	column.set_instance_shader_parameter("use_normalized_gobo_topology",true)
	var axial := pixels(await capture("axis"))
	wall.position.z = 6.0
	var blocked := pixels(await capture("blocked"))
	passed = passed and blocked == Vector4.ZERO
	wall.position.z = -4.0
	camera.position.z = 0.0
	var inside := pixels(await capture("inside"))
	passed = passed and axial.x>.04 and axial.w<.02 and inside.x>.04 and inside.w<.02
	camera.position.z = 8.0
	wall.position.z = -4.0
	column.visible = false
	volume.visible = true
	var front := pixels(await capture("surface"))
	passed = passed and front.x>.1 and front.y<.02 and front.z<.02 and front.w<.02
	wall.rotation.x = .42
	var inclined := pixels(await capture("inclined"))
	passed = passed and inclined.x>.08 and inclined.y<.02 and inclined.z<.02
	wall.rotation.x = 0.0
	pair.sample(2000000)
	var moved := pixels(await capture("moved"))
	passed = passed and moved.z>.1 and moved.x<.02 and moved.y<.02 and moved.w<.02
	pair.sample(0)
	# Coincident top-half masks should retain both halves of a color split.
	pair.release()
	pair = preload("res://scripts/runtime/optical_mask_pair.gd").new({},{},b,b)
	pair.bind(surface)
	surface.set_shader_parameter("emission", Color(.5,0,.5))
	surface.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,2,0))
	var mixed := await capture("split")
	var size := mixed.get_size()
	var left := mixed.get_pixel(int(size.x*.46),int(size.y*.46))
	var right := mixed.get_pixel(int(size.x*.54),int(size.y*.46))
	print("split ",left," ",right)
	passed = passed and left.r>.1 and right.b>.1 and left.b<.02 and right.r<.02 and pixels(mixed).w<.02
	pair.release()
	transport.bind(surface)
	transport.bind(shaft)
	surface.set_shader_parameter("wheel_a0",Vector4(1,1,1,0))
	surface.set_shader_parameter("emission", Color.WHITE)
	var crossing := await capture("crossing")
	passed = carrier(crossing) and passed
	wall.rotation.x=.42
	passed = carrier(await capture("crossing_inclined")) and passed
	wall.rotation.x=0
	# Rotate the entire projection rig so the receiver is a horizontal floor.
	var rig := Node3D.new()
	root.add_child(rig)
	for node in [wall,camera,column,volume]: node.reparent(rig)
	rig.rotation.x=-PI*.5
	surface.set_shader_parameter("world_to_projector",rig.transform.affine_inverse())
	passed = carrier(await capture("crossing_floor")) and passed
	rig.rotation.x=0
	volume.visible=false
	column.visible=true
	passed = carrier(await capture("crossing_axis")) and passed
	wall.position.z=6
	passed = pixels(await capture("crossing_blocked"))==Vector4.ZERO and passed
	wall.position.z=-4
	camera.position.z=0
	passed = carrier(await capture("crossing_inside")) and passed
	camera.position.z=8
	column.rotation.x=0
	var lateral := pixels(await capture("crossing_side"))
	passed = lateral.length()>.02 and passed
	quit(0 if passed else 1)

func setup_optics() -> Array:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z = 8.0
	var wall := MeshInstance3D.new()
	var plane := QuadMesh.new()
	plane.size = Vector2(30,30)
	wall.mesh = plane
	var black := StandardMaterial3D.new()
	black.albedo_color = Color.BLACK
	wall.material_override = black
	root.add_child(wall)
	wall.position.z = -4
	var column := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.height = 10.0
	cylinder.top_radius = 2.0
	cylinder.bottom_radius = 2.0
	cylinder.flip_faces = true
	column.mesh = cylinder
	var shaft := ShaderMaterial.new()
	shaft.shader = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd").mask_depth_shader()
	column.material_override = shaft
	root.add_child(column)
	column.set_instance_shader_parameter("beam_dynamic_state", Color(1,1,1,20))
	column.set_instance_shader_parameter("cone_height", 10.0)
	column.set_instance_shader_parameter("topology_near_radius", 2.0)
	column.set_instance_shader_parameter("gobo_projection_radius", 2.0)
	column.set_instance_shader_parameter("topology_far_radius", 2.0)
	column.set_instance_shader_parameter("profile_parameters", Vector4(2,1,0,0))
	var surface := ShaderMaterial.new()
	surface.shader = load("res://scripts/shaders/custom_footprint.gdshader")
	surface.set_shader_parameter("world_to_projector",Transform3D.IDENTITY)
	surface.set_shader_parameter("emission", Color(1,1,1))
	surface.set_shader_parameter("emission_energy", 8.0)
	surface.set_shader_parameter("aperture_tangent",.6)
	var volume := MeshInstance3D.new()
	volume.mesh = preload("res://scripts/beam_renderers/custom_footprint_volume.gd").volume_mesh()
	volume.material_override = surface
	volume.scale = Vector3(6,6,10)
	volume.visible = false
	root.add_child(volume)
	return [camera,wall,column,volume]
