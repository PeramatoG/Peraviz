extends "res://tests/manual/gobo_layer_audit.gd"

var passed := true
var column: MeshInstance3D
var surface: ShaderMaterial

func capture(label: String) -> Image:
	for i in 3: await RenderingServer.frame_post_draw
	report(label)
	var image := root.get_texture().get_image()
	image.save_png("user://iris_"+label+".png")
	return image

func aperture(value: float) -> void:
	column.set_instance_shader_parameter("iris_opening",value)
	surface.set_shader_parameter("iris_opening",value)

func measure(image: Image) -> Vector2:
	var width := 0
	var area := 0
	for y in image.get_height():
		for x in image.get_width():
			if image.get_pixel(x,y).v>.035:
				if y==image.get_height()/2: width+=1
				area+=1
	print("width / area ",width," ",area)
	return Vector2(width,area)

func verify(ok: bool,label: String) -> void:
	if not ok:
		print("FAIL ",label)
		passed=false

func run() -> void:
	var transport = await imported_passage(true)
	if transport==null:
		quit(1)
		return
	verify(absf(imported_opening-.75)<.001,"2 Hz pulse at 1/3 s")
	var nodes := setup_optics()
	var camera: Camera3D = nodes[0]
	var wall: MeshInstance3D = nodes[1]
	column = nodes[2]
	var volume: MeshInstance3D = nodes[3]
	var shaft: ShaderMaterial = column.material_override
	surface = volume.material_override
	column.visible=false
	volume.visible=true
	surface.set_shader_parameter("profile_parameters",Vector4(2,0,0,0))
	surface.set_shader_parameter("profile_feather_start",.999)
	surface.set_shader_parameter("edge_softness",0.0)
	var reference := await capture("baseline")
	var size := measure(reference)
	var center := reference.get_size()/2
	for value in [1.0,.5,.25,0.0]:
		aperture(value)
		var image := await capture("wall_%d" % int(value*100))
		var stats := measure(image)
		verify(absf(stats.x/size.x-value)<.03 and absf(stats.y/size.y-value*value)<.03,"diameter and area")
		if value>0:
			verify(absf(reference.get_pixelv(center).v-image.get_pixelv(center).v)<.01,"unchanged interior")
		else: verify(stats==Vector2.ZERO,"closed")
		if value==1: verify(reference.get_data()==image.get_data(),"open identity")
	aperture(.5)
	surface.set_shader_parameter("aperture_tangent",.3)
	verify(absf(measure(await capture("zoom")).x/size.x-.25)<.03,"independent Zoom")
	surface.set_shader_parameter("aperture_tangent",.6)
	var art := half_plane(false).get_image()
	art.fill_rect(Rect2i(23,0,4,64),Color.BLACK)
	surface.set_shader_parameter("has_artwork",true)
	surface.set_shader_parameter("pattern_texture",ImageTexture.create_from_image(art))
	aperture(1)
	var before := await capture("art")
	aperture(.5)
	var partial := await capture("art_half")
	var err := 0.0
	for x in range(int(center.x-size.x*.20),center.x):
		err=maxf(err,absf(before.get_pixel(x,center.y).v-partial.get_pixel(x,center.y).v))
	verify(err<.01 and measure(partial).y<measure(before).y*.4,"stationary asymmetric detail")
	aperture(1)
	verify((await capture("restored")).get_data()==before.get_data(),"reopen")
	surface.set_shader_parameter("has_artwork",false)
	surface.set_shader_parameter("wheel_a0",Vector4(2,0,0,.5))
	surface.set_shader_parameter("wheel_b0",Vector4(0,0,2,0))
	aperture(.5)
	var split := await capture("split")
	verify(split.get_pixelv(center-Vector2i(6,0)).r>.1 and split.get_pixelv(center+Vector2i(6,0)).b>.1,"split")
	var pair := preload("res://scripts/runtime/optical_mask_pair.gd").new(
		{"phase_at_local_reference":0,"angular_velocity_dps":180,"local_reference_usec":0},
		{"phase_at_local_reference":0,"angular_velocity_dps":-90,"local_reference_usec":0},
		half_plane(false),half_plane(true))
	pair.bind(surface)
	pair.bind(shaft)
	var first := await capture("pair_start")
	pair.sample(2000000)
	var moved := await capture("pair_rotated")
	verify(measure(first).y>100 and measure(moved).y>100 and first.get_data()!=moved.get_data(),"moving pair")
	verify(first.get_pixelv(center+Vector2i(-8,-8)).r>.1 and moved.get_pixelv(center+Vector2i(-8,8)).r>.1,"split inside pair")
	verify(first.get_pixelv(center+Vector2i(-25,-8)).v<.02,"exterior blocked")
	column.visible=true
	volume.visible=false
	verify(measure(await capture("pair_side")).y>0,"paired shaft")
	aperture(0)
	verify(measure(await capture("pair_side_closed"))==Vector2.ZERO,"paired blackout")
	pair.release()
	aperture(.5)
	surface.set_shader_parameter("wheel_a0",Vector4(1,1,1,0))
	volume.visible=false
	column.visible=true
	var side := measure(await capture("side_half"))
	aperture(1)
	var full := measure(await capture("side"))
	verify(side.x>0 and absf(side.x/full.x-.5)<.1,"side chord")
	column.mesh = preload("res://scripts/beam_renderers/volumetric_gobo_prism_shape_provider.gd").mask_envelope()
	column.rotation.x = PI * .5
	column.scale.y = 10.0
	column.set_instance_shader_parameter("use_normalized_gobo_topology",true)
	aperture(0)
	verify(measure(await capture("shaft_closed"))==Vector2.ZERO,"shaft blackout")
	aperture(imported_opening)
	transport.bind(surface)
	transport.bind(shaft)
	verify(carrier(await capture("axis")),"axis passage")
	camera.position.z=0
	verify(carrier(await capture("inside")),"inside")
	camera.position.z=8
	wall.position.z=6
	verify(measure(await capture("blocked"))==Vector2.ZERO,"occlusion")
	wall.position.z=-4
	column.visible=false
	volume.visible=true
	verify(carrier(await capture("crossing")),"wall passage")
	wall.rotation.x=.42
	verify(carrier(await capture("inclined")),"inclined")
	wall.rotation.x=0
	var rig := Node3D.new()
	root.add_child(rig)
	for node in nodes: node.reparent(rig)
	rig.rotation.x=-PI*.5
	surface.set_shader_parameter("world_to_projector",rig.transform.affine_inverse())
	verify(carrier(await capture("floor")),"floor")
	quit(0 if passed else 1)
