extends PopupPanel

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const THEME = preload("res://scripts/ui/application_theme.tres")

var _appearance: RefCounted
var _button: Button
var _options := {}
var _title: Label
var _ambient: HSlider
var _haze: HSlider
var _haze_label: Label
var _reset: Button

func configure(appearance: RefCounted, anchor: Button, advanced: Callable) -> void:
	_appearance = appearance
	_button = anchor
	theme = THEME.duplicate()
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("#121212")
	panel.border_color = Color("#5d492b")
	panel.set_border_width_all(1)
	panel.set_corner_radius_all(4)
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		panel.set_content_margin(side, 10.0)
	theme.set_stylebox(&"panel", &"PopupPanel", panel)
	preload("res://scripts/ui/window_modes.gd").install_escape(self)
	var layout := VBoxContainer.new()
	layout.custom_minimum_size.x = 280
	layout.add_theme_constant_override("separation", 6)
	add_child(layout)
	_title = Label.new()
	layout.add_child(_title)
	var group := ButtonGroup.new()
	for id: String in Profiles.FACTORY:
		var choice := Button.new()
		choice.text = Profiles.FACTORY[id].label
		choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
		choice.toggle_mode = true
		choice.button_group = group
		choice.pressed.connect(_appearance.select_profile.bind(id))
		layout.add_child(choice)
		_options[id] = choice
	layout.add_child(HSeparator.new())
	_ambient = _slider(layout, "Ambient light", _appearance.set_ambient, 0.01)
	_haze = _slider(layout, "Haze density", _appearance.set_haze, 0.005)
	_haze_label = Label.new()
	_haze_label.add_theme_font_size_override("font_size", 11)
	_haze_label.text = "Quick haze is unavailable for this beam setup."
	layout.add_child(_haze_label)
	_reset = Button.new()
	_reset.text = "Reset adjustments"
	_reset.pressed.connect(_appearance.reset_adjustments)
	layout.add_child(_reset)
	var settings := Button.new()
	settings.text = "Advanced visual settings…"
	settings.pressed.connect(func() -> void:
		hide()
		advanced.call())
	layout.add_child(settings)
	anchor.pressed.connect(_open)
	_appearance.changed.connect(_sync)
	anchor.visibility_changed.connect(func() -> void:
		if not anchor.is_visible_in_tree(): hide())
	popup_hide.connect(func() -> void:
		if is_instance_valid(anchor) and anchor.is_visible_in_tree(): anchor.grab_focus())
	var timer := Timer.new()
	timer.wait_time = 0.15
	timer.timeout.connect(_sync_ambient)
	add_child(timer)
	visibility_changed.connect(func() -> void:
		if visible: timer.start()
		else: timer.stop())

func _open() -> void:
	_sync_controls()
	var pos := _button.get_screen_position() + Vector2(0, _button.size.y + 4)
	reset_size()
	popup(Rect2i(Vector2i(pos), size))

func _slider(parent: Control, label_text: String, action: Callable, increment: float) -> HSlider:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var caption := Label.new()
	caption.text = label_text
	caption.custom_minimum_size.x = 88
	row.add_child(caption)
	var slider := HSlider.new()
	slider.max_value = 1.0
	slider.step = increment
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = label_text
	slider.value_changed.connect(action)
	row.add_child(slider)
	var value := Label.new()
	value.custom_minimum_size.x = 40
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	slider.set_meta("value_label", value)
	return slider

func _sync() -> void:
	if visible: _sync_controls()

func _sync_ambient() -> void:
	_set_value(_ambient, _appearance.ambient(), true)

func _sync_controls() -> void:
	_title.text = "Visual appearance · Modified" if _appearance.is_modified() else "Visual appearance"
	for id: String in _options: _options[id].set_pressed_no_signal(id == _appearance.profile)
	_sync_ambient()
	var medium: String = _appearance.haze_key()
	var available := not medium.is_empty()
	_haze.tooltip_text = ("Vector Prism shaft visibility" if medium == Profiles.SHAFT_HAZE else "Shared fog density") if available else _haze_label.text
	_set_value(_haze, _appearance.haze_ratio(), available)
	_haze.editable = available
	_haze_label.visible = not available
	_reset.disabled = not _appearance.is_modified()

func _set_value(slider: HSlider, fraction: float, available: bool) -> void:
	slider.set_value_no_signal(fraction)
	var value: Label = slider.get_meta("value_label")
	value.text = "%d%%" % roundi(fraction * 100.0) if available else "—"
