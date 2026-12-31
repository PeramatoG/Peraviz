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

func run() -> void:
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
	quit(0 if passed else 1)
