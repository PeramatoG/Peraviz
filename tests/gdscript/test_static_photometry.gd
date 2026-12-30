extends SceneTree

const PROFILES := {
	"A": ["Wash", 12, 20], "B": ["Wash", 14, 23], "C": ["Wash", 25, 39],
	"D": ["Spot", 9, 15], "E": ["Spot", 32, 45],
	"Defaults": ["Wash", 25, 25], "Invalid": ["Wash", 25, 25],
	"Dark": ["None", 15, 20], "Ambient": ["Glow", 19, 31],
	"Fixed": ["Wash", 14, 23], "Moving": ["Spot", 18, 30],
}
const MIXED := "00000000-0000-0000-0000-000000000008"

var test = preload("res://tests/gdscript/headless_test_case.gd").new()
var app: Node
var peer := PacketPeerUDP.new()

func _initialize() -> void:
	run.call_deferred()

func inspect(stage: String, zoom: float = 18.0, dimmer: float = -1.0) -> void:
	var adapter: RefCounted = app._fixture_light_apply_service._dense_adapter
	var seen := {}
	for i in adapter._binding_records.size():
		var rec: Dictionary = adapter._binding_records[i]
		var key: String = rec.geometry_key.get_file()
		var label := stage + " " + key
		var expected: Array = PROFILES[key]
		var angle: float = zoom if key == "Moving" else expected[1]
		var field: float = expected[2]
		if key == "Moving":
			field = rad_to_deg(2 * atan(tan(deg_to_rad(15)) * tan(deg_to_rad(angle / 2)) / tan(deg_to_rad(9))))
		var profile: Dictionary = rec.beam_optical_profile
		var source: String = {"Defaults": "gdtf-default", "Invalid": "invalid-fallback"}.get(key, "explicit")
		test.check(profile.beam_angle_source == source and profile.field_angle_source == source, label + " provenance")
		test.check(profile.beam_type == expected[0] and profile.beam_angle == expected[1] and profile.field_angle == expected[2], label + " static profile")
		var physical: PackedFloat32Array = adapter._native.physical_values(i)
		test.check(is_equal_approx(physical[8], angle / 2) and is_equal_approx(physical[9], angle), label + " dense " + str(physical.slice(8,10)))
		if dimmer >= 0 and key == "A":
			test.check(is_equal_approx(physical[0], dimmer), label + " dimmer " + str(physical[0]))
		if key in ["D", "E"] and stage in ["first", "color"]:
			test.check(physical[1] > physical[2] if stage == "first" else physical[1] < physical[2], label + " RGB change")
		for handle in adapter._outputs[i].lights:
			seen[key] = true
			test.check(handle.projected == (key not in ["Dark", "Ambient"]), label + " projection eligibility")
			if not handle.projected: continue
			var projection: RefCounted = handle.projection
			test.check(is_equal_approx(handle.params.beam_angle, angle), label + " renderer angle " + str(handle.params.beam_angle))
			test.check(is_equal_approx(projection.source_full_angle_deg, angle), label + " projection angle")
			test.check(is_equal_approx(projection.resolved_field_angle_deg, field), label + " field " + str(projection.resolved_field_angle_deg))
			test.check(is_equal_approx(projection.lens_radius, 0.05 if key == "Defaults" else 0.0887), label + " radius")
	test.check(seen.size() == PROFILES.size(), stage + " physical outputs " + str(seen.keys()))

func publish(level: int, red: int, zoom: int) -> void:
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])
	packet.resize(530)
	for i in 8: packet[18+i*8] = level
	packet[43] = red
	packet[44] = 120
	packet[67] = zoom >> 8
	packet[68] = zoom & 255
	packet[69] = 255 # Enable Zoom through its ModeMaster.
	test.check(peer.put_packet(packet) == OK, "Publish ArtDMX")
	await create_timer(0.06).timeout
	for i in 12: await process_frame

func run() -> void:
	var path := ProjectSettings.globalize_path("user://static_photometry.mvr")
	test.check(OS.execute("python3", [ProjectSettings.globalize_path("res://tests/integration/generate_static_photometry.py"),path]) == 0, "Generate profiles")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	var result: Dictionary = await app._load_mvr_scene(path, "mvr", false)
	test.check(result.ok, "Import profiles")
	inspect("setup")
	var controller: RefCounted = app._dmx_controller
	test.check(controller.start_dmx(), "Start Art-Net")
	for i in 4: await process_frame
	peer.connect_to_host("127.0.0.1",6454)
	var zoom := 60.0 * 32768 / 65535
	await publish(255, 255, 32768)
	inspect("first", zoom, 1)
	await publish(128, 10, 32768)
	inspect("color", zoom, 128.0 / 255)
	await publish(0, 10, 32768)
	inspect("blackout", zoom, 0)
	await publish(255, 255, 32999)
	zoom = 60.0 * 32999 / 65535
	inspect("recovery", zoom, 1)
	app._fixture_light_apply_service._dense_adapter._native.invalidate_renderer()
	for i in 10: await process_frame
	inspect("held", zoom, 1)
	app._apply_visual_settings({"beam_render_mode": 1})
	for i in 10: await process_frame
	inspect("replacement", zoom, 1)
	test.check(await app.app_shell.document.apply_mode(MIXED, "Static"), "Remove Zoom via mode edit")
	for i in 10: await process_frame
	inspect("mode", 18, 1)
	controller.stop_dmx()
	peer.close()
	var archive := path + ".pvz"
	var saved: Dictionary = app._project_archive.save_project(archive, path, "test", app._visual_settings, app._collect_dmx_project_settings(), {})
	test.check(saved.ok, "Save optical project")
	var opened: Dictionary = app._project_archive.open_project(archive)
	result = await app._load_mvr_scene(str(opened.scene_path), "pvz", false, opened)
	test.check(result.ok, "Reactivate project")
	inspect("project")
	app._clear_scene()
	app.free()
	test.finish(self)
