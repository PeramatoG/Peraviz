extends VBoxContainer
class_name SceneExplorer

var tree: Tree
var search: LineEdit
var show_object_uuids: bool = false
var _selection: SceneSelection
var _items: Dictionary = {}
var _activation_items: Dictionary = {}
var _syncing: bool = false
var _document: RefCounted
var _activation_menu: MenuButton
const EYE = preload("res://assets/ui/visibility.svg")
const EYE_OFF = preload("res://assets/ui/visibility-off.svg")

func configure(selection: SceneSelection) -> void:
	_selection = selection
	var title := Label.new()
	title.text = "SCENE EXPLORER"
	var heading := HBoxContainer.new()
	add_child(heading)
	heading.add_child(title)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_activation_menu = MenuButton.new()
	_activation_menu.icon = EYE
	_activation_menu.tooltip_text = "Object activation"
	heading.add_child(_activation_menu)
	_activation_menu.hide()
	search = LineEdit.new()
	search.placeholder_text = "Search name or fixture ID…"
	search.clear_button_enabled = true
	search.text_changed.connect(_filter)
	add_child(search)
	tree = Tree.new()
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_MULTI
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.multi_selected.connect(_picked)
	add_child(tree)
	_selection.changed.connect(_sync)

func configure_activation(document: RefCounted) -> void:
	_document = document
	_activation_menu.show()
	var menu := _activation_menu.get_popup()
	menu.add_item("Enable selection", 0)
	menu.add_item("Disable selection", 1)
	menu.add_item("Show All", 2)
	menu.id_pressed.connect(func(id: int) -> void:
		var targets: PackedStringArray = _document.activation.state.disabled_ids() if id == 2 else _selection.ids
		_document.apply_activation(targets, id != 1))
	tree.button_clicked.connect(_activation_clicked)
	_document.activation.changed.connect(_refresh_activation)

func _activation_clicked(item: TreeItem, _column: int, _id: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT or _document == null: return
	var id := str(item.get_metadata(0))
	_document.apply_activation(PackedStringArray([id]), not _document.activation.state.explicit_enabled(id))

func _refresh_activation(ids: PackedStringArray) -> void:
	if _document == null: return
	for id: String in ids:
		var item: TreeItem = _activation_items.get(id.to_lower())
		if item == null or not _document.activation.state.editable(id): continue
		var explicit: bool = _document.activation.state.explicit_enabled(id)
		var effective: bool = _document.activation.state.effective_enabled(id)
		var icon: Texture2D = EYE if effective else EYE_OFF
		var tooltip := "Disable object" if effective else ("Disabled by an ancestor. Click to disable this object explicitly." if explicit else "Enable object")
		if item.get_button_count(0) == 0: item.add_button(0, icon, 0, false, tooltip)
		else:
			item.set_button(0, 0, icon)
			item.set_button_tooltip_text(0, 0, tooltip)
		item.set_button_color(0, 0, Color.WHITE if explicit == effective else Color(0.64, 0.64, 0.64))

# TreeItems are lightweight; there is no Control per property or live packet refresh.
func publish(nodes: Dictionary, provider: FixtureRowProvider) -> void:
	tree.clear()
	_items.clear()
	_activation_items.clear()
	var root := tree.create_item()
	for id in nodes:
		var node: Node3D = nodes[id]
		if str(node.get_meta("peraviz_type", "")) in ["fixture_geometry", "geometry", "symbol"]: continue
		var item := tree.create_item(root)
		_items[str(id)] = item
		_activation_items[str(id).to_lower()] = item
		var row: Dictionary = provider.get_fixture_row(str(id)) if node.get_meta("peraviz_type", "") == "fixture" else {}
		item.set_text(0, str(row.get("fixture_name", node.get_meta("peraviz_name", node.name))))
		item.set_metadata(0, str(id))
		item.set_tooltip_text(0, "%s\nFixture ID: %s" % [node.get_meta("peraviz_type", "Object"), row.get("fixture_id", "—")])
		if show_object_uuids: item.set_tooltip_text(0, item.get_tooltip_text(0) + "\nUUID: " + str(id))
	# Follow actual reconstructed parents; skip presentation-only geometry shells.
	for id in _items:
		var parent: Node = nodes[id].get_parent()
		while parent != null:
			var parent_id: String = str(parent.get_meta("peraviz_object_id", ""))
			if _items.has(parent_id):
				var item: TreeItem = _items[id]
				root.remove_child(item)
				_items[parent_id].add_child(item)
				break
			parent = parent.get_parent()
	_refresh_activation(PackedStringArray(_items.keys()))
	_filter(search.text)
	_sync()

func _picked(picked: TreeItem, _column: int, selected_now: bool) -> void:
	if _syncing: return
	var selected := PackedStringArray()
	var item: TreeItem = tree.get_next_selected(null)
	while item != null:
		selected.append(str(item.get_metadata(0)))
		item = tree.get_next_selected(item)
	var ordered := PackedStringArray()
	for id in _selection.ids:
		if selected.has(id): ordered.append(id)
	for id in selected:
		if not ordered.has(id): ordered.append(id)
	var active := str(picked.get_metadata(0))
	if selected_now and ordered.has(active):
		ordered.remove_at(ordered.find(active))
		ordered.append(active)
	_selection.select(ordered)

func _sync() -> void:
	_syncing = true
	tree.deselect_all()
	for id in _selection.ids:
		if _items.has(id):
			var item: TreeItem = _items[id]
			item.select(0)
			var parent := item.get_parent()
			while parent != null:
				parent.collapsed = false
				parent = parent.get_parent()
	if not _selection.ids.is_empty() and _items.has(_selection.ids[0]): tree.scroll_to_item(_items[_selection.ids[0]])
	_syncing = false

func _filter(query: String) -> void:
	query = query.to_lower().strip_edges()
	for item: TreeItem in _items.values():
		item.visible = query.is_empty() or (item.get_text(0) + " " + item.get_tooltip_text(0) + " " + str(item.get_metadata(0))).to_lower().contains(query)
	if query.is_empty(): return
	for item: TreeItem in _items.values():
		if not item.visible: continue
		var parent := item.get_parent()
		while parent != null:
			parent.visible = true
			parent.collapsed = false
			parent = parent.get_parent()

func set_technical_identity(enabled: bool) -> void:
	show_object_uuids = enabled
	for id in _items:
		var item: TreeItem = _items[id]
		var tooltip: String = item.get_tooltip_text(0).split("\nUUID: ")[0]
		item.set_tooltip_text(0, tooltip + ("\nUUID: " + str(id) if enabled else ""))
