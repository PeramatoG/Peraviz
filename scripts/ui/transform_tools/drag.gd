extends RefCounted

const VIEW := 6
var camera: Camera3D
var pivot: Vector3
var axes: Basis
var normal: Vector3
var handle: int
var rotating: bool
var start: Vector3
var previous_direction: Vector3
var _screen_to_ring := Transform2D.IDENTITY
var _screen_rotation := false
var _previous_screen_direction: Vector2
var _has_direction := false
var _screen_pivot: Vector2
var angle := 0.0
var delta := Vector3.ZERO

func begin(view: Camera3D, point: Vector3, frame: Basis, index: int, rotate: bool, cursor: Vector2,
		screen_ring: Transform2D = Transform2D.IDENTITY) -> bool:
	camera = view
	pivot = point
	axes = frame
	handle = index
	rotating = rotate
	_screen_pivot = camera.unproject_position(pivot)
	var facing := view_direction(view, point)
	normal = -view.global_basis.z.normalized()
	if rotate:
		normal = axes[index]
		if screen_ring != Transform2D.IDENTITY:
			_screen_rotation = true
			_screen_to_ring = screen_ring.affine_inverse()
			_previous_screen_direction = (_screen_to_ring * cursor).normalized()
			_has_direction = not _previous_screen_direction.is_zero_approx()
			return _has_direction
	elif handle < 3:
		var axis := axes[index]
		normal = (facing - axis * facing.dot(axis)).normalized()
	elif handle < VIEW:
		normal = axes[handle - 3]
	var hit: Variant = _hit(cursor)
	if hit == null: return false
	start = hit
	previous_direction = (start - pivot).normalized()
	_has_direction = not previous_direction.is_zero_approx()
	return not rotating or _has_direction

static func view_direction(view: Camera3D, point: Vector3) -> Vector3:
	return -view.global_basis.z.normalized() if view.projection == Camera3D.PROJECTION_ORTHOGONAL else (point - view.global_position).normalized()

func sample(cursor: Vector2) -> bool:
	if rotating and cursor.distance_squared_to(_screen_pivot) < 49.0:
		_has_direction = false
		return false
	if _screen_rotation:
		var ring_direction := (_screen_to_ring * cursor).normalized()
		if _has_direction: angle += _previous_screen_direction.angle_to(ring_direction)
		_previous_screen_direction = ring_direction
		_has_direction = true
		return true
	var hit: Variant = _hit(cursor)
	if hit == null: return false
	var point: Vector3 = hit
	if rotating:
		var direction := (point - pivot).normalized()
		if direction.is_zero_approx(): return false
		if _has_direction:
			angle += atan2(normal.dot(previous_direction.cross(direction)), previous_direction.dot(direction))
		previous_direction = direction
		_has_direction = true
	else:
		delta = point - start
		if handle < 3:
			delta = axes[handle] * delta.dot(axes[handle])
	return true

func translation(snap: bool, step: float) -> Vector3:
	if not snap: return delta
	if handle == VIEW:
		var frame := camera.global_basis.orthonormalized()
		# Camera right and up are the fixed screen-plane snapping directions.
		return frame.x * snappedf(delta.dot(frame.x), step) + frame.y * snappedf(delta.dot(frame.y), step)
	var output := Vector3.ZERO
	for axis in range(3):
		if (handle < 3 and axis == handle) or (handle >= 3 and axis != handle - 3):
			output += axes[axis] * snappedf(delta.dot(axes[axis]), step)
	return output

func rotation(snap: bool, step_degrees: float) -> float:
	return deg_to_rad(snappedf(rad_to_deg(angle), step_degrees)) if snap else angle

func _hit(cursor: Vector2) -> Variant:
	var ray := camera.project_ray_normal(cursor)
	if absf(ray.dot(normal)) < 0.015: return null
	return Plane(normal, pivot).intersects_ray(camera.project_ray_origin(cursor), ray)
