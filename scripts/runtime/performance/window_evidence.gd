extends RefCounted

const COUNTERS := ["accepted_packets_total", "relevant_updates_total", "consumed_universe_states_total",
	"native_packets_submitted_total", "native_source_programs_total", "pump_apply_calls_total", "shutter_ticks_total",
	"shutter_evaluations_total", "native_color_evaluation_us_total", "native_color_composition_us_total",
	"shutter_presentation_us_total", "process_iterations_total", "engine_draws_total", "draw_signals_total"]

static func sample(workload: Dictionary) -> Dictionary:
	var result := {}
	for key in COUNTERS:
		if workload.has(key): result[key] = workload[key]
	for key in ["receiver_epoch", "receiver_running", "active_continuous_gobo_layers", "active_shutter_authorities", "active_custom_footprints"]:
		result[key] = workload.get(key)
	return result

static func deltas(before: Dictionary, after: Dictionary, duration_ms: Variant) -> Dictionary:
	var result := {}
	for key in COUNTERS:
		if not before.has(key) and not after.has(key): continue
		var first: Variant = before.get(key)
		var last: Variant = after.get(key)
		if first == null or last == null:
			result[key] = {"state": "unavailable", "delta": null, "per_second": null}
		elif before.get("receiver_epoch") != after.get("receiver_epoch") or last < first:
			result[key] = {"state": "counter_epoch_changed", "delta": null, "per_second": null}
		else:
			var change: int = last - first
			var rate: Variant = null
			if duration_ms != null and duration_ms > 0.0: rate = change * 1000.0 / float(duration_ms)
			result[key] = {"state": "sampled", "delta": change,
				"per_second": rate}
	return result

static func workload_changes(before: Dictionary, after: Dictionary) -> Dictionary:
	var changes := {}
	for key in ["lit_physical_emitters", "visible_shafts", "active_custom_footprints", "active_continuous_gobo_layers", "active_shutter_authorities"]:
		if before.get(key) != after.get(key): changes[key] = [before.get(key), after.get(key)]
	return changes
