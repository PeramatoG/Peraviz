extends Node

const Gizmo = preload("res://scripts/ui/transform_tools/gizmo.gd")
const Drag = preload("res://scripts/ui/transform_tools/drag.gd")
const WORLD_AXES := Basis(Vector3.RIGHT, Vector3.FORWARD, Vector3.UP)
const AXIS_LABELS := ["X", "Y", "Z", "YZ", "XZ", "XY", "View"]
enum Tool { SELECT, MOVE, ROTATE }
enum Pivot { CENTER, ACTIVE, INDIVIDUAL }

var _shell: Node
var _owner: Node3D
var _camera: Camera3D
var _document: RefCounted
var _selection: SceneSelection
var _preferences: UserPreferences
var _overlay: Control
var _buttons: Array[Button]
var _settings: HBoxContainer
var _tool := Tool.SELECT
var _pivot_mode := Pivot.CENTER
var _local := false
var _pivot := Vector3.ZERO
var _axes := WORLD_AXES
var _ids := PackedStringArray()
var _drag: RefCounted
var _scene_generation := -1
var _runtime_generation := -1
var _document_instance: RefCounted
var _revision := -1
var _view: Array = []
var _control_snap := false
var _queued := false
var _sample_valid := true
var _candidate: Array = []
var _delta := Vector3.ZERO
var _angle := 0.0
var _applied := false
var _notice := ""

func configure(shell: Node, scene_owner: Node3D, document: RefCounted, selection: SceneSelection,
		preferences: UserPreferences, buttons: Array[Button]) -> void:
	_shell = shell
	_owner = scene_owner
	_camera = scene_owner.camera
	_document = document
	_selection = selection
	_preferences = preferences
	_buttons = buttons
	_overlay = Gizmo.new()
	_overlay.name = "TransformGizmo"
	_shell._area.add_child(_overlay)
	_shell._area.move_child(_overlay, 0)
	_overlay.hide()
	for index in _buttons.size():
		_buttons[index].toggled.connect(_toggle.bind(index))
	_add_settings(_shell._toolbar)
	_selection.changed.connect(_refresh_frame)
	_document.changed.connect(_refresh_frame)
	_owner.get_window().focus_exited.connect(cancel)
	_refresh_frame()

func _toggle(enabled: bool, index: int) -> void:
	if enabled:
		set_tool(index)
	elif index == _tool:
		if index == Tool.SELECT:
			# Preserve the Select toggle's orbit-only state.
			_shell._set_selection_enabled(false)
		else:
			set_tool(Tool.SELECT)

func set_tool(index: int) -> void:
	cancel()
	_tool = index as Tool
	for i in _buttons.size(): _buttons[i].set_pressed_no_signal(i == _tool)
	_shell._set_selection_enabled(true)
	_refresh_frame()

func _add_settings(toolbar: Control) -> void:
	_settings = HBoxContainer.new()
	toolbar.add_child(_settings)
	var orientation := OptionButton.new()
	for option in ["World", "Local"]: orientation.add_item(option)
	orientation.tooltip_text = "Manipulation axes. Local follows the active object's authored orientation."
	_settings.add_child(orientation)
	orientation.item_selected.connect(func(index: int) -> void:
		_local = index == 1
		_refresh_frame())
	var pivot := OptionButton.new()
	for option in ["Selection center", "Active object", "Individual origins"]: pivot.add_item(option)
	pivot.tooltip_text = "Rotation pivot"
	_settings.add_child(pivot)
	pivot.item_selected.connect(func(index: int) -> void:
		_pivot_mode = index as Pivot
		_refresh_frame())
	var snap := CheckButton.new()
	snap.text = "Snap"
	snap.button_pressed = _preferences.transform_snap
	snap.tooltip_text = "Snap the drag delta. Hold Ctrl to invert snapping while dragging."
	_settings.add_child(snap)
	snap.toggled.connect(func(enabled: bool) -> void:
		_preferences.transform_snap = enabled
		_preferences.save_to_disk())
	var increments := MenuButton.new()
	increments.text = "Increments"
	_settings.add_child(increments)
	var popup := increments.get_popup()
	var move_steps := [0.001, 0.01, 0.05, 0.1, 0.25, 0.5, 1.0]
	var rotate_steps := [1.0, 5.0, 10.0, 15.0, 30.0, 45.0, 90.0]
	for i in move_steps.size(): popup.add_item("%s m" % move_steps[i], i)
	popup.add_separator()
	for i in rotate_steps.size(): popup.add_item("%s°" % rotate_steps[i], 10 + i)
	popup.add_separator()
	popup.add_item("Custom increments…", 20)
	var custom := ConfirmationDialog.new()
	custom.title = "Transform snapping"
	var fields := VBoxContainer.new()
	custom.add_child(fields)
	var inputs: Array[LineEdit] = []
	for title in ["Move increment (m)", "Rotate increment (°)"]:
		var caption := Label.new()
		caption.text = title
		fields.add_child(caption)
		var input := LineEdit.new()
		inputs.append(input)
		fields.add_child(input)
	var error := Label.new()
	fields.add_child(error)
	custom.dialog_hide_on_ok = false
	_owner.add_child(custom)
	custom.confirmed.connect(func() -> void:
		var move := inputs[0].text.to_float()
		var rotate := inputs[1].text.to_float()
		if not inputs[0].text.is_valid_float() or not inputs[1].text.is_valid_float() or not _preferences.set_transform_increments(move, rotate):
			error.text = "Enter a move step between 0.00000001 and 1e9 m, and an angle up to 360°."
			return
		_preferences.save_to_disk()
		custom.hide())
	popup.id_pressed.connect(func(id: int) -> void:
		if id == 20:
			cancel()
			inputs[0].text = str(_preferences.transform_move_step)
			inputs[1].text = str(_preferences.transform_rotate_step)
			error.text = ""
			custom.popup_centered()
		else:
			var move: float = move_steps[id] if id < 10 else _preferences.transform_move_step
			var rotate: float = rotate_steps[id - 10] if id >= 10 else _preferences.transform_rotate_step
			_preferences.set_transform_increments(move, rotate)
			_preferences.save_to_disk())
	_settings.hide()

func _refresh_frame() -> void:
	cancel()
	_ids.clear()
	_notice = ""
	if _tool == Tool.SELECT or _document.native == null:
		_settings.hide()
		_overlay.hide()
		return
	for id in _selection.ids:
		var node := _selection.node_for(id)
		if node == null or not node.is_visible_in_tree():
			_settings.hide()
			_overlay.hide()
			return
	var roots: Array = _document.native.transform_roots(_selection.ids)
	if roots.is_empty():
		_settings.hide()
		_overlay.hide()
		return
	_settings.show()
	var center := Vector3.ZERO
	var by_id := {}
	for root: Dictionary in roots:
		_ids.append(root.uuid)
		by_id[root.uuid] = root
		center += root.origin
	var reference: Dictionary = roots[0]
	var active: Node = _selection.node_for(_selection.active_id())
	while active != null:
		var id := _selection.id_for(active)
		if by_id.has(id):
			reference = by_id[id]
			break
		active = active.get_parent()
	_pivot = center / roots.size() if _pivot_mode == Pivot.CENTER else reference.origin
	_axes = reference.axes if _local else WORLD_AXES

func _permitted() -> bool:
	return (not _shell._atmosphere_panel._handles.editing() and _tool != Tool.SELECT and not _ids.is_empty() and _shell._toolbar.is_visible_in_tree()
		and not _owner._scene_loading and not _owner._scene_load_failed and not _owner._dmx_controller.is_rebuilding()
		and not _owner.picker.visible and not _owner.visual_settings_window.visible
		and not _document._discard_dialog.visible and not _document._export_dialog.visible)

func _runtime_token() -> int:
	var runtime = _owner._dmx_controller._dmx_fixture_runtime
	return -1 if runtime == null else runtime._runtime_generation

func _camera_contract() -> Array:
	return [_camera.global_transform, _camera.get_camera_projection(), _camera.scene_view_rect]

func _valid_interaction() -> bool:
	return (_permitted() and _document_instance == _document.native and _document.state().get("revision", -1) == _revision
		and _scene_generation == _owner._scene_load_generation and _runtime_generation == _runtime_token()
		and _view == _camera_contract())

func _project() -> void:
	_overlay.visible = _permitted()
	if _overlay.visible:
		_overlay.update_projection(_camera, _pivot + (_delta if _drag != null else Vector3.ZERO),
			_axes, _tool == Tool.ROTATE, _camera.scene_view_rect)

func _process(_dt: float) -> void:
	if _overlay == null: return
	if _drag != null and not _valid_interaction(): cancel()
	if _queued: _flush_preview()
	_project()
	if not _overlay.visible: return
	var cursor := get_viewport().get_mouse_position()
	var blocked: bool = _shell._cube.get_global_rect().has_point(cursor)
	var hover: int = -1 if blocked or _drag != null else _overlay.pick(cursor)
	_overlay.feedback(hover, -1 if _drag == null else _drag.handle, _notice)

# Called from the camera's unhandled-input path, after menus and controls had priority.
func try_begin(event: InputEventMouseButton) -> bool:
	if event.button_index != MOUSE_BUTTON_LEFT or not event.pressed or event.shift_pressed or _document.is_busy():
		return false
	if _shell._cube.get_global_rect().has_point(event.position): return false
	if _shell._atmosphere_panel._handles.editing():
		return _shell._atmosphere_panel._handles.try_begin(event.position)
	if not _permitted(): return false
	_project()
	var handle: int = _overlay.pick(event.position)
	if handle < 0: return false
	var session = Drag.new()
	if not session.begin(_camera, _pivot, _axes, handle, _tool == Tool.ROTATE, event.position, _overlay.screen_ring(handle)):
		return false
	_camera.set_placement_navigation_locked(true)
	_drag = session
	_document_instance = _document.native
	_revision = _document.state().revision
	_scene_generation = _owner._scene_load_generation
	_runtime_generation = _runtime_token()
	_view = _camera_contract()
	_control_snap = event.ctrl_pressed
	_sample_valid = true
	_notice = AXIS_LABELS[handle]
	return true

func _input(event: InputEvent) -> void:
	if _drag == null: return
	if event is InputEventMouseMotion:
		if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
			cancel()
		else:
			_sample_valid = _drag.sample(event.position)
			_control_snap = event.ctrl_pressed
			_queued = _sample_valid
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		_control_snap = event.ctrl_pressed
		_sample_valid = _drag.sample(event.position)
		_queued = _sample_valid
		_finish()
	elif event is InputEventKey:
		if event.keycode == KEY_CTRL:
			_control_snap = event.pressed
			_queued = _sample_valid
		elif event.pressed and event.keycode in [KEY_ESCAPE, KEY_F11, KEY_Q, KEY_W, KEY_E, KEY_Z, KEY_Y]:
			cancel()
			if event.keycode in [KEY_Q, KEY_W, KEY_E]:
				set_tool([KEY_Q, KEY_W, KEY_E].find(event.keycode))
	get_viewport().set_input_as_handled()

func _flush_preview() -> bool:
	_queued = false
	if not _valid_interaction():
		cancel()
		return false
	var snap: bool = _preferences.transform_snap != _control_snap
	var moving: Vector3 = Vector3.ZERO if _drag.rotating else _drag.translation(snap, _preferences.transform_move_step)
	var turn: float = _drag.rotation(snap, _preferences.transform_rotate_step) if _drag.rotating else 0.0
	if moving.length_squared() < 1e-14: moving = Vector3.ZERO
	if absf(wrapf(turn, -PI, PI)) < 1e-7: turn = snappedf(turn, TAU)
	if _applied and moving == _delta and turn == _angle: return true
	var axis: Vector3 = _axes[_drag.handle] if _drag.rotating else Vector3.UP
	var own_origin := _ids.size() == 1 or _pivot_mode == Pivot.INDIVIDUAL
	var changes: Array = _document_instance.gizmo_transforms(_ids, moving, axis, turn, _pivot, own_origin)
	if changes.is_empty() or not _document.preview_transforms(changes, _revision):
		var why: String = _document_instance.state().error if changes.is_empty() else _document.transform_error
		cancel()
		_notice = why if not why.is_empty() else "This placement cannot preserve the canonical basis."
		_owner._status_presenter.show_toast(_notice, true)
		return false
	_candidate = changes
	_delta = moving
	_angle = turn
	_applied = true
	var tag: String = AXIS_LABELS[_drag.handle]
	var local_delta := _axes.transposed() * moving
	if _drag.rotating:
		_notice = "%s  %+.1f°" % [tag, rad_to_deg(turn)]
	elif _drag.handle < 3:
		_notice = "%s  %+.3f m" % [tag, local_delta[_drag.handle]]
	else:
		_notice = "%s  X %+.3f  Y %+.3f  Z %+.3f m" % [tag, local_delta.x, local_delta.y, local_delta.z]
	_notice += "  Snap on" if snap else "  Snap off"
	return true

func _finish() -> void:
	if not _sample_valid or not _flush_preview():
		cancel()
		return
	var description := "Rotate objects" if _drag.rotating else "Move objects"
	var changes := _candidate
	var base := _revision
	_end()
	await _document.apply_transforms(changes, base, "local", description)
	_refresh_frame()

func _end() -> void:
	if _drag != null: _camera.set_placement_navigation_locked(false)
	_drag = null
	_document_instance = null
	_queued = false
	_candidate = []
	_delta = Vector3.ZERO
	_angle = 0.0
	_applied = false
	_notice = ""

func cancel() -> void:
	if _drag == null: return
	_end()
	_document.cancel_transform_preview()
