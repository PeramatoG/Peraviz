extends SceneTree

var test = preload("res://tests/gdscript/headless_test_case.gd").new()
var runtime: RefCounted
var app: Node
var colors := {}
var packet := PackedByteArray()

func _initialize() -> void:
	run.call_deferred()

func publish(value: int, master: int) -> Dictionary:
	for base in [0,8,16]:
		packet[base] = 255
		packet[base+1] = value
		packet[base+2] = master
	runtime._native_visual_runtime.submit_universe_frame(0,packet)
	var frame: Dictionary = runtime._native_visual_runtime.consume_latest_visual_frame()
	if not frame.descriptors.is_empty():
		runtime._sectioned_visual_frame_applier.apply_snapshot(frame,app,app._fixture_light_apply_service,0.016,runtime,runtime._native_fixture_uuids_by_id,runtime._fixture_nodes)
	colors.clear()
	var rows := {}
	for b in range(0,frame.descriptors.size(),5):
		if frame.descriptors[b] == 3:
			for i in frame.descriptors[b+1]:
				var f: int = frame.descriptors[b+3]+i*4
				colors[frame.integers[frame.descriptors[b+2]+i*3+1]] = Vector3(frame.floats[f],frame.floats[f+1],frame.floats[f+2])
		if frame.descriptors[b] != 5: continue
		for i in frame.descriptors[b+1]:
			var k: int = frame.descriptors[b+2]+i*8
			var f: int = frame.descriptors[b+3]+i*15
			rows[frame.integers[k+1]] = [frame.integers[k+3],frame.integers[k+4],frame.integers[k+5],frame.floats[f+1],frame.floats[f+2]]
	return rows

func run() -> void:
	var path := ProjectSettings.globalize_path("user://wheel_lab.mvr")
	test.check(OS.execute("python3",[ProjectSettings.globalize_path("res://tests/integration/generate_physical_wheels.py"),path])==0,"Generate wheel lab")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	var result: Dictionary = await app._load_mvr_scene(path,"mvr",false)
	test.check(result.ok,"Load wheel lab")
	runtime = app._dmx_controller._dmx_fixture_runtime
	packet.resize(512)
	publish(16,0)
	var rows := publish(96,0)
	print("FIXED ",rows)
	var adapter = app._fixture_light_apply_service._dense_adapter
	var split_count := 0
	for output in adapter._outputs:
		var id: int = output.canonical_id
		if not rows.has(id): continue
		var row: Array = rows[id]
		test.check(row[0]==0 and row[1]==2 and row[2]==3 and is_equal_approx(row[3],.5),"Discrete half slot")
		var target = adapter.spatial_wheels.targets[id]
		for index in 2:
			if target.held[index*2].w != .5: continue
			split_count += 1
			for material in [target.shaft,target.surface]:
				if material:
					test.check(material.get_shader_parameter(target_name(index)) == target.held[index*2],"Shaft and footprint receive the same layer")
	test.check(split_count==2,"Only the untimed wheels arrive immediately")
	rows = publish(96,128)
	print("MASTER ",rows)
	test.check(rows.size()==3,"Master byte alone switches all three functions")
	var orientations := {}
	for row in rows.values():
		test.check(row[0]==1 and row[1]==4,"Index uses 96 / 159 of a turn")
		orientations[int(row[4])] = true
	test.check(orientations.has(0) and orientations.has(90) and orientations.has(270),"Index inherits main attribute placement")
	rows = publish(160,0)
	for row in rows.values(): test.check(row[0]==2,"Spin starts at the function boundary")
	publish(191,0)
	test.check(publish(191,0).is_empty(),"Repeated stop holds position")
	publish(16,0)
	# Keep the position open and the subtractive byte at full. Only its master changes.
	for base in [0,8,16]: packet[base+5] = 255
	publish(0,128)
	test.check(colors.size()==3,"Master high opens all wheels and activates magenta")
	for color in colors.values(): test.check(color.x>.5 and color.y<.01 and color.z>.5,"Only magenta filters the source")
	publish(0,127)
	test.check(colors.size()==3,"Master-only change must republish all three sources")
	for color in colors.values(): test.check(color.x<.01 and color.y>.5 and color.z>.5,"Only cyan filters the source")
	adapter.refresh_renderer()
	app._clear_scene()
	app.free()
	test.finish(self)

func target_name(index: int) -> StringName:
	return &"wheel_a0" if index == 0 else &"wheel_a1"
