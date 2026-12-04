extends Node

signal active_changed(active: bool)
signal progress(phase: String, case_label: String, intervals: int, elapsed_s: float)
signal finished(report: Dictionary)

const Stats = preload("res://scripts/runtime/performance/statistics.gd")
const Cases = preload("res://scripts/runtime/performance/cases.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")
const OWNER := "diagnostics"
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
var _presentation_revision := -1
var _has_lease := false
var _mutating := false
var _uncap := false
var _restore_vsync: Variant
var _adapter: RefCounted
var _visual_baseline := {}

func configure(viewer: Node, sampler: RefCounted) -> void:
	_viewer = viewer
	metrics = sampler
	set_process(false)

func is_active() -> bool:
	return not _phase.is_empty()

func preflight(mode: String, selected: Array, profile: String) -> Array[Dictionary]:
	return Cases.plan(_viewer, mode, selected, profile, Workload.snapshot(_viewer, true))

func start(mode: String, selected: Array, profile: String, config: Dictionary) -> bool:
	if is_active() or _viewer._scene_loading or _viewer.app_shell.document.is_busy() or _viewer._dmx_controller.is_rebuilding():
		return false
	_before = _context(true)
	_plan = Cases.plan(_viewer, mode, selected, profile, _before.workload)
	var exclusive := _plan.any(func(row: Dictionary) -> bool: return not row.passive and row.skip.is_empty())
	if exclusive and not config.get("confirmed", false): return false
	var headless: bool = _before.metrics.device.headless
	_uncap = exclusive and config.get("uncap", false) and not headless
	var cap: Dictionary = _before.settings.parameters.fps
	if cap.source == "command_line": _uncap = false
	var warmup := clampf(float(config.get("warmup_s", 1.0)), 0.1, 15.0)
	var duration := clampf(float(config.get("sample_s", 2.0)), 0.2, 30.0)
	_started = Time.get_ticks_usec()
	_report = {"schema_version": 1, "run_id": Crypto.new().generate_random_bytes(12).hex_encode(),
		"utc": Time.get_datetime_string_from_system(true) + "Z", "status": "running", "original": _before,
		"configuration": {"mode": mode, "warmup_s": warmup, "sample_s": duration,
			"min_intervals": clampi(int(config.get("min_intervals", 20)), 3, 300),
			"timeout_s": duration + 5.0, "first_draw_timeout_s": clampf(float(config.get("first_draw_timeout_s", 20.0)), 5.0, 60.0),
			"max_intervals": MAX_INTERVALS, "requested_uncapped": config.get("uncap", false)},
		"method": "Monotonic intervals bounded by Godot frame_post_draw. Excludes warm-up. CPU/GPU gauges are sampled at most 4 Hz.",
		"limitations": ["Draw completion cadence is not screen presentation. CPU and GPU timings overlap.",
			"Software adapters do not represent physical GPU performance.", "No receipt, source, camera or temporal authority is changed.",
			"Isolation changes visible quality or coverage. Measured changes interact and are not additive."],
		"plan": _plan.duplicate(true), "cases": [], "events": []}
	_generation = _viewer._scene_load_generation
	_camera = _viewer.camera.global_transform
	_projection = _camera_properties()
	_presentation_revision = _viewer._active_beam_renderer._resource_revision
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
	if exclusive and not _apply_requests({}):
		_finish("failed", "Another presentation lease is active.")
		return true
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
		"warm-up":
			if _first_draw == 0 and now - _changed > int(_report.configuration.first_draw_timeout_s * 1e6):
				_finish("failed", "Timed out waiting for a rendered frame.")
			elif _first_draw > 0 and now - _first_draw >= int(_report.configuration.warmup_s * 1e6):
				_phase = "sampling"
				_elapsed = now
				_last_draw = 0
				_last_gauge = 0
		"sampling":
			var age := float(now - _elapsed) / 1e6
			if _intervals.size() >= MAX_INTERVALS or age >= _report.configuration.timeout_s or (
				age >= _report.configuration.sample_s and _intervals.size() >= _report.configuration.min_intervals):
				_complete_window()

func _stable() -> bool:
	if _viewer._scene_load_generation != _generation or _viewer._scene_loading or _viewer._dmx_controller.is_rebuilding() or _viewer.app_shell.document.is_busy(): return false
	if not _camera.is_equal_approx(_viewer.camera.global_transform) or _projection != _camera_properties(): return false
	if Workload.display(_viewer).viewport_px != _before.display.viewport_px: return false
	if bool(_viewer._dmx_controller.is_dmx_enabled()) != bool(_before.workload.receiver_running): return false
	if _has_lease:
		var workload := Workload.snapshot(_viewer)
		if not Workload.static_reason(_viewer, workload).is_empty(): return false
	return true

func _begin_case() -> void:
	_row = _plan[_index]
	if not _row.skip.is_empty():
		_skip(_row, _row.skip)
		_index += 1
		return
	_before_window()
	if _row.passive:
		_order.assign(["observation"])
	else:
		_order.assign(["baseline_before", "candidate", "baseline_after"])
		if _report.configuration.mode == "full":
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
	var kind := _order[_step]
	var candidate := kind.begins_with("candidate")
	var controlled := not bool(_row.passive)
	var start_us := Time.get_ticks_usec()
	var request := Cases.requests(_viewer, _row) if candidate else {}
	if _has_lease:
		if controlled and _uncap: request["fps"] = 0
		if not _apply_requests(request):
			_finish("failed", "The diagnostic lease could not be updated.")
			return
	_set_vsync(controlled)
	var gate: String = _row.get("gate", "") if candidate else ""
	_set_gates(gate)
	var applied_us := Time.get_ticks_usec() - start_us
	var context := _context(true)
	var effective := Cases.signature(context.settings, context.display, context.workload)
	if candidate and gate == "footprints" and _adapter != null:
		effective.footprint_layer_gate = not _adapter._diagnostic_footprint_layers.is_empty()
	if kind == "baseline_before": _comparison_signature = effective
	if candidate:
		var key: String = _row.get("key", _row.get("gate", ""))
		if key == "footprints": key = "footprint_layer_gate"
		if (key.is_empty() and effective == _comparison_signature) or (not key.is_empty() and effective.get(key) == _comparison_signature.get(key)):
			_set_gates("")
			_set_vsync(false)
			_apply_requests({})
			_skip(_row, "The renderer consumer readback did not change.", _results)
			_results = {}
			_index += 1
			_phase = "acquire"
			return
	_window = {"kind": kind, "candidate": candidate, "start_offset_ms": (start_us - _started) / 1000.0,
		"cold_switch_ms": applied_us / 1000.0, "overrides": request, "consumer_gate": gate, "effective": effective, "display": context.display,
		"workload_start": context.workload, "effective_settings": context.settings,
		"atmosphere_ownership_changed": context.settings.extinction.local_atmosphere_backend != _before.settings.extinction.local_atmosphere_backend or
			context.settings.extinction.atmospheric_extinction_backend != _before.settings.extinction.atmospheric_extinction_backend,
		"capped_or_vsync": context.display.fps_cap > 0 or context.display.vsync != DisplayServer.VSYNC_DISABLED or
			context.settings.parameters.fps.source == "command_line"}
	_changed = start_us
	_first_draw = 0
	_intervals = PackedFloat64Array()
	_gauges = {}
	_phase = "warm-up"
	_event(kind, _row.id)

func _set_gates(gate: String) -> void:
	var current := Workload.adapter(_viewer)
	if _adapter != null and _adapter != current: _adapter.set_diagnostic_consumers(false, false)
	_adapter = current
	if _adapter != null: _adapter.set_diagnostic_consumers(gate == "shafts", gate == "footprints")
	Workload.set_local_gate(_viewer, gate)

func _on_draw(now: int) -> void:
	if _phase == "warm-up" and _first_draw == 0: _first_draw = now
	if _phase != "sampling": return
	if _last_draw > 0 and now > _last_draw and _intervals.size() < MAX_INTERVALS:
		_intervals.append((now - _last_draw) / 1000.0)
	_last_draw = now
	if metrics.last_gauge_us <= _elapsed or metrics.last_gauge_us == _last_gauge: return
	_last_gauge = metrics.last_gauge_us
	var current: Dictionary = metrics.gauges()
	for key in GAUGES:
		var value: Variant = current.get(key)
		if value == null: continue
		var samples: PackedFloat64Array = _gauges.get(key, PackedFloat64Array())
		samples.append(float(value))
		_gauges[key] = samples

func _complete_window() -> void:
	_window["interval_ms_samples"] = _intervals
	_window["first_draw_ms"] = (_first_draw - _changed) / 1000.0
	_window["frame_ms"] = Stats.frame_summary(_intervals)
	_window["interval_ms_samples"] = _intervals
	_window["status"] = "measured" if _intervals.size() >= _report.configuration.min_intervals else "insufficient_samples"
	var gauge_summary := {}
	for key in GAUGES: gauge_summary[key] = Stats.summarize(_gauges.get(key, PackedFloat64Array()), false)
	_window["gauges"] = gauge_summary
	_window["workload_end"] = Workload.snapshot(_viewer)
	_results[_window.kind] = _window
	_window = {}
	_step += 1
	if _step < _order.size():
		_phase = "setup"
		return
	_set_gates("")
	_set_vsync(false)
	if _has_lease: _apply_requests({})
	var result := {"id": _row.id, "label": _row.label, "status": "measured", "windows": _results, "comparisons": []}
	if not _row.passive:
		result.comparisons.append(_comparison("baseline_before", "candidate", "baseline_after"))
		if _results.has("candidate_repeat"):
			result.comparisons.append(_comparison("baseline_after", "candidate_repeat", "baseline_repeat_after"))
	else:
		result["lighting_policy"] = "uncontrolled_live" if _before.workload.receiver_running else "observed_current_presentation"
	_report.cases.append(result)
	_index += 1
	_results = {}
	_phase = "acquire"

func _comparison(before: String, candidate: String, after: String) -> Dictionary:
	var sane := [_results[before], _results[candidate], _results[after]].all(
		func(window: Dictionary) -> bool: return window.status == "measured")
	var result := Stats.compare(_results[before].frame_ms, _results[candidate].frame_ms, _results[after].frame_ms) if sane else {"confidence": "insufficient_samples"}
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
		"workload": Workload.snapshot(_viewer, inventory), "build": Workload.build_info(_viewer)}

func _finish(status: String, reason: String = "") -> void:
	_phase = ""
	set_process(false)
	if metrics.drawn.is_connected(_on_draw): metrics.drawn.disconnect(_on_draw)
	metrics.unsubscribe(OWNER)
	if _viewer._performance.requested_changed.is_connected(_on_requested): _viewer._performance.requested_changed.disconnect(_on_requested)
	if _viewer._appearance.changed.is_connected(_on_requested): _viewer._appearance.changed.disconnect(_on_requested)
	var document: RefCounted = _viewer.app_shell.document
	if document.operation_committed.is_connected(_on_document): document.operation_committed.disconnect(_on_document)
	if document.project_operation_committed.is_connected(_on_document): document.project_operation_committed.disconnect(_on_document)
	if not _window.is_empty():
		_window["status"] = "interrupted"
		_window["interval_ms_samples"] = _intervals
		_window["frame_ms"] = Stats.frame_summary(_intervals)
		_results[_window.kind] = _window
		_window = {}
	if status != "completed" and not _results.is_empty() and _index < _plan.size():
		_report.cases.append({"id": _row.id, "label": _row.label, "status": "interrupted", "windows": _results})
	_results = {}
	_set_gates("")
	_adapter = null
	_set_vsync(false)
	if _has_lease: _viewer._performance.release_temporary(OWNER)
	_has_lease = false
	var restored := _context(true)
	_report["restoration"] = {"released": restored.settings.temporary_owner != OWNER, "display_before": _before.display,
		"display_after": restored.display, "same_owner_readback": Cases.signature(restored.settings, restored.display, restored.workload) ==
			Cases.signature(_before.settings, _before.display, _before.workload), "receiver_running": restored.workload.receiver_running,
		"same_display": restored.display == _before.display,
		"same_generation": _viewer._scene_load_generation == _generation,
		"temporary_owner": restored.settings.temporary_owner}
	_report["status"] = status
	_report["reason"] = reason
	_report["elapsed_ms"] = (Time.get_ticks_usec() - _started) / 1000.0
	_event("cleanup", "")
	active_changed.emit(false)
	finished.emit(_report.duplicate(true))
