extends SceneTree
## Graphical Forward+ check. The opaque wall cuts a 2 m radius column 1.5 m
## ahead of its axis, well beyond the soft contact band from the entry shell.

func _initialize() -> void:
	run.call_deferred()

func center_green() -> float:
	for frame in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	return image.get_pixelv(image.get_size() / 2).g

func run() -> void:
	var camera := Camera3D.new()
	root.add_child(camera)
	camera.position.z = 8.0
	var column := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.height = 10.0
	cylinder.top_radius = 2.0
	cylinder.bottom_radius = 2.0
	cylinder.flip_faces = true
	column.mesh = cylinder
	var material := ShaderMaterial.new()
	material.shader = VolumetricBeamRenderer.soft_intersection_shader()
	material.set_shader_parameter("wash_intersection_width", 0.1)
	column.material_override = material
	root.add_child(column)
	column.set_instance_shader_parameter("beam_dynamic_state", Color(0,1,0,20))
	column.set_instance_shader_parameter("cone_height", 10.0)
	column.set_instance_shader_parameter("topology_near_radius", 2.0)
	column.set_instance_shader_parameter("gobo_projection_radius", 2.0)
	column.set_instance_shader_parameter("profile_parameters", Vector4(2,5,0,0))
	var wall := MeshInstance3D.new()
	wall.mesh = QuadMesh.new()
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	wall.material_override = black
	root.add_child(wall)
	var passed := true
	for projection in [Camera3D.PROJECTION_PERSPECTIVE, Camera3D.PROJECTION_ORTHOGONAL]:
		camera.projection = projection
		wall.position.z = -3.0
		var clear := await center_green()
		wall.position.z = 1.5
		var clipped := await center_green()
		print("projection=", projection, " clear=", clear, " clipped=", clipped)
		passed = passed and clear > 0.1 and clipped < clear * 0.5
	quit(0 if passed else 1)
