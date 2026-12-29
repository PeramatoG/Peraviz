extends "res://tests/gdscript/test_mvr_document_editing.gd"

const GROUP := "d81621cd-78c4-5f81-bdc6-f05023cba8d6"
const STATIC := "908bccfa-04f2-5e6a-8324-3eaf9e134a3f"

func run() -> void:
	existed = FileAccess.file_exists(prefs_path)
	saved = FileAccess.get_file_as_bytes(prefs_path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.set_value("ui", "fixture_casing_lod", false)
	config.save(prefs_path)
	var stem := ProjectSettings.globalize_path("user://activation-%d" % OS.get_process_id())
	var source := stem + ".mvr"
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source, "--transforms"])) == 0, "Create canonical activation fixture")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	var imported: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(imported.get("ok", false), "Import objects to activate")
	if not imported.get("ok", false):
		await finish()
		return
	var editor: RefCounted = app.app_shell.document
	var local_state := preload("res://scripts/project/scene_activation_state.gd").new()
	local_state.open(editor.native.activation_hierarchy(), {"version": 2, "disabled_objects": [ID_A]})
	test.check(local_state.effective_enabled(ID_A), "Unsupported metadata version defaults to enabled")
	local_state.open(editor.native.activation_hierarchy(), {"version": 1, "disabled_objects": [123, ID_A, ID_A.to_upper(), "unknown"]})
	test.check(local_state.disabled_ids() == PackedStringArray([ID_A]), "Metadata admits only distinct known canonical identities")
	test.check(not editor.apply_activation(PackedStringArray([ID_A, ID_A.to_upper()]), false)
		and not editor.state().dirty, "Duplicate UUID request rejects atomically")
	test.check(editor.apply_activation(PackedStringArray([ID_A]), true) and not editor.state().can_undo,
		"An activation no-op adds no history")
	var fixture: Node3D = app._scene_registry.get_fixture(ID_A)
	var pan: Node3D = axis(ID_A, true)
	var other_pan: Node3D = axis(ID_B, true)
	var original_pan := pan.transform
	var canonical: Array = []
	var project_operations: Array = []
	editor.operation_committed.connect(func(row: Dictionary) -> void: canonical.append(row))
	editor.project_operation_committed.connect(func(row: Dictionary) -> void: project_operations.append(row))
	test.check(app._dmx_controller.start_dmx(), "Start actual Art-Net reception")
	udp.connect_to_host("127.0.0.1", 6454)
	await send_dmx()
	if OS.get_environment("PERAVIZ_NATIVE_EVALUATION") == "parallel":
		test.check(app._fixture_light_apply_service._dense_adapter._native.get_sizes().get("native_async_active",false),
			"Activation retires a real asynchronous presentation generation")
	var received := pan.transform
	var other_received := other_pan.transform
	test.check(not received.is_equal_approx(original_pan), "Held input moves the fixture")
	app.app_shell.selection.select(PackedStringArray([ID_A]))
	var row: TreeItem = app.app_shell.explorer._items[ID_A]
	app.app_shell.explorer.tree.button_clicked.emit(row, 0, 0, MOUSE_BUTTON_LEFT)
	test.check(not editor.activation.state.explicit_enabled(ID_A) and app.app_shell.explorer._items[ID_A] == row,
		"Explorer eye disables one object without rebuilding the tree")
	test.check(fixture.is_visible_in_tree() == false and pan.transform.is_equal_approx(original_pan), "Housing and old mechanical state are retired immediately")
	test.check(editor.state().revision == 0 and editor.state().dirty and canonical.is_empty()
		and project_operations.size() == 1, "Only the project revision and project receipt change")
	test.check(app.app_shell.selection.ids == PackedStringArray([ID_A]) and app._fixture_inspection_panel._activation_button.text == "Disabled",
		"Explorer selection and Inspector remain available")
	var archive := stem + "-export.mvr"
	test.check(editor.export_mvr(archive) and FileAccess.get_sha256(archive) == FileAccess.get_sha256(source)
		and editor.state().dirty, "Export preserves canonical bytes and the local unsaved change")
	test.check(await editor.history(false) and fixture.visible and not editor.state().dirty, "Undo restores the saved activation state")
	await poll()
	test.check(pan.transform.is_equal_approx(original_pan) and other_pan.transform.is_equal_approx(other_received),
		"Restored housing waits without replaying held input")
	await app._dmx_controller.refresh_fixture_bindings("activation_regression")
	test.check(pan.transform.is_equal_approx(original_pan), "Same-scene runtime rebuild keeps the fixture waiting for fresh input")
	var receiver = app._dmx_controller._dmx_receiver
	await queue_dmx()
	test.check(receiver.get_stats().mailbox_pending_dirty > 0, "Fresh ArtDmx is queued before the first tick after rebuilding")
	await poll()
	test.check(pan.transform.is_equal_approx(received), "Fresh unchanged sequence-zero ArtDmx survives transport reattachment")
	test.check(await editor.history(true) and not fixture.visible, "Redo suspends the fixture again")
	test.check(await editor.apply_transform_component(PackedStringArray([ID_A]), false, false, 0, 1.0)
		and not fixture.visible, "Numerical editing works while disabled")
	test.check(await editor.history(false) and not fixture.visible, "Chronological Undo reverses placement before activation")
	var patch: Dictionary = editor.fixture(ID_A).addresses[0]
	test.check(await editor.apply_patch(ID_A, 0, int(patch.universe), int(patch.address) + 1) and not fixture.visible,
		"Patch changes keep disabled fixtures suspended")
	test.check(await editor.history(false) and not fixture.visible, "Patch Undo retains project activation")
	test.check(editor.apply_activation(PackedStringArray([GROUP, STATIC]), false), "Disable a group and static object as one entry")
	test.check(not editor.activation.state.effective_enabled(ID_A), "Group ancestry retains the explicit fixture disablement")
	var project := stem + ".pvz"
	app._on_save_project_selected(project)
	test.check(not editor.state().dirty, "PVZ save records the project-local save point")
	app._dmx_controller.stop_dmx()
	await app._open_project(project)
	test.check(not app._scene_registry.get_fixture(ID_A).visible and not app._node_index[STATIC].visible,
		"PVZ reopens with activation preferences")
	test.check(editor.apply_activation(editor.activation.state.disabled_ids(), true), "Enable all with one command")
	test.check(app._scene_registry.get_fixture(ID_A).visible and app._node_index[STATIC].visible, "Show All restores visible geometry")
	await finish()

func send_dmx() -> void:
	app._dmx_controller.process_dmx(0.016)
	await queue_dmx()
	await poll()

func queue_dmx() -> void:
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])
	var data := PackedByteArray()
	data.resize(512)
	data[0] = 255
	data[1] = 64
	data[2] = 32
	packet.append_array(data)
	test.check(udp.put_packet(packet) == OK, "Send native loopback ArtDmx")
	# Wait for the receiver thread without letting the controller drain the mailbox.
	var receiver = app._dmx_controller._dmx_receiver
	var deadline := Time.get_ticks_msec() + 1000
	while receiver.get_stats().mailbox_pending_dirty == 0 and Time.get_ticks_msec() < deadline:
		await process_frame
