extends SceneTree

var test = preload("res://tests/gdscript/headless_test_case.gd").new()
var app: Node
var peer := PacketPeerUDP.new()
var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])

func _initialize() -> void:
	run.call_deferred()

const TEMPS := {
	"K2700":2700, "K3090":3090, "K3200":3200, "K5600":5600, "K6500":6500, "K8000":8000,
	"Missing":6000, "Invalid":6000, "Unresolved":6000, "Unusable":6000,
	"Hot":2700, "Cold":8000, "Ambient":2700, "Lens":8000, "Cell":3090, "Black":2700
}
const XY := {
	2700:Vector2(.459,.410), 3090:Vector2(.430,.402), 3200:Vector2(.423,.399),
	5600:Vector2(.331,.341), 6000:Vector2(.322,.332), 6500:Vector2(.3135,.324), 8000:Vector2(.295,.305)
}

# Invert the renderer encoding and compare CIE xy before exposure or tone mapping.
func xy(v: PackedFloat32Array) -> Vector2:
	var c := Color(v[1],v[2],v[3]).srgb_to_linear()
	var x := .4124564*c.r + .3575761*c.g + .1804375*c.b
	var y := .2126729*c.r + .7151522*c.g + .072175*c.b
	var z := .0193339*c.r + .119192*c.g + .9503041*c.b
	return Vector2(x,y) / maxf(x+y+z, .000001)

func inspect(stage: String, level: int = -1) -> void:
	var adapter: RefCounted = app._fixture_light_apply_service._dense_adapter
	var cells := 0
	test.check(adapter._binding_records.size() == 31, stage + " all physical Beams")
	for i in adapter._binding_records.size():
		var rec: Dictionary = adapter._binding_records[i]
		var key: String = rec.geometry_key.get_file()
		var v: PackedFloat32Array = adapter._native.physical_values(i)
		var output = adapter._outputs[i]
		var label := stage + " " + key + " " + str(v)
		var profile: Dictionary = rec.beam_optical_profile
		if key == "Cell": cells += 1
		if stage == "setup" and key in TEMPS:
			var light: SpotLight3D = output.lights[0].light
			test.check(light.light_color.is_equal_approx(Color(v[1],v[2],v[3])), label + " initial anchor")
			var material: BaseMaterial3D = rec.lens_material_targets[0].material
			test.check(material.emission.is_equal_approx(Color(v[1],v[2],v[3])), label + " initial lens")
		if key in TEMPS:
			test.check(xy(v).distance_to(XY[TEMPS[key]]) < .004 and v[10] == 1, label + " white point")
			var provenance: String = {"Missing":"gdtf-default","Invalid":"invalid-fallback","Unresolved":"gdtf-default","Unusable":"gdtf-default"}.get(key,"explicit")
			test.check(profile.temperature_source == provenance, label + " provenance")
			if level >= 0:
				test.check(is_equal_approx(v[0],level/255.0), label + " dimmer")
				if key not in ["Lens","Ambient","Black"]:
					test.check(is_equal_approx(v[4],200.0*level/255.0), label + " independent energy")
		if key == "Measured": test.check(profile.source_method == "spectrum" and v[2] == 1 and v[1] < .1, label)
		if key == "Cie": test.check(profile.source_method == "cie" and v[1] == 1 and v[2] < .02, label)
		if key in ["Ambient","Lens","Black"]: test.check(v[11] == 0, label + " non-projecting")
		if key == "RGBW" and stage == "mode": test.check(xy(v).distance_to(XY[2700]) < .004, label)
		if stage == "setup" and key in ["RGBW","Whites","NoDimmer","Extra"]: test.check(v[10] == 0, label)
		if key == "Hybrid" and stage == "mix":
			test.check(xy(v).distance_to(XY[3200]) < .004 and v[10] == 1, label + " absolute linked CTO")
		if stage == "live":
			if key == "Hybrid": test.check(v[1] == 1 and v[2] < .05 and v[3] < .05 and v[10] > 0 and v[11] == 1, label + " red CMY")
			if key == "Opaque": test.check(v[10] == 0 and v[11] == 0, label + " genuine zero transmission")
			if key in ["RGBW","Whites"]: test.check(xy(v).distance_to(XY[2700]) < .004, label)
			if key == "NoDimmer": test.check(v[1] == 1 and v[2] == 0 and v[3] == 0 and v[11] == 1, label)
			if key == "Extra": test.check(v[1] < .1 and v[2] == 1, label)
			if key == "Tinted": test.check(xy(v).y > XY[3200].y and absf(v[10]-.96) < .001, label)
			if key == "TintFilter": test.check(absf(v[10]-.5) < .001 and xy(v).distance_to(XY[3200]) < .004, label)
			if key == "Filtered": test.check(absf(v[10]-.5) < .001 and xy(v).distance_to(XY[3200]) < .004, label)
			var corrected := {"Down":3200,"Up":5600,"Correct":3090}
			if key in corrected: test.check(xy(v).distance_to(XY[corrected[key]]) < .004, label)
		if stage == "half" and key == "Filtered":
			test.check(xy(v).distance_to(XY[3200]) < .004 and v[10] == 1, label + " open CMY")
		if stage == "mix":
			if key == "RGBW": test.check(v[1] == 1 and v[2] == 0 and v[3] == 1, label)
			if key == "Whites": test.check(xy(v).distance_to(XY[8000]) < .004, label)
			if key == "Extra": test.check(v[1] == 1 and v[2] < .02, label)
			if key == "Filtered": test.check(v[1] == 1 and v[2] == 0 and v[3] == 0, label)
			if key == "NoDimmer": test.check(v[10] == 0 and v[11] == 0, label)
		if stage == "replacement" and key in TEMPS and v[11] > 0:
			var spot: SpotLight3D = output.lights[0].light
			test.check(spot.light_color.is_equal_approx(Color(v[1],v[2],v[3])), label + " native light")
		if stage not in ["live","mix","recovery"]: continue
		var handle = output.lights[0]
		var lens: PackedFloat32Array = adapter._native.material_values(output.materials[0].rid)
		if key == "Black":
			test.check(lens[3] == 0, label + " zero flux")
			continue
		if v[10] == 0: continue
		test.check(lens.slice(0,3) == v.slice(1,4) and lens[3] > 0, label + " lens " + str(lens))
		if not handle.projected: continue
		var shaft: Variant = handle.beam.get_instance_shader_parameter("beam_dynamic_state")
		if adapter._groups[i] != null and adapter._groups[i].material != null:
			shaft = adapter._groups[i].material.get_shader_parameter("control_group_dynamic_state")
		if not shaft is Color:
			test.check(false, label + " missing shaft state")
			continue
		test.check(Vector3(shaft.r,shaft.g,shaft.b).is_equal_approx(Vector3(v[1],v[2],v[3])), label + " shaft")
		var volume: MeshInstance3D = handle.light.get_meta("peraviz_custom_footprint")
		var surface: PackedFloat32Array = adapter._native.footprint_values(volume.material_override.get_rid())
		test.check(surface.slice(0,3) == v.slice(1,4), label + " surface")
	test.check(cells == 2, stage + " GeometryReference instances")

func publish(level: int) -> void:
	for i in 28: packet[18+i*8] = level
	test.check(peer.put_packet(packet) == OK, "Publish ArtDMX")
	await create_timer(0.08).timeout
	for i in 15: await process_frame

func run() -> void:
	var path := ProjectSettings.globalize_path("user://physical_sources.mvr")
	test.check(OS.execute("python3", [ProjectSettings.globalize_path("res://tests/integration/generate_physical_sources.py"),path]) == 0, "Generate sources")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	app._visual_settings.merge({"beam_render_mode":0, "beam_presentation":1, "footprint_backend":"custom"}, true)
	app._update_beam_renderer_mode(true)
	var result: Dictionary = await app._load_mvr_scene(path, "mvr", false)
	test.check(result.ok, "Import sources")
	inspect("setup")
	var controller: RefCounted = app._dmx_controller
	test.check(controller.start_dmx(), "Start Art-Net")
	for i in 4: await process_frame
	peer.connect_to_host("127.0.0.1",6454)
	packet.resize(530)
	for i in [14,15]: packet[18+i*8+4] = 255
	for i in [16,17,18,19,20,22,24,25]: packet[18+i*8+1] = 255
	for i in [26,27]:
		packet[18+i*8+2] = 255
		packet[18+i*8+3] = 255
	await publish(255)
	inspect("live",255)
	packet[18+26*8+2] = 0
	packet[18+26*8+3] = 0
	packet[18+26*8+4] = 255
	packet[18+14*8+4] = 0
	packet[18+14*8+1] = 255
	packet[18+14*8+3] = 255
	packet[18+15*8+4] = 0
	packet[18+15*8+5] = 255
	packet[18+16*8+1] = 0
	packet[18+16*8+2] = 255
	packet[18+16*8+3] = 255
	packet[18+20*8+1] = 0
	packet[18+20*8+2] = 255
	packet[18+22*8+1] = 0
	await publish(64)
	inspect("mix",64)
	packet[18+16*8+2] = 0
	packet[18+16*8+3] = 0
	await publish(128)
	inspect("half",128)
	var runtime: Object = controller._dmx_fixture_runtime._native_visual_runtime
	var cooked: int = runtime.get_stats().color_targets_cooked
	await publish(0)
	inspect("blackout",0)
	await publish(255)
	inspect("recovery",255)
	test.check(runtime.get_stats().color_targets_cooked == cooked, "Dimmer changes leave all color programs clean")
	app._fixture_light_apply_service._dense_adapter._native.invalidate_renderer()
	for i in 10: await process_frame
	inspect("held",255)
	app._apply_visual_settings({"beam_render_mode":1,"footprint_backend":"native","enable_realtime_spotlights":true})
	for i in 12: await process_frame
	inspect("replacement",255)
	var editor: RefCounted = app.app_shell.document
	var ids := PackedStringArray(["00000000-0000-0000-0000-000000000002"])
	test.check(editor.apply_activation(ids,false) and editor.apply_activation(ids,true), "Reactivate warm source")
	await publish(255)
	inspect("active",255)
	test.check(await editor.apply_mode("00000000-0000-0000-0000-000000000010","Fixed"), "Change RGBW to fixed source")
	for i in 10: await process_frame
	inspect("mode",255)
	controller.stop_dmx()
	peer.close()
	var archive := path + ".pvz"
	var saved: Dictionary = app._project_archive.save_project(archive,path,"test",app._visual_settings,app._collect_dmx_project_settings(),{})
	test.check(saved.ok, "Save physical project")
	var opened: Dictionary = app._project_archive.open_project(archive)
	result = await app._load_mvr_scene(str(opened.scene_path), "pvz", false, opened)
	test.check(result.ok, "Reactivate project")
	inspect("project")
	app._clear_scene()
	app.free()
	test.finish(self)
