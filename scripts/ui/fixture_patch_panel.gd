extends VBoxContainer

const NumericStepper = preload("res://scripts/ui/numeric_field_stepper.gd")

const Palette = preload("res://scripts/ui/ui_palette.gd")

var _document: RefCounted
var _selection: SceneSelection
var _rows := VBoxContainer.new()
var _message := Label.new()

func configure(document: RefCounted, selection: SceneSelection) -> void:
	_document = document
	_selection = selection
	var heading := Label.new()
	heading.text = "Patch"
	add_child(heading)
	_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message.add_theme_font_size_override("font_size", 12)
	add_child(_rows)
	add_child(_message)
	_document.changed.connect(refresh)
	_selection.changed.connect(refresh)
	refresh()

# Rebuild compact forms on explicit document/selection events, never per frame.
func refresh() -> void:
	for child in _rows.get_children():
		_rows.remove_child(child)
		child.queue_free()
	visible = not _selection.ids.is_empty()
	_message.text = ""
	if _selection.ids.is_empty(): return
	for id in _selection.ids:
		var node := _selection.node_for(id)
		if node == null or str(node.get_meta("peraviz_type", "")) != "fixture":
			hide()
			return
	if _selection.ids.size() != 1:
		var first: Array = _document.fixture(_selection.ids[0]).get("addresses", [])
		var mixed := false
		for id in _selection.ids: mixed = mixed or _document.fixture(id).get("addresses", []) != first
		_message.text = ("Mixed patches. " if mixed else "Shared patch. ") + "Select one fixture to edit."
		return
	var id: String = _selection.ids[0]
	var info: Dictionary = _document.patch_fixture(id)
	var enabled: bool = info.get("patch_editable", false)
	var entries: Array = info.get("addresses", [])
	var footprints: Dictionary = {}
	for item in info.get("breaks", []): footprints[int(item["break"])] = int(item.footprint)
	if not enabled: _message.text = str(info.get("patch_reason", info.get("reason", "Patch is unavailable")))
	elif entries.is_empty(): _message.text = "Unpatched."
	var missing := footprints.duplicate()
	var show_breaks := entries.size() > 1 or footprints.size() > 1
	for entry in entries:
		var number: int = entry["break"]
		missing.erase(number)
		_add_row(id, entry, enabled, footprints.get(number, 0), show_breaks or number != 0, info.get("clipped", false))
	if not missing.is_empty() and info.get("editable", false):
		_add_missing(id, info.get("dmx_mode", ""), missing)

func _add_row(id: String, entry: Dictionary, enabled: bool, footprint: int, show_break: bool, clipped: bool) -> void:
	var box := VBoxContainer.new()
	_rows.add_child(box)
	var heading := Label.new()
	heading.text = "Footprint: %d slots" % footprint if footprint > 0 else "Footprint: unknown"
	if show_break:
		heading.text = ("MVR break %d · %d slots · Required" % [entry["break"], footprint]) if footprint > 0 else ("MVR break %d · Unused" % entry["break"])
		if footprint == 0 and enabled:
			var remove := Button.new()
			remove.name = "RemoveUnusedBreak"
			remove.text = "Remove"
			remove.tooltip_text = "Remove this unused authored break assignment."
			box.add_child(remove)
			remove.pressed.connect(func() -> void:
				if not await _document.apply_patch(id, entry["break"], 0, 0, "remove"):
					_message.text = _document.patch_error)
	box.add_child(heading)
	var row := HBoxContainer.new()
	box.add_child(row)
	var warning := _add_boundary_warning(box)
	var installed: String = ""
	if clipped and footprint > 0 and int(entry.address) + footprint - 1 > 512:
		installed = "Warning · MVR break %d crosses slot 512. Controls that do not fit are omitted." % entry["break"]
	warning.text = installed
	warning.visible = not installed.is_empty()
	for field in ["universe", "address"]:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(column)
		var caption := Label.new()
		caption.text = field.capitalize()
		column.add_child(caption)
		var input := LineEdit.new()
		input.text = str(entry[field])
		input.max_length = 10
		input.custom_minimum_size.x = 64
		input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		input.editable = enabled
		input.tooltip_text = "Press Enter to apply. Leaving the field discards unconfirmed changes."
		NumericStepper.mount(column, input, 1.0, 0, 1.0, 32768.0 if field == "universe" else 512.0)
		input.text_changed.connect(func(value: String) -> void:
			_message.text = ""
			if field == "address":
				_preview_boundary(warning, value, entry["break"], footprint, int(entry.address), installed))
		var reset := func() -> void:
			input.text = str(entry[field])
			if field == "address":
				warning.text = installed
				warning.visible = not installed.is_empty()
		input.focus_exited.connect(reset)
		input.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
				reset.call()
				input.accept_event()
				input.release_focus())
		input.text_submitted.connect(func(text: String) -> void:
			# Submit only this field; another field's unconfirmed draft never enters a document command.
			var raw := text.strip_edges()
			var maximum := 32768 if field == "universe" else 512
			reset.call()
			if not raw.is_valid_int() or int(raw) < 1 or int(raw) > maximum:
				_message.text = "%s must be a whole number from 1 to %d." % [field.capitalize(), maximum]
				return
			var universe: int = int(raw) if field == "universe" else int(entry.universe)
			var address: int = int(raw) if field == "address" else int(entry.address)
			if not await _document.apply_patch(id, int(entry["break"]), universe, address): _message.text = _document.patch_error
			elif not _document.patch_warnings.is_empty(): _message.text = "\n".join(_document.patch_warnings))

func _add_boundary_warning(parent: VBoxContainer) -> Label:
	var warning := Label.new()
	warning.name = "UniverseBoundaryWarning"
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning.add_theme_font_size_override("font_size", 12)
	warning.add_theme_color_override("font_color", Palette.AMBER)
	warning.hide()
	parent.add_child(warning)
	return warning

func _preview_boundary(warning: Label, value: String, number: int, footprint: int, current: int = 0, installed: String = "") -> void:
	var raw := value.strip_edges()
	var address := int(raw) if raw.is_valid_int() else 0
	warning.text = installed
	if address != current and address >= 1 and address <= 512 and footprint > 0 and address + footprint - 1 > 512:
		warning.text = "Warning · MVR break %d would cross slot 512. Controls that do not fit are omitted unless Auto Span can continue this mode." % number
	warning.visible = not warning.text.is_empty()

func _add_missing(id: String, mode: String, footprints: Dictionary) -> void:
	var inputs: Dictionary = {}
	for number in footprints:
		var box := VBoxContainer.new()
		_rows.add_child(box)
		var label := Label.new()
		label.text = "MVR break %d · %d slots · Required" % [number, footprints[number]]
		box.add_child(label)
		var row := HBoxContainer.new()
		box.add_child(row)
		var universe := LineEdit.new()
		var address := LineEdit.new()
		universe.placeholder_text = "Universe"
		address.placeholder_text = "Address"
		for input in [universe, address]:
			input.custom_minimum_size.x = 60
			input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			input.max_length = 5
			input.text_changed.connect(func(_text: String) -> void: _message.text = "")
			NumericStepper.mount(row, input, 1.0, 0, 1.0, 32768.0 if input == universe else 512.0, 1.0)
		var warning := _add_boundary_warning(box)
		var footprint: int = footprints[number]
		address.text_changed.connect(func(value: String) -> void: _preview_boundary(warning, value, number, footprint))
		inputs[number] = [universe, address]
	var add := Button.new()
	add.text = "Add required assignments"
	_rows.add_child(add)
	add.pressed.connect(func() -> void:
		var assignments: Array = []
		for number in inputs:
			var pair: Array = inputs[number]
			var u: String = pair[0].text.strip_edges()
			var a: String = pair[1].text.strip_edges()
			if not u.is_valid_int() or not a.is_valid_int() or int(u) < 1 or int(u) > 32768 or int(a) < 1 or int(a) > 512:
				_message.text = "MVR break %d needs universe 1–32768 and address 1–512." % number
				return
			assignments.append({"break": number, "universe": int(u), "address": int(a)})
		if not await _document.apply_mode(id, mode, assignments):
			_message.text = _document.mode_error)
