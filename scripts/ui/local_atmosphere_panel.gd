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
var _background: Control
var _show_bounds: CheckButton
var _status: Label
var _form: VBoxContainer
var _fields := {}
var _add_buttons: Array[Button] = []
var _region_buttons: Array[Button] = []
var _tool := OptionButton.new()
var _error := Label.new()
var _handles: Control
var _publishing := false
var _gesture := 0
var _last_control: Control
var _last_edit := 0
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
	_surface_extinction.text = "Native volumetric fog (higher cost)"
	_surface_extinction.tooltip_text = "Adds depth to scene surfaces, lenses, transparency and projections. Uses the Forward+ fog grid."
	add_child(_surface_extinction)
	_surface_extinction.toggled.connect(func(value: bool) -> void: _set_setting("surface_extinction", value))
	_background = _number(self, "Background shafts", 0.0, 1.0, 0.05)
	_background.tooltip_text = "0 confines shaft visibility to regions. Background extinction uses the Atmospheric Extinction settings."
	_connect_number(_background, "background_shaft", -1)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.hide()
	add_child(_error)
	var actions := HFlowContainer.new()
	add_child(actions)
	_presets = OptionButton.new()
	_presets.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for label in ["Stage Haze", "Dense Smoke", "Ground Fog"]: _presets.add_item(label)
	actions.add_child(_presets)
	var add := _button(actions, "Add", _add_region)
	add.tooltip_text = "Ground Fog enables local atmosphere with a lightweight layer. Other presets retain the current switches."
	var visible_fog := _button(actions, "Add + enable native fog", _add_region.bind(true))
	visible_fog.tooltip_text = "Add and enable local atmosphere and Forward+ surface extinction for all enabled regions."
	_add_buttons = [add, visible_fog]
	visible_fog.hide()
	_presets.item_selected.connect(func(index: int) -> void: visible_fog.visible = index == 1)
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
	_app._extinction.local_effective_changed.connect(_refresh_status)
	refresh()

func _build_form() -> void:
	var field := LineEdit.new()
	field.placeholder_text = "Volume name"
	field.max_length = 64
	_form.add_child(field)
	_fields["name"] = field
	field.text_changed.connect(func(value: String) -> void: _edit("name", value, field))
	field.focus_exited.connect(_finish_edit)
	field.text_submitted.connect(func(_text: String) -> void: field.release_focus())
	var enabled := CheckButton.new()
	enabled.text = "Region enabled"
	_form.add_child(enabled)
	_fields["enabled"] = enabled
	enabled.toggled.connect(func(value: bool) -> void: _edit("enabled", value))
	var shape := OptionButton.new()
	shape.add_item("Box")
	shape.add_item("Ground Fog")
	_form.add_child(shape)
	_fields["shape"] = shape
	shape.item_selected.connect(func(index: int) -> void:
		_edit("shape", Settings.SHAPES[index])
		_sync_shape())
	var layer := CheckButton.new()
	layer.text = "Lightweight ground layer"
	layer.tooltip_text = "Uses opaque scene depth. Turn off for shafts only. Native volumetric fog takes precedence."
	_form.add_child(layer)
	_fields["ground_layer"] = layer
	layer.toggled.connect(func(value: bool) -> void:
		_edit("ground_layer", value)
		_sync_shape())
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
	_fields.bank_margin_m.input.tooltip_text = "Soft spill beyond each horizontal edge of the editing box. Zero keeps the original bounds."
	_fields.bank_density.input.tooltip_text = "Multiplies extinction in this bank. Higher values hide more of the floor."
	_fields.light_pickup.input.tooltip_text = "Multiplies colored shaft density in this bank. Zero keeps ambient fill."
	for key in _fields:
		var control: Variant = _fields[key]
		if control is Array:
			for axis in 3: _connect_number(control[axis], key, axis)
		elif key not in ["name", "enabled", "shape", "ground_layer"]:
			_connect_number(control, key, -1)

func _connect_number(number: Control, key: String, axis: int) -> void:
	number.edited.connect(func() -> void:
		if number.valid():
			_error.hide()
			_edit(key, number.value, number, axis)
		else:
			_error.text = "Enter a number from %s to %s." % [number.lower, number.upper]
			_error.show())
	number.finished.connect(_finish_edit)

func _number(parent: Control, title: String, lower: float, upper: float, step: float) -> Control:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var label := Label.new()
	label.text = title
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var number := preload("res://scripts/ui/atmosphere_number.gd").new()
	number.configure(lower, upper, step)
	row.add_child(number)
	return number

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
	_update_status(current)
	_enabled.disabled = not can_edit
	_surface_extinction.disabled = not can_edit
	_background.set_editable(can_edit)
	_presets.disabled = not can_edit
	for button in _add_buttons: button.disabled = not can_edit or current.regions.size() >= Settings.MAX_STORED
	if _snapshot == current and _available == can_edit: return
	_handles.cancel()
	if _publishing:
		_snapshot = current
		var index := _selected_index()
		if index >= 0:
			var row: Dictionary = current.regions[index]
			_region_list.set_item_text(index, row.name if row.enabled else row.name + " (disabled)")
		_draw_bounds()
		return
	_last_control = null
	_available = can_edit
	_snapshot = current
	_enabled.set_pressed_no_signal(current.enabled)
	_surface_extinction.set_pressed_no_signal(current.surface_extinction)
	_background.value = current.background_shaft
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
	_last_control = null
	_update_status(_snapshot)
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
	_fields.ground_layer.set_pressed_no_signal(row.ground_layer)
	_display_transform(row)
	for key in ["shaft_density", "extinction_coefficient", "edge_feather_m", "vertical_falloff"] + Settings.FIELD.keys():
		_fields[key].value = row[key]
	_sync_shape()

func _display_transform(row: Dictionary) -> void:
	for key in ["position_m", "rotation_deg", "size_m"]:
		for axis in 3: _fields[key][axis].value = row[key][axis]

func _sync_shape() -> void:
	var ground: bool = _fields.shape.selected == 1
	_fields.ground_layer.visible = ground
	_fields.ground_layer.disabled = _snapshot.surface_extinction
	for key in ["bank_margin_m", "bank_density", "light_pickup"]:
		_fields[key].get_parent().visible = ground and _fields.ground_layer.button_pressed and not _snapshot.surface_extinction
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
		_background.value = _snapshot.background_shaft

func _add_region(visible_fog := false) -> void:
	if not _available or _snapshot.regions.size() >= Settings.MAX_STORED: return
	var draft := _snapshot.duplicate(true)
	var bounds: AABB = _app._loaded_bounds if _app._has_loaded_bounds else AABB()
	var row := Settings.create(_presets.selected, bounds)
	if row.ground_layer or visible_fog: draft.enabled = true
	if visible_fog:
		draft.surface_extinction = true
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

func _finish_edit() -> void:
	_last_control = null
	if is_inside_tree() and not _publishing and not _snapshot.is_empty():
		_background.value = _snapshot.background_shaft
		_load_selected()

func _edit(key: String, value: Variant, control: Control = null, axis := -1) -> void:
	var index := _selected_index()
	if not _available or _publishing: return
	var draft := _snapshot.duplicate(true)
	if key == "background_shaft":
		draft[key] = value
	elif index < 0:
		return
	elif axis >= 0:
		draft.regions[index][key][axis] = value
	else:
		draft.regions[index][key] = value
	# Publish synchronously so save, selection and history never race a timer.
	var now := Time.get_ticks_usec()
	if control == null or control != _last_control or now - _last_edit > 800000:
		_gesture += 1
	_last_control = control
	_last_edit = now
	_publishing = true
	var accepted: bool = _document.set_local_atmosphere(draft, _gesture if control != null else 0)
	_publishing = false
	if not accepted: _finish_edit()

func _refresh_status() -> void:
	if is_visible_in_tree() and not _publishing: _update_status(_document.local_atmosphere())

func _update_status(current: Dictionary) -> void:
	var local: RefCounted = _app._extinction._local
	var state := "Select a region"
	for row in current.regions:
		if row.id != _selected: continue
		if not current.enabled or not row.enabled: state = "Disabled"
		elif not local.fallback.is_empty():
			match local.fallback:
				"active_limit": state = "Inactive · more than four active regions"
				"missing_scene": state = "Inactive · no scene"
				_: state = "Unsupported · requires Forward+ and Vector Prism"
		elif local.diagnostic_suppress: state = "Suppressed by diagnostics"
		elif local.has_layer(row.id): state = "Active · lightweight ground layer"
		elif local.has_volume(row.id): state = "Active · scene and surface extinction"
		elif local.active_count > 0 and row.shaft_density > 0.0: state = "Active · shafts only"
		else: state = "Inactive · no effective density"
		if current.enabled and row.enabled and local.diagnostic_suppress_surface:
			state += " · surface suppressed by diagnostics"
		if row.shape == "ground_fog": state += "\nSet Base Z to the stage floor."
		if row.shaft_density == 0.0: state += "\nShaft density is zero."
		if row.variation == 0.0: state += "\nMotion requires variation."
		break
	_status.text = "%d / %d active · %d saved\n%s" % [local.active_count, Settings.MAX_ACTIVE, current.regions.size(), state]

func _publish_and_select(value: Dictionary, id: String) -> void:
	if _document.set_local_atmosphere(value): _select(id)

func _frame() -> void:
	var index := _selected_index()
	if index < 0: return
	var row: Dictionary = _snapshot.regions[index]
	var extent := Settings.world_size(row)
	_app.camera.focus_on_aabb(Settings.transform(row) * AABB(-extent * 0.5, extent))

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
		var extent := Settings.world_size(row)
		var hit: Variant = AABB(-extent * 0.5, extent).intersects_segment(inverse * start, inverse * end)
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
		var line_material := StandardMaterial3D.new()
		line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		line_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		line_material.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		line_material.no_depth_test = true
		line_material.disable_fog = true
		line_material.vertex_color_use_as_albedo = true
		_bounds.material_override = line_material
		_bounds.mesh = ImmediateMesh.new()
		_app.add_child(_bounds)
	var lines := _bounds.mesh as ImmediateMesh
	lines.clear_surfaces()
	lines.surface_begin(Mesh.PRIMITIVE_LINES)
	for stored in _snapshot.regions:
		var row: Dictionary = preview if stored.id == _selected and not preview.is_empty() else stored
		var transform := Settings.transform(row)
		var extent := Settings.world_size(row)
		var bounds := AABB(-extent * 0.5, extent)
		for index in BOX_EDGES:
			lines.surface_set_color(Color.GOLD if row.id == _selected else Color(0.35, 0.85, 1.0, 0.45))
			lines.surface_add_vertex(transform * bounds.get_endpoint(index))
	lines.surface_end()
	_bounds.show()
