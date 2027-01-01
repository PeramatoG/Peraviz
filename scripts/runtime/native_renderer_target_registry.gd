extends RefCounted

class_name NativeRendererTargetRegistry

const Aperture = preload("res://scripts/beam_geometry_calculator.gd")
var _aperture_filter := BeamPresentationDiagnostics.aperture_filter()

const NativeGoboResourceRegistryScript = preload("res://scripts/runtime/native_gobo_resource_registry.gd")

var _node_index: Dictionary = {}
var _scene_registry: Object = null
var _callbacks: Dictionary = {}
var _pan_targets: Dictionary = {}
var _tilt_targets: Dictionary = {}
var _dimmer_targets: Dictionary = {}
var _optics_targets: Dictionary = {}
var _zoom_authority_targets: Dictionary = {}
var _color_targets: Dictionary = {}
var _target_resolution_failures: Dictionary = {}
var _geometry_targets_by_key: Dictionary = {}
var _emitters_by_ancestor: Dictionary = {}
var _indexed_setup: bool = true
var _dimmer_emitter_owner_by_key: Dictionary = {}
var _beam_profiles_by_geometry_key: Dictionary = {}
var _beam_output_records_by_geometry_key: Dictionary = {}
var _beam_output_records_by_id: Dictionary = {}
var _shaft_record_index: Dictionary = {}
var _shaft_record_index_dirty: bool = true
var shaft_registry_calls: int = 0
var shaft_registry_scans: int = 0
var _summary: Dictionary = {}
var _lens_material_cache: Dictionary = {}
var _gobo_resources: RefCounted = NativeGoboResourceRegistryScript.new()
var _renderer_generation: int = 0
var _render_emitter_groups: Array = []
var _aggregate_candidates: Dictionary = {}
var _control_group_fallbacks: Dictionary = {}
var _render_group_diagnostics: Dictionary = {}
var installed_manifest: Array = []
var _reusable_outputs: Dictionary = {}
var _reused_output_keys: Dictionary = {}

func configure(dependencies: Dictionary) -> void:
	_node_index = dependencies.get("node_index", {})
	_scene_registry = dependencies.get("scene_registry", null)
	_callbacks = dependencies.get("callbacks", {})
	_gobo_resources.set_presentation_callback(_callbacks.get("present_native_gobo", Callable()))
	clear_scene_state()

func clear_scene_state() -> void:
	installed_manifest = []
	clear_renderer_targets()
	_gobo_resources.reset_scene_state()

func clear() -> void:
	clear_scene_state()

func clear_renderer_targets(keep_physical: bool = false) -> void:
	_pan_targets.clear()
	_tilt_targets.clear()
	_dimmer_targets.clear()
	_optics_targets.clear()
	_zoom_authority_targets.clear()
	_color_targets.clear()
	_target_resolution_failures.clear()
	_geometry_targets_by_key.clear()
	_emitters_by_ancestor.clear()
	_dimmer_emitter_owner_by_key.clear()
	_beam_profiles_by_geometry_key.clear()
	_beam_output_records_by_geometry_key.clear()
	_beam_output_records_by_id.clear()
	_shaft_record_index.clear()
	_shaft_record_index_dirty = true
	shaft_registry_calls = 0
	shaft_registry_scans = 0
	if not keep_physical:
		for targets in _lens_material_cache.values():
			for entry in targets:
				var mesh: MeshInstance3D = entry.mesh
				if not is_instance_valid(mesh): continue
				if entry.surface == -1:
					if mesh.material_override == entry.material: mesh.material_override = entry.source_material
				elif mesh.get_surface_override_material(entry.surface) == entry.material:
					mesh.set_surface_override_material(entry.surface, entry.original_override)
		_lens_material_cache.clear()
	_render_emitter_groups.clear()
	_aggregate_candidates.clear()
	_control_group_fallbacks.clear()
	_render_group_diagnostics.clear()
	_summary = _new_summary()
	_renderer_generation += 1
	if not keep_physical: _gobo_resources.clear_renderer_targets()

func install_gobo_assets(asset_rows: Array, budget: SceneLoadBudget = null) -> void:
	await _gobo_resources.install_or_update_assets(asset_rows, budget)
	if budget != null and not budget.valid(): return
	_gobo_resources.rehydrate_renderer_state(_beam_output_records_by_id)

const OpticalProjectionScript = preload("res://scripts/runtime/optical_projection_state.gd")

func apply_iris(target: int, opening: float) -> bool:
	if not (opening >= 0.0 and opening <= 1.0) or not _beam_output_records_by_id.has(target): return false
	_present_iris(_beam_output_records_by_id[target],opening)
	return true

func _present_iris(record: Dictionary, opening: float) -> void:
	for light in record.emitter_anchors:
		if light is SpotLight3D and is_instance_valid(light):
			OpticalProjectionScript.resolve(light).apply_iris(light,opening)
	for beam in record.beam_instances:
		if is_instance_valid(beam): beam.set_instance_shader_parameter(&"iris_opening",opening)

func apply_gobo_passage(integers: PackedInt32Array, i: int, floats: PackedFloat32Array, f: int) -> bool:
	var target := integers[i+1]
	if not _beam_output_records_by_id.has(target): return false
	_gobo_resources.apply_passage(integers,i,floats,f,_beam_output_records_by_id[target])
	return true

func apply_gobo_selection(beam_target_id: int, wheel_id: int, wheel_instance_index: int, slot_index: int, asset_id: int, selection_mode: int) -> Dictionary:
	var target_record: Dictionary = get_beam_output_record(beam_target_id)
	if target_record.is_empty():
		return {"applied": false, "failure_reason": "beam target not registered"}
	return _gobo_resources.apply_selection(beam_target_id, wheel_id, wheel_instance_index, slot_index, asset_id, selection_mode, target_record)

func apply_gobo_indexed_rotation(beam_target_id: int, wheel_id: int, wheel_instance_index: int, angle_degrees: float) -> Dictionary:
	var target_record: Dictionary = get_beam_output_record(beam_target_id)
	if target_record.is_empty():
		return {"applied": false, "failure_reason": "beam target not registered"}
	return _gobo_resources.apply_indexed_rotation(beam_target_id, wheel_id, wheel_instance_index, angle_degrees, target_record)

func apply_gobo_rotation_state(beam_target_id: int, wheel_id: int, wheel_instance_index: int, rotation_mode: int, revision: int, phase_degrees: float, angular_velocity_dps: float, reference_seconds: float, native_now_seconds: float) -> Dictionary:
	var target_record: Dictionary = get_beam_output_record(beam_target_id)
	if target_record.is_empty():
		return {"applied": false, "failure_reason": "beam target not registered"}
	return _gobo_resources.apply_rotation_state(beam_target_id, wheel_id, wheel_instance_index, rotation_mode, revision, phase_degrees, angular_velocity_dps, reference_seconds, native_now_seconds, target_record)

func advance_gobo_motion(delta_seconds: float) -> void:
	_gobo_resources.advance_motion(delta_seconds, _beam_output_records_by_id)

func get_gobo_counters() -> Dictionary:
	return _gobo_resources.counters()

func install_manifest(renderer_manifest: Array, budget: SceneLoadBudget = null, keep_physical: bool = false) -> void:
	_reusable_outputs = _beam_output_records_by_geometry_key.duplicate() if keep_physical else {}
	_reused_output_keys.clear()
	clear_renderer_targets(keep_physical)
	installed_manifest = renderer_manifest
	_indexed_setup = OS.get_environment("PERAVIZ_SETUP_REFERENCE_INDEXES") != "1"
	_build_geometry_target_map(renderer_manifest)
	_index_emitter_ancestors()
	_index_beam_profiles(renderer_manifest)
	var total := _beam_profiles_by_geometry_key.size()
	var completed := 0
	# Native classification nominates provisional resource candidates before any shaft is allocated.
	for item in renderer_manifest:
		if item is not Dictionary: continue
		total += maxi(1, item.get("targets", []).size())
		for descriptor in item.get("render_emitter_groups", []):
			_render_emitter_groups.append(descriptor)
			if int(descriptor.get("presentation_class", 0)) == 1:
				for canonical in descriptor["physical_ids"]: _aggregate_candidates[int(canonical)] = true
	# Bind even canonical physical outputs with no live scalar contributor.
	for geometry_key in _beam_profiles_by_geometry_key:
		if budget != null and not await budget.target_checkpoint(completed, total): return
		completed += 1
		var emitter: Node3D = _geometry_targets_by_key.get(geometry_key) as Node3D
		if emitter != null:
			_resolve_beam_output_record(_fixture_uuid_from_geometry_key(geometry_key), emitter, int(_beam_profiles_by_geometry_key[geometry_key].get("beam_render_target_id", 0)))
	for item in renderer_manifest:
		if item is not Dictionary:
			continue
		var row: Dictionary = item
		_control_group_fallbacks.merge(row.get("control_group_fallbacks", {}), true)
		_render_group_diagnostics.merge(row.get("render_group_diagnostics", {}), true)
		var targets: Array = row.get("targets", [])
		if not targets.is_empty():
			for target_item in targets:
				if budget != null and not await budget.target_checkpoint(completed, total): return
				completed += 1
				if target_item is Dictionary:
					_register_renderer_target(target_item)
			continue
		if budget != null and not await budget.target_checkpoint(completed, total): return
		_register_legacy_manifest_row(row)
		completed += 1
	if budget != null: budget.report_render_progress(completed, total)
	if not keep_physical: _gobo_resources.rehydrate_renderer_state(_beam_output_records_by_id)
	_reusable_outputs.clear()
	_reused_output_keys.clear()
	if not keep_physical:
		_log_summary_once()
		_log_output_fanout_once()

# Break old control-group sharing only on the edited fixture before it gains independent routes.
func restore_individual_lenses(uuid: String) -> void:
	for key: String in _lens_material_cache:
		if not key.begins_with(uuid + "/"): continue
		for entry: Dictionary in _lens_material_cache[key]:
			var mesh: MeshInstance3D = entry.mesh
			if not is_instance_valid(mesh): continue
			var material: BaseMaterial3D = entry.get("individual_material", entry.material)
			entry.material = material
			if entry.surface == -1: mesh.material_override = material
			else: mesh.set_surface_override_material(entry.surface, material)

# Reset only the edited fixture before replaying the new interpretation of its held input.
func activation_output_indices(fixtures: Dictionary) -> PackedInt32Array:
	var indices := PackedInt32Array()
	for key: String in _beam_output_records_by_geometry_key:
		if not fixtures.has(_fixture_uuid_from_geometry_key(key)): continue
		var record: Dictionary = _beam_output_records_by_geometry_key[key]
		var index: int = record.get("dense_output_index", -1)
		if index >= 0 and not indices.has(index): indices.append(index)
	return indices

func reset_activation_targets(fixtures: Dictionary) -> void:
	for key: String in _beam_output_records_by_geometry_key:
		if fixtures.has(_fixture_uuid_from_geometry_key(key)):
			_gobo_resources.retire_mode_target(_beam_output_records_by_geometry_key[key], true)
	for key: String in _geometry_targets_by_key:
		if not fixtures.has(_fixture_uuid_from_geometry_key(key)): continue
		var node: Node3D = _geometry_targets_by_key[key]
		if node.has_meta("peraviz_mode_base_transform"):
			node.transform = node.get_meta("peraviz_mode_base_transform")

func reset_fixture_mode_effects(uuid: String, old_outputs: Array, reuse_geometry: bool) -> void:
	for record: Dictionary in old_outputs:
		if reuse_geometry:
			for light in record.get("emitter_anchors",[]):
				if is_instance_valid(light) and light.has_meta(OpticalProjectionScript.META) and OpticalProjectionScript.resolve(light).iris_opening != 1.0:
					_present_iris(record,1.0)
					break
		_gobo_resources.retire_mode_target(record, reuse_geometry)
	if not reuse_geometry: return
	for key: String in _geometry_targets_by_key:
		if not key.begins_with(uuid + "/"): continue
		var target: Node3D = _geometry_targets_by_key[key]
		if target.has_meta("peraviz_mode_base_transform"):
			target.transform = target.get_meta("peraviz_mode_base_transform")
	for key: String in _beam_output_records_by_geometry_key:
		if not key.begins_with(uuid + "/"): continue
		var record: Dictionary = _beam_output_records_by_geometry_key[key]
		_apply_initial_optics_profile(record.emitter_anchors, record.beam_optical_profile)
		for object: Light3D in record.emitter_anchors:
			if is_instance_valid(object):
				var params: Dictionary = object.get_meta("peraviz_beam_last_params", {})
				params["gobo_rotation_deg"] = 0.0
				object.set_meta("peraviz_beam_last_params", params)
				object.light_energy = 0.0
		for entry: Dictionary in record.lens_material_targets:
			entry.material.emission = record.beam_optical_profile.get("initial_source", Color.WHITE)
			entry.material.emission_energy_multiplier = 0.0

func install_mode_gobo_assets(rows: Array) -> void:
	_gobo_resources.install_or_update_assets(rows)

# Detach retired geometry's cache entries before its replacement is resolved.
func take_fixture_lens_cache(uuid: String) -> Dictionary:
	var retained: Dictionary = {}
	for key: String in _lens_material_cache.keys():
		if key.begins_with(uuid + "/"):
			retained[key] = _lens_material_cache[key]
			_lens_material_cache.erase(key)
	return retained

# Validate fixture-local targets before installing a new dense layout.
func mode_target_failure(uuid: String) -> String:
	for target in _target_resolution_failures.values():
		if target.get("fixture_uuid", "") == uuid:
			return str(target.get("reason", "Renderer target is unavailable."))
	return ""

func _log_output_fanout_once() -> void:
	var fanouts: Array[int] = []
	var top: Array[Dictionary] = []
	var histogram: Dictionary = {}
	var outputs_with_color: Dictionary = {}
	for target_id in _dimmer_targets:
		var count: int = ((_dimmer_targets[target_id] as Dictionary).get("beam_output_records", []) as Array).size()
		fanouts.append(count)
		top.append({"target_id": int(target_id), "outputs": count})
		histogram[count] = int(histogram.get(count, 0)) + 1
	for target_record_item in _color_targets.values():
		for output_item in (target_record_item as Dictionary).get("beam_output_records", []):
			if output_item is Dictionary:
				outputs_with_color[int((output_item as Dictionary).get("beam_render_target_id", 0))] = true
	if fanouts.is_empty():
		return
	fanouts.sort()
	top.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["outputs"]) > int(b["outputs"]))
	var median_index: int = int(floor(float(fanouts.size()) * 0.5))
	print("[native-renderer-fanout] dimmer_targets=%d output_records=%d unique_emitters=%d color_outputs=%d min=%d median=%d max=%d fanout_hist=%s top=%s" % [_dimmer_targets.size(), _beam_output_records_by_id.size(), get_emitter_anchors().size(), outputs_with_color.size(), fanouts[0], fanouts[median_index], fanouts[-1], str(histogram), str(top.slice(0, mini(10, top.size())))])

func apply_transform_targets(pan_component_id: int, tilt_component_id: int, pan_degrees: float, tilt_degrees: float) -> Dictionary:
	var pan_axis: Node3D = _pan_targets.get(pan_component_id, null) as Node3D
	var tilt_axis: Node3D = _tilt_targets.get(tilt_component_id, null) as Node3D
	var result: Dictionary = {"pan_requested": pan_component_id > 0, "pan_applied": false, "tilt_requested": tilt_component_id > 0, "tilt_applied": false, "failed": 0}
	if pan_component_id > 0 and pan_axis != null:
		pan_axis.rotation_degrees.y = pan_degrees
		result["pan_applied"] = true
	elif pan_component_id > 0:
		if not _target_resolution_failures.has(pan_component_id):
			_target_resolution_failures[pan_component_id] = {"target_id": pan_component_id, "semantic": "pan", "reason": "target never registered"}
		result["failed"] = int(result["failed"]) + 1
	if tilt_component_id > 0 and tilt_axis != null:
		tilt_axis.rotation_degrees.x = tilt_degrees
		result["tilt_applied"] = true
	elif tilt_component_id > 0:
		if not _target_resolution_failures.has(tilt_component_id):
			_target_resolution_failures[tilt_component_id] = {"target_id": tilt_component_id, "semantic": "tilt", "reason": "target never registered"}
		result["failed"] = int(result["failed"]) + 1
	return result

func apply_transform_targets_fast(pan_component_id: int, tilt_component_id: int, pan_degrees: float, tilt_degrees: float) -> bool:
	var applied: bool = false
	var pan_axis: Node3D = _pan_targets.get(pan_component_id, null) as Node3D
	var tilt_axis: Node3D = _tilt_targets.get(tilt_component_id, null) as Node3D
	if pan_component_id > 0 and pan_axis != null:
		pan_axis.rotation_degrees.y = pan_degrees
		applied = true
	if tilt_component_id > 0 and tilt_axis != null:
		tilt_axis.rotation_degrees.x = tilt_degrees
		applied = true
	return applied

func has_dimmer_target(dimmer_target_id: int) -> bool:
	return dimmer_target_id > 0 and _dimmer_targets.has(dimmer_target_id)

func has_optics_target(optics_target_id: int) -> bool:
	return optics_target_id > 0 and _optics_targets.has(optics_target_id)

func has_color_target(color_target_id: int) -> bool:
	return color_target_id > 0 and _color_targets.has(color_target_id)

func get_optics_target_record(optics_target_id: int) -> Dictionary:
	if optics_target_id <= 0:
		return {}
	return _optics_targets.get(optics_target_id, {})

func get_dimmer_target_record(dimmer_target_id: int) -> Dictionary:
	if dimmer_target_id <= 0:
		return {}
	return _dimmer_targets.get(dimmer_target_id, {})

func get_color_target_record(color_target_id: int) -> Dictionary:
	if color_target_id <= 0:
		return {}
	return _color_targets.get(color_target_id, {})

func has_beam_output_record(beam_target_id: int) -> bool:
	return beam_target_id > 0 and _beam_output_records_by_id.has(beam_target_id)

func get_beam_output_record(beam_target_id: int) -> Dictionary:
	if beam_target_id <= 0:
		return {}
	return _beam_output_records_by_id.get(beam_target_id, {})

func get_emitter_anchors() -> Array:
	var result: Array = []
	var seen: Dictionary = {}
	for record_item in _beam_output_records_by_id.values():
		var record: Dictionary = record_item
		for light_item in record.get("emitter_anchors", []):
			var light: SpotLight3D = light_item as SpotLight3D
			if light == null or not is_instance_valid(light) or seen.has(light.get_instance_id()):
				continue
			seen[light.get_instance_id()] = true
			result.append(light)
	return result

func get_presentation_ownership_diagnostics(active_emitter_ids: Dictionary) -> Dictionary:
	var unique_emitters: Dictionary = {}
	var active_emitters: Dictionary = {}
	var active_records: int = 0
	for record_item in _beam_output_records_by_id.values():
		var record: Dictionary = record_item
		var record_active: bool = false
		for light_item in record.get("emitter_anchors", []):
			var light: SpotLight3D = light_item as SpotLight3D
			if light == null or not is_instance_valid(light):
				continue
			var light_id: int = light.get_instance_id()
			unique_emitters[light_id] = true
			if active_emitter_ids.has(light_id):
				active_emitters[light_id] = true
				record_active = true
		if record_active:
			active_records += 1
	return {
		"native_dimmer_targets": _dimmer_targets.size(),
		"native_output_records": _beam_output_records_by_id.size(),
		"unique_native_emitters": unique_emitters.size(),
		"active_output_records": active_records,
		"active_native_emitters": active_emitters.size(),
	}

# Build only at a target-generation boundary. Live replacements address exact
# record slots; they never rescan all targets for each physical emitter.
func _ensure_shaft_record_index() -> void:
	if not _shaft_record_index_dirty: return
	_shaft_record_index_dirty = false
	_shaft_record_index.clear()
	shaft_registry_scans += 1
	var records: Array = _beam_output_records_by_id.values()
	for target_map in [_dimmer_targets, _optics_targets, _color_targets]: records.append_array(target_map.values())
	for record in records:
		var anchors: Array = record.get("emitter_anchors", [])
		for index in range(anchors.size()):
			if not is_instance_valid(anchors[index]): continue
			var id: int = anchors[index].get_instance_id()
			if not _shaft_record_index.has(id): _shaft_record_index[id] = []
			_shaft_record_index[id].append([record, index])

func rebind_beam_resource(light: SpotLight3D, beam: MeshInstance3D) -> void:
	if not is_instance_valid(light): return
	_ensure_shaft_record_index()
	shaft_registry_calls += 1
	_write_shaft_slots(light.get_instance_id(), beam)

# Batches share the same generation-scoped reverse index as individual replacements.
func rebind_shaft_instances(changes: Dictionary) -> void:
	if changes.is_empty(): return
	_ensure_shaft_record_index()
	shaft_registry_calls += 1
	for id in changes: _write_shaft_slots(id, changes[id])

func _write_shaft_slots(id: int, beam: MeshInstance3D) -> void:
	for slot in _shaft_record_index.get(id, []):
		var beams: Array = slot[0].get("beam_instances", [])
		while beams.size() <= slot[1]: beams.append(null)
		beams[slot[1]] = beam
		slot[0]["beam_instances"] = beams

func get_target_failure(target_id: int) -> Variant:
	return _target_resolution_failures.get(target_id, null)

func get_summary() -> Dictionary:
	return {
		"pan_targets_resolved": _pan_targets.size(),
		"tilt_targets_resolved": _tilt_targets.size(),
		"dimmer_targets_resolved": _dimmer_targets.size(),
		"optics_targets_resolved": _optics_targets.size(),
		"color_targets_resolved": _color_targets.size(),
		"registry_summary": _summary.duplicate(true),
		"target_resolution_failures": _target_resolution_failures.duplicate(true),
	}

func _register_legacy_manifest_row(row: Dictionary) -> void:
	var fixture_uuid: String = str(row.get("fixture_uuid", ""))
	if fixture_uuid.is_empty():
		return
	_register_axis_target(_pan_targets, row, int(row.get("pan_component_id", 0)), str(row.get("pan_geometry_key", "")), "pan")
	_register_axis_target(_tilt_targets, row, int(row.get("tilt_component_id", 0)), str(row.get("tilt_geometry_key", "")), "tilt")
	_register_dimmer_target(row, int(row.get("dimmer_target_id", 0)), fixture_uuid, str(row.get("dimmer_geometry_key", "")))

func _register_renderer_target(target: Dictionary) -> void:
	var semantic: String = str(target.get("semantic", "")).to_lower()
	var fixture_uuid: String = str(target.get("fixture_uuid", ""))
	var geometry_key: String = str(target.get("geometry_key", ""))
	if semantic == "pan":
		_register_axis_target(_pan_targets, target, int(target.get("target_id", target.get("component_id", 0))), geometry_key, "pan")
	elif semantic == "tilt":
		_register_axis_target(_tilt_targets, target, int(target.get("target_id", target.get("component_id", 0))), geometry_key, "tilt")
	elif semantic == "dimmer":
		_register_dimmer_target(target, int(target.get("render_target_id", target.get("target_id", 0))), fixture_uuid, geometry_key)
	elif semantic == "color":
		_register_color_target(target, int(target.get("render_target_id", target.get("target_id", 0))), fixture_uuid, geometry_key)
	elif semantic == "zoom" or semantic == "beam_profile":
		if semantic == "zoom": _zoom_authority_targets[int(target.get("render_target_id", target.get("target_id", 0)))] = true
		_register_optics_target(target, int(target.get("render_target_id", target.get("target_id", 0))), fixture_uuid, geometry_key)

func _new_summary() -> Dictionary:
	return {
		"imported_geometry_keys": 0,
		"empty_manifest_geometry_keys": 0,
		"duplicate_imported_geometry_keys": 0,
		"duplicate_manifest_target_ids": 0,
		"registration_timing_failures": 0,
		"pan_requested": 0,
		"pan_resolved": 0,
		"pan_failed": 0,
		"tilt_requested": 0,
		"tilt_resolved": 0,
		"tilt_failed": 0,
		"dimmer_requested": 0,
		"optics_requested": 0,
		"optics_resolved": 0,
		"optics_failed": 0,
		"dimmer_resolved": 0,
		"dimmer_failed": 0,
		"dimmer_owner_geometries_resolved": 0,
		"dimmer_targets_with_emitter_nodes": 0,
		"dimmer_targets_with_lights": 0,
		"dimmer_targets_with_beam_instances": 0,
		"dimmer_targets_with_lens_materials": 0,
		"dimmer_targets_with_optional_spotlights": 0,
		"dimmer_targets_with_no_mutable_resource": 0,
		"dimmer_target_overlaps": 0,
		"beam_profiles_indexed": 0,
		"duplicate_beam_profile_geometry_keys": 0,
		"emitter_nodes_missing_beam_profile": 0,
		"projected_beam_profiles": 0,
		"emission_only_beam_profiles": 0,
		"explicit_luminous_flux_profiles": 0,
		"default_luminous_flux_profiles": 0,
		"invalid_luminous_flux_profiles": 0,
		"dimmer_projected_flux_sum_lm": 0.0,
		"dimmer_emission_only_flux_sum_lm": 0.0,
		"first_failures": [],
	}

func _build_geometry_target_map(renderer_manifest: Array) -> void:
	var fixture_uuids: Dictionary = {}
	for item in renderer_manifest:
		if item is Dictionary:
			var fixture_uuid: String = str(item.get("fixture_uuid", ""))
			if not fixture_uuid.is_empty():
				fixture_uuids[fixture_uuid] = true
	for node_id in _node_index.keys():
		var node3d: Node3D = _node_index.get(node_id, null) as Node3D
		if node3d == null:
			continue
		var key: String = str(node3d.get_meta("peraviz_gdtf_geometry_key", ""))
		if key.is_empty():
			continue
		var fixture_uuid: String = str(node3d.get_meta("peraviz_fixture_uuid", ""))
		if fixture_uuid.is_empty():
			fixture_uuid = _fixture_uuid_from_geometry_key(key)
		if not fixture_uuids.has(fixture_uuid):
			continue
		if _geometry_targets_by_key.has(key):
			_summary["duplicate_imported_geometry_keys"] = int(_summary.get("duplicate_imported_geometry_keys", 0)) + 1
		_geometry_targets_by_key[key] = node3d
	_summary["imported_geometry_keys"] = _geometry_targets_by_key.size()

func _index_beam_profiles(renderer_manifest: Array) -> void:
	for item in renderer_manifest:
		if item is not Dictionary:
			continue
		for target_item in (item as Dictionary).get("targets", []):
			if target_item is not Dictionary:
				continue
			var target: Dictionary = target_item
			if str(target.get("semantic", "")).to_lower() != "beam_profile":
				continue
			var geometry_key: String = str(target.get("geometry_key", ""))
			if geometry_key.is_empty():
				continue
			if _beam_profiles_by_geometry_key.has(geometry_key):
				_increment_counter("duplicate_beam_profile_geometry_keys")
				continue
			var profile: Dictionary = target.get("beam_optical_profile", {})
			profile["geometry_key"] = geometry_key
			profile["presentation_control_group"] = int(target.get("presentation_control_group", 0))
			profile["beam_render_target_id"] = int(target.get("render_target_id", target.get("target_id", 0)))
			_beam_profiles_by_geometry_key[geometry_key] = profile
			_increment_counter("beam_profiles_indexed")
			if bool(profile.get("has_projected_beam", true)):
				_increment_counter("projected_beam_profiles")
			else:
				_increment_counter("emission_only_beam_profiles")
			match str(profile.get("luminous_flux_source", "")):
				"explicit":
					_increment_counter("explicit_luminous_flux_profiles")
				"gdtf_default":
					_increment_counter("default_luminous_flux_profiles")
				"invalid_safe_value":
					_increment_counter("invalid_luminous_flux_profiles")

func _register_axis_target(targets: Dictionary, manifest_row: Dictionary, target_id: int, geometry_key: String, role: String) -> void:
	if target_id <= 0:
		return
	_increment_counter("%s_requested" % role)
	if geometry_key.is_empty():
		_increment_counter("empty_manifest_geometry_keys")
		_register_target_failure(manifest_row, target_id, role, "Manifest target has an empty canonical geometry key.")
		return
	if targets.has(target_id):
		_increment_counter("duplicate_manifest_target_ids")
		_register_target_failure(manifest_row, target_id, role, "Duplicate native target handle in renderer manifest.")
		return
	var target: Node3D = _geometry_targets_by_key.get(geometry_key, null) as Node3D
	if target == null:
		_register_target_failure(manifest_row, target_id, role, "No imported geometry node has canonical geometry key %s" % geometry_key)
		return
	if not target.has_meta("peraviz_mode_base_transform"): target.set_meta("peraviz_mode_base_transform", target.transform)
	targets[target_id] = target
	_increment_counter("%s_resolved" % role)

func _resolve_beam_target_resources(manifest_row: Dictionary, target_id: int, fixture_uuid: String, geometry_key: String, role: String, _cache_suffix: String = "") -> Dictionary:
	if geometry_key.is_empty():
		_increment_counter("empty_manifest_geometry_keys")
		_register_target_failure(manifest_row, target_id, role, "Manifest target has an empty canonical geometry key.")
		return {}
	var target: Node3D = _geometry_targets_by_key.get(geometry_key, null) as Node3D
	if target == null:
		_register_target_failure(manifest_row, target_id, role, "No imported geometry node has canonical geometry key %s" % geometry_key)
		return {}
	var emitter_nodes: Array = _collect_descendant_emitters(geometry_key)
	if role == "dimmer":
		emitter_nodes = _filter_dimmer_target_emitters(manifest_row, target_id, emitter_nodes)
	var output_records: Array = []
	for emitter_node in emitter_nodes:
		var output_record: Dictionary = _resolve_beam_output_record(fixture_uuid, emitter_node as Node3D, target_id)
		if not output_record.is_empty():
			output_records.append(output_record)
	return _build_semantic_target_record(manifest_row, target_id, fixture_uuid, geometry_key, target, output_records)

func _resolve_beam_output_record(fixture_uuid: String, emitter_node: Node3D, fallback_target_id: int) -> Dictionary:
	if emitter_node == null:
		return {}
	var geometry_key: String = str(emitter_node.get_meta("peraviz_gdtf_geometry_key", ""))
	if geometry_key.is_empty():
		return {}
	if _beam_output_records_by_geometry_key.has(geometry_key):
		return _beam_output_records_by_geometry_key.get(geometry_key, {})
	var profile: Dictionary = _profile_for_geometry_key(geometry_key)
	if profile.is_empty():
		_increment_counter("emitter_nodes_missing_beam_profile")
		profile = _default_profile_for_geometry_key(geometry_key)
	var beam_render_target_id: int = int(profile.get("beam_render_target_id", fallback_target_id))
	var previous: Dictionary = _reusable_outputs.get(geometry_key, {})
	if previous.get("emitter_node") == emitter_node and previous.get("beam_render_target_id") == beam_render_target_id:
		var reused := previous.duplicate()
		# The same physical geometry can change between additive and static modes.
		reused["beam_optical_profile"] = profile
		reused["presentation_control_group"] = int(profile.get("presentation_control_group", 0))
		_beam_output_records_by_geometry_key[geometry_key] = reused
		_beam_output_records_by_id[beam_render_target_id] = reused
		_reused_output_keys[geometry_key] = true
		return reused
	var emitter_anchors: Array = _call_array("collect_emitter_lights", [geometry_key, [emitter_node]])
	if _aggregate_candidates.has(beam_render_target_id):
		for light in emitter_anchors: _call_variant("prepare_deferred_shaft", [light, profile])
	var emitter_records: Array = _build_emitter_records([emitter_node], emitter_anchors)
	var lens_material_targets: Array = _prepare_lens_materials(geometry_key, [emitter_node])
	_apply_lens_profiles(lens_material_targets)
	var beam_instances: Array = _prepare_beam_instances(emitter_anchors)
	var output_record: Dictionary = {
		"beam_render_target_id": beam_render_target_id,
		"presentation_control_group": int(profile.get("presentation_control_group", 0)),
		"fixture_uuid": fixture_uuid,
		"geometry_key": geometry_key,
		"owner_geometry_key": geometry_key,
		"emitter_node": emitter_node,
		"emitter_nodes": [emitter_node],
		"emitter_anchors": emitter_anchors,
		"optional_spotlights": emitter_anchors,
		"beam_instances": beam_instances,
		"lens_material_targets": lens_material_targets,
		"emitter_records": emitter_records,
		"emitter_photometrics": emitter_records,
		"beam_optical_profile": profile,
		"projected_lumen_scale": float(profile.get("projected_lumen_scale", 1.0)),
		"emission_lumen_scale": float(profile.get("emission_lumen_scale", 1.0)),
		"has_projected_beam": bool(profile.get("has_projected_beam", true)),
	}
	_beam_output_records_by_geometry_key[geometry_key] = output_record
	if beam_render_target_id > 0:
		_beam_output_records_by_id[beam_render_target_id] = output_record
		_shaft_record_index_dirty = true
	return output_record

func _build_semantic_target_record(manifest_row: Dictionary, target_id: int, fixture_uuid: String, geometry_key: String, target: Node3D, output_records: Array) -> Dictionary:
	var emitter_nodes: Array = []
	var emitter_anchors: Array = []
	var beam_instances: Array = []
	var lens_material_targets: Array = []
	var emitter_records: Array = []
	for output_item in output_records:
		var output_record: Dictionary = output_item
		emitter_nodes.append_array(output_record.get("emitter_nodes", []))
		emitter_anchors.append_array(output_record.get("emitter_anchors", []))
		beam_instances.append_array(output_record.get("beam_instances", []))
		lens_material_targets.append_array(output_record.get("lens_material_targets", []))
		emitter_records.append_array(output_record.get("emitter_records", []))
	return {
		"fixture_uuid": fixture_uuid,
		"property_id": int(manifest_row.get("property_id", 0)),
		"component_id": int(manifest_row.get("component_id", 0)),
		"render_target_id": target_id,
		"target_id": target_id,
		"owner_geometry_key": geometry_key,
		"owner_geometry_node": target,
		"geometry_nodes": [target],
		"emitter_nodes": emitter_nodes,
		"emitter_anchors": emitter_anchors,
		"optional_spotlights": emitter_anchors,
		"beam_instances": beam_instances,
		"lens_material_targets": lens_material_targets,
		"emitter_records": emitter_records,
		"emitter_photometrics": emitter_records,
		"beam_output_records": output_records,
	}

func _register_dimmer_target(manifest_row: Dictionary, target_id: int, fixture_uuid: String, geometry_key: String) -> void:
	if target_id <= 0:
		return
	_increment_counter("dimmer_requested")
	if _dimmer_targets.has(target_id):
		_increment_counter("duplicate_manifest_target_ids")
		_register_target_failure(manifest_row, target_id, "dimmer", "Duplicate native Dimmer target handle in renderer manifest.")
		return
	var record: Dictionary = _resolve_beam_target_resources(manifest_row, target_id, fixture_uuid, geometry_key, "dimmer")
	if record.is_empty():
		return
	_dimmer_targets[target_id] = record
	_shaft_record_index_dirty = true
	_increment_counter("dimmer_owner_geometries_resolved")
	if not record.get("emitter_nodes", []).is_empty():
		_increment_counter("dimmer_targets_with_emitter_nodes")
	if not record.get("emitter_anchors", []).is_empty():
		_increment_counter("dimmer_targets_with_lights")
		_increment_counter("dimmer_targets_with_optional_spotlights")
	if not record.get("beam_instances", []).is_empty():
		_increment_counter("dimmer_targets_with_beam_instances")
	if not record.get("lens_material_targets", []).is_empty():
		_increment_counter("dimmer_targets_with_lens_materials")
	var projected_flux_sum: float = 0.0
	var emission_only_flux_sum: float = 0.0
	for item in record.get("emitter_records", []):
		var emitter_record: Dictionary = item
		if bool(emitter_record.get("has_projected_beam", true)):
			projected_flux_sum += float(emitter_record.get("effective_luminous_flux_lm", 0.0))
		else:
			emission_only_flux_sum += float(emitter_record.get("effective_luminous_flux_lm", 0.0))
	_summary["dimmer_projected_flux_sum_lm"] = float(_summary.get("dimmer_projected_flux_sum_lm", 0.0)) + projected_flux_sum
	_summary["dimmer_emission_only_flux_sum_lm"] = float(_summary.get("dimmer_emission_only_flux_sum_lm", 0.0)) + emission_only_flux_sum
	if record.get("emitter_anchors", []).is_empty() and record.get("beam_instances", []).is_empty() and record.get("lens_material_targets", []).is_empty():
		_increment_counter("dimmer_targets_with_no_mutable_resource")
	_increment_counter("dimmer_resolved")

func _register_color_target(manifest_row: Dictionary, target_id: int, fixture_uuid: String, geometry_key: String) -> void:
	if target_id <= 0:
		return
	_increment_counter("color_requested")
	if _color_targets.has(target_id):
		_increment_counter("duplicate_manifest_target_ids")
		_register_target_failure(manifest_row, target_id, "color", "Duplicate native Color target handle in renderer manifest.")
		return
	var record: Dictionary = _resolve_beam_target_resources(manifest_row, target_id, fixture_uuid, geometry_key, "color", ":color")
	if record.is_empty():
		return
	_color_targets[target_id] = record
	_shaft_record_index_dirty = true
	_increment_counter("color_resolved")

func _register_optics_target(manifest_row: Dictionary, target_id: int, fixture_uuid: String, geometry_key: String) -> void:
	if target_id <= 0:
		return
	_increment_counter("optics_requested")
	if _optics_targets.has(target_id):
		var existing: Dictionary = _optics_targets.get(target_id, {})
		var profile: Dictionary = manifest_row.get("beam_optical_profile", {})
		if not profile.is_empty():
			existing["beam_optical_profile"] = profile
			if not _reused_output_keys.has(geometry_key): _apply_initial_optics_profile(existing.get("emitter_anchors", []), profile)
			_optics_targets[target_id] = existing
			_shaft_record_index_dirty = true
		return
	var record: Dictionary = _resolve_beam_target_resources(manifest_row, target_id, fixture_uuid, geometry_key, "optics", ":optics")
	if record.is_empty():
		return
	var optical_profile: Dictionary = manifest_row.get("beam_optical_profile", {})
	record["beam_optical_profile"] = optical_profile
	if not _reused_output_keys.has(geometry_key): _apply_initial_optics_profile(record.get("emitter_anchors", []), optical_profile)
	_optics_targets[target_id] = record
	_shaft_record_index_dirty = true
	_increment_counter("optics_resolved")

func _apply_initial_optics_profile(emitter_anchors: Array, optical_profile: Dictionary) -> void:
	if optical_profile.is_empty():
		return
	for anchor in emitter_anchors:
		var light: SpotLight3D = anchor as SpotLight3D
		if light == null or not is_instance_valid(light):
			continue
		var existing_params: Dictionary = light.get_meta("peraviz_beam_last_params", {}) if light.has_meta("peraviz_beam_last_params") else {}
		var aperture := Aperture.cache_aperture(light, optical_profile, true)
		var render_radius: float = aperture.render_near_radius_m
		var initial: Callable = _callbacks.get("initial_aperture_params", Callable())
		var params := existing_params.duplicate()
		if params.is_empty() and initial.is_valid():
			params = initial.call(light, float(optical_profile.get("beam_angle", 25.0)), render_radius)
		var beam_range := clampf(float(params.get("beam_visual_length_m", params.get("beam_range", light.spot_range))), 1.0, 150.0)
		for key in ["beam_type_explicit", "beam_angle_explicit", "field_angle_explicit"]:
			params[key] = bool(optical_profile.get(key, false))
		for key in ["beam_angle_source", "field_angle_source"]:
			if optical_profile.has(key): params[key] = optical_profile[key]
		params["beam_type"] = str(optical_profile.get("beam_type", params.get("beam_type", "Wash")))
		params["beam_angle"] = float(optical_profile.get("beam_angle", params.get("beam_angle", 25.0)))
		params["field_angle"] = float(optical_profile.get("field_angle", params.get("field_angle", 0.0)))
		params["profile_beam_angle"] = float(optical_profile.get("beam_angle", params.get("beam_angle", 25.0)))
		if optical_profile.has("initial_source"):
			var source: Color = optical_profile.initial_source
			params["beam_color"] = Color(source.r, source.g, source.b)
			light.light_color = params["beam_color"]
		params["lens_radius"] = render_radius
		params["render_near_radius_m"] = render_radius
		params["official_beam_radius_m"] = float(optical_profile.get("official_beam_radius_m", params.get("official_beam_radius_m", 0.0)))
		params["measured_model_aperture_radius_m"] = aperture.measured_model_aperture_radius_m
		params["render_near_radius_source"] = aperture.render_near_radius_source
		params["rectangle_ratio"] = float(optical_profile.get("rectangle_ratio", params.get("rectangle_ratio", 1.7777)))
		params["beam_visual_length_m"] = beam_range
		params["beam_range"] = beam_range
		params["scaled_intensity"] = float(params.get("scaled_intensity", 0.0))
		params["beam_intensity"] = float(params.get("beam_intensity", 0.0))
		params["normalized_dimmer"] = float(params.get("normalized_dimmer", 0.0))
		light.set_meta("peraviz_beam_last_params", params)
		var callback: Callable = _callbacks.get("apply_beam_optics", Callable())
		if callback.is_valid():
			callback.call(light, params)
		if not _aperture_filter.is_empty():
			var geometry: String = light.get_parent().get_meta("peraviz_gdtf_geometry_key", "")
			if geometry.to_lower().begins_with(_aperture_filter + "/"):
				var inspection := params.duplicate()
				inspection["wash_intersection_width_m"] = _inspection_width()
				BeamPresentationDiagnostics.aperture_overlay(light, geometry, aperture, inspection)

func _inspection_width() -> float:
	var callback: Callable = _callbacks.get("apply_beam_optics", Callable())
	var viewer: Object = callback.get_object()
	return float(viewer.get("_visual_settings").get("wash_intersection_width_m", 0.5)) if viewer != null else 0.0

func _prepare_beam_instances(emitter_anchors: Array) -> Array:
	var beam_instances: Array = []
	for anchor in emitter_anchors:
		var spot: SpotLight3D = anchor as SpotLight3D
		if spot == null or not is_instance_valid(spot):
			continue
		var profile: Dictionary = spot.get_meta("peraviz_beam_optical_profile", {}) if spot.has_meta("peraviz_beam_optical_profile") else {}
		if not bool(profile.get("has_projected_beam", true)):
			continue
		spot.visible = false
		spot.light_energy = 0.0
		spot.set_meta("peraviz_beam_base_intensity", 0.0)
		_call_void("ensure_beam_runtime", [spot])
		var beam: MeshInstance3D = _call_variant("get_beam_resource", [spot]) as MeshInstance3D
		if beam != null and is_instance_valid(beam):
			beam.visible = false
			beam_instances.append(beam)
	return beam_instances

func _filter_dimmer_target_emitters(manifest_row: Dictionary, target_id: int, emitter_nodes: Array) -> Array:
	var filtered: Array = []
	for emitter_node in emitter_nodes:
		var node3d: Node3D = emitter_node as Node3D
		if node3d == null:
			continue
		var emitter_key: String = str(node3d.get_meta("peraviz_gdtf_geometry_key", ""))
		if emitter_key.is_empty():
			continue
		if _dimmer_emitter_owner_by_key.has(emitter_key):
			_increment_counter("dimmer_target_overlaps")
			_register_target_failure(manifest_row, target_id, "dimmer", "Emitter %s is already owned by Dimmer target %s." % [emitter_key, str(_dimmer_emitter_owner_by_key.get(emitter_key))])
			continue
		_dimmer_emitter_owner_by_key[emitter_key] = target_id
		filtered.append(node3d)
	return filtered

func _profile_for_geometry_key(geometry_key: String) -> Dictionary:
	if geometry_key.is_empty():
		return {}
	return _beam_profiles_by_geometry_key.get(geometry_key, {})

func _default_profile_for_geometry_key(geometry_key: String) -> Dictionary:
	return {
		"geometry_key": geometry_key,
		"has_projected_beam": true,
		"projected_lumen_scale": 1.0,
		"emission_lumen_scale": 1.0,
		"effective_luminous_flux_lm": 10000.0,
		"luminous_flux_source": "legacy_default",
	}

func _build_emitter_records(emitter_nodes: Array, emitter_anchors: Array) -> Array:
	var records: Array = []
	for index in range(emitter_nodes.size()):
		var node3d: Node3D = emitter_nodes[index] as Node3D
		if node3d == null:
			continue
		var geometry_key: String = str(node3d.get_meta("peraviz_gdtf_geometry_key", ""))
		var profile: Dictionary = _profile_for_geometry_key(geometry_key)
		if profile.is_empty():
			_increment_counter("emitter_nodes_missing_beam_profile")
			profile = _default_profile_for_geometry_key(geometry_key)
		var record: Dictionary = profile.duplicate(true)
		record["geometry_key"] = geometry_key
		if index < emitter_anchors.size() and emitter_anchors[index] is SpotLight3D:
			var light: SpotLight3D = emitter_anchors[index]
			Aperture.cache_aperture(light, record, profile.get("luminous_flux_source") != "legacy_default")
			light.set_meta("peraviz_beam_optical_profile", record)
			light.set_meta("peraviz_has_projected_beam", bool(record.get("has_projected_beam", true)))
		records.append(record)
	return records

func _apply_lens_profiles(lens_material_targets: Array) -> void:
	for target in lens_material_targets:
		if target is not Dictionary:
			continue
		var entry: Dictionary = target
		var existing_profile: Variant = entry.get("beam_optical_profile", {})
		if existing_profile is Dictionary and not (existing_profile as Dictionary).is_empty():
			continue
		entry["beam_optical_profile"] = _profile_for_geometry_key(str(entry.get("geometry_key", "")))

# Bind the model owned by this exact Beam, never a fixture-wide housing subtree.
func _prepare_lens_materials(cache_key: String, geometry_nodes: Array) -> Array:
	if _lens_material_cache.has(cache_key):
		return _lens_material_cache.get(cache_key, [])
	var targets: Array = []
	for geometry_node: Node3D in geometry_nodes:
		var verified: bool = bool(geometry_node.get_meta("peraviz_is_beam", false)) and not _profile_for_geometry_key(cache_key).is_empty()
		var visual: Node3D = geometry_node.get_meta("peraviz_model_visual") as Node3D if geometry_node.has_meta("peraviz_model_visual") else null
		if visual != null:
			if not bool(visual.get_meta("peraviz_model_fallback", false)):
				_prepare_lens_material_targets_recursive(visual, targets, cache_key, verified)
		else:
			_prepare_lens_material_targets_recursive(geometry_node, targets, cache_key, false)
	_lens_material_cache[cache_key] = targets
	return targets

func _prepare_lens_material_targets_recursive(node: Node3D, output_targets: Array, owner_key: String, verified: bool) -> void:
	if node == null or node is Light3D: return
	var key: String = str(node.get_meta("peraviz_gdtf_geometry_key", ""))
	if not key.is_empty() and key != owner_key: return
	if node is MeshInstance3D and (verified or _is_emitter_lens_mesh(node)):
		_prepare_mesh_lens_material_targets(node, output_targets, owner_key)
	for child in node.get_children():
		if child is Node3D:
			_prepare_lens_material_targets_recursive(child, output_targets, owner_key, verified)

func _prepare_mesh_lens_material_targets(mesh_instance: MeshInstance3D, output_targets: Array, owner_key: String) -> void:
	if mesh_instance.mesh == null: return
	var whole_override: bool = mesh_instance.material_override != null
	var surface_count: int = 1 if whole_override else mesh_instance.mesh.get_surface_count()
	for index in range(surface_count):
		var surface_index: int = -1 if whole_override else index
		var original_override: Material = mesh_instance.material_override if whole_override else mesh_instance.get_surface_override_material(index)
		var material: Material = original_override if original_override != null else mesh_instance.mesh.surface_get_material(index)
		var prepared: BaseMaterial3D = _prepare_lens_emissive_material(material, _profile_for_geometry_key(owner_key).get("initial_source", Color.WHITE))
		if prepared == null: continue
		if whole_override: mesh_instance.material_override = prepared
		else: mesh_instance.set_surface_override_material(index, prepared)
		output_targets.append({"mesh": mesh_instance, "surface": surface_index, "material": prepared, "individual_material": prepared, "source_material": material, "original_override": original_override, "geometry_key": owner_key, "beam_optical_profile": _profile_for_geometry_key(owner_key)})

func _prepare_lens_emissive_material(material: Material, source: Color = Color.WHITE) -> BaseMaterial3D:
	# Unknown shader/pass behavior keeps its authored appearance and exact fallback.
	if material != null and (not material is BaseMaterial3D or material.next_pass != null): return null
	var prepared: BaseMaterial3D = material.duplicate(false) as BaseMaterial3D if material != null else StandardMaterial3D.new()
	if prepared == null: return null
	prepared.emission_enabled = true
	prepared.emission = Color(source.r, source.g, source.b)
	prepared.emission_energy_multiplier = 0.0
	return prepared

# Setup-only reverse ancestry edges preserve the original geometry insertion order.
func _index_emitter_ancestors() -> void:
	_emitters_by_ancestor.clear()
	if not _indexed_setup: return
	for key: String in _geometry_targets_by_key:
		var node: Node3D = _geometry_targets_by_key[key]
		if not bool(node.get_meta("peraviz_is_emitter", false)): continue
		var ancestor: String = key
		while not ancestor.is_empty():
			if not _emitters_by_ancestor.has(ancestor): _emitters_by_ancestor[ancestor] = []
			_emitters_by_ancestor[ancestor].append(node)
			var separator: int = ancestor.rfind("/")
			if separator < 0: break
			ancestor = ancestor.substr(0, separator)

func _collect_descendant_emitters(geometry_key: String) -> Array:
	if _indexed_setup: return _emitters_by_ancestor.get(geometry_key, [])
	var nodes: Array = []
	var prefix: String = geometry_key + "/"
	for key in _geometry_targets_by_key.keys():
		var candidate_key: String = str(key)
		if candidate_key != geometry_key and not candidate_key.begins_with(prefix):
			continue
		var node: Node3D = _geometry_targets_by_key.get(key, null) as Node3D
		if node != null and bool(node.get_meta("peraviz_is_emitter", false)):
			nodes.append(node)
	return nodes

func _fixture_uuid_from_geometry_key(geometry_key: String) -> String:
	var slash_index: int = geometry_key.find("/")
	return geometry_key if slash_index < 0 else geometry_key.substr(0, slash_index)

func _increment_counter(key: String) -> void:
	_summary[key] = int(_summary.get(key, 0)) + 1

func _register_target_failure(manifest_row: Dictionary, target_id: int, semantic: String, reason: String) -> void:
	_increment_counter("%s_failed" % semantic)
	var failure: Dictionary = _target_failure(manifest_row, target_id, semantic, reason)
	_target_resolution_failures[target_id] = failure
	var failures: Array = _summary.get("first_failures", [])
	if failures.size() < 5:
		failures.append(failure)
	_summary["first_failures"] = failures

func _log_summary_once() -> void:
	print("[native-target-registry] imported_geometry_keys=%d pan=%d/%d/%d tilt=%d/%d/%d dimmer=%d/%d/%d dimmer_resources=owners:%d emitters:%d lights:%d beams:%d materials:%d empty:%d empty_manifest_keys=%d duplicate_imported_keys=%d duplicate_manifest_target_ids=%d registration_timing_failures=%d first_failures=%s" % [
		int(_summary.get("imported_geometry_keys", 0)),
		int(_summary.get("pan_requested", 0)),
		int(_summary.get("pan_resolved", 0)),
		int(_summary.get("pan_failed", 0)),
		int(_summary.get("tilt_requested", 0)),
		int(_summary.get("tilt_resolved", 0)),
		int(_summary.get("tilt_failed", 0)),
		int(_summary.get("dimmer_requested", 0)),
		int(_summary.get("dimmer_resolved", 0)),
		int(_summary.get("dimmer_failed", 0)),
		int(_summary.get("dimmer_owner_geometries_resolved", 0)),
		int(_summary.get("dimmer_targets_with_emitter_nodes", 0)),
		int(_summary.get("dimmer_targets_with_lights", 0)),
		int(_summary.get("dimmer_targets_with_beam_instances", 0)),
		int(_summary.get("dimmer_targets_with_lens_materials", 0)),
		int(_summary.get("dimmer_targets_with_no_mutable_resource", 0)),
		int(_summary.get("empty_manifest_geometry_keys", 0)),
		int(_summary.get("duplicate_imported_geometry_keys", 0)),
		int(_summary.get("duplicate_manifest_target_ids", 0)),
		int(_summary.get("registration_timing_failures", 0)),
		_compact_failures_for_log(_summary.get("first_failures", [])),
	])

func _compact_failures_for_log(failures_variant: Variant) -> String:
	var failures: Array = failures_variant if failures_variant is Array else []
	if failures.is_empty():
		return "[]"
	var compact: Array = []
	for failure_variant in failures.slice(0, 3):
		var failure: Dictionary = failure_variant if failure_variant is Dictionary else {}
		compact.append({
			"fixture_uuid": str(failure.get("fixture_uuid", "")),
			"semantic": str(failure.get("semantic", "")),
			"target_id": int(failure.get("target_id", 0)),
			"reason": str(failure.get("reason", "")),
		})
	return str(compact)

func _target_failure(manifest_row: Dictionary, target_id: int, semantic: String, reason: String) -> Dictionary:
	var fixture_uuid: String = str(manifest_row.get("fixture_uuid", ""))
	var matching_keys: Array = _matching_imported_geometry_keys(fixture_uuid)
	return {
		"fixture_uuid": fixture_uuid,
		"fixture_id": int(manifest_row.get("fixture_id", 0)),
		"semantic": semantic,
		"target_id": target_id,
		"geometry_key": str(manifest_row.get("geometry_key", manifest_row.get("%s_geometry_key" % semantic, ""))),
		"matching_imported_key_count": matching_keys.size(),
		"matching_imported_key_sample": matching_keys.slice(0, 3),
		"fixture_root_path": _fixture_root_path(fixture_uuid),
		"reason": reason,
	}

func _matching_imported_geometry_keys(fixture_uuid: String) -> Array:
	var keys: Array = []
	var prefix: String = fixture_uuid + "/"
	for key in _geometry_targets_by_key.keys():
		var candidate: String = str(key)
		if candidate.begins_with(prefix):
			keys.append(candidate)
			if keys.size() >= 8:
				break
	return keys

func _fixture_root_path(fixture_uuid: String) -> String:
	if _scene_registry == null or fixture_uuid.is_empty() or not _scene_registry.has_method("get_fixture"):
		return ""
	var fixture_node: Node = _scene_registry.get_fixture(fixture_uuid)
	return str(fixture_node.get_path()) if fixture_node != null else ""

func _is_emitter_lens_mesh(mesh_instance: MeshInstance3D) -> bool:
	var callback: Callable = _callbacks.get("is_emitter_lens_mesh", Callable())
	if callback.is_valid():
		return bool(callback.call(mesh_instance))
	var name_hint: String = mesh_instance.name.to_lower()
	return name_hint.contains("lens") or name_hint.contains("glass")

func _call_array(callback_name: String, args: Array) -> Array:
	var value: Variant = _call_variant(callback_name, args)
	return value if value is Array else []

func _call_void(callback_name: String, args: Array) -> void:
	_call_variant(callback_name, args)

func _call_variant(callback_name: String, args: Array) -> Variant:
	if not _callbacks.has(callback_name):
		return null
	var callback: Callable = _callbacks[callback_name]
	if not callback.is_valid():
		return null
	return callback.callv(args)

# Exports immutable scene-generation routes once; physical outputs remain independent.
func get_dense_presentation_bindings() -> Dictionary:
	var ids := PackedInt32Array()
	var scales := PackedFloat32Array()
	var routes := PackedInt32Array()
	var authority_routes := PackedInt32Array()
	var outputs: Array = []
	var canonical_ids: Array = _beam_output_records_by_id.keys()
	canonical_ids.sort()
	var indices: Dictionary = {}
	for canonical_id in canonical_ids:
		var record: Dictionary = _beam_output_records_by_id[canonical_id]
		indices[canonical_id] = outputs.size()
		record["dense_output_index"] = outputs.size()
		record["dense_output_generation"] = _renderer_generation
		ids.append(int(canonical_id))
		scales.append(maxf(float(record.get("projected_lumen_scale", 1.0)), 0.0))
		outputs.append(record)
	for section in [2, 3, 4]:
		var target_map: Dictionary = _dimmer_targets if section == 2 else (_color_targets if section == 3 else _optics_targets)
		for target_id in target_map:
			for record in target_map[target_id].get("beam_output_records", []):
				var canonical_id: int = int(record.get("beam_render_target_id", 0))
				if indices.has(canonical_id):
					var route := PackedInt32Array([section, int(target_id), int(indices[canonical_id])])
					routes.append_array(route)
					# Native implicit intensity uses this exact Beam identity; authority stays in C++.
					if section == 3: routes.append_array(PackedInt32Array([2, int(target_id), int(indices[canonical_id])]))
					# Static per-Beam profiles are routes, never independent selected-mode Zoom authority.
					if section != 4 or _zoom_authority_targets.has(target_id): authority_routes.append_array(route)
	var render_groups: Array = []
	for descriptor in _render_emitter_groups:
		var bound: Dictionary = descriptor.duplicate(false)
		bound["anchor"] = _geometry_targets_by_key.get(str(descriptor.get("anchor_geometry_key", "")))
		render_groups.append(bound)
	return {"ids": ids, "scales": scales, "routes": routes, "authority_routes": authority_routes, "outputs": outputs, "render_groups": render_groups, "control_fallbacks": _control_group_fallbacks, "render_diagnostics": _render_group_diagnostics}

# Presentation policy never resets selected gobo assets or their monotonic motion clocks.
func set_presentation_enabled(enabled: bool) -> void:
	_gobo_resources.set_presentation_enabled(enabled, _beam_output_records_by_id)
