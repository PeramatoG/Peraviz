extends RefCounted
class_name BeamApertureMeasurementService

const CONFIDENCE_NONE: float = 0.0
const CONFIDENCE_MESH_SLICE: float = 0.9
const BEAM_LOCAL_DIRECTION: Vector3 = Vector3(0.0, -1.0, 0.0)
const BEAM_LOCAL_U: Vector3 = Vector3(1.0, 0.0, 0.0)
const BEAM_LOCAL_V: Vector3 = Vector3(0.0, 0.0, 1.0)

# Only enabled while installing an immutable imported scene. Include every
# owned mesh, its Beam-local transform and name classification in the key.
var cache_enabled := false
var _measurements := {}

func measure_circular_aperture(beam_root: Node3D, require_name_hints: bool = true) -> Dictionary:
	if beam_root == null:
		return _empty_result("missing Beam geometry node")
	var parts := []
	_collect_parts(beam_root, Transform3D.IDENTITY, false, parts, beam_root)
	var key := [require_name_hints, parts]
	if cache_enabled and _measurements.has(key): return _measurements[key].duplicate()
	var measurement := _measure(parts, require_name_hints)
	if cache_enabled: _measurements[key] = measurement.duplicate()
	return measurement

func _measure(parts: Array, require_name_hints: bool) -> Dictionary:
	var samples: Array[Vector3] = []
	_collect_samples(parts, require_name_hints, samples)
	var named := require_name_hints and not samples.is_empty()
	if samples.is_empty() and require_name_hints:
		_collect_samples(parts, false, samples)
	if samples.is_empty(): return _empty_result("empty Beam-owned mesh surfaces")
	var output_y := INF
	for p in samples:
		if _is_finite_vector(p): output_y = minf(output_y, p.y)
	if not is_finite(output_y): return _empty_result("non-finite Beam-owned mesh samples")
	var slice: Array[Vector2] = []
	var low := Vector2(INF, INF)
	var high := -low
	for p in samples:
		if not _is_finite_vector(p) or p.y > output_y + 0.002: continue
		var point := Vector2(p.x, p.z)
		slice.append(point)
		low = low.min(point)
		high = high.max(point)
	var half_extent := (high - low) * 0.5
	if slice.size() < 3 or minf(half_extent.x, half_extent.y) <= 0.0: return _empty_result("no output-facing aperture slice")
	var center := (low + high) * 0.5
	var radius := 0.0
	for point in slice: radius = maxf(radius, point.distance_to(center))
	# Off-axis, displaced or unnamed slices remain useful comparisons only.
	var reliable := named and center.length() <= radius * 0.25 and absf(output_y) <= radius
	return {"measured_model_aperture_radius_m": radius, "measured_aperture_half_width_m": half_extent.x,
		"measured_aperture_half_height_m": half_extent.y, "measurement_center_xz": center, "measurement_output_y": output_y,
		"measurement_confidence": CONFIDENCE_MESH_SLICE if reliable else 0.4,
		"measurement_provenance": "beam_owned_named_output_slice" if named else "beam_owned_unclassified_output_slice",
		"beam_direction": BEAM_LOCAL_DIRECTION, "aperture_u": BEAM_LOCAL_U, "aperture_v": BEAM_LOCAL_V, "sample_count": slice.size()}

func _collect_parts(node: Node3D, to_beam: Transform3D, named_parent: bool, parts: Array, beam_root: Node3D) -> void:
	var named := named_parent or _is_lens_mesh(str(node.get_meta("peraviz_name", node.name)))
	if node is MeshInstance3D and node.mesh != null:
		parts.append([node.mesh, to_beam, named])
	for child in node.get_children():
		if child is Node3D and not child is Light3D and not child.get_meta("peraviz_is_beam", false):
			var relative: Transform3D = beam_root.global_transform.affine_inverse() * child.global_transform if child.top_level else to_beam * child.transform
			_collect_parts(child, relative, named, parts, beam_root)

func _collect_samples(parts: Array, require_name_hints: bool, output: Array[Vector3]) -> void:
	for part in parts:
		if require_name_hints and not part[2]: continue
		var mesh: Mesh = part[0]
		var to_beam: Transform3D = part[1]
		for surface_index in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(surface_index)
			if arrays.size() <= Mesh.ARRAY_VERTEX: continue
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]: output.append(to_beam * vertex)

func _is_lens_mesh(node_name: String) -> bool:
	var n: String = node_name.to_lower()
	return n.contains("lens") or n.contains("glass")

func _is_finite_vector(v: Vector3) -> bool:
	return is_finite(v.x) and is_finite(v.y) and is_finite(v.z)

func _empty_result(reason: String) -> Dictionary:
	return {"measured_model_aperture_radius_m": 0.0, "measured_aperture_half_width_m": 0.0, "measured_aperture_half_height_m": 0.0, "measurement_confidence": CONFIDENCE_NONE, "measurement_provenance": reason, "beam_direction": BEAM_LOCAL_DIRECTION, "aperture_u": BEAM_LOCAL_U, "aperture_v": BEAM_LOCAL_V}
