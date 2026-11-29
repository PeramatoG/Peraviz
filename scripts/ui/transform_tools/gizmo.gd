extends Control

const Drag = preload("res://scripts/ui/transform_tools/drag.gd")
const AXIS_COLORS := [Color("#ef585e"), Color("#55d487"), Color("#609dff")]
const SCREEN_SIZE := 92.0
const SEGMENTS := 64
const RING_HALF_WIDTH := 0.11
var _handles: Dictionary = {}
var _screen_rings: Dictionary = {}
var _ring_edges: Dictionary = {}
var _ring_indices := PackedInt32Array()
var _center := Vector2.ZERO
var _offset := Vector2.ZERO
var _hot := -1
var _active := -1
var _readout := ""
var _camera: Camera3D
var _clip := Rect2()
var _pivot := Vector3.ZERO
var _axes := Basis.IDENTITY
var _rotation := false
var _cached: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	for i in SEGMENTS:
		var vertex := 2 * i
		_ring_indices.append_array([vertex, vertex + 1, vertex + 2, vertex + 1, vertex + 3, vertex + 2])

func update_projection(camera: Camera3D, pivot: Vector3, axes: Basis, rotating: bool, clip: Rect2) -> void:
	var next := [camera.global_transform, camera.get_camera_projection(), pivot, axes, rotating, clip]
	if _cached == next: return
	_cached = next
	_camera = camera
	_clip = clip
	_pivot = pivot
	_axes = axes
	_rotation = rotating
	_offset = get_global_transform_with_canvas().origin
	_handles.clear()
	_screen_rings.clear()
	_ring_edges.clear()
	_project_handles()
	queue_redraw()

func _project_handles() -> void:
	if not _clip.has_area() or not _in_depth(_pivot): return
	_center = _camera.unproject_position(_pivot)
	if not _clip.has_point(_center): return
	var depth := -_camera.to_local(_pivot).z
	var span := _camera.project_position(_center + Vector2(SCREEN_SIZE, 0), depth).distance_to(_pivot)
	if not is_finite(span) or span <= 0.000001: return
	var facing: Vector3 = Drag.view_direction(_camera, _pivot)
	for axis in range(3):
		if _rotation:
			_project_ring(axis, span, facing)
			continue
		var end: Vector3 = _pivot + _axes[axis] * span
		if _in_depth(end):
			var tip := _camera.unproject_position(end)
			if tip.distance_to(_center) >= 22:
				var direction := (tip - _center).normalized()
				_handles[axis] = PackedVector2Array([_center + direction * 12.0, tip])
		if absf(facing.dot(_axes[axis])) < 0.2: continue
		var u: Vector3 = _axes[(axis + 1) % 3] * span
		var v: Vector3 = _axes[(axis + 2) % 3] * span
		var square := PackedVector2Array()
		for corner in [Vector2(0.24, 0.24), Vector2(0.42, 0.24), Vector2(0.42, 0.42), Vector2(0.24, 0.42)]:
			var point: Vector3 = _pivot + u * corner.x + v * corner.y
			if not _in_depth(point):
				square.clear()
				break
			square.append(_camera.unproject_position(point))
		if not square.is_empty(): _handles[axis + 3] = square
	if not _rotation: _handles[Drag.VIEW] = PackedVector2Array([_center])

func _project_ring(axis: int, span: float, facing: Vector3) -> void:
	var alignment := facing.dot(_axes[axis])
	var screen_shape := Transform2D.IDENTITY
	if absf(alignment) < 0.16:
		# Retain a narrow, pickable ellipse when the plane is nearly edge-on.
		var tangent := _axes[axis].cross(facing).normalized()
		var direction := (_camera.unproject_position(_pivot + tangent * span) - _center).normalized()
		if direction.is_zero_approx(): return
		var side := -1.0 if alignment <= 0.0 else 1.0
		screen_shape = Transform2D(direction * SCREEN_SIZE, direction.orthogonal() * side * 14.0, _center)
	var a: Vector3 = _axes[(axis + 1) % 3] * span
	var b: Vector3 = _axes[(axis + 2) % 3] * span
	var ring := PackedVector2Array()
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	for i in range(SEGMENTS + 1):
		var direction := Vector2.from_angle(TAU * float(i % SEGMENTS) / SEGMENTS)
		if screen_shape != Transform2D.IDENTITY:
			ring.append(screen_shape * direction)
			inner.append(screen_shape * (direction * (1.0 - RING_HALF_WIDTH)))
			outer.append(screen_shape * (direction * (1.0 + RING_HALF_WIDTH)))
		else:
			var radial := a * direction.x + b * direction.y
			var near_edge := _pivot + radial * (1.0 - RING_HALF_WIDTH)
			var far_edge := _pivot + radial * (1.0 + RING_HALF_WIDTH)
			if not _in_depth(near_edge) or not _in_depth(far_edge): return
			ring.append(_camera.unproject_position(_pivot + radial))
			inner.append(_camera.unproject_position(near_edge))
			outer.append(_camera.unproject_position(far_edge))
	_handles[axis] = ring
	_ring_edges[axis] = [inner, outer]
	if screen_shape != Transform2D.IDENTITY: _screen_rings[axis] = screen_shape


func _in_depth(point: Vector3) -> bool:
	var depth := -_camera.to_local(point).z
	return depth > _camera.near and depth < _camera.far

func screen_ring(handle: int) -> Transform2D:
	return _screen_rings.get(handle, Transform2D.IDENTITY)

func pick(cursor: Vector2) -> int:
	if not visible or not _clip.has_point(cursor): return -1
	if _handles.has(Drag.VIEW) and cursor.distance_to(_center) <= 10.0: return Drag.VIEW
	if not _rotation:
		for key in [3, 4, 5]:
			if _handles.has(key) and Geometry2D.is_point_in_polygon(cursor, _handles[key]): return key
	var best := -1
	var nearest := INF
	for axis in range(3):
		if not _handles.has(axis): continue
		var on_band := false
		if _rotation:
			var edges: Array = _ring_edges[axis]
			on_band = Geometry2D.is_point_in_polygon(cursor, edges[1]) and not Geometry2D.is_point_in_polygon(cursor, edges[0])
		var points: PackedVector2Array = _handles[axis]
		for i in range(1, points.size()):
			var closest := Geometry2D.get_closest_point_to_segment(cursor, points[i - 1], points[i])
			if not _clip.has_point(closest): continue
			var distance := cursor.distance_to(closest)
			if distance < nearest and (on_band or distance < (5.0 if _rotation else 9.0)):
				nearest = distance
				best = axis
	return best

func feedback(hovered: int, active: int, message: String) -> void:
	if _hot == hovered and _active == active and _readout == message: return
	_hot = hovered
	_active = active
	_readout = message
	queue_redraw()

func _draw() -> void:
	if _handles.is_empty(): return
	for key in _handles:
		var color: Color = Color.WHITE if key == Drag.VIEW else AXIS_COLORS[key % 3]
		if key == _hot or key == _active: color = Color("#ffe47b")
		if _rotation:
			_draw_ring(key, color)
			continue
		var points: PackedVector2Array = _handles[key].duplicate()
		for i in points.size(): points[i] -= _offset
		var outline := Color(0.06, 0.07, 0.10, 0.95)
		if key == Drag.VIEW:
			draw_circle(points[0], 9.0, outline, true, -1.0, true)
			draw_circle(points[0], 6.0, color, false, 1.6, true)
		elif key >= 3:
			draw_colored_polygon(points, Color(color, 0.38 if key == _hot or key == _active else 0.19))
			points.append(points[0])
			draw_polyline(points, outline, 3.0, true)
			draw_polyline(points, color, 1.15, true)
		else:
			var stroke := Color(color.darkened(0.55), 0.85)
			draw_polyline(points, stroke, 4.5, true)
			draw_polyline(points, color, 3.0, true)
			var tip := points[1]
			var direction := (tip - points[0]).normalized()
			var base := tip - direction * 11.0
			draw_colored_polygon(PackedVector2Array([tip, base + direction.orthogonal() * 4.5, base - direction.orthogonal() * 4.5]), color)
			var tag := tip + direction * 12.0
			draw_string_outline(get_theme_default_font(), tag, ["X","Y","Z"][key], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, 2, stroke)
			draw_string(get_theme_default_font(), tag, ["X","Y","Z"][key], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)
	if not _readout.is_empty():
		var font := get_theme_default_font()
		var width := font.get_string_size(_readout, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x + 16.0
		var anchor := _center - _offset + Vector2(14, 25)
		anchor.x = clampf(anchor.x, _clip.position.x - _offset.x, maxf(_clip.position.x - _offset.x, _clip.end.x - _offset.x - width))
		anchor.y = minf(anchor.y, _clip.end.y - _offset.y - 25.0)
		draw_rect(Rect2(anchor, Vector2(width, 25)), Color(0.06, 0.07, 0.10, 0.94))
		draw_string(font, anchor + Vector2(8, 17), _readout, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

func _draw_ring(axis: int, color: Color) -> void:
	var edges: Array = _ring_edges[axis]
	var inner := PackedVector2Array()
	var outer := PackedVector2Array()
	var strip := PackedVector2Array()
	for i in range(SEGMENTS + 1):
		inner.append(edges[0][i] - _offset)
		outer.append(edges[1][i] - _offset)
		strip.append(inner[i])
		strip.append(outer[i])
	var emphasis := _hot == axis or _active == axis
	var fill := Color(color, 0.70 if emphasis else 0.36)
	RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), _ring_indices, strip, PackedColorArray([fill]))
	var rim := Color(color, 0.94 if emphasis else 0.72)
	draw_polyline(outer, rim, 1.4, true)
	draw_polyline(inner, rim, 1.1, true)
