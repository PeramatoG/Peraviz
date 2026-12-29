extends RefCounted

# Step the existing draft and let the field's normal confirmation validate and publish it.
static func mount(parent: Container, field: LineEdit, step: float, decimals: int, minimum: float, maximum: float, empty_value: float = NAN) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 1)
	parent.add_child(row)
	field.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(field)
	var buttons := VBoxContainer.new()
	buttons.add_theme_constant_override("separation", 0)
	row.add_child(buttons)
	var format := "%%.%df" % decimals
	var adjust := func(direction: int) -> void:
		if not field.editable: return
		var raw := field.text.strip_edges()
		var numeric := raw.is_valid_int() if decimals == 0 else raw.is_valid_float()
		if not numeric and (not raw.is_empty() or not is_finite(empty_value)): return
		var value := raw.to_float() if numeric else empty_value
		if not is_finite(value): return
		var next := clampf(value + (direction * step if numeric else 0.0), minimum, maximum)
		field.grab_focus()
		field.text = format % next
		field.caret_column = field.text.length()
		field.text_changed.emit(field.text)
	for direction in [1, -1]:
		var button := Button.new()
		button.name = "Increase" if direction > 0 else "Decrease"
		button.text = "▴" if direction > 0 else "▾"
		button.tooltip_text = ("Increase by " if direction > 0 else "Decrease by ") + (format % step)
		button.focus_mode = Control.FOCUS_NONE
		button.disabled = not field.editable
		button.custom_minimum_size.x = 15
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 9)
		for style in ["normal", "hover", "pressed", "disabled"]:
			var background := StyleBoxFlat.new()
			background.bg_color = Color(1, 1, 1, 0.16 if style in ["hover", "pressed"] else 0.05)
			button.add_theme_stylebox_override(style, background)
		buttons.add_child(button)
		button.pressed.connect(adjust.bind(direction))
	field.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventKey and event.pressed and event.keycode in [KEY_UP, KEY_DOWN]:
			field.accept_event()
			adjust.call(1 if event.keycode == KEY_UP else -1))
