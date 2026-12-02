extends PopupPanel

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const SlotDialog = preload("res://scripts/ui/visual/appearance_slot_dialog.gd")
const RECALL := 100
const THEME = preload("res://scripts/ui/application_theme.tres")

var _appearance: RefCounted
var _button: Button
var _options := {}
var _slot_menus := {}
var _title: Label
var _ambient: HSlider
var _haze: HSlider
var _gains := {}
var _footprint: HSlider
var _reset: Button
var _save_menu: MenuButton
var _dialog: ConfirmationDialog
var _scroll: ScrollContainer
var _layout: VBoxContainer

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
	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.follow_focus = true
	add_child(_scroll)
	_layout = VBoxContainer.new()
	_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout.add_theme_constant_override("separation", 6)
	_scroll.add_child(_layout)
	_title = Label.new()
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_layout.add_child(_title)
	_build_profiles()
	_layout.add_child(HSeparator.new())
	_ambient = _slider("Ambient light", _appearance.set_ambient, 1.0, 0.01)
	_haze = _slider("Haze density", _appearance.set_haze, 1.0, 0.005)
	_gains[Profiles.LENS_GAIN] = _slider("Lens intensity", _appearance.set_gain.bind(Profiles.LENS_GAIN), Profiles.GAINS[Profiles.LENS_GAIN], 0.01)
	_footprint = _slider("Footprint intensity", _set_footprint, Profiles.GAINS[Profiles.FOOTPRINT_GAIN], 0.01)
	_gains[Profiles.BEAM_GAIN] = _slider("Beam intensity", _appearance.set_gain.bind(Profiles.BEAM_GAIN), Profiles.GAINS[Profiles.BEAM_GAIN], 0.01)
	var actions := HBoxContainer.new()
	_layout.add_child(actions)
	_save_menu = MenuButton.new()
	_save_menu.text = "Save appearance as…"
	_save_menu.focus_mode = Control.FOCUS_ALL
	actions.add_child(_save_menu)
	_save_menu.get_popup().index_pressed.connect(func(index: int) -> void:
		_edit_slot(SlotDialog.Action.SAVE, Profiles.CUSTOM_IDS[index]))
	_reset = Button.new()
	_reset.text = "Reset adjustments"
	_reset.pressed.connect(_appearance.reset_adjustments)
	actions.add_child(_reset)
	var settings := Button.new()
	settings.text = "Advanced visual settings…"
	settings.pressed.connect(func() -> void:
		hide()
		advanced.call())
	_layout.add_child(settings)
	_dialog = SlotDialog.new()
	anchor.add_child(_dialog)
	_dialog.configure(_appearance)
	_refresh_slots()
	anchor.pressed.connect(_open)
	_appearance.changed.connect(_sync)
	_appearance.catalog_changed.connect(_refresh_slots)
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

func _build_profiles() -> void:
	var group := ButtonGroup.new()
	_section("Factory profiles")
	var grid := GridContainer.new()
	grid.columns = 2
	_layout.add_child(grid)
	for profile: Dictionary in _appearance.choices():
		if profile.factory: _add_choice(grid, group, profile)
	_section("User profiles")
	for profile: Dictionary in _appearance.choices():
		if profile.factory: continue
		var row := HBoxContainer.new()
		_layout.add_child(row)
		_add_choice(row, group, profile)
		var menu := MenuButton.new()
		menu.text = "More"
		menu.focus_mode = Control.FOCUS_ALL
		menu.tooltip_text = "Manage this Custom profile"
		var id: String = profile.id
		menu.get_popup().id_pressed.connect(_slot_action.bind(id))
		_slot_menus[id] = menu
		row.add_child(menu)

func _section(caption: String) -> void:
	var label := Label.new()
	label.text = caption
	label.add_theme_font_size_override("font_size", 11)
	_layout.add_child(label)

func _add_choice(parent: Container, group: ButtonGroup, profile: Dictionary) -> void:
	var choice := Button.new()
	choice.text = profile.name
	choice.alignment = HORIZONTAL_ALIGNMENT_LEFT
	choice.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	choice.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	choice.toggle_mode = true
	choice.button_group = group
	choice.pressed.connect(_choose.bind(profile.id))
	if profile.factory: choice.tooltip_text = "Read-only factory profile"
	parent.add_child(choice)
	_options[profile.id] = choice

func _choose(id: String) -> void:
	if id in Profiles.CUSTOM_IDS and _appearance.slot(id).is_empty():
		_edit_slot(SlotDialog.Action.SAVE, id)
	else:
		_appearance.select_profile(id)
		_sync_controls()

func _edit_slot(action: SlotDialog.Action, id: String) -> void:
	hide()
	_dialog.open_for(action, id)

func _slot_action(action: int, id: String) -> void:
	if action == RECALL:
		_appearance.select_profile(id, true)
	else:
		_edit_slot(action as SlotDialog.Action, id)

func _refresh_slots() -> void:
	var destination := _save_menu.get_popup()
	destination.clear()
	for profile: Dictionary in _appearance.choices():
		if profile.factory: continue
		var choice: Button = _options[profile.id]
		choice.text = profile.name if profile.populated else profile.name + " · Empty"
		choice.tooltip_text = profile.name if profile.populated else "Save the current appearance to " + profile.name
		destination.add_item(choice.text)
		var menu: PopupMenu = _slot_menus[profile.id].get_popup()
		menu.clear()
		menu.add_item("Save current appearance here…", SlotDialog.Action.SAVE)
		if profile.populated:
			menu.add_item("Recall saved global profile", RECALL)
			menu.add_item("Rename…", SlotDialog.Action.RENAME)
			menu.add_item("Clear…", SlotDialog.Action.CLEAR)

func _open() -> void:
	_sync_controls()
	var pos := _button.get_screen_position() + Vector2(0, _button.size.y + 4)
	var parent_window := _button.get_window()
	var bounds := Rect2i(Vector2i.ZERO, parent_window.size)
	if not parent_window.gui_embed_subwindows:
		var usable := DisplayServer.screen_get_usable_rect(parent_window.current_screen)
		bounds = Rect2i(parent_window.position, parent_window.size).intersection(usable)
		if not bounds.has_area(): bounds = usable
	var content := Vector2i(_layout.get_combined_minimum_size().ceil())
	var preferred := Vector2i(maxi(350, content.x + 30), content.y + 22)
	var fitted := Vector2i(mini(preferred.x, bounds.size.x), mini(preferred.y, maxi(1, bounds.size.y - 16)))
	pos.x = clampf(pos.x, bounds.position.x, bounds.end.x - fitted.x)
	pos.y = clampf(pos.y, bounds.position.y, bounds.end.y - fitted.y)
	popup(Rect2i(Vector2i(pos), fitted))

func _slider(label_text: String, action: Callable, maximum: float, step_size: float) -> HSlider:
	var row := HBoxContainer.new()
	_layout.add_child(row)
	var caption := Label.new()
	caption.text = label_text
	caption.custom_minimum_size.x = 112
	row.add_child(caption)
	var slider := HSlider.new()
	slider.max_value = maximum
	slider.step = step_size
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.tooltip_text = label_text
	slider.value_changed.connect(action)
	row.add_child(slider)
	var value := Label.new()
	value.custom_minimum_size.x = 46
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value)
	slider.set_meta("value_label", value)
	return slider

func _set_footprint(value: float) -> void:
	var key: String = _appearance.footprint_gain_key()
	if not key.is_empty(): _appearance.set_gain(value, key)

func _sync() -> void:
	if visible: _sync_controls()

func _sync_ambient() -> void:
	_set_value(_ambient, _appearance.ambient(), true, true)

func _sync_controls() -> void:
	var selected: String = _appearance.display_name()
	_title.text = selected + (" · Modified" if _appearance.is_modified() else "")
	_title.tooltip_text = _title.text
	var detached: bool = _appearance.is_detached()
	for id: String in _options:
		_options[id].set_pressed_no_signal(id == _appearance.profile and not detached)
	_sync_ambient()
	var medium: String = _appearance.haze_key()
	_haze.tooltip_text = ("Vector Prism shaft visibility" if medium == Profiles.SHAFT_HAZE else "Shared fog density") if not medium.is_empty() else "Haze is unavailable for this beam setup"
	_set_value(_haze, _appearance.haze_ratio(), not medium.is_empty(), true)
	var independent: bool = _appearance.has_independent_beam_gain()
	_gains[Profiles.BEAM_GAIN].tooltip_text = "Beam intensity" if independent else "Native fog uses the realtime lights and has no separate shaft gain"
	_set_value(_gains[Profiles.BEAM_GAIN], _appearance.gain(Profiles.BEAM_GAIN), independent)
	_set_value(_gains[Profiles.LENS_GAIN], _appearance.gain(Profiles.LENS_GAIN), true)
	var footprint_key: String = _appearance.footprint_gain_key()
	_footprint.tooltip_text = "Footprint intensity is unavailable for this optical backend" if footprint_key.is_empty() else (
		"Experimental realtime light intensity" if footprint_key == Profiles.SPOT_GAIN else "Footprint / surface intensity")
	_set_value(_footprint, _appearance.gain(footprint_key), not footprint_key.is_empty())
	_reset.disabled = not _appearance.is_modified()

func _set_value(slider: HSlider, gain: float, available: bool, percentage: bool = false) -> void:
	slider.set_value_no_signal(gain)
	slider.editable = available
	var value: Label = slider.get_meta("value_label")
	value.text = ("%d%%" % roundi(gain * 100.0) if percentage else "%.2f" % gain) if available else "—"
