extends HBoxContainer

signal edited
signal finished

# Preserve exact values when the formatted display has not been edited.
var input := LineEdit.new()
var lower: float
var upper: float
var step: float
var _exact := 0.0
var _display := ""
var value: float:
	get:
		if input.text == _display: return _exact
		var token := input.text.strip_edges().replace(",", ".")
		if not token.right(1).is_valid_int() or not token.is_valid_float(): return NAN
		return token.to_float()
	set(number):
		_exact = number
		_display = String.num(number, 8)
		input.text = _display

func configure(minimum: float, maximum: float, increment: float) -> void:
	lower = minimum
	upper = maximum
	step = increment
	input.custom_minimum_size.x = 78
	input.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(input)
	input.text_changed.connect(func(_text: String) -> void: edited.emit())
	input.text_submitted.connect(func(_text: String) -> void: input.release_focus())
	input.focus_exited.connect(func() -> void: finished.emit())
	for sign_value: int in [-1, 1]:
		var button := Button.new()
		button.text = "−" if sign_value < 0 else "+"
		button.pressed.connect(_increment.bind(sign_value))
		add_child(button)

func set_editable(enabled: bool) -> void:
	input.editable = enabled
	for child in get_children():
		if child is Button: child.disabled = not enabled

func valid() -> bool:
	return is_finite(value) and value >= lower and value <= upper

func _increment(direction: int) -> void:
	if not valid(): return
	value = clampf(value + direction * step, lower, upper)
	edited.emit()
