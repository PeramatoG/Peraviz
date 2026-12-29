extends VBoxContainer

const Registry = preload("res://scripts/runtime/performance_parameters.gd")
var _service: RefCounted
var _profile := OptionButton.new()
var _status := Label.new()
var _controls := {}
var _effective := {}

func configure(service: RefCounted) -> void:
	_service = service
	name = tr("Performance")
	var toolbar := HBoxContainer.new()
	add_child(toolbar)
	_profile.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for profile in Registry.PROFILES: _profile.add_item(tr(Registry.PROFILES[profile]))
	_profile.item_selected.connect(func(index: int) -> void: _service.select_profile(Registry.PROFILES.keys()[index]))
	toolbar.add_child(_profile)
	var reset := Button.new()
	reset.icon = get_theme_icon("reload", "EditorIcons") if has_theme_icon("reload", "EditorIcons") else null
	if reset.icon == null: reset.text = "↺"
	reset.tooltip_text = tr("Reset selected performance preset")
	reset.pressed.connect(_service.reset_profile)
	toolbar.add_child(reset)
	add_child(_status)
	_status.tooltip_text = tr("Local presets affect rendering on this computer. The show retains its authored visual settings.")
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	var fields := VBoxContainer.new()
	fields.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(fields)
	var group := ""
	for key in Registry.PARAMETERS:
		var descriptor: Dictionary = Registry.PARAMETERS[key]
		if group != descriptor.group:
			group = descriptor.group
			var heading := Label.new()
			heading.text = tr(group)
			fields.add_child(heading)
		var row := HBoxContainer.new()
		fields.add_child(row)
		var label := Label.new()
		label.text = tr(descriptor.label)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var option := OptionButton.new()
		option.add_item(tr("Inherit"))
		for value in descriptor.values: option.add_item(_format(key, value))
		option.item_selected.connect(func(index: int) -> void:
			var value: Variant = descriptor.values[index - 1] if index > 0 else null
			_service.edit(key, value))
		row.add_child(option)
		var effective := Label.new()
		effective.custom_minimum_size.x = 130
		effective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		row.add_child(effective)
		_controls[key] = option
		_effective[key] = effective
	_service.snapshot_changed.connect(refresh)
	refresh()

func refresh() -> void:
	var state: Dictionary = _service.snapshot()
	if state.is_empty(): return
	_profile.select(Registry.PROFILES.keys().find(state.profile))
	_status.text = tr("Modified preset · Saved on this computer") if state.modified else tr("Factory preset · Saved on this computer")
	for key in Registry.PARAMETERS:
		var row: Dictionary = state.parameters[key]
		var option: OptionButton = _controls[key]
		option.select(Registry.PARAMETERS[key].values.find(row.requested) + 1)
		option.disabled = row.source == "command_line"
		var label: Label = _effective[key]
		var reason := reason_label(row.source)
		label.text = "%s · %s" % [_format(key, row.effective), reason]
		label.tooltip_text = tr("Effective %s. Authored or inherited %s. %s.") % [_format(key, row.effective), _format(key, row.authored), reason]
		option.tooltip_text = label.tooltip_text

static func reason_label(source: String) -> String:
	match source:
		"project": return "Project"
		"local_baseline": return "Local baseline"
		"preset": return "Preset"
		"command_line": return "Command line"
		"temporary": return "Temporary override"
		"requires_rd": return "Unavailable in Compatibility"
		"requires_forward_plus", "smaa_requires_forward_plus": return "Requires Forward+"
		"requires_vector_prism": return "Requires Vector Prism"
	return source

func _format(key: String, value: Variant) -> String:
	if value == null: return tr("Inherit")
	var descriptor: Dictionary = Registry.PARAMETERS[key]
	var index: int = descriptor.values.find(value)
	if descriptor.has("labels") and index >= 0: return tr(descriptor.labels[index])
	match key:
		"fps": return tr("Unlimited") if int(value) == 0 else "%d FPS" % int(value)
		"scale": return "%s%%" % value
	if descriptor.owner == "permission": return tr("Yes") if value else tr("No")
	return str(value)
