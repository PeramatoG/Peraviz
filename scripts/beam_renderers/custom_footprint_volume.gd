extends MeshInstance3D

# Renderer resource only. OpticalProjectionState owns every optical calculation.
const META: StringName = &"peraviz_custom_footprint"
const SHADER = preload("res://scripts/shaders/custom_footprint.gdshader")
# Opt-in lifetime counters. Read interval differences; setter calls are not draws.
enum Work { SYNC, NOTIFICATION, WORLD_CHECK, WORLD_CHANGE, INVERSE_WRITE, ORIGIN_WRITE, BOUNDS, UNIFORM_WRITE, GLOBAL_READ, DEFERRED, ACTIVATION }
const WORK_NAMES = ["sync_calls", "transform_notifications", "world_checks", "world_changes", "inverse_writes", "origin_writes", "bounds_recomputations", "uniform_writes", "global_transform_reads", "deferred_notifications", "activation_checks"]
var _work := PackedInt64Array()
var trace_enabled: bool = false:
	set(value):
		trace_enabled = value
		if value and _work.is_empty(): _work.resize(WORK_NAMES.size())

# Fine clocks are a separate diagnostic mode: ordinary tracing keeps count-only cost.
# Inclusive scopes overlap; sub-microsecond stages include clock/dispatch overhead.
const CPU_NAMES = ["notification_us", "world_check_us", "global_read_us", "affine_inverse_us", "matrix_setter_us", "origin_setter_us", "bounds_us"]
enum CPU { NOTIFICATION, WORLD, GLOBAL_READ, INVERSE, MATRIX, ORIGIN, BOUNDS }
var _cpu := PackedInt64Array()
var profile_enabled: bool = false:
	set(value):
		profile_enabled = value
		if value and _cpu.is_empty(): _cpu.resize(CPU_NAMES.size())

func cpu_times() -> Dictionary:
	var result: Dictionary = {}
	for index in range(CPU_NAMES.size()): result[CPU_NAMES[index]] = _cpu[index] if not _cpu.is_empty() else 0
	return result

# Presentation admission only: native material energy/enabled state is authoritative.
# Receiver rejection and camera culling never put a projector to sleep.
var _projection_active: bool = true
var _projection_pending: bool = false

# Native calls this synchronously before admitting the retained instance RID.
func set_projection_active(active: bool) -> void:
	if active == _projection_active: return
	_projection_active = active
	if not active: return
	if trace_enabled: _work[Work.ACTIVATION] += 1
	# A Pan/Tilt write may still have a queued notification. Always read the exact
	# current ancestry before activation, even when no notification reached us yet.
	if _projection_pending:
		_projection_pending = false
		sync(true)
	else:
		_sync_world(true)

var visibility_callback: Callable
var projection: RefCounted
var max_range: float = 40.0
var raster_range: float = 40.0
var parameter_updates: int = 0
var culled: bool = false
var _geometry_revision: int = -1
var _profile_revision: int = -1
var _source_id: int = -1
var _softness: float = -1.0
var _range_applied: float = -1.0
var _world_inverse: Transform3D
var _world: Transform3D
var _known_world: bool = false
var _bounds: AABB
var _bounds_known: bool = false
var _material: ShaderMaterial
static var _volume: ArrayMesh

func work_counts() -> Dictionary:
	var result: Dictionary = {}
	for index in range(WORK_NAMES.size()): result["custom_" + WORK_NAMES[index]] = _work[index] if not _work.is_empty() else 0
	return result

func _init() -> void:
	name = "PeravizCustomFootprint"
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ignore_occlusion_culling = true # Camera occlusion of a volume face is not receiver occlusion.
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	material_override = _material
	mesh = volume_mesh()
	set_notify_transform(true)

static func volume_mesh() -> ArrayMesh:
	if _volume != null: return _volume
	# Circumscribe the complete circular support cone; never inscribe/crop it.
	# Twelve sides remove square-corner overdraw while retaining every ray.
	const SIDES: int = 12
	var ring := PackedVector3Array()
	var radius := 1.0 / cos(PI / SIDES)
	for index in range(SIDES):
		var angle := (float(index) * TAU + PI) / SIDES
		ring.append(Vector3(cos(angle) * radius, sin(angle) * radius, -1.0))
	var vertices := PackedVector3Array()
	for index in range(SIDES):
		vertices.append_array(PackedVector3Array([Vector3.ZERO, ring[(index + 1) % SIDES], ring[index]]))
	for index in range(1, SIDES - 1):
		vertices.append_array(PackedVector3Array([ring[0], ring[index], ring[index + 1]]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	_volume = ArrayMesh.new()
	_volume.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _volume

func configure(state: RefCounted, range_m: float) -> void:
	if projection != state:
		_geometry_revision = -1
		_profile_revision = -1
		_source_id = -1
	projection = state
	if projection.iris_opening != 1.0: _material.set_shader_parameter(&"iris_opening",projection.iris_opening)
	max_range = clampf(range_m, 0.1, 500.0)
	sync()

func sync(exact_world: bool = false) -> void:
	if trace_enabled: _work[Work.SYNC] += 1
	if not _projection_active:
		_projection_pending = true
		return
	if projection == null or not projection.configured or not is_inside_tree(): return
	if _geometry_revision != projection.geometry_revision or _range_applied != max_range:
		_geometry_revision = projection.geometry_revision
		_range_applied = max_range
		var tangent: float = tan(deg_to_rad(projection.half_angle_deg))
		# Footprint range is independent of the atmospheric shaft's cutoff.
		# Receiver-aware raster bounds are applied after optical uniforms.
		raster_range = max_range
		scale = Vector3(tangent * raster_range, tangent * raster_range, raster_range)
		_material.set_shader_parameter("aperture_tangent", tangent)
		_material.set_shader_parameter("filter_lens_radius", projection.lens_radius)
		_material.set_shader_parameter("projection_range", max_range)
		parameter_updates += 1
		if trace_enabled: _work[Work.UNIFORM_WRITE] += 3
	if _profile_revision != projection.profile_revision:
		_profile_revision = projection.profile_revision
		_material.set_shader_parameter("profile_parameters", projection.radial_profile.signature)
		_material.set_shader_parameter("profile_feather_start", projection.radial_profile.feather_start)
		_material.set_shader_parameter("profile_anchored", projection.radial_profile.anchored)
		_material.set_shader_parameter("soft_open_profile", projection.radial_profile.diffuse)
		parameter_updates += 1
		if trace_enabled: _work[Work.UNIFORM_WRITE] += 4
	sync_softness()
	var source: Texture2D = projection.pattern_texture
	var source_id: int = source.get_instance_id() if source != null else 0
	if _source_id != source_id:
		_source_id = source_id
		_material.set_shader_parameter("has_artwork", source != null)
		_material.set_shader_parameter("pattern_texture", source)
		var aspect := Vector2.ONE
		if source != null:
			var size := source.get_size()
			aspect = size / maxf(size.x, size.y)
		_material.set_shader_parameter("artwork_aspect", aspect)
		parameter_updates += 1
		if trace_enabled: _work[Work.UNIFORM_WRITE] += 3
	if not _sync_world(exact_world): _update_bounds()

# Profile-only edits do not touch transforms, coverage, texture bindings or bounds.
func sync_softness() -> void:
	if not _projection_active:
		_projection_pending = true
		return
	if projection == null or _softness == projection.footprint_softness: return
	_softness = projection.footprint_softness
	_material.set_shader_parameter("edge_softness", _softness)
	parameter_updates += 1
	if trace_enabled: _work[Work.UNIFORM_WRITE] += 1

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED and projection != null and is_inside_tree():
		if trace_enabled: _work[Work.NOTIFICATION] += 1
		var started: int = Time.get_ticks_usec() if profile_enabled else 0
		if not _projection_active:
			_projection_pending = true
			if trace_enabled: _work[Work.DEFERRED] += 1
			if profile_enabled: _cpu[CPU.NOTIFICATION] += Time.get_ticks_usec() - started
			return
		_sync_world()
		if profile_enabled: _cpu[CPU.NOTIFICATION] += Time.get_ticks_usec() - started

func _sync_world(exact_world: bool = false) -> bool:
	var started: int = Time.get_ticks_usec() if profile_enabled else 0
	if trace_enabled: _work[Work.WORLD_CHECK] += 1
	var anchor := get_parent() as Node3D
	if anchor == null: return false
	var stage: int = Time.get_ticks_usec() if profile_enabled else 0
	var world := anchor.global_transform
	if trace_enabled: _work[Work.GLOBAL_READ] += 1
	if profile_enabled: _cpu[CPU.GLOBAL_READ] += Time.get_ticks_usec() - stage
	if _known_world and (world == _world if exact_world else world.is_equal_approx(_world)):
		if profile_enabled: _cpu[CPU.WORLD] += Time.get_ticks_usec() - started
		return false
	# Rotation can change every matrix element while retaining the exact origin.
	var origin_changed: bool = not _known_world or world.origin != _world.origin
	if trace_enabled:
		_work[Work.WORLD_CHANGE] += 1
		_work[Work.INVERSE_WRITE] += 1
		_work[Work.UNIFORM_WRITE] += 1
	_world = world
	_known_world = true
	if profile_enabled: stage = Time.get_ticks_usec()
	_world_inverse = world.affine_inverse()
	if profile_enabled:
		_cpu[CPU.INVERSE] += Time.get_ticks_usec() - stage
		stage = Time.get_ticks_usec()
	_material.set_shader_parameter("world_to_projector", _world_inverse)
	if profile_enabled: _cpu[CPU.MATRIX] += Time.get_ticks_usec() - stage
	if origin_changed:
		if profile_enabled: stage = Time.get_ticks_usec()
		_material.set_shader_parameter("projector_origin", world.origin)
		if profile_enabled: _cpu[CPU.ORIGIN] += Time.get_ticks_usec() - stage
		if trace_enabled:
			_work[Work.ORIGIN_WRITE] += 1
			_work[Work.UNIFORM_WRITE] += 1
	parameter_updates += 1
	_update_bounds()
	if profile_enabled: _cpu[CPU.WORLD] += Time.get_ticks_usec() - started
	return true

func set_receiver_bounds(bounds: AABB, known: bool) -> void:
	# Setup/edit boundary only: conservative scene-bounds broad phase, not a
	# collider-dependent center ray. Depth/frustum masks do the fine selection.
	_bounds = bounds
	_bounds_known = known and bounds.position.is_finite() and bounds.size.is_finite() and bounds.size.x >= 0.0 and bounds.size.y >= 0.0 and bounds.size.z >= 0.0
	if not _projection_active:
		_projection_pending = true
		return
	_update_bounds()

# AABB support along the projector depth axis is conservative under arbitrary
# mechanical ancestry, inclination and parity. Unknown bounds retain full range.
func _update_bounds() -> void:
	var started: int = Time.get_ticks_usec() if profile_enabled else 0
	if trace_enabled: _work[Work.BOUNDS] += 1
	if projection == null or not projection.configured: return
	var limited: float = max_range
	if _bounds_known and _known_world:
		var inverse: Transform3D = _world_inverse
		var half: Vector3 = _bounds.size * 0.5
		var center: Vector3 = inverse * _bounds.get_center()
		var extent: float = absf(inverse.basis.x.z) * half.x + absf(inverse.basis.y.z) * half.y + absf(inverse.basis.z.z) * half.z
		var farthest: float = -center.z + extent
		if is_finite(farthest):
			limited = clampf(farthest + maxf(0.01, absf(farthest) * 0.00001), 0.01, max_range)
	if raster_range != limited:
		raster_range = limited
		var tangent: float = tan(deg_to_rad(projection.half_angle_deg))
		scale = Vector3(tangent * limited, tangent * limited, limited)
	culled = _bounds_known and not (global_transform * mesh.get_aabb()).intersects(_bounds.grow(0.01))
	# The fragment fade is zero outside the world-space range sphere.
	# A broad cone's bounding box can still contain those distant corners.
	if _bounds_known and _known_world and not culled:
		var nearest := _world.origin.clamp(_bounds.position, _bounds.end)
		var radius := max_range + maxf(0.01, max_range * 0.00001)
		culled = _world.origin.distance_squared_to(nearest) > radius * radius
	visible = not culled
	if profile_enabled: _cpu[CPU.BOUNDS] += Time.get_ticks_usec() - started
