extends "res://tests/gdscript/test_mvr_document_editing.gd"

const GROUP := "d81621cd-78c4-5f81-bdc6-f05023cba8d6"
const TRUSS := "d0596921-b0d1-5033-ac23-6f9de1609a51"
const PROP := "908bccfa-04f2-5e6a-8324-3eaf9e134a3f"
const SUPPORT := "5f600925-821e-541e-8b87-f3750c482eb3"

func run() -> void:
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(1366, 768)
	existed = FileAccess.file_exists(prefs_path)
	saved = FileAccess.get_file_as_bytes(prefs_path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.set_value("ui", "fixture_casing_lod", false)
	config.save(prefs_path)
	var stem := ProjectSettings.globalize_path("user://transform-%d" % OS.get_process_id())
	var mvr := stem + ".mvr"
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, mvr, "--transforms"])) == 0, "Generate canonical placement scene")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	app.set_process(false)
	var loaded: Dictionary = await app._load_mvr_scene(mvr, "mvr", false)
	test.check(loaded.get("ok", false), "Load canonical placement scene")
	if not loaded.get("ok", false):
		await finish()
		return
	app.camera.set_process(false)
	var editor: RefCounted = app.app_shell.document
	var selection: SceneSelection = app.app_shell.selection
	var group: Node3D = selection.node_for(GROUP)
	var fixture: Node3D = selection.node_for(ID_A)
	var rig_truss: Node3D = selection.node_for(TRUSS)
	var prop: Node3D = selection.node_for(PROP)
	var support: Node3D = selection.node_for(SUPPORT)
	if group == null or fixture == null or rig_truss == null or prop == null or support == null:
		test.check(false, "All supported canonical types have published nodes")
		await finish()
		return
	var inspector: VBoxContainer = app._fixture_inspection_panel._transform_panel
	var events: Array = []
	editor.operation_committed.connect(func(receipt: Dictionary) -> void: events.append(receipt))
	var camera_before: Transform3D = app.camera.global_transform
	var generation: int = app._dmx_controller._dmx_fixture_runtime._runtime_generation
	selection.select(PackedStringArray([TRUSS, PROP]))
	test.check(inspector._inputs[1].text.is_empty(), "Inspector shows a mixed world depth")
	var input: LineEdit = inspector._inputs[1]
	var outside := Control.new()
	outside.position = Vector2(24, 60)
	outside.size = Vector2(40, 40)
	outside.mouse_filter = Control.MOUSE_FILTER_STOP
	var outside_presses: Array[InputEvent] = []
	outside.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed: outside_presses.append(event))
	root.add_child(outside)
	await process_frame
	input.grab_focus()
	input.text = "-9.50"
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = outside.get_global_rect().get_center()
	click.pressed = true
	root.push_input(click, true)
	click.pressed = false
	root.push_input(click, true)
	test.check(not input.has_focus() and input.text.is_empty() and events.is_empty() and not editor.state().dirty,
		"Clicking a non-focusable area discards the draft without publishing a placement")
	test.check(outside_presses.size() == 1, "Discarding preserves the original outside click")
	outside.queue_free()
	await process_frame
	input.grab_focus()
	input.text = "-1.25"
	var enter := InputEventKey.new()
	enter.keycode = KEY_ENTER
	enter.pressed = true
	root.push_input(enter, true)
	test.check(events.size() == 1 and events[0].changes.size() == 2 and editor.state().revision == 1, "One Inspector batch publishes one revision")
	test.check(is_equal_approx(rig_truss.global_position.z, 1.25) and is_equal_approx(prop.global_position.z, 1.25), "MVR Y maps to negative Godot Z")
	test.check(await editor.history(false) and not editor.state().dirty, "Undo restores absent truss Matrix and the original prop")
	test.check(await editor.history(true) and editor.state().dirty, "Redo restores the batch")
	selection.select(PackedStringArray([PROP]))
	var position: LineEdit = inspector._inputs[0]
	var angle: LineEdit = inspector._inputs[5]
	var before_steps: int = editor.state().revision
	position.get_parent().find_child("Increase", true, false).pressed.emit()
	test.check(position.text == "0.010" and editor.state().revision == before_steps, "Position arrows draft a centimetre without committing")
	angle.get_parent().find_child("Decrease", true, false).pressed.emit()
	test.check(angle.text == "-1.0" and editor.state().revision == before_steps, "Rotation arrows draft a degree without committing")
	var basis: Basis = prop.basis
	test.check(await editor.apply_transform_component(selection.ids, false, true, 2, 30.0), "Rotate a mirrored and sheared static prop")
	test.check(prop.basis.determinant() < 0.0 and is_equal_approx(basis.x.length(), prop.basis.x.length())
		and is_equal_approx(basis.x.dot(basis.z), prop.basis.x.dot(prop.basis.z)), "Rotation preserves dimensions and the shear")
	selection.select(PackedStringArray([SUPPORT]))
	test.check(await editor.apply_transform_component(selection.ids, false, false, 0, 0.75)
		and is_equal_approx(support.position.x, 0.75), "Move a support in its parent frame")
	var revision: int = editor.state().revision
	var candidate: Array = editor.native.relative_transforms(PackedStringArray([GROUP,ID_A]),
		PackedFloat64Array([1,2,3]), PackedFloat64Array([0,0,0]), PackedFloat64Array([0,0,0]))
	var initial_group := group.transform
	test.check(candidate.size() == 1 and editor.preview_transforms(candidate, revision)
		and group.transform != initial_group and editor.state().revision == revision, "Preview changes one scene root with no canonical revision")
	editor.cancel_transform_preview()
	test.check(group.transform == initial_group, "Cancelling preview restores presentation")
	var original_transform := fixture.transform
	fixture.position.x += 0.5
	var mismatched := fixture.transform
	test.check(not await editor.apply_transform_component(PackedStringArray([ID_A]), false, false, 0, 2.0)
		and fixture.transform == mismatched and editor.state().revision == revision, "Mismatched runtime state rejects publication and retains the current scene")
	fixture.transform = original_transform
	var event_count := events.size()
	test.check(not await editor.apply_transforms(candidate, revision - 1) and events.size() == event_count, "Stale requests publish nothing")
	test.check(await editor.apply_transforms(candidate, revision) and events.size() == event_count + 1
		and events.back().origin == "external" and not events.back().changes[0].has("runtime_transform") and not events.back().changes[0].has("runtime_before"), "External commit publishes the same engine-independent receipt")
	test.check(is_equal_approx(group.position.y, 3.5), "World delta preserves the folded MVR layer elevation")
	test.check(await editor.apply_patch(ID_A,0,2,1), "Patch joins the same chronological history")
	test.check(await editor.history(false) and editor.fixture(ID_A).addresses[0].universe == 1, "Undo restores patch before placement")
	var fixture_pan: Node3D = axis(ID_A,true)
	test.check(app._dmx_controller.start_dmx(), "Start the production Art-Net receiver")
	udp.connect_to_host("127.0.0.1", 6454)
	await send_dmx()
	if OS.get_environment("PERAVIZ_NATIVE_EVALUATION") == "parallel":
		test.check(app._fixture_light_apply_service._dense_adapter._native.get_sizes().native_async_active,
			"Placement runs with active asynchronous presentation")
	var held := fixture_pan.transform
	var resource_ids := source_materials()
	selection.select(PackedStringArray([ID_A]))
	test.check(await editor.apply_transform_component(selection.ids, true, true, 2, 20.0), "Rotate a fixture while receiving DMX")
	await poll()
	test.check(fixture_pan.transform.is_equal_approx(held) and generation == app._dmx_controller._dmx_fixture_runtime._runtime_generation
		and resource_ids == source_materials() and app.camera.global_transform == camera_before, "Placement keeps held DMX, camera, target resources and runtime generation")
	test.check(selection.ids == PackedStringArray([ID_A]) and selection.node_for(ID_A) == fixture, "Selection and node identity survive placement")
	var project := stem + ".pvz"
	var exported := stem + "-edited.mvr"
	var planned: PackedFloat64Array = editor.object_transform(ID_A, false).matrix
	app._on_save_project_selected(project)
	test.check(not editor.state().dirty and editor.export_mvr(exported), "Save PVZ and export canonical MVR")
	var zip := ZIPReader.new()
	test.check(zip.open(project) == OK and zip.read_file("scene.mvr") == FileAccess.get_file_as_bytes(exported), "Embedded and exported scene bytes match")
	zip.close()
	test.check(OS.execute("python3", PackedStringArray([generator, "--verify-transforms", mvr, exported])) == 0, "Independent ZIP/XML validation confirms resource hashes and unrelated XML")
	app._dmx_controller.stop_dmx()
	await app._open_project(project)
	test.check(app.app_shell.document.object_transform(ID_A, false).get("matrix") == planned
		and not app.app_shell.document.state().can_undo, "Reopened PVZ retains canonical placement with a fresh history")
	await finish()
