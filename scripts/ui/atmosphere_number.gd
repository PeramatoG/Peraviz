extends HBoxContainer

# Keep the raw draft until Apply, independently of focus order and arrow steps.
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
		return token.to_float() if token.is_valid_float() else NAN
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
	for sign_value: int in [-1, 1]:
		var button := Button.new()
		button.text = "−" if sign_value < 0 else "+"
		button.pressed.connect(_increment.bind(sign_value))
		add_child(button)

func valid() -> bool:
	return is_finite(value) and value >= lower and value <= upper

func _increment(direction: int) -> void:
	if valid(): value = clampf(value + direction * step, lower, upper)
