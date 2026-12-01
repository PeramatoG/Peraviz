extends VBoxContainer
class_name SceneExplorer

const ExplorerProjection = preload("res://scripts/ui/scene_explorer_projection.gd")
const EYE = preload("res://assets/ui/visibility.svg")
const EYE_OFF = preload("res://assets/ui/visibility-off.svg")
const ICONS := {
	"Fixture": preload("res://assets/ui/object-fixture.svg"),
	"Truss": preload("res://assets/ui/object-truss.svg"),
	"Support": preload("res://assets/ui/object-support.svg"),
	"SceneObject": preload("res://assets/ui/object-scene.svg"),
	"GroupObject": preload("res://assets/ui/object-group.svg"),
	"Layer": preload("res://assets/ui/object-layer.svg"),
}

var tree: Tree
var search: LineEdit
var show_object_uuids := false
var _selection: SceneSelection
var _items := {}
var _rows := {}
var _categories := {}
var _category_totals := {}
var _activation_marks := {}
var _syncing := false
var _document: RefCounted
var _preferences: UserPreferences
var _activation_menu: MenuButton
var _mode_select: OptionButton
var _sort_select: OptionButton
var _projection := ExplorerProjection.new()
var _mode := 0
var _sort_by_id := false
var _expanded := [{}, {}]
var _query := ""

func configure(selection: SceneSelection, preferences: UserPreferences = null) -> void:
	_selection = selection
	_preferences = preferences
	if preferences != null:
		_mode = int(preferences.explorer_hierarchy)
		_sort_by_id = preferences.explorer_sort_by_id
	var heading := HBoxContainer.new()
	add_child(heading)
	var title := Label.new()
	title.text = "SCENE EXPLORER"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_activation_menu = MenuButton.new()
	_activation_menu.icon = EYE
	_activation_menu.tooltip_text = "Object activation"
	heading.add_child(_activation_menu)
	_activation_menu.hide()
	var controls := HBoxContainer.new()
	add_child(controls)
	_mode_select = _option(controls, ["By Type", "Hierarchy"], _mode, "Organize scene objects", set_mode)
	_mode_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_sort_select = _option(controls, ["Name", "Fixture ID"], int(_sort_by_id), "Sort fixtures", set_fixture_sort)
	search = LineEdit.new()
	search.placeholder_text = "Search name, ID, type or layer…"
	search.clear_button_enabled = true
	search.text_changed.connect(_filter)
	add_child(search)
	tree = Tree.new()
	tree.hide_root = true
	tree.select_mode = Tree.SELECT_MULTI
	tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tree.add_theme_constant_override("draw_guides", 0)
	tree.add_theme_constant_override("draw_relationship_lines", 0)
	tree.add_theme_color_override("guide_color", Color.TRANSPARENT)
	tree.multi_selected.connect(_picked)
	add_child(tree)
	_selection.changed.connect(_sync)

func _option(parent: Control, labels: Array, selected: int, hint: String, action: Callable) -> OptionButton:
	var option := OptionButton.new()
	for label: String in labels: option.add_item(label)
	option.select(selected)
	option.tooltip_text = hint
	option.item_selected.connect(action)
	parent.add_child(option)
	return option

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

func publish(nodes: Dictionary, provider: FixtureRowProvider) -> void:
	var canonical_available: bool = _document != null and _document.native != null and _document.native.state().ready
	var source: Array = _document.native.scene_objects() if canonical_available else []
	_projection.publish(source, nodes, provider, canonical_available)
	_expanded = [{}, {}]
	_rebuild()
	if _document == null: return
	var unavailable := 0
	var examples := PackedStringArray()
	for row: Dictionary in _projection.rows.values():
		if row.reason.is_empty(): continue
		unavailable += 1
		if examples.size() < 4: examples.append("%s (%s) — %s" % [row.label, row.type, row.reason])
	if unavailable > 0:
		push_warning("Activation unavailable for %d Explorer object(s). %s" % [unavailable, " | ".join(examples)])

func set_mode(index: int) -> void:
	if _mode == index: return
	if _query.is_empty(): _remember_expansion()
	_mode = index
	_mode_select.select(index)
	if _preferences != null:
		_preferences.explorer_hierarchy = index == 1
		_preferences.save_to_disk()
	_rebuild()

func set_fixture_sort(index: int) -> void:
	if _sort_by_id == (index == 1): return
	if _query.is_empty(): _remember_expansion()
	_sort_by_id = index == 1
	_sort_select.select(index)
	if _preferences != null:
		_preferences.explorer_sort_by_id = _sort_by_id
		_preferences.save_to_disk()
	_rebuild()

func _rebuild() -> void:
	_projection.sort(_mode, _sort_by_id)
	_syncing = true
	tree.clear()
	_items.clear()
	_rows.clear()
	_categories.clear()
	_category_totals.clear()
	_activation_marks.clear()
	var root := tree.create_item()
	if _mode == 0:
		for type: String in ExplorerProjection.TYPES:
			var keys: Array = _projection.categories.get(type, [])
			if keys.is_empty(): continue
			var category := tree.create_item(root)
			category.set_selectable(0, false)
			category.set_metadata(0, "category:" + type)
			category.set_text(0, "%s  (%d)" % [ExplorerProjection.TYPES[type], keys.size()])
			category.set_custom_color(0, Color("#c4c4c4"))
			category.set_custom_bg_color(0, Color("#191919"))
			category.set_icon(0, ICONS[type])
			_categories[type] = category
			_category_totals[type] = Vector3i.ZERO
			for key: String in keys: _add_row(category, key)
	else:
		_add_children(root, "")
	_refresh_activation(PackedStringArray(_projection.by_activation.keys()))
	# An entirely read-only category still explains why its control is unavailable.
	for type: String in _categories:
		if _category_totals[type].x == 0: _draw_category(type)
	_apply_filter()
	_sync(false)

func _add_children(parent: TreeItem, key: String) -> void:
	for child: String in _projection.children.get(key, []):
		_add_children(_add_row(parent, child), child)

func _add_row(parent: TreeItem, key: String) -> TreeItem:
	var row: Dictionary = _projection.rows[key]
	var item := tree.create_item(parent)
	_rows[key] = item
	item.set_metadata(0, key)
	item.set_icon(0, ICONS[row.type])
	var label: String = row.label
	if _sort_by_id and not row.fixture_id.is_empty():
		label = "%s  ·  %s" % [row.fixture_id, label]
	item.set_text(0, label)
	item.set_selectable(0, not row.runtime.is_empty())
	if not row.runtime.is_empty(): _items[row.runtime] = item
	_set_tooltip(item, row)
	if _document != null and row.activation.is_empty():
		item.add_button(0, EYE_OFF, 0, true, "Activation unavailable. " + row.reason)
	return item

func _set_tooltip(item: TreeItem, row: Dictionary) -> void:
	var details := PackedStringArray([row.label, ExplorerProjection.LABELS[row.type]])
	if not row.fixture_id.is_empty(): details.append("Fixture ID: " + row.fixture_id)
	if not row.layer.is_empty() and row.type != "Layer": details.append("Layer: " + row.layer)
	if not row.reason.is_empty(): details.append("Activation unavailable. " + row.reason)
	if show_object_uuids and not row.uuid.is_empty(): details.append("UUID: " + row.uuid)
	item.set_tooltip_text(0, "\n".join(details))

func _activation_clicked(item: TreeItem, _column: int, _id: int, mouse_button: int) -> void:
	if mouse_button != MOUSE_BUTTON_LEFT or _document == null: return
	var key := str(item.get_metadata(0))
	if key.begins_with("category:"):
		var type := key.trim_prefix("category:")
		var targets := PackedStringArray()
		for member: String in _projection.categories[type]:
			var member_id: String = _projection.rows[member].activation
			if not member_id.is_empty(): targets.append(member_id)
		var totals: Vector3i = _category_totals[type]
		_document.apply_activation(targets, totals.y != totals.x)
		return
	var id: String = _projection.rows[key].activation
	if not id.is_empty():
		_document.apply_activation(PackedStringArray([id]), not _document.activation.state.explicit_enabled(id))

func _refresh_activation(ids: PackedStringArray) -> void:
	if _document == null: return
	var affected := {}
	for id: String in ids:
		var key: String = _projection.by_activation.get(id.to_lower(), "")
		var item: TreeItem = _rows.get(key)
		if item == null: continue
		var explicit: bool = _document.activation.state.explicit_enabled(id)
		var effective: bool = _document.activation.state.effective_enabled(id)
		var tooltip := "Disable object" if effective else ("Disabled by an ancestor. Click to disable this object explicitly." if explicit else "Enable object")
		_draw_eye(item, EYE if effective else EYE_OFF, tooltip, Color.WHITE if explicit == effective else Color("#a3a3a3"))
		var type: String = _projection.rows[key].type
		if _category_totals.has(type):
			var mark := Vector3i(1, int(explicit), int(effective))
			_category_totals[type] += mark - _activation_marks.get(id, Vector3i.ZERO)
			_activation_marks[id] = mark
			affected[type] = true
	for type: String in affected: _draw_category(type)

func _draw_category(type: String) -> void:
	var totals: Vector3i = _category_totals[type]
	var item: TreeItem = _categories[type]
	if _document == null: return
	if totals.x == 0:
		item.add_button(0, EYE_OFF, 0, true, "No category members are available for activation.")
		return
	var mixed: bool = (totals.y > 0 and totals.y < totals.x) or (totals.z > 0 and totals.z < totals.x)
	var tooltip := "%d of %d eligible objects active. %s." % [totals.z, totals.x,
		"Disable all eligible members" if totals.x == totals.y else "Enable all eligible members"]
	if totals.y != totals.z: tooltip += " Authored ancestors control inherited disablement."
	_draw_eye(item, EYE if totals.z > 0 else EYE_OFF, tooltip,
		Color("#e8bb68") if mixed else Color.WHITE)
	item.set_tooltip_text(0, tooltip)

func _draw_eye(item: TreeItem, icon: Texture2D, tooltip: String, tint: Color) -> void:
	if item.get_button_count(0) == 0: item.add_button(0, icon, 0, false, tooltip)
	else:
		item.set_button(0, 0, icon)
		item.set_button_tooltip_text(0, 0, tooltip)
	item.set_button_color(0, 0, tint)

func _picked(picked: TreeItem, _column: int, selected_now: bool) -> void:
	if _syncing: return
	var selected := {}
	var item: TreeItem = tree.get_next_selected(null)
	while item != null:
		var row: Dictionary = _projection.rows.get(str(item.get_metadata(0)), {})
		if not row.get("runtime", "").is_empty(): selected[row.runtime] = true
		item = tree.get_next_selected(item)
	var ordered := PackedStringArray()
	for id: String in _selection.ids:
		if selected.has(id) or (_items.has(id) and not _items[id].visible): ordered.append(id)
	for id: String in selected:
		if not ordered.has(id): ordered.append(id)
	var active: String = _projection.rows.get(str(picked.get_metadata(0)), {}).get("runtime", "")
	if selected_now and ordered.has(active):
		ordered.remove_at(ordered.find(active))
		ordered.append(active)
	_selection.select(ordered)

func _sync(reveal: bool = true) -> void:
	_syncing = true
	tree.deselect_all()
	for id: String in _selection.ids:
		var item: TreeItem = _items.get(id)
		if item == null or not item.visible: continue
		item.select(0)
		if reveal and _query.is_empty():
			var parent := item.get_parent()
			while parent != null:
				parent.collapsed = false
				parent = parent.get_parent()
	var active: TreeItem = _items.get(_selection.active_id())
	if reveal and active != null and active.visible: tree.scroll_to_item(active)
	_syncing = false

func _remember_expansion() -> void:
	for item: TreeItem in _rows.values(): _expanded[_mode][item.get_metadata(0)] = item.collapsed
	for item: TreeItem in _categories.values(): _expanded[_mode][item.get_metadata(0)] = item.collapsed

func _filter(query: String) -> void:
	var normalized := query.to_lower().strip_edges()
	if normalized == _query: return
	if _query.is_empty(): _remember_expansion()
	_query = normalized
	_apply_filter()
	_sync(false)

func _apply_filter() -> void:
	var filtering := not _query.is_empty()
	for item: TreeItem in _categories.values():
		item.visible = not filtering
		item.collapsed = _expanded[_mode].get(item.get_metadata(0), false) if not filtering else false
	for key: String in _rows:
		var item: TreeItem = _rows[key]
		item.visible = not filtering
		item.collapsed = _expanded[_mode].get(key, false) if not filtering else false
	if not filtering: return
	for key: String in _rows:
		if not _projection.rows[key].search.contains(_query): continue
		var item: TreeItem = _rows[key]
		while item != null and not item.visible:
			item.visible = true
			item = item.get_parent()

func set_technical_identity(enabled: bool) -> void:
	show_object_uuids = enabled
	for key: String in _rows: _set_tooltip(_rows[key], _projection.rows[key])
