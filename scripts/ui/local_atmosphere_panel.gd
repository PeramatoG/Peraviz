extends VBoxContainer

const Settings = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const BOX_EDGES := [0, 1, 0, 2, 0, 4, 1, 3, 1, 5, 2, 3, 2, 6, 3, 7, 4, 5, 4, 6, 5, 7, 6, 7]

var _app: Node3D
var _document: RefCounted
var _snapshot := {}
var _selected := ""
var _available := false
var _region_list: ItemList
var _presets: OptionButton
var _enabled: CheckButton
var _surface_extinction: CheckButton
var _background: SpinBox
var _show_bounds: CheckButton
var _status: Label
var _form: VBoxContainer
var _fields := {}
var _region_buttons: Array[Button] = []
var _tool := OptionButton.new()
var _error := Label.new()
var _handles: Control
var _numbers: Array[Control] = []
var _bounds: MeshInstance3D

func configure(app: Node3D, document: RefCounted) -> void:
	_app = app
	_document = document
	name = "Atmosphere"
	_enabled = CheckButton.new()
	_enabled.text = "Local atmosphere (experimental)"
	add_child(_enabled)
	_enabled.toggled.connect(func(value: bool) -> void: _set_setting("enabled", value))
	_surface_extinction = CheckButton.new()
	_surface_extinction.text = "Scene and surface extinction"
	_surface_extinction.tooltip_text = "Adds depth to scene surfaces, lenses, transparency and projections. Uses the Forward+ fog grid."
	add_child(_surface_extinction)
	_surface_extinction.toggled.connect(func(value: bool) -> void: _set_setting("surface_extinction", value))
	_background = _number(self, "Background shafts", 0.0, 1.0, 0.05)
	_background.tooltip_text = "0 confines shaft visibility to regions. Background extinction uses the Atmospheric Extinction settings."
	_background.value_changed.connect(func(value: float) -> void: _set_setting("background_shaft", value))
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.hide()
	add_child(_error)
	var actions := HBoxContainer.new()
	add_child(actions)
	_presets = OptionButton.new()
	_presets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for label in ["Stage Haze", "Dense Smoke", "Ground Fog"]: _presets.add_item(label)
	actions.add_child(_presets)
	_button(actions, "Add", _add_region)
	_region_list = ItemList.new()
	_region_list.custom_minimum_size.y = 90
	_region_list.tooltip_text = "Select a region to edit its properties."
	_region_list.item_selected.connect(func(index: int) -> void: _select(_region_list.get_item_metadata(index)))
	add_child(_region_list)
	var region_actions := HFlowContainer.new()
	add_child(region_actions)
	_region_buttons = [_button(region_actions, "Duplicate", _duplicate_region), _button(region_actions, "Delete", _delete_region),
		_button(region_actions, "Frame", _frame)]
	_show_bounds = CheckButton.new()
	_show_bounds.text = "Show editing bounds"
	_show_bounds.toggled.connect(func(_value: bool) -> void: _draw_bounds())
	add_child(_show_bounds)
	for label in ["Move", "Resize", "Rotate"]: _tool.add_item(label)
	region_actions.add_child(_tool)
	_handles = preload("res://scripts/ui/atmosphere_handles.gd").new()
	app.app_shell._area.add_child(_handles)
	_handles.configure(self)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_form = VBoxContainer.new()
	_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_form)
	_build_form()
	visibility_changed.connect(_refresh_visibility)
	_document.changed.connect(refresh)
	refresh()

func _build_form() -> void:
	var field := LineEdit.new()
	field.placeholder_text = "Volume name"
	field.max_length = 64
	_form.add_child(field)
	_fields["name"] = field
	var enabled := CheckButton.new()
	enabled.text = "Region enabled"
	_form.add_child(enabled)
	_fields["enabled"] = enabled
	var shape := OptionButton.new()
	shape.add_item("Box")
	shape.add_item("Ground Fog")
	_form.add_child(shape)
	_fields["shape"] = shape
	shape.item_selected.connect(func(_index: int) -> void: _sync_shape())
	for property in [["position_m", "Position", -10000.0, 10000.0, 0.05],
			["rotation_deg", "Rotation", -360.0, 360.0, 1.0], ["size_m", "Size", 0.05, 200.0, 0.05]]:
		var components: Array[Control] = []
		for axis in 3:
			var title: String = "%s %s (%s)" % [str(property[1]), "XYZ"[axis], "°" if property[0] == "rotation_deg" else "m"]
			components.append(_number(_form, title, property[2], property[3], property[4]))
		_fields[property[0]] = components
	_fields["shaft_density"] = _number(_form, "Shaft density", 0.0, 4.0, 0.01)
	_fields["extinction_coefficient"] = _number(_form, "Extinction (m⁻¹)", 0.0, 0.08, 0.001)
	_fields["edge_feather_m"] = _number(_form, "Feather (m)", 0.0, 10.0, 0.05)
	_fields["vertical_falloff"] = _number(_form, "Vertical falloff", 0.25, 8.0, 0.05)
	for key in Settings.FIELD:
		var spec: Array = Settings.FIELD[key]
		_fields[key] = _number(_form, spec[0], spec[1], spec[2], spec[3])
	var actions := HBoxContainer.new()
	_form.add_child(actions)
	_button(actions, "Revert", _load_selected)
	_button(actions, "Apply", _apply_region)

func _number(parent: Control, title: String, lower: float, upper: float, step: float) -> Control:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	if parent == _form:
		var number := preload("res://scripts/ui/atmosphere_number.gd").new()
		number.configure(lower, upper, step)
		row.add_child(number)
		_numbers.append(number)
		return number
	var input := SpinBox.new()
	input.min_value = lower
	input.max_value = upper
	input.step = step
	input.custom_minimum_size.x = 82
	row.add_child(input)
	return input

func _button(parent: Control, title: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = title
	parent.add_child(button)
	button.pressed.connect(action)
	return button

func _refresh_visibility() -> void:
	if not is_inside_tree() or _app == null: return
	refresh()
	_draw_bounds()

func refresh() -> void:
	var can_edit: bool = _document.state().ready and not _app._scene_loading
	var current: Dictionary = _document.local_atmosphere()
	var diagnostics: Dictionary = _app._extinction.diagnostics()
	_status.text = "%d / %d active · %d saved" % [diagnostics.local_atmosphere_active_count, Settings.MAX_ACTIVE, current.regions.size()]
	match diagnostics.local_atmosphere_fallback_reason:
		"active_limit": _status.text += "\nEnable up to four regions with density or extinction."
		"requires_forward_plus", "requires_vector_prism": _status.text += "\nLocal rendering requires Forward+ and Vector Prism."
	_enabled.disabled = not can_edit
	_surface_extinction.disabled = not can_edit
	_background.editable = can_edit
	_presets.disabled = not can_edit
	_presets.get_parent().get_child(1).disabled = not can_edit or current.regions.size() >= Settings.MAX_STORED
	if _snapshot == current and _available == can_edit: return
	_handles.cancel()
	# Changes to the workspace switches must not overwrite unfinished region text.
	var keep_form: bool = _available and can_edit and _snapshot.get("regions") == current.regions
	_available = can_edit
	_snapshot = current
	_enabled.set_pressed_no_signal(current.enabled)
	_surface_extinction.set_pressed_no_signal(current.surface_extinction)
	_background.set_value_no_signal(current.background_shaft)
	if keep_form: return
	_region_list.clear()
	for region in current.regions:
		var index := _region_list.add_item(region.name if region.enabled else region.name + " (disabled)")
		_region_list.set_item_metadata(index, region.id)
		if region.id == _selected: _region_list.select(index)
	_load_selected()
	_draw_bounds()

func _selected_index() -> int:
	for index in _snapshot.get("regions", []).size():
		if _snapshot.regions[index].id == _selected: return index
	return -1

func _select(id: String) -> void:
	_handles.cancel()
	_selected = id
	for index in _region_list.item_count:
		if _region_list.get_item_metadata(index) == id: _region_list.select(index)
	_load_selected()
	_draw_bounds()

func _load_selected() -> void:
	_error.hide()
	var index := _selected_index()
	_form.visible = index >= 0 and _available
	for button in _region_buttons:
		button.disabled = not _form.visible
	if not _form.visible: return
	var row: Dictionary = _snapshot.regions[index]
	_fields.name.text = row.name
	_fields.enabled.set_pressed_no_signal(row.enabled)
	_fields.shape.select(Settings.SHAPES.find(row.shape))
	_display_transform(row)
	for key in ["shaft_density", "extinction_coefficient", "edge_feather_m", "vertical_falloff"] + Settings.FIELD.keys():
		_fields[key].value = row[key]
	_sync_shape()

func _display_transform(row: Dictionary) -> void:
	for key in ["position_m", "rotation_deg", "size_m"]:
		for axis in 3: _fields[key][axis].value = row[key][axis]

func _sync_shape() -> void:
	var ground: bool = _fields.shape.selected == 1
	_fields.vertical_falloff.get_parent().visible = ground
	_fields.upper_m.get_parent().visible = ground
	_fields.position_m[2].get_parent().get_child(0).text = "Base Z (m)" if ground else "Center Z (m)"

func _set_setting(key: String, value: Variant) -> void:
	if not _available: return
	var draft := _snapshot.duplicate(true)
	draft[key] = value
	if not _document.set_local_atmosphere(draft):
		_enabled.set_pressed_no_signal(_snapshot.enabled)
		_surface_extinction.set_pressed_no_signal(_snapshot.surface_extinction)
		_background.set_value_no_signal(_snapshot.background_shaft)

func _add_region() -> void:
	if not _available or _snapshot.regions.size() >= Settings.MAX_STORED: return
	var draft := _snapshot.duplicate(true)
	var bounds: AABB = _app._loaded_bounds if _app._has_loaded_bounds else AABB()
	var row := Settings.create(_presets.selected, bounds)
	draft.regions.append(row)
	_publish_and_select(draft, row.id)

func _duplicate_region() -> void:
	var index := _selected_index()
	if index < 0 or _snapshot.regions.size() >= Settings.MAX_STORED: return
	var draft := _snapshot.duplicate(true)
	var row: Dictionary = draft.regions[index].duplicate(true)
	row.id = Settings.new_id()
	row.name += " copy"
	row.enabled = false
	draft.regions.insert(index + 1, row)
	_publish_and_select(draft, row.id)

func _delete_region() -> void:
	var index := _selected_index()
	if index < 0: return
	var draft := _snapshot.duplicate(true)
	draft.regions.remove_at(index)
	_publish_and_select(draft, "")

func _draft_region() -> Dictionary:
	for number in _numbers:
		if not number.valid():
			_error.text = "%s must be between %s and %s." % [number.get_parent().get_child(0).text, number.lower, number.upper]
			_error.show()
			number.input.grab_focus()
			return {}
	var row: Dictionary = _snapshot.regions[_selected_index()].duplicate(true)
	row.name = _fields.name.text
	row.enabled = _fields.enabled.button_pressed
	row.shape = Settings.SHAPES[_fields.shape.selected]
	for key in ["position_m", "rotation_deg", "size_m"]:
		row[key] = [_fields[key][0].value, _fields[key][1].value, _fields[key][2].value]
	for key in ["shaft_density", "extinction_coefficient", "edge_feather_m", "vertical_falloff"] + Settings.FIELD.keys():
		row[key] = _fields[key].value
	return row

func can_drag() -> bool:
	var row := _draft_region()
	if row.is_empty(): return false
	if row == _snapshot.regions[_selected_index()]: return true
	_error.text = "Apply or revert the pending changes before dragging."
	_error.show()
	return false

func _apply_region() -> void:
	var index := _selected_index()
	if index < 0: return
	var row := _draft_region()
	if row.is_empty(): return
	var draft := _snapshot.duplicate(true)
	draft.regions[index] = row
	if _document.set_local_atmosphere(draft): _load_selected()

func _publish_and_select(value: Dictionary, id: String) -> void:
	if _document.set_local_atmosphere(value): _select(id)

func _frame() -> void:
	var index := _selected_index()
	if index < 0: return
	var row: Dictionary = _snapshot.regions[index]
	var size := Settings.world_size(row)
	_app.camera.focus_on_aabb(Settings.transform(row) * AABB(-size * 0.5, size))

func pick(screen: Vector2) -> bool:
	if not is_visible_in_tree() or not _show_bounds.button_pressed or not _available: return false
	var camera: Camera3D = _app.camera
	var start := camera.project_ray_origin(screen)
	var end := start + camera.project_ray_normal(screen) * camera.far
	var nearest := INF
	var id := ""
	for row in _snapshot.regions:
		var transform := Settings.transform(row)
		var inverse := transform.affine_inverse()
		var size := Settings.world_size(row)
		var hit: Variant = AABB(-size * 0.5, size).intersects_segment(inverse * start, inverse * end)
		if hit is Vector3:
			var distance := start.distance_squared_to(transform * (hit as Vector3))
			if distance < nearest:
				nearest = distance
				id = row.id
	if id.is_empty(): return false
	if id != _selected: _select(id)
	return true

func _draw_bounds(preview: Dictionary = {}) -> void:
	var show_overlay: bool = is_visible_in_tree() and _show_bounds.button_pressed and _available and not _snapshot.regions.is_empty()
	if not show_overlay:
		if is_instance_valid(_bounds): _bounds.hide()
		return
	if not is_instance_valid(_bounds):
		_bounds = MeshInstance3D.new()
		_bounds.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_bounds.top_level = true
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		material.no_depth_test = true
		material.disable_fog = true
		material.vertex_color_use_as_albedo = true
		_bounds.material_override = material
		_bounds.mesh = ImmediateMesh.new()
		_app.add_child(_bounds)
	var lines := _bounds.mesh as ImmediateMesh
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for stored in _snapshot.regions:
		var row: Dictionary = preview if stored.id == _selected and not preview.is_empty() else stored
		var transform := Settings.transform(row)
		var size := Settings.world_size(row)
		var bounds := AABB(-size * 0.5, size)
		for index in BOX_EDGES:
			lines.surface_set_color(Color.GOLD if row.id == _selected else Color(0.35, 0.85, 1.0, 0.45))
			lines.surface_add_vertex(transform * bounds.get_endpoint(index))
	lines.surface_end()
	_bounds.show()
