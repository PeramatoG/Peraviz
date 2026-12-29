extends "res://scripts/ui/transform_tools/gizmo.gd"

const Settings = preload("res://scripts/runtime/local_atmosphere_settings.gd")
enum Tool { MOVE, RESIZE, ROTATE }
var _panel: VBoxContainer
var _drag: RefCounted
var _source := {}
var _preview := {}
var _faces := {}
var _face_sign := 0
var _contract: Array
var _mode := -1

func configure(panel: VBoxContainer) -> void:
	_panel = panel
	_camera = panel._app.camera
	hide()
	get_window().focus_exited.connect(cancel)
	panel.visibility_changed.connect(cancel)
	panel._show_bounds.toggled.connect(func(_value: bool) -> void: cancel())
	panel._tool.item_selected.connect(func(_index: int) -> void: cancel())

func editing() -> bool:
	return is_instance_valid(_panel) and _panel.is_visible_in_tree() and _panel._show_bounds.button_pressed \
		and _panel._available and not _panel._app._scene_loading and _panel._selected_index() >= 0

func _context() -> Array:
	return [_panel._document.native, _panel._document.state().revision, _panel._selected,
		_camera.global_transform, _camera.get_camera_projection(), _camera.scene_view_rect, _panel._app._scene_load_generation]

func _process(_dt: float) -> void:
	visible = editing()
	if _drag != null and (not visible or _contract != _context()): cancel()
	if not visible: return
	var row: Dictionary = _panel._snapshot.regions[_panel._selected_index()] if _preview.is_empty() else _preview
	var placement := Settings.transform(row)
	var frame := placement.basis * Settings.MVR_TO_WORLD
	if _mode != _panel._tool.selected:
		_mode = _panel._tool.selected
		_cached.clear()
		queue_redraw()
	if _mode == Tool.RESIZE:
		_project_faces(placement.origin, frame, Settings.vector(row.size_m))
	else:
		var pivot := Settings.MVR_TO_WORLD * Settings.vector(row.position_m)
		update_projection(_camera, pivot, frame, _mode == Tool.ROTATE, _camera.scene_view_rect)
	feedback(_hit_handle(get_viewport().get_mouse_position()), -1 if _drag == null else _drag.handle, "")

func _project_faces(center: Vector3, frame: Basis, extent: Vector3) -> void:
	var next := [_camera.global_transform, _camera.get_camera_projection(), center, frame, extent, _camera.scene_view_rect]
	if next == _cached: return
	_cached = next
	_clip = _camera.scene_view_rect
	_offset = get_global_transform_with_canvas().origin
	_faces.clear()
	for i in 6:
		var face := center + frame[i % 3] * extent[i % 3] * (0.5 if i < 3 else -0.5)
		if _in_depth(face):
			var cursor := _camera.unproject_position(face)
			if _clip.has_point(cursor): _faces[i] = cursor
	queue_redraw()

func _draw() -> void:
	if _mode != Tool.RESIZE:
		super._draw()
		return
	for i: int in _faces:
		var rect := Rect2(_faces[i] - _offset - Vector2(6, 6), Vector2(12, 12))
		draw_rect(rect.grow(2), Color.BLACK)
		draw_rect(rect, Color.GOLD if _hot == i else AXIS_COLORS[i % 3])

func _hit_handle(cursor: Vector2) -> int:
	if _mode != Tool.RESIZE: return pick(cursor)
	for i: int in _faces:
		if cursor.distance_to(_faces[i]) < 10.0: return i
	return -1

func try_begin(cursor: Vector2) -> bool:
	_process(0.0)
	var index := _hit_handle(cursor)
	if index < 0 or not visible: return false
	_panel._finish_edit()
	var row: Dictionary = _panel._snapshot.regions[_panel._selected_index()]
	var frame := Settings.transform(row).basis * Settings.MVR_TO_WORLD
	var pivot := Settings.MVR_TO_WORLD * Settings.vector(row.position_m)
	_face_sign = 0
	if _mode == Tool.RESIZE:
		_face_sign = 1 if index < 3 else -1
		index %= 3
		pivot = Settings.transform(row).origin + frame[index] * row.size_m[index] * _face_sign * 0.5
	var session := Drag.new()
	if not session.begin(_camera, pivot, frame, index, _mode == Tool.ROTATE, cursor, screen_ring(index)): return false
	_drag = session
	_source = row
	_contract = _context()
	_camera.set_placement_navigation_locked(true)
	return true

static func candidate(row: Dictionary, session: RefCounted, face_sign: int) -> Dictionary:
	var next := row.duplicate(true)
	var movement: Vector3 = session.delta
	if session.rotating:
		if is_zero_approx(session.angle): return next
		var axis: Vector3 = Settings.MVR_TO_WORLD.inverse() * session.normal
		var orientation := Basis.from_euler(Settings.vector(row.rotation_deg) * (PI / 180.0), EULER_ORDER_ZYX)
		next.rotation_deg = Settings.coordinates((Basis(axis.normalized(), session.angle) * orientation).get_euler(EULER_ORDER_ZYX) * (180.0 / PI))
	elif face_sign != 0:
		var i: int = session.handle
		var axis: Vector3 = session.axes[i]
		var extent: float = row.size_m[i]
		next.size_m[i] = clampf(extent + movement.dot(axis) * face_sign, 0.05, 200.0)
		movement = axis * (next.size_m[i] - extent) * face_sign
		if row.shape == "ground_fog" and i == 2:
			if face_sign > 0: movement = Vector3.ZERO
		else:
			movement *= 0.5
	var offset := Settings.MVR_TO_WORLD.inverse() * movement
	for i in 3:
		if not is_zero_approx(offset[i]): next.position_m[i] += offset[i]
	return Settings._read_region(next)

func _input(event: InputEvent) -> void:
	if _drag == null: return
	get_viewport().set_input_as_handled()
	if not editing() or _contract != _context() or (event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE):
		cancel()
		return
	if event is InputEventKey: return
	var finish: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed
	if not finish and not (event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT):
		cancel()
		return
	if not _drag.sample(event.position):
		if finish: cancel()
		return
	_preview = candidate(_source, _drag, _face_sign)
	if _preview.is_empty():
		cancel()
		return
	if finish:
		var draft: Dictionary = _panel._snapshot.duplicate(true)
		draft.regions[_panel._selected_index()] = _preview
		cancel()
		_panel._document.set_local_atmosphere(draft)
	else:
		_render_preview(_preview)
		_panel._display_transform(_preview)
		_panel._draw_bounds(_preview)

# Only the presentation sees intermediate transforms. The document remains authoritative.
func _render_preview(row: Dictionary) -> void:
	var app: Node3D = _panel._app
	var settings: Dictionary = app._visual_settings.duplicate()
	if not row.is_empty():
		var local: Dictionary = settings[Settings.KEY].duplicate(true)
		for index in local.regions.size():
			if local.regions[index].id == row.id: local.regions[index] = row
		settings[Settings.KEY] = local
	app._extinction.apply(app.world_environment.environment, settings, app)

func cancel() -> void:
	if _drag == null: return
	_drag = null
	_camera.set_placement_navigation_locked(false)
	if not _preview.is_empty(): _render_preview({})
	_preview = {}
	_panel._display_transform(_source)
	_panel._draw_bounds()
	_source = {}
	_contract.clear()
