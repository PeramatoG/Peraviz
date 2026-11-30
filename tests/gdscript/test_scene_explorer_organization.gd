extends "res://tests/gdscript/test_mvr_document_editing.gd"

const STATIC := "908bccfa-04f2-5e6a-8324-3eaf9e134a3f"

func run() -> void:
	existed = FileAccess.file_exists(prefs_path)
	saved = FileAccess.get_file_as_bytes(prefs_path) if existed else PackedByteArray()
	var config := ConfigFile.new()
	config.set_value("session", "auto_load_last_file", false)
	config.save(prefs_path)
	var source := ProjectSettings.globalize_path("user://explorer-%d.mvr" % OS.get_process_id())
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_mvr_editing_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source, "--explorer"])) == 0, "Generate canonical Explorer source")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	var imported: Dictionary = await app._load_mvr_scene(source, "mvr", false)
	test.check(imported.get("ok", false), "Import canonical Explorer source")
	if not imported.get("ok", false):
		await finish()
		return
	var shell: AppShell = app.app_shell
	var explorer := shell.explorer
	var editor: RefCounted = shell.document
	var layers: Array = editor.native.scene_objects().filter(func(row: Dictionary) -> bool: return row.type == "Layer")
	var layer_uuid: String = layers[0].uuid
	var trusses: Array = editor.native.scene_objects().filter(func(row: Dictionary) -> bool: return row.type == "Truss")
	var truss_uuid: String = trusses[0].uuid
	var support: Array = editor.native.scene_objects().filter(func(row: Dictionary) -> bool: return row.type == "Support")
	var support_uuid: String = support[0].uuid
	test.check(explorer._mode == 0 and explorer._categories.size() == 5, "Default semantic categories omit Layer and include authored types")
	test.check(explorer._items[STATIC].get_text(0) == "Geometry3D" and explorer._items.size() == 10,
		"An authored Geometry3D name survives and generated parts are excluded")
	var runtime_part: Node3D = app._node_index.values().filter(func(node: Node3D) -> bool:
		return str(node.get_meta("peraviz_type", "")) == "model_part" and node.get_parent() == shell.selection.node_for(truss_uuid))[0]
	test.check(shell.selection.id_for(runtime_part) == truss_uuid, "Picking internal geometry resolves to its authored truss")
	test.check(editor.activation.state.editable(truss_uuid) and editor.activation.state.editable(support_uuid) and editor.activation.state.editable(ID_A),
		"Provider references do not make actual scene UUIDs ambiguous")
	var fixture_root: TreeItem = explorer._categories["Fixture"]
	test.check(fixture_root.get_first_child().get_text(0) == "Quantum 2", "Case-insensitive natural name ordering preserves repeated names")
	explorer.set_fixture_sort(1)
	test.check(explorer._categories["Fixture"].get_first_child() == explorer._items[ID_A], "Fixture IDs sort numerically")
	shell.selection.select(PackedStringArray([truss_uuid, ID_A]))
	explorer._categories["Fixture"].collapsed = true
	explorer.set_mode(1)
	test.check(shell.selection.active_id() == ID_A and shell.selection.ids.size() == 2, "Projection preserves multi-selection and active identity")
	var layer_item: TreeItem = explorer._rows[explorer._projection.by_activation[layer_uuid]]
	test.check(layer_item.get_button_count(0) == 1 and not layer_item.is_selectable(0) and shell.selection.node_for(layer_uuid) == null,
		"Canonical Layer supports activation without a selectable runtime node")
	var item: TreeItem = explorer._items[truss_uuid]
	test.check(item.get_parent().get_text(0) == "Nested Group" and item.get_parent().get_parent().get_parent() == layer_item,
		"Hierarchy keeps nested groups and authored Layer ownership")
	var duplicate_names: Array = explorer._projection.rows.values().filter(func(row: Dictionary) -> bool: return row.label.begins_with("Duplicate ["))
	test.check(duplicate_names.size() == 2 and duplicate_names[0].label != duplicate_names[1].label, "Duplicate Layer labels remain distinct")
	var invalid_layers: Array = explorer._projection.rows.values().filter(func(row: Dictionary) -> bool: return row.label.begins_with("Unnamed layer"))
	test.check(invalid_layers.size() == 2 and invalid_layers[0].reason.contains("duplicated"), "Duplicate unnamed Layer identity is diagnosed")
	explorer._filter("geometry3d")
	test.check(explorer._items[STATIC].visible and layer_item.visible and not explorer._items[ID_A].visible,
		"Filtering keeps document ancestors and excludes unrelated rows")
	explorer._filter("")
	test.check(explorer._items[ID_A].is_selected(0) and not editor.state().dirty, "Clearing search restores selection without a scene edit")
	explorer.set_mode(0)
	test.check(explorer._categories["Fixture"].collapsed, "By Type keeps its own expansion state")
	var saved_preferences := UserPreferences.new()
	saved_preferences.load_from_disk()
	test.check(not saved_preferences.explorer_hierarchy and saved_preferences.explorer_sort_by_id, "Organization and sorting persist as application preferences")
	var notifications: Array = []
	var canonical: Array = []
	editor.activation.changed.connect(func(ids: PackedStringArray) -> void: notifications.append(ids))
	editor.operation_committed.connect(func(row: Dictionary) -> void: canonical.append(row))
	item = explorer._items[truss_uuid]
	explorer.tree.button_clicked.emit(item, 0, 0, MOUSE_BUTTON_LEFT)
	test.check(not shell.selection.node_for(truss_uuid).visible and explorer._items[truss_uuid] == item,
		"Truss eye updates in place and hides its runtime object")
	shell.set_project_name("A touring lighting project with a very long display title.pvz")
	root.size = Vector2i(850, 686)
	root.content_scale_factor = 1.25
	await process_frame
	await process_frame
	test.check(shell._dirty_marker.visible and shell._row.get_global_rect().encloses(shell._dirty_marker.get_global_rect()),
		"Dirty indicator has dedicated room when the narrow toolbar truncates the project name")
	explorer.set_mode(1)
	explorer.tree.button_clicked.emit(explorer._rows[explorer._projection.by_activation[layer_uuid]], 0, 0, MOUSE_BUTTON_LEFT)
	test.check(not shell.selection.node_for(support_uuid).visible and not shell.selection.node_for(ID_A).visible,
		"Layer suspends support and fixture descendants")
	explorer.set_mode(0)
	var fixture_category: TreeItem = explorer._categories["Fixture"]
	test.check("ancestor" in fixture_category.get_button_tooltip_text(0, 0), "Category explains inherited disablement")
	explorer.tree.button_clicked.emit(fixture_category, 0, 0, MOUSE_BUTTON_LEFT)
	explorer.tree.button_clicked.emit(fixture_category, 0, 0, MOUSE_BUTTON_LEFT)
	test.check(not shell.selection.node_for(ID_A).visible and editor.activation.state.explicit_enabled(ID_A),
		"Category bulk enable preserves suspended ancestor")
	var receipts := notifications.size()
	test.check(receipts == 4 and editor.state().revision == 0 and canonical.is_empty(), "Every bulk commit emits one project notification")
	test.check(editor.apply_activation(PackedStringArray([ID_A]), true)
		and not editor.apply_activation(PackedStringArray(["not-an-object"]), false)
		and notifications.size() == receipts, "No-op or rejected activation stays silent")
	test.check(await editor.history(false) and not editor.activation.state.explicit_enabled(ID_A), "One Undo reverses the category batch")
	explorer._activation_menu.get_popup().id_pressed.emit(2)
	test.check(shell.selection.node_for(ID_A).visible and shell.selection.node_for(truss_uuid).visible,
		"Show All clears explicit Layer, fixture and truss choices")
	await finish()
