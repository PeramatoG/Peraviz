extends "res://tests/gdscript/test_mvr_document_editing.gd"

const Drag = preload("res://scripts/ui/transform_tools/drag.gd")
const GROUP := "d81621cd-78c4-5f81-bdc6-f05023cba8d6"
const PROP := "908bccfa-04f2-5e6a-8324-3eaf9e134a3f"

func run() -> void:
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1600, 900)
	existed = FileAccess.file_exists(prefs_path)
	saved = FileAccess.get_file_as_bytes(prefs_path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.set_value("ui", "fixture_casing_lod", false)
	config.save(prefs_path)
	var stem := ProjectSettings.globalize_path("user://gizmo-%d" % OS.get_process_id())
	var source := stem + ".mvr"
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source, "--transforms"])) == 0, "Generate canonical gizmo fixture")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	var loaded: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(loaded.get("ok", false), "Import graphical placement scene")
	if not loaded.get("ok", false):
		await finish()
		return
	var shell = app.app_shell
	var selection: SceneSelection = shell.selection
	var editor: RefCounted = shell.document
	var tools = shell._placement_tools
	var camera = app.camera
	selection.select(PackedStringArray([ID_A]))
	camera.set_view_direction(Vector3(1, 1, 2))
	shell.frame_selection()
	await process_frame
	await process_frame
	var node: Node3D = selection.node_for(ID_A)
	var initial := node.transform
	var original_global := node.global_position
	var pan: Node3D = axis(ID_A, true)
	test.check(app._dmx_controller.start_dmx(), "Art-Net starts for gizmo verification")
	udp.connect_to_host("127.0.0.1", 6454)
	await send_dmx()
	if OS.get_environment("PERAVIZ_NATIVE_EVALUATION") == "parallel":
		test.check(app._fixture_light_apply_service._dense_adapter._native.get_sizes().native_async_active,
			"Gizmo placement runs with active asynchronous presentation")
	var held := pan.transform
	var resource_ids := source_materials()
	var generation: int = app._dmx_controller._dmx_fixture_runtime._runtime_generation
	var receipts: Array = []
	editor.operation_committed.connect(func(receipt: Dictionary) -> void: receipts.append(receipt))
	key(KEY_W)
	tools._project()
	test.check(tools._tool == tools.Tool.MOVE and tools._overlay._handles.has(0), "W activates visible Move handles")
	if not tools._overlay._handles.has(0):
		await finish()
		return
	var shaft: PackedVector2Array = tools._overlay._handles[0]
	var start := shaft[0].lerp(shaft[1], 0.65)
	mouse(start, true)
	test.check(tools._drag != null and app.camera._placement_navigation_locked, "Handle owns mouse input before picking or orbit")
	if tools._drag == null:
		await finish()
		return
	test.check(node.transform == initial, "Starting a drag does not jump")
	var target: Vector2 = camera.unproject_position(tools._drag.start + Vector3.RIGHT * 0.373)
	motion(target, true)
	await process_frame
	await process_frame
	test.check(is_equal_approx(node.global_position.x, original_global.x + 0.4)
		and editor.state().revision == 0 and receipts.is_empty(), "Ctrl snaps the delta with no history or committed receipt")
	await update_pan(185)
	test.check(tools._drag != null and not pan.transform.is_equal_approx(held), "Fresh Art-Net changes Pan during the preview")
	held = pan.transform
	key(KEY_ESCAPE)
	test.check(node.transform == initial and tools._drag == null and not camera._placement_navigation_locked
		and selection.ids == PackedStringArray([ID_A]), "Escape rolls back before it can clear selection")
	test.check(receipts.is_empty() and not editor.state().dirty, "Cancelled drag does not dirty document")
	tools._project()
	start = tools._overlay._handles[0][0].lerp(tools._overlay._handles[0][1], 0.65)
	mouse(start, true)
	if tools._drag == null:
		test.check(false, "Second drag takes pointer ownership")
		await finish()
		return
	target = camera.unproject_position(tools._drag.start + Vector3.RIGHT * 0.35)
	for step in range(1, 121):
		motion(start.lerp(target, float(step) / 120.0), false)
	test.check(receipts.is_empty() and not editor.state().dirty, "Many pointer events do not publish")
	mouse(target, false)
	await process_frame
	test.check(receipts.size() == 1 and receipts[0].origin == "local" and editor.state().revision == 1,
		"Release flushes the last candidate and publishes one local transaction")
	test.check(is_equal_approx(node.global_position.x, original_global.x + 0.35), "Move keeps the selected world-axis total")
	await poll()
	test.check(pan.transform.is_equal_approx(held)
		and app._dmx_controller._dmx_fixture_runtime._runtime_generation == generation
		and source_materials() == resource_ids, "Held Pan, DMX generation and render resources survive gizmo placement")
	test.check(await editor.history(false) and node.transform == initial, "Undo restores the gizmo placement")
	test.check(await editor.history(true), "Redo restores the gizmo move")
	await check_ring(tools, camera, node)
	await check_constraints(tools, camera, editor, node)
	await check_edge_on_ring(tools, camera, editor, node)
	selection.select(PackedStringArray([GROUP, ID_A]))
	test.check(tools._ids == PackedStringArray([GROUP]) and selection.active_id() == ID_A, "A selected child follows its selected root")
	selection.select(PackedStringArray([GROUP, PROP]))
	test.check(selection.active_id() == PROP, "Last added object is active")
	selection.clear()
	tools._project()
	test.check(not tools._overlay.visible, "Empty selection hides gizmos")
	app._dmx_controller.stop_dmx()
	var project := stem + ".pvz"
	var edited := stem + "-edited.mvr"
	app._on_save_project_selected(project)
	test.check(editor.export_mvr(edited), "Gizmo edits export canonically")
	var zip := ZIPReader.new()
	test.check(zip.open(project) == OK and zip.read_file("scene.mvr") == FileAccess.get_file_as_bytes(edited), "PVZ and export share one archive")
	zip.close()
	test.check(OS.execute("python3", PackedStringArray([generator, "--verify-transforms", source, edited])) == 0, "Independent archive verification preserves resources")
	var matrix: PackedFloat64Array = editor.object_transform(ID_A, false).matrix
	await app._open_project(project)
	test.check(app.app_shell.document.object_transform(ID_A, false).matrix == matrix, "PVZ reopens the graphical edit")
	await app._load_mvr_scene(edited, "mvr", false)
	test.check(app.app_shell.document.object_transform(ID_A, false).matrix == matrix, "Standalone MVR reimports the same placement")
	await finish()

func update_pan(value: int) -> void:
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,2,0,0,0,2,0])
	var data := PackedByteArray()
	data.resize(512)
	data[0] = 255
	data[1] = value
	data[2] = 32
	packet.append_array(data)
	test.check(udp.put_packet(packet) == OK, "Send changed Pan during active placement")
	await create_timer(0.05).timeout
	await poll()

func check_ring(tools, camera: Camera3D, node: Node3D) -> void:
	key(KEY_E)
	tools._project()
	var ring: PackedVector2Array = tools._overlay._handles.get(2, PackedVector2Array())
	test.check(not ring.is_empty(), "E activates visible MVR Z rotation ring")
	if ring.is_empty(): return
	var start := Vector2.ZERO
	var index := 0
	for point in ring:
		if tools._overlay.pick(point) == 2:
			start = point
			break
		index += 1
	if index >= ring.size():
		test.check(false, "An exposed Z ring segment is pickable")
		return
	var before := node.transform
	mouse(start, true)
	if tools._drag == null:
		test.check(false, "A ring begins a rotation")
		return
	# Rotate beyond one revolution in small signed steps and preserve the wrap.
	for step in range(1, 81):
		motion(ring[(index + step) % 64], false)
	test.check(tools._drag.angle > TAU, "Rotation unwraps across a full turn")
	var target := ring[(index + 80) % 64]
	mouse(target, false)
	await process_frame
	test.check(node.position.is_equal_approx(before.origin) and not node.basis.is_equal_approx(before.basis),
		"Rotation changes orientation around the canonical origin")
	start = camera.unproject_position(node.global_position)
	test.check(camera.scene_view_rect.has_point(start), "Pivot remains in the scene viewport")

func check_constraints(tools, camera, editor: RefCounted, node: Node3D) -> void:
	key(KEY_W)
	camera.set_projection_mode(true)
	await process_frame
	await process_frame
	tools._project()
	var frame: Basis = tools._axes
	var pivot: Vector3 = tools._pivot
	var pixel: Vector2 = camera.unproject_position(pivot)
	for handle in range(7):
		var normal: Vector3 = frame[handle - 3] if handle >= 3 and handle < 6 else camera.global_basis.z
		var trial: Vector3 = frame[handle] * -0.23 if handle < 3 else normal.cross(Vector3(1, 2, 3)).normalized() * 0.23
		var session = Drag.new()
		test.check(session.begin(camera, pivot, frame, handle, false, pixel), "Orthographic drag constraint %d begins" % handle)
		test.check(session.sample(camera.unproject_position(pivot + trial)), "Orthographic drag constraint %d samples" % handle)
		test.check(session.translation(false, 0.1).distance_to(trial) < 0.0001, "Orthographic drag constraint %d preserves its signed delta" % handle)
		if handle < 3:
			test.check(session.translation(true, 0.1).distance_to(frame[handle] * -0.2) < 0.0001, "Axis %d preserves negative delta when snapping" % handle)
	var shaft: PackedVector2Array = tools._overlay._handles.get(0, PackedVector2Array())
	test.check(not shaft.is_empty(), "Orthographic view projects a move shaft")
	if shaft.is_empty(): return
	var start := shaft[0].lerp(shaft[1], 0.72)
	var before := node.transform
	var revision: int = editor.state().revision
	mouse(start, true)
	mouse(start, false)
	test.check(editor.state().revision == revision and node.transform == before, "Clicking a shaft without motion is a no-op")
	mouse(start, true)
	if tools._drag == null:
		test.check(false, "Focus interruption starts with an active drag")
		return
	var target: Vector2 = camera.unproject_position(tools._drag.start + Vector3.RIGHT * 0.35)
	motion(target, false)
	await process_frame
	await process_frame
	test.check(node.transform != before, "Orthographic drag previews before interruption")
	root.focus_exited.emit()
	test.check(tools._drag == null and node.transform == before and editor.state().revision == revision,
		"Focus loss restores placement and leaves history untouched")
	var preferences: UserPreferences = app._user_preferences
	test.check(not preferences.set_transform_increments(0.0, 45.0)
		and not preferences.set_transform_increments(0.25, 361.0)
		and preferences.set_transform_increments(0.25, 22.5), "Validated custom increments reject invalid input atomically")
	tools._settings.get_child(0).item_selected.emit(1)
	test.check(not tools._axes.x.is_equal_approx(frame.x), "Local axes follow the rotated authored orientation")
	tools._settings.get_child(0).item_selected.emit(0)

func check_edge_on_ring(tools, camera, editor: RefCounted, node: Node3D) -> void:
	camera.set_view_direction(Vector3.RIGHT)
	camera.current_yaw = camera.target_yaw
	camera.current_pitch = camera.target_pitch
	camera.current_roll = camera.target_roll
	camera._update_camera_transform()
	key(KEY_E)
	await process_frame
	tools._project()
	var handles: Dictionary = tools._overlay._handles
	test.check(handles.size() == 3 and tools._overlay._screen_rings.size() == 2,
		"Axis-aligned orthographic view still shows all rotation rings")
	if handles.has(0):
		var face: Array = tools._overlay._ring_edges[0]
		var inner: Vector2 = face[0][8]
		var outer: Vector2 = face[1][8]
		test.check(inner.distance_to(outer) > 10.0 and tools._overlay.pick(inner.lerp(outer, 0.92)) == 0,
			"The face-on annulus has a pickable radial surface")
		test.check(tools._overlay.pick(camera.unproject_position(tools._pivot)) == -1, "The rotation annulus keeps the center open")
	var ring: PackedVector2Array = handles.get(2, PackedVector2Array())
	if ring.is_empty(): return
	var index := 0
	while index < ring.size() and tools._overlay.pick(ring[index]) != 2:
		index += 1
	test.check(index < ring.size(), "The edge-on ring exposes a pickable segment")
	if index >= ring.size(): return
	var before := node.transform
	var revision: int = editor.state().revision
	mouse(ring[index], true)
	test.check(tools._drag != null, "The edge-on ring accepts a drag")
	if tools._drag == null: return
	for step in range(1, 73):
		motion(ring[posmod(index - step, ring.size() - 1)], false)
	test.check(tools._drag.angle < -TAU, "Screen-space rotation accumulates a signed full turn")
	await process_frame
	await process_frame
	test.check(node.transform != before, "The edge-on ring previews the canonical rotation")
	key(KEY_ESCAPE)
	test.check(node.transform == before and editor.state().revision == revision,
		"Cancel restores the edge-on rotation without advancing history")

func key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	root.push_input(event, true)

func mouse(point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = pressed
	root.push_input(event, true)

func motion(point: Vector2, ctrl: bool) -> void:
	var event := InputEventMouseMotion.new()
	event.position = point
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.ctrl_pressed = ctrl
	root.push_input(event, true)
