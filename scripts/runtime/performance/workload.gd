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
		"visible_shafts": null, "bound_shafts": null, "bound_custom_footprints": dense._footprints.volumes.size() if dense != null else null, "visible_realtime_lights": null,
		"receiver_epoch": controller.diagnostic_receiver_epoch, "pump_apply_calls_total": controller.diagnostic_apply_calls,
		"receiver_restart_downtime_us": controller.diagnostic_downtime_us, "receiver_resume_first_packet_us": controller.diagnostic_first_packet_us if controller.diagnostic_first_packet_us > 0 else null,
		"receiver_restart_failed": controller.diagnostic_restart_failed,
		"shutter_ticks_total": native.get("shutter_ticks"),
		"daylight_moving": _daylight_moving(viewer.day_night_environment_controller),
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
		"native_fog": environment.get("volumetric_fog_enabled") if environment != null else null,
		"bloom": environment.get("glow_enabled") if environment != null else null,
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

static func isolation_readback(viewer: Node) -> Dictionary:
	var dense := adapter(viewer)
	var layers: Dictionary = dense.diagnostic_layer_readback() if dense != null else {}
	var local: RefCounted = viewer._extinction._local
	var daylight: DayNightEnvironmentController = viewer.day_night_environment_controller
	var controller: RefCounted = viewer._dmx_controller
	return {"layers": layers, "local_owner": local.diagnostic_owner, "local_suppressed": local.diagnostic_suppress,
		"local_surface_suppressed": local.diagnostic_suppress_surface,
		"temporal_owner": viewer.diagnostic_temporal_owner, "gobo_held": viewer.diagnostic_gobo_hold,
		"shutter_held": viewer.diagnostic_shutter_hold, "smoke_held": viewer._fake_smoke.diagnostic_motion_hold,
		"daylight_held": daylight.diagnostic_time_hold if daylight != null else false,
		"transport_owner": controller.diagnostic_owner, "transport": controller.diagnostic_transport}

static func controlled_boundary(viewer: Node, workload: Dictionary) -> bool:
	var readback := isolation_readback(viewer)
	return viewer._active_beam_mode != 1 and readback.temporal_owner == "diagnostics" and readback.gobo_held and readback.shutter_held and readback.smoke_held and (
		viewer.day_night_environment_controller == null or readback.daylight_held) and (
		not workload.receiver_running or readback.transport == "hold")

static func restoration_signature(context: Dictionary) -> Dictionary:
	var settings: Dictionary = context.settings
	var readback: Dictionary = context.owners.duplicate(true)
	var layers: Dictionary = readback.layers
	layers.erase("shafts_hidden")
	layers.erase("footprints_hidden")
	var parameters := {}
	for key in settings.parameters:
		parameters[key] = settings.parameters[key].effective
	var smoke := {}
	for key in ["atmosphere_enabled", "atmosphere_field_mode", "atmosphere_animation_active", "atmosphere_sampling_quality",
		"atmosphere_max_density_lookups", "atmosphere_directional_scattering_enabled", "atmosphere_anisotropy"]:
		smoke[key] = settings.smoke.get(key)
	return {"parameters": parameters, "display": owned_display(context.display), "owners": readback, "smoke": smoke,
		"fog": settings.extinction, "native_fog": context.workload.native_fog, "bloom": context.workload.bloom,
		"receiver_running": context.workload.receiver_running, "lease_owner": settings.temporary_owner}

static func owned_display(display_state: Dictionary) -> Dictionary:
	return {"scale": display_state.scale, "aa": display_state.screen_space_aa, "fps_cap": display_state.fps_cap,
		"vsync": display_state.vsync, "viewport_px": display_state.viewport_px, "projection": display_state.projection}

static func set_local_gate(viewer: Node, owner: String, gate: String) -> bool:
	var local: RefCounted = viewer._extinction._local
	if owner.is_empty() or local.diagnostic_owner != owner: return false
	var suppress := gate == "local"
	var surface := gate == "local_surface"
	if local.diagnostic_suppress == suppress and local.diagnostic_suppress_surface == surface: return true
	local.diagnostic_suppress = suppress
	local.diagnostic_suppress_surface = surface
	Updates.apply_environment(viewer, {Local.KEY: true}, false)
	return local.diagnostic_suppress == suppress and local.diagnostic_suppress_surface == surface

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
		"screen_px": _screen_size(), "scale": scale, "configured_viewport_aa": int(viewport.screen_space_aa),
		"screen_space_aa": 0 if RenderingServer.get_current_rendering_method() == "gl_compatibility" else int(viewport.screen_space_aa),
		"fps_cap": Engine.max_fps, "vsync": _vsync(),
		"projection": int(viewer.camera.projection), "refresh_hz": _refresh_rate()}

static func _daylight_moving(sky: DayNightEnvironmentController) -> bool:
	return sky != null and sky.enabled and sky.use_continuous_cycle and sky.auto_advance and sky._fixed.is_empty() and not sky.diagnostic_time_hold

static func _screen_size() -> Variant:
	if DisplayServer.get_name() == "headless": return null
	var size := DisplayServer.screen_get_size()
	return [size.x, size.y]

static func _refresh_rate() -> Variant:
	if DisplayServer.get_name() == "headless": return null
	var rate := DisplayServer.screen_get_refresh_rate()
	if rate > 0: return rate
	return null

static func _vsync() -> Variant:
	if DisplayServer.get_name() == "headless": return null
	return int(DisplayServer.window_get_vsync_mode())
