extends RefCounted

# Route and surface ownership changes still revoke the entire installation.
# Zoom itself only changes optical uniforms and sometimes the mesh geometry.
static func _eligible(adapter: RefCounted, handle: RefCounted) -> bool:
	if not handle.projected or handle.has_gobo or handle.binding_group: return false
	if not is_instance_valid(handle.light) or handle.light.light_projector != null: return false
	return adapter._renderer != null and adapter._renderer.has_method("supports_native_dynamic") \
		and adapter._renderer.supports_native_dynamic(handle.light, handle.beam)

static func matches(adapter: RefCounted, handle: RefCounted) -> bool:
	if not is_instance_valid(handle.beam): return false
	var material := handle.beam.material_override as ShaderMaterial
	return material != null and material.get_rid() == handle.binding_material \
		and (material.get_shader_parameter(&"use_control_group_state") == true) == handle.binding_group \
		and float(handle.params.get("intensity_visibility_threshold", 0.015)) == handle.binding_threshold \
		and _eligible(adapter, handle) == handle.binding_eligible

# Preserve the legacy loop for small scenes and all unsupported optical/resource policies.
static func install(adapter: RefCounted) -> void:
	adapter._record_event(&"native_beam_binding_passes")
	preload("res://scripts/runtime/native_shutter_bindings.gd").install(adapter)
	var objects := PackedInt64Array()
	var thresholds := PackedFloat64Array()
	objects.resize(adapter._render_bindings.rows.size())
	thresholds.resize(objects.size())
	thresholds.fill(0.015)
	var settings: Dictionary = adapter._loader.get("_visual_settings")
	var supported: bool = OS.get_environment("PERAVIZ_NATIVE_BEAM_APPLY") != "0" and adapter._renderer != null and adapter._renderer.has_method("supports_native_dynamic") and not adapter._diagnostic_open_surface_lights and not bool(settings.get("beam_debug_optics", false)) and not bool(settings.get("enable_realtime_spotlights", false)) and int(settings.get("beam_presentation", 1)) == 1
	var candidates: Array = []
	for row_index in range(adapter._render_bindings.rows.size()):
		var row = adapter._render_bindings.rows[row_index]
		for handle in row.output.lights:
			# A revoked native writer leaves the script's previous signature obsolete.
			if handle.native_candidate: handle.bound_state.invalidate()
			handle.native_candidate = false
			handle.binding_eligible = _eligible(adapter, handle)
		if not supported or row.presentation_class != 0 or row.output.lights.size() != 1: continue
		if not adapter._groups.is_empty() and adapter._groups[row.output.index] != null: continue
		var handle = row.output.lights[0]
		if not handle.binding_eligible: continue
		objects[row_index] = handle.beam.get_instance_id()
		thresholds[row_index] = handle.binding_threshold
		candidates.append(handle)
	if adapter._trace: adapter._totals["native_beam_eligible_candidates"] = candidates.size()
	# Application probes demonstrate gains at 32+ compatible independent resources.
	# Total physical outputs and aggregate rows never substitute for eligible candidates.
	if candidates.size() < 32:
		adapter._native.clear_beams()
		return
	if adapter._native.install_beams(adapter._generation, objects, thresholds):
		for handle in candidates: handle.native_candidate = true
