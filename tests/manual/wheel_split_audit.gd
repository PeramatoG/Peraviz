extends SceneTree
## Run under Forward+ with a display. Use the actual shaft and receiver shaders
## against a black neutral wall. Ratios replace a 50/50 red-blue aggregate.

func _initialize() -> void:
	run.call_deferred()

func report(label: String) -> void:
	print(label, " draws ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		" primitives ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		" texture bytes ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED))

func capture(label: String) -> bool:
	for i in 4: await RenderingServer.frame_post_draw
	report(label)
	var image := root.get_texture().get_image()
	var size := image.get_size()
	var a := image.get_pixel(int(size.x*.45),size.y/2)
	var b := image.get_pixel(int(size.x*.55),size.y/2)
	var path := "user://wheel_" + label + ".png"
	image.save_png(path)
	print(ProjectSettings.globalize_path(path)," ",a," ",b)
	return a.r > .08 and b.b > .08 and a.b < .04 and b.r < .04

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
	shaft.shader = load(VolumetricBeamRenderer.BEAM_SHADER_PATH)
	var binding := preload("res://scripts/runtime/spatial_wheel_bindings.gd").Target.new()
	binding.shaft = shaft
	column.material_override = shaft
	root.add_child(column)
	column.set_instance_shader_parameter("beam_dynamic_state", Color(1,0,1,20))
	column.set_instance_shader_parameter("cone_height", 10.0)
	column.set_instance_shader_parameter("topology_near_radius", 2.0)
	column.set_instance_shader_parameter("topology_far_radius", 2.0)
	column.set_instance_shader_parameter("gobo_projection_radius", 2.0)
	column.set_instance_shader_parameter("profile_parameters", Vector4(2,1,0,0))
	var surface := ShaderMaterial.new()
	surface.shader = load("res://scripts/shaders/custom_footprint.gdshader")
	surface.set_shader_parameter("world_to_projector",Transform3D.IDENTITY)
	surface.set_shader_parameter("emission", Color(1,0,1))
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
	binding.surface = surface
	binding.publish(0, Vector4(2,0,0,.5), Vector4(0,0,2,0))
	var passed := await capture("shaft")
	# Look through the split. Off-axis pixels still see both sides until
	# an opaque receiver cuts the ray before the second filter region.
	shaft.set_shader_parameter("wheel_b0",Vector4(0,0,2,PI*.5))
	for z in [-4.0, 1.0]:
		wall.position.z = z
		for i in 4: await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		for x in [.45,.55]:
			var sample_color := frame.get_pixel(int(frame.get_width()*x),frame.get_height()/2)
			print("Through split ",z," ",sample_color)
			passed = passed and sample_color.r > .08 and (sample_color.b > .08 if z < 0 else sample_color.b < .04)
	binding.publish(0,Vector4.ZERO,Vector4.ZERO)
	passed = passed and shaft.shader.resource_path == VolumetricBeamRenderer.BEAM_SHADER_PATH
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,2,0))
	wall.position.z = -4
	column.visible = false
	volume.visible = true
	surface.set_shader_parameter("wheel_a0",Vector4.ZERO)
	for i in 4: await RenderingServer.frame_post_draw
	report("surface seated")
	surface.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
	passed = await capture("surface") and passed
	# Inspect the same horizontal pixel pair after the edge moves past both.
	surface.set_shader_parameter("wheel_a0",Vector4(6.66667,0,0,.85))
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,1.17647,0))
	for i in 4: await RenderingServer.frame_post_draw
	var moved := root.get_texture().get_image()
	var size := moved.get_size()
	var left := moved.get_pixel(int(size.x*.45),size.y/2)
	passed = passed and left.b > .1 and left.r < .04
	surface.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,2,PI*.5))
	for i in 4: await RenderingServer.frame_post_draw
	var rotated := root.get_texture().get_image()
	var top := rotated.get_pixel(size.x/2,int(size.y*.45))
	var bottom := rotated.get_pixel(size.x/2,int(size.y*.55))
	print("Moved ",left," vertical ",top," ",bottom)
	passed = passed and top.b > .1 and bottom.r > .1 and top.r < .04 and bottom.b < .04
	surface.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,2,0))
	# Cross red/blue with yellow/cyan. Only red through yellow and blue through cyan survive.
	surface.set_shader_parameter("wheel_a1",Vector4(2,1,0,.5))
	surface.set_shader_parameter("wheel_b1",Vector4(0,1,2,PI*.5))
	surface.set_shader_parameter("emission", Color(.25,0,.25))
	for i in 4: await RenderingServer.frame_post_draw
	var dual := root.get_texture().get_image()
	var tl := dual.get_pixel(int(size.x*.46),int(size.y*.46))
	var tr := dual.get_pixel(int(size.x*.54),int(size.y*.46))
	var bl := dual.get_pixel(int(size.x*.46),int(size.y*.54))
	var br := dual.get_pixel(int(size.x*.54),int(size.y*.54))
	print("Crossed ",tl," ",tr," ",bl," ",br)
	passed = passed and tr.b>.1 and bl.r>.1 and tl.v<.04 and br.v<.04
	dual.save_png("user://wheel_crossed.png")
	quit(0 if passed else 1)
