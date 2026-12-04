extends RefCounted

const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const Local = preload("res://scripts/runtime/local_atmosphere_settings.gd")

static func ready(viewer: Node) -> bool:
	var document: RefCounted = viewer.app_shell.document
	return document != null and document.native != null and document.native.state().ready and not viewer._scene_loading

static func adapter(viewer: Node) -> RefCounted:
	return viewer._fixture_light_apply_service._dense_adapter

# This snapshot is allowlisted at the source. Never export receiver peers or the
# full trace dictionary. Interval counters remain exclusively owned by CLI trace.
static func snapshot(viewer: Node, inventory: bool = false) -> Dictionary:
	var controller: RefCounted = viewer._dmx_controller
	var receiver: Object = controller._dmx_receiver
	var stats: Dictionary = receiver.get_stats() if is_instance_valid(receiver) else {}
	var dense := adapter(viewer)
	var native: Dictionary = dense._native.get_sizes() if dense != null and dense.is_installed() else {}
	var gobo: RefCounted = viewer._native_target_registry._gobo_resources
	var environment: Environment = viewer.world_environment.environment
	var runtime: Object = controller._dmx_fixture_runtime._native_visual_runtime if controller._dmx_fixture_runtime != null else null
	var evaluation: Dictionary = runtime.get_stats() if is_instance_valid(runtime) else {}
	var timing := {}
	for prefix in ["rx_to_native", "native_to_apply", "rx_to_apply"]:
		var count: int = stats.get(prefix + "_samples", 0)
		timing[prefix] = {"samples": count, "p50_us": stats.get(prefix + "_p50_us") if count > 0 else null,
			"p95_us": stats.get(prefix + "_p95_us") if count > 0 else null}
	var result := {
		"show_loaded": not viewer._loaded_mvr_path.is_empty(),
		"configured_fixtures": viewer._scene_registry._fixture_entries.size(),
		"physical_emitter_outputs": native.get("physical_outputs"),
		"configured_render_rows": native.get("render_rows"),
		"aggregate_groups": dense._render_bindings.aggregate_outputs().size() if dense != null else null,
		"active_custom_footprints": native.get("active_custom_footprints"),
		"active_shutter_authorities": native.get("shutter_active_authorities"),
		"shutter_evaluations_total": native.get("shutter_waveform_evaluations"),
		"active_continuous_gobo_layers": gobo._active_continuous_layers.size(),
		"native_presentation_bytes": native.get("native_buffer_bytes"),
		"visible_shafts": null, "bound_shafts": null, "visible_realtime_lights": null,
		"receiver_running": controller.is_dmx_enabled(), "receiving_signal": controller._last_receiving_signal,
		"last_packet_ms_ago": stats.get("last_packet_ms_ago"), "accepted_packets_total": stats.get("valid_artdmx_accepted"),
		"relevant_packets_total": stats.get("relevant_packets"), "relevant_updates_total": stats.get("relevant_state_updates"),
		"consumed_universe_states_total": stats.get("scene_dirty_states_consumed"),
		"active_transport_slots": stats.get("active_slot_count"),
		"last_apply_changed_universes": controller._last_changed_universes,
		"last_apply_updated_fixtures": controller._last_updated_fixtures,
		"lit_physical_emitters": null, "held_cue_proven": false, "trace_enabled": controller._perf_trace_enabled, "dmx_latency_lifetime": timing,
		"native_packets_submitted_total": evaluation.get("packets_submitted"),
		"native_source_programs_total": evaluation.get("source_programs_evaluated") if controller._perf_trace_enabled else null,
		"native_color_evaluation_us_total": evaluation.get("color_evaluation_us") if controller._perf_trace_enabled else null,
		"native_color_composition_us_total": evaluation.get("color_composition_us") if controller._perf_trace_enabled else null,
		"shutter_presentation_us_total": native.get("shutter_presentation_us") if controller._perf_trace_enabled else null,
		"native_async_presentation": native.get("native_async_active"),
		"native_fog": environment.volumetric_fog_enabled if environment != null else null,
		"bloom": environment.glow_enabled if environment != null else null,
	}
	if inventory and dense != null and dense.is_installed():
		var visible: Dictionary = dense._render_bindings.counts(dense)
		result.visible_shafts = visible.total_visible_vector_prism_shafts
		result.bound_shafts = visible.allocated_member_shafts + visible.aggregate_shaft_resources
		var lights := 0
		for output in dense._outputs:
			for handle in output.lights:
				if handle.realtime_visible and is_instance_valid(handle.light) and handle.light.is_visible_in_tree(): lights += 1
		result.visible_realtime_lights = lights
		result.lit_physical_emitters = dense.active_ids().size()
	# Packet history alone cannot prove a displayed held cue.
	return result

static func static_reason(viewer: Node, sample: Dictionary) -> String:
	if not ready(viewer): return "A ready canonical show is required."
	if sample.receiver_running: return "Art-Net is running. Use passive capture or stop reception yourself before starting a comparison."
	if sample.active_shutter_authorities == null and viewer._dmx_controller.get_render_diagnostic_mode() != "transforms-only":
		return "The current presentation has no verified temporal inventory."
	if sample.active_continuous_gobo_layers > 0 or int(sample.get("active_shutter_authorities", 0) if sample.active_shutter_authorities != null else 0) > 0:
		return "Held shutter or gobo programs are moving. Use passive capture or set a static lighting cue."
	var sky: DayNightEnvironmentController = viewer.day_night_environment_controller
	if sky != null and sky.enabled and sky.use_continuous_cycle and sky.auto_advance and sky._fixed.is_empty():
		return "The daylight cycle is moving. Pause it for controlled measurements."
	if bool(viewer.performance_snapshot().smoke.atmosphere_animation_active):
		return "Atmospheric smoke is animated. Pause its motion in Visual Settings for controlled comparisons."
	return ""

static func set_local_gate(viewer: Node, gate: String) -> void:
	var local: RefCounted = viewer._extinction._local
	var suppress := gate == "local"
	var surface := gate == "local_surface"
	if local.diagnostic_suppress == suppress and local.diagnostic_suppress_surface == surface: return
	local.diagnostic_suppress = suppress
	local.diagnostic_suppress_surface = surface
	Updates.apply_environment(viewer, {Local.KEY: true}, false)

static func build_info(viewer: Node) -> Dictionary:
	var loader: Object = viewer._loader
	var info: Dictionary = loader.diagnostics_build_info() if is_instance_valid(loader) and loader.has_method("diagnostics_build_info") else {
		"version": viewer._read_peraviz_version(), "commit": "unknown", "tree": "unknown"}
	info["build_type"] = "debug" if OS.is_debug_build() else "release"
	return info

static func display(viewer: Node) -> Dictionary:
	var viewport: Viewport = viewer.get_viewport()
	var size := viewport.get_visible_rect().size
	var scale := viewport.scaling_3d_scale
	return {"viewport_px": [int(size.x), int(size.y)], "internal_estimate_px": [roundi(size.x * scale), roundi(size.y * scale)],
		"screen_px": _screen_size(), "scale": scale, "screen_space_aa": int(viewport.screen_space_aa),
		"fps_cap": Engine.max_fps, "vsync": int(DisplayServer.window_get_vsync_mode()) if DisplayServer.get_name() != "headless" else null,
		"projection": int(viewer.camera.projection)}

static func _screen_size() -> Variant:
	if DisplayServer.get_name() == "headless": return null
	var size := DisplayServer.screen_get_size()
	return [size.x, size.y]
