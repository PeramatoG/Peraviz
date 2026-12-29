extends VBoxContainer

const NumericStepper = preload("res://scripts/ui/numeric_field_stepper.gd")

var _document: RefCounted
var _selection: SceneSelection
var _space := OptionButton.new()
var _reason := Label.new()
var _inputs: Array[LineEdit] = []
var _confirmed: PackedStringArray = []
var _coordinates := VBoxContainer.new()

func configure(document: RefCounted, selection: SceneSelection) -> void:
	_document = document
	_selection = selection
	var heading := HBoxContainer.new()
	add_child(heading)
	var title := Label.new()
	title.text = "Transform"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(title)
	_space.add_item("World")
	_space.add_item("Parent local")
	_space.tooltip_text = "MVR axes. Parent local uses the parent coordinate frame."
	heading.add_child(_space)
	add_child(_coordinates)
	for is_rotation in [false, true]:
		var label := Label.new()
		label.text = "Rotation (°)" if is_rotation else "Position (m)"
		_coordinates.add_child(label)
		var row := HBoxContainer.new()
		_coordinates.add_child(row)
		for axis in range(3):
			var column := VBoxContainer.new()
			column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(column)
			var axis_label := Label.new()
			axis_label.text = ["X", "Y", "Z"][axis]
			column.add_child(axis_label)
			var field := LineEdit.new()
			var index := _inputs.size()
			_inputs.append(field)
			field.custom_minimum_size.x = 49.0
			field.max_length = 32
			field.placeholder_text = "Mixed"
			field.tooltip_text = "Enter applies. Use the arrows to adjust an entered value. Escape or leaving discards the draft."
			NumericStepper.mount(column, field, 1.0 if is_rotation else 0.01, 1 if is_rotation else 3, -1e12, 1e12)
			field.text_submitted.connect(_submit.bind(index))
			field.focus_exited.connect(_reset.bind(index))
			field.gui_input.connect(_field_input.bind(index))
	_reason.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_reason)
	_space.item_selected.connect(func(_index: int) -> void: refresh())
	_selection.changed.connect(refresh)
	_document.changed.connect(refresh)
	refresh()

func refresh() -> void:
	visible = not _selection.ids.is_empty()
	if not visible: return
	var world := _space.selected == 0
	var values: Array[PackedFloat64Array] = []
	_reason.text = ""
	for id in _selection.ids:
		var info: Dictionary = _document.object_transform(id, world)
		if not info.get("editable", false):
			_reason.text = str(info.get("reason", "Placement unavailable."))
			break
		values.append(info.components)
	_coordinates.visible = _reason.text.is_empty()
	_reason.visible = not _reason.text.is_empty()
	if not _coordinates.visible: return
	_confirmed.clear()
	for index in range(6):
		var pattern := "%.3f" if index < 3 else "%.1f"
		var value := _format_component(pattern, values[0][index], index)
		for components in values:
			if _format_component(pattern, components[index], index) != value:
				value = ""
				break
		_confirmed.append(value)
		_inputs[index].text = value

func _format_component(pattern: String, value: float, index: int) -> String:
	var precision := 0.0005 if index < 3 else 0.05
	return pattern % (0.0 if absf(value) < precision else value)

func _reset(index: int) -> void:
	if index < _confirmed.size():
		_inputs[index].text = _confirmed[index]

# A viewport or label click may leave a LineEdit focused. End its draft without consuming the click.
func _input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT:
		return
	var field := get_viewport().gui_get_focus_owner() as LineEdit
	if field == null or not _inputs.has(field):
		return
	var row := field.get_parent() as Control
	var local_position: Vector2 = row.get_global_transform_with_canvas().affine_inverse() * event.position
	if not Rect2(Vector2.ZERO, row.size).has_point(local_position):
		field.release_focus()

func _field_input(event: InputEvent, index: int) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		_reset(index)
		_inputs[index].accept_event()
		_inputs[index].release_focus()

func _submit(text: String, index: int) -> void:
	var raw := text.strip_edges()
	_reason.hide()
	_reset(index)
	if raw == _confirmed[index]: return
	if not raw.is_valid_float() or not is_finite(raw.to_float()):
		_reason.text = "Enter a finite number."
		_reason.show()
		return
	var committed: bool = await _document.apply_transform_component(
		_selection.ids, _space.selected == 0, index >= 3, index % 3, raw.to_float())
	if not committed:
		_reason.text = _document.transform_error
		_reason.show()
