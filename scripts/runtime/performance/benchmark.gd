extends Node

signal active_changed(active: bool)
signal progress(phase: String, case_label: String, intervals: int, elapsed_s: float)
signal finished(report: Dictionary)

const Stats = preload("res://scripts/runtime/performance/statistics.gd")
const Cases = preload("res://scripts/runtime/performance/cases.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")
const OWNER := "diagnostics"
const Isolation = preload("res://scripts/runtime/performance/isolation.gd")
const Rates = preload("res://scripts/runtime/performance/window_evidence.gd")
const MAX_INTERVALS := 8192
const GAUGES := ["process_ms", "physics_ms", "render_setup_cpu_ms", "viewport_cpu_ms", "viewport_gpu_ms",
	"draw_calls", "objects", "primitives", "engine_static_bytes", "renderer_video_bytes", "renderer_texture_bytes", "renderer_buffer_bytes"]

var _viewer: Node
var metrics: RefCounted
var _phase := ""
var _report := {}
var _plan: Array[Dictionary] = []
var _index := 0
var _order: Array[String] = []
var _step := 0
var _row := {}
var _results := {}
var _before := {}
var _comparison_signature := {}
var _window := {}
var _intervals := PackedFloat64Array()
var _gauges := {}
var _elapsed := 0
var _started := 0
var _changed := 0
var _first_draw := 0
var _last_draw := 0
var _next_check := 0
var _last_gauge := 0
var _cancel_reason := ""
var _generation := -1
var _camera := Transform3D.IDENTITY
var _projection := []
var _presentation_revision: Variant
var _presentation: RefCounted
var _has_lease := false
var _mutating := false
var _uncap := false
var _restore_vsync: Variant
var _isolation: RefCounted
var _config := {}
var _requested_overrides := {}
var _setup_us := 0
var _setup_change_us := 0
var _gauge_series: Array[Dictionary] = []
var _workload_series: Array[Dictionary] = []
var _workload_sample_due := 0
var _process_start := {}
var _ever_mutated := false
var _exclusive_requested := false
var _visual_baseline := {}

func configure(viewer: Node, sampler: RefCounted) -> void:
	_viewer = viewer
	metrics = sampler
	set_process(false)

func is_active() -> bool:
	return not _phase.is_empty()

func preflight(mode: String, selected: Array, profile: String, options: Dictionary = {}) -> Array[Dictionary]:
	return Cases.plan(_viewer, mode, selected, profile, Workload.snapshot(_viewer, true), options)

func start(mode: String, selected: Array, profile: String, config: Dictionary) -> bool:
	if is_active() or _viewer._scene_loading or _viewer.app_shell.document.is_busy() or _viewer._dmx_controller.is_rebuilding():
		return false
	_before = _context(true)
	_config = config.duplicate()
	_plan = Cases.plan(_viewer, mode, selected, profile, _before.workload, _config)
	_isolation = Isolation.new()
	_isolation.configure(_viewer)
	_ever_mutated = false
	var exclusive := _plan.any(func(row: Dictionary) -> bool: return not row.passive and row.skip.is_empty())
	_exclusive_requested = _plan.any(func(row: Dictionary) -> bool: return not row.passive and row.workload != "live")
	if exclusive and not config.get("confirmed", false): return false
	var headless: bool = _before.metrics.device.headless
	_uncap = exclusive and config.get("uncap", false) and not headless
	var cap: Dictionary = _before.settings.parameters.fps
	if cap.source == "command_line": _uncap = false
	var warmup := clampf(float(config.get("warmup_s", 1.0)), 0.1, 15.0)
	var duration := clampf(float(config.get("sample_s", 2.0)), 0.2, 60.0)
	_started = Time.get_ticks_usec()
	_report = {"schema_version": 1, "run_id": Crypto.new().generate_random_bytes(12).hex_encode(),
		"utc": Time.get_datetime_string_from_system(true) + "Z", "status": "running", "original": _before,
		"configuration": {"mode": mode, "workload": config.get("workload", "dynamic"),
			"allow_input_hold": config.get("allow_input_hold", false), "allow_interrupt": config.get("allow_interrupt", false),
			"allow_temporal": config.get("allow_temporal", false), "warmup_s": warmup, "sample_s": duration,
			"min_intervals": clampi(int(config.get("min_intervals", 20)), 3, 300),
			"timeout_s": duration + 5.0, "first_draw_timeout_s": clampf(float(config.get("first_draw_timeout_s", 20.0)), 5.0, 60.0),
			"max_intervals": MAX_INTERVALS, "requested_uncapped": config.get("uncap", false)},
		"method": "Monotonic intervals bounded by Godot frame_post_draw. Excludes warm-up. CPU/GPU gauges are sampled at most 4 Hz.",
		"limitations": ["Draw completion cadence is not screen presentation. CPU and GPU timings overlap.",
			"Software adapters do not represent physical GPU performance.",
			"Dynamic comparisons are exploratory even when counts appear similar. They do not measure pure subsystem cost.",
			"Only explicitly approved transitions suspend input application, reception or autonomous motion.",
			"Isolation changes visible quality or coverage. Measured changes interact and are not additive."],
		"plan": _plan.duplicate(true), "cases": [], "events": []}
	_generation = _viewer._scene_load_generation
	_camera = _viewer.camera.global_transform
	_projection = _camera_properties()
	_presentation = _viewer._active_beam_renderer
	_presentation_revision = _presentation.get("_resource_revision") if _presentation != null else null
	_visual_baseline = _viewer._project_visual_settings.duplicate(true)
	var fingerprint := [str(_camera), str(_projection), _before.display.viewport_px, _before.workload.configured_fixtures,
		_before.workload.physical_emitter_outputs]
	_report["workload_fingerprint"] = JSON.stringify(fingerprint).sha256_text()
	_index = 0
	_row = {}
	_results = {}
	_window = {}
	_cancel_reason = ""
	_next_check = 0
	_restore_vsync = null
	_phase = "acquire"
	active_changed.emit(true)
	if headless:
		for row in _plan: _skip(row, "Rendered frame measurement is unavailable in headless mode.")
		_finish("unavailable")
		return true
	if exclusive and not _viewer._performance.snapshot().temporary_owner.is_empty():
		_finish("failed", "Another presentation lease is active.")
		return true
	if exclusive and not _apply_requests({}):
		_finish("failed", "Another presentation lease is active.")
		return true
	_viewer._dmx_controller.diagnostic_count_apply = true
	metrics.subscribe(OWNER)
	metrics.drawn.connect(_on_draw)
	_viewer._performance.requested_changed.connect(_on_requested)
	_viewer._appearance.changed.connect(_on_requested)
	_viewer.app_shell.document.operation_committed.connect(_on_document)
	_viewer.app_shell.document.project_operation_committed.connect(_on_document)
	set_process(true)
	return true

func cancel(reason: String = "Cancelled by user.") -> void:
	if is_active(): _cancel_reason = reason

# The viewer calls this before removing renderer resources or shutting down.
func abort(reason: String) -> void:
	if is_active(): _finish("aborted", reason)

func _on_requested() -> void:
	if not _mutating: cancel("Appearance or performance settings changed during the run.")

func _on_document(_operation: Dictionary) -> void:
	cancel("The show was edited during the run.")

func _camera_properties() -> Array:
	var camera: Camera3D = _viewer.camera
	return [camera.projection, camera.fov, camera.size, camera.near, camera.far, camera.h_offset, camera.v_offset,
		camera.frustum_offset, camera.keep_aspect, camera.cull_mask]

func _process(_delta: float) -> void:
	if not _cancel_reason.is_empty():
		_finish("cancelled", _cancel_reason)
		return
	var now := Time.get_ticks_usec()
	if now >= _next_check:
		_next_check = now + 250_000
		if not _stable():
			_finish("aborted", "Camera, viewport, lighting source or scene state changed during the run.")
			return
		progress.emit(_phase, _row.get("label", ""), _intervals.size(), (now - _started) / 1e6)
	match _phase:
		"acquire":
			if _index >= _plan.size():
				_finish("completed")
			else:
				_begin_case()
		"setup":
			_begin_window()
		"draining":
			if _isolation.is_ready():
				_publish_window()
			elif now - _setup_us > 3_000_000:
				_fail_case("Native input did not drain before the deadline.")
		"warm-up":
			if _first_draw == 0 and now - _changed > int(_report.configuration.first_draw_timeout_s * 1e6):
				_fail_case("Timed out waiting for a rendered frame.")
			elif _first_draw > 0 and now - _first_draw >= int(_report.configuration.warmup_s * 1e6):
				_phase = "sampling"
				_elapsed = now
				_last_draw = 0
				_last_gauge = 0
				_process_start = metrics.cadence_counters()
				_window["workload_start"] = Workload.snapshot(_viewer, true)
				_workload_sample_due = now
		"sampling":
			var age := float(now - _elapsed) / 1e6
			if now >= _workload_sample_due and _workload_series.size() < 66:
				_workload_sample_due = now + 1_000_000
				_workload_series.append({"offset_us": now - _elapsed, "counters": Rates.sample(Workload.snapshot(_viewer))})
			if _intervals.size() >= MAX_INTERVALS or age >= _report.configuration.timeout_s or (
				age >= _report.configuration.sample_s and _intervals.size() >= _report.configuration.min_intervals):
				_complete_window()

func _stable() -> bool:
	if _viewer._scene_load_generation != _generation or _viewer._scene_loading or _viewer._dmx_controller.is_rebuilding() or _viewer.app_shell.document.is_busy(): return false
	if not _camera.is_equal_approx(_viewer.camera.global_transform) or _projection != _camera_properties(): return false
	var current_display := Workload.display(_viewer)
	if current_display.viewport_px != _before.display.viewport_px: return false
	if not _window.is_empty() and Workload.owned_display(current_display) != Workload.owned_display(_window.display): return false
	if _viewer.get_window().mode == Window.MODE_MINIMIZED or _viewer._project_visual_settings != _visual_baseline: return false
	if _viewer._active_beam_renderer != _presentation: return false
	if _presentation != null and _presentation.get("_resource_revision") != _presentation_revision: return false
	var controller: RefCounted = _viewer._dmx_controller
	if controller.diagnostic_transport != "off" and controller.is_dmx_enabled() != _before.workload.receiver_running: return false
	if _has_lease and _viewer._performance.snapshot().temporary_owner != OWNER: return false
	if not _isolation.valid(): return false
	return true

func _begin_case() -> void:
	_row = _plan[_index].duplicate()
	if _row.skip.is_empty():
		_row.skip = Cases.availability(_viewer, _row, Workload.snapshot(_viewer, true), _config)
	if not _row.skip.is_empty():
		_skip(_row, _row.skip)
		_index += 1
		return
	_before_window()
	if _row.passive:
		_order.assign(["observation"])
	else:
		_order.assign(["baseline_before", "candidate", "baseline_after"])
		if (_report.configuration.mode == "full" or _config.get("repeat_bracket", false)) and _row.get("gate", "") != "receiver_off":
			_order.append_array(["candidate_repeat", "baseline_repeat_after"])
	_step = 0
	_phase = "setup"

func _before_window() -> void:
	_results = {}
	_comparison_signature = {}

func _apply_requests(overrides: Dictionary) -> bool:
	_mutating = true
	var applied: bool = _viewer._performance.apply_temporary(OWNER, overrides)
	_mutating = false
	if applied: _has_lease = true
	return applied

func _set_vsync(uncapped: bool) -> void:
	if not _uncap: return
	if uncapped:
		if _restore_vsync == null: _restore_vsync = DisplayServer.window_get_vsync_mode()
		if DisplayServer.window_get_vsync_mode() != DisplayServer.VSYNC_DISABLED:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	elif _restore_vsync != null:
		DisplayServer.window_set_vsync_mode(int(_restore_vsync) as DisplayServer.VSyncMode)
		_restore_vsync = null

func _begin_window() -> void:
	var candidate := _order[_step].begins_with("candidate")
	var active_case := not bool(_row.passive)
	_setup_us = Time.get_ticks_usec()
	if active_case and not _isolation.begin(_row, candidate):
		_finish("failed", "A transport or presentation owner is unavailable.")
		return
	_requested_overrides = Cases.requests(_viewer, _row) if candidate else {}
	if active_case and _uncap: _requested_overrides["fps"] = 0
	if _has_lease and active_case and not _apply_requests(_requested_overrides):
		_finish("failed", "The diagnostic lease could not be updated.")
		return
	if active_case: _set_vsync(true)
	_setup_change_us = Time.get_ticks_usec() - _setup_us
	if _isolation.is_ready(): _publish_window()
	else: _phase = "draining"

func _publish_window() -> void:
	var kind := _order[_step]
	var candidate := kind.begins_with("candidate")
	if not _row.passive and not _isolation.install(_row, candidate):
		_finish("failed", "A diagnostic consumer could not be installed.")
		return
	var ready_us := Time.get_ticks_usec()
	var gate: String = _row.get("gate", "") if candidate else ""
	if not _row.passive: _ever_mutated = true
	var context := _context(true)
	var effective := Cases.signature(context.settings, context.display, context.workload, context.owners)
	if kind == "baseline_before": _comparison_signature = effective
	if candidate:
		var key: String = _row.get("key", {"footprints": "footprint_layer_gate", "shafts": "shaft_layer_gate",
			"apply_hold": "transport", "receiver_off": "transport", "gobo_motion": "gobo_held",
			"shutter_motion": "shutter_held", "smoke_motion": "smoke_held", "daylight_motion": "daylight_held"}.get(gate, gate))
		if gate in ["held", "combined"]: key = ""
		if (key.is_empty() and _comparable_settings(effective) == _comparable_settings(_comparison_signature)) or (
				not key.is_empty() and effective.get(key) == _comparison_signature.get(key)):
			_fail_case("The intended renderer or playback consumer did not change.", "skipped")
			return
	var held_verified: bool = _row.workload == "held" and Workload.controlled_boundary(_viewer, context.workload)
	_window = {"kind": kind, "candidate": candidate, "start_offset_ms": (_setup_us - _started) / 1000.0,
		"cold_switch_ms": (ready_us - _setup_us) / 1000.0, "apply_call_ms": _setup_change_us / 1000.0,
		"overrides": _requested_overrides, "consumer_gate": gate, "effective": effective, "display": context.display,
		"workload_start": context.workload, "effective_settings": context.settings, "owners": context.owners,
		"workload_policy": _row.workload, "held_verified": held_verified,
		"atmosphere_ownership_changed": context.settings.extinction.local_atmosphere_backend != _before.settings.extinction.local_atmosphere_backend or
			context.settings.extinction.atmospheric_extinction_backend != _before.settings.extinction.atmospheric_extinction_backend,
		"capped_or_vsync": context.display.fps_cap > 0 or context.display.vsync != DisplayServer.VSYNC_DISABLED or
			context.settings.parameters.fps.source == "command_line"}
	_changed = ready_us
	_first_draw = 0
	_intervals = PackedFloat64Array()
	_gauges = {}
	_gauge_series = []
	_workload_series = []
	_phase = "warm-up"
	_event(kind, _row.id)

func _comparable_settings(effective: Dictionary) -> Dictionary:
	var copy := effective.duplicate()
	copy.erase("shafts")
	copy.erase("footprints")
	return copy

func _release_case() -> bool:
	var clean: bool = _isolation.release()
	_set_vsync(false)
	if _has_lease: clean = _apply_requests({}) and clean
	return clean

func _fail_case(reason: String, status: String = "failed") -> void:
	if not _release_case():
		_finish("failed", "Cannot restore the isolated owner. Check Art-Net and renderer status.")
		return
	_window = {}
	_report.cases.append({"id": _row.id, "label": _row.label, "status": status, "reason": reason, "windows": _results})
	_event(status, _row.id)
	_index += 1
	_results = {}
	_phase = "acquire"

func _on_draw(now: int) -> void:
	if _phase == "warm-up" and _first_draw == 0: _first_draw = now
	if _phase != "sampling": return
	if _last_draw > 0 and now > _last_draw and _intervals.size() < MAX_INTERVALS:
		_intervals.append((now - _last_draw) / 1000.0)
	_last_draw = now
	if metrics.last_gauge_us <= _elapsed or metrics.last_gauge_us == _last_gauge: return
	_last_gauge = metrics.last_gauge_us
	var current: Dictionary = metrics.gauges()
	if _gauge_series.size() < 256:
		_gauge_series.append({"offset_us": _last_gauge - _elapsed, "readback": current})
	for key in GAUGES:
		var value: Variant = current.get(key)
		if value == null: continue
		var samples: PackedFloat64Array = _gauges.get(key, PackedFloat64Array())
		samples.append(float(value))
		_gauges[key] = samples

func _complete_window() -> void:
	_window["first_draw_ms"] = (_first_draw - _changed) / 1000.0
	_window["frame_ms"] = Stats.frame_summary(_intervals)
	_window["interval_ms_samples"] = _intervals
	_window["status"] = "measured" if _intervals.size() >= _report.configuration.min_intervals else "insufficient_samples"
	var gauge_summary := {}
	for key in GAUGES: gauge_summary[key] = Stats.summarize(_gauges.get(key, PackedFloat64Array()), false)
	_window["gauges"] = gauge_summary
	_window["workload_end"] = Workload.snapshot(_viewer, true)
	_window["gauge_samples"] = _gauge_series
	_window["workload_samples"] = _workload_series
	_window["cadence"] = Rates.deltas(_process_start, metrics.cadence_counters(), _window.frame_ms.duration_ms)
	_window["rates"] = Rates.deltas(_window.workload_start, _window.workload_end, _window.frame_ms.duration_ms)
	_window["owners_end"] = Workload.isolation_readback(_viewer)
	if _window.held_verified: _window.held_verified = Workload.controlled_boundary(_viewer, _window.workload_end)
	if _row.id == "idle.blackout" and _window.workload_end.lit_physical_emitters != 0:
		_window.status = "workload_changed"
	if _window.owners.transport == "hold":
		var rates: Dictionary = _window.rates
		_window["hold_verified"] = (_window.owners_end.transport == "hold" and rates.pump_apply_calls_total.delta == 0 and
			rates.get("native_packets_submitted_total", {}).get("delta") == 0)
		if not _window.hold_verified: _window.status = "invalid_hold"
	_results[_window.kind] = _window
	_window = {}
	_step += 1
	if not _isolation.release(true):
		_finish("failed", "The diagnostic receiver could not be restarted.")
		return
	if _step < _order.size():
		_phase = "setup"
		return
	if not _release_case():
		_finish("failed", "A diagnostic owner could not be restored.")
		return
	var result := {"id": _row.id, "label": _row.label, "status": "measured", "windows": _results, "comparisons": []}
	if not _row.passive:
		result["workload_policy"] = _row.workload
		result.comparisons.append(_comparison("baseline_before", "candidate", "baseline_after"))
		if _results.has("candidate_repeat"):
			result.comparisons.append(_comparison("baseline_after", "candidate_repeat", "baseline_repeat_after"))
	else:
		result["lighting_policy"] = "uncontrolled_live" if _before.workload.receiver_running else "observed_current_presentation"
		if _row.id == "idle.blackout": result["lighting_policy"] = "dark_endpoints_only"
	if _results.values().any(func(window: Dictionary) -> bool: return window.status == "invalid_hold"):
		result.status = "failed"
		result["reason"] = "Input submission or publication changed during the hold window."
	elif _results.values().any(func(window: Dictionary) -> bool: return window.status != "measured"):
		result.status = "insufficient"
		if _results.values().any(func(window: Dictionary) -> bool: return window.status == "workload_changed"):
			result.status = "unstable"
	elif result.comparisons.any(func(comparison: Dictionary) -> bool: return comparison.confidence == "drifting_baseline"):
		result.status = "unstable"
	elif not _row.passive and not result.comparisons.all(func(comparison: Dictionary) -> bool: return comparison.get("held_verified", false)):
		result.status = "exploratory"
	_report.cases.append(result)
	_index += 1
	_results = {}
	_phase = "acquire"

func _comparison(before: String, candidate: String, after: String) -> Dictionary:
	var sane := [_results[before], _results[candidate], _results[after]].all(
		func(window: Dictionary) -> bool: return window.status == "measured")
	var result := Stats.compare(_results[before].frame_ms, _results[candidate].frame_ms, _results[after].frame_ms) if sane else {"confidence": "insufficient_samples"}
	var held: bool = [_results[before], _results[candidate], _results[after]].all(
		func(window: Dictionary) -> bool: return window.held_verified)
	result["held_verified"] = held
	if sane and not held and result.confidence == "stable_baseline": result.confidence = "exploratory_unmatched_cue"
	var first: Dictionary = _results[before].workload_start
	var last: Dictionary = _results[after].workload_end
	result["bracket_workload_changes"] = Rates.workload_changes(first, last)
	result.merge({"before": before, "candidate": candidate, "after": after,
		"capped_or_vsync": _results[candidate].capped_or_vsync}, true)
	return result

func _skip(row: Dictionary, reason: String, measurements: Dictionary = {}) -> void:
	_report.cases.append({"id": row.id, "label": row.label, "status": "skipped", "reason": reason, "windows": measurements})
	_event("skip", row.id)

func _event(event_name: String, case_id: String) -> void:
	_report.events.append({"offset_ms": (Time.get_ticks_usec() - _started) / 1000.0, "event": event_name, "case": case_id})

func _context(inventory: bool) -> Dictionary:
	return {"metrics": metrics.snapshot(), "display": Workload.display(_viewer), "settings": _viewer.performance_snapshot(),
		"workload": Workload.snapshot(_viewer, inventory), "owners": Workload.isolation_readback(_viewer), "build": Workload.build_info(_viewer)}

func _finish(status: String, reason: String = "") -> void:
	_phase = ""
	set_process(false)
	if metrics.drawn.is_connected(_on_draw): metrics.drawn.disconnect(_on_draw)
	metrics.unsubscribe(OWNER)
	_viewer._dmx_controller.diagnostic_count_apply = false
	if _viewer._performance.requested_changed.is_connected(_on_requested): _viewer._performance.requested_changed.disconnect(_on_requested)
	if _viewer._appearance.changed.is_connected(_on_requested): _viewer._appearance.changed.disconnect(_on_requested)
	var document: RefCounted = _viewer.app_shell.document
	if document.operation_committed.is_connected(_on_document): document.operation_committed.disconnect(_on_document)
	if document.project_operation_committed.is_connected(_on_document): document.project_operation_committed.disconnect(_on_document)
	if not _window.is_empty():
		_window["status"] = "interrupted"
		_window["gauge_samples"] = _gauge_series
		_window["workload_samples"] = _workload_series
		_window["interval_ms_samples"] = _intervals
		_window["frame_ms"] = Stats.frame_summary(_intervals)
		_results[_window.kind] = _window
		_window = {}
	if status != "completed" and not _results.is_empty() and _index < _plan.size():
		_report.cases.append({"id": _row.id, "label": _row.label, "status": "interrupted", "windows": _results})
	_results = {}
	var owner_release: bool = _isolation.release()
	_presentation = null
	_set_vsync(false)
	var had_settings_lease := _has_lease
	if _has_lease: owner_release = _viewer._performance.release_temporary(OWNER) and owner_release
	_has_lease = false
	var restored := _context(true)
	var expected := Workload.restoration_signature(_before)
	var actual := Workload.restoration_signature(restored)
	var discrepancies := []
	for domain in expected:
		if expected[domain] != actual.get(domain): discrepancies.append(domain)
	var same_generation: bool = _viewer._scene_load_generation == _generation
	var modified := _ever_mutated or had_settings_lease
	var state := "restored" if modified else "not_modified"
	if not owner_release:
		state = "failed"
		status = "failed"
		reason = "Diagnostic ownership or Art-Net restart failed. Check the receiver status and restart reception manually if needed."
	elif not same_generation:
		state = "unverifiable"
	elif not discrepancies.is_empty():
		state = "externally_changed" if status in ["cancelled", "aborted"] or not modified else "failed"
		if state == "failed":
			status = "failed"
			reason = "Restoration readback differs in: " + ", ".join(discrepancies)
	var isolation_results: Dictionary = _isolation.restoration()
	_report["restoration"] = {"released": owner_release and restored.settings.temporary_owner != OWNER, "state": state,
		"discrepancies": discrepancies, "display_before": _before.display, "display_after": restored.display,
		"same_owner_readback": discrepancies.is_empty(), "receiver_running": restored.workload.receiver_running,
		"same_display": Workload.owned_display(restored.display) == Workload.owned_display(_before.display), "same_generation": same_generation,
		"temporary_owner": restored.settings.temporary_owner, "owners_after": restored.owners,
		"receiver_epoch_after": restored.workload.receiver_epoch, "receiver_resume_first_packet_us": restored.workload.receiver_resume_first_packet_us,
		"intervention": isolation_results}
	if status == "completed" and _exclusive_requested and not _report.cases.any(
			func(item: Dictionary) -> bool: return item.status in ["exploratory", "measured", "unstable"] and not item.get("comparisons", []).is_empty()):
		status = "observation_only"
	_report["status"] = status
	_report["reason"] = reason
	_report["elapsed_ms"] = (Time.get_ticks_usec() - _started) / 1000.0
	_event("cleanup", "")
	active_changed.emit(false)
	finished.emit(_report.duplicate(true))
