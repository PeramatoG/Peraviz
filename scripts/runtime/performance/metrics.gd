extends RefCounted

signal drawn(timestamp_us: int)
signal updated

const Statistics = preload("res://scripts/runtime/performance/statistics.gd")
const HISTORY := 300
const GAUGE_INTERVAL_US := 250_000

var _viewport: WeakRef
var _consumers := {}
var _timer := preload("res://scripts/runtime/performance/viewport_timing.gd").new()
var _intervals := PackedFloat64Array()
var _next_interval := 0
var _count := 0
var _last_draw := 0
var last_gauge_us := 0
var _device := {}
var _last_gpu := -1.0
var _last_cpu := -1.0
var _gauges := {}
var _graphical := false
var _process_iterations := 0
var _draw_signals := 0
var _last_process_us := 0
var _process_clock_ms: Variant

func configure(viewport: Viewport) -> void:
	_viewport = weakref(viewport)
	_device = device()
	_graphical = DisplayServer.get_name() != "headless"

func subscribe(consumer: StringName) -> bool:
	if consumer.is_empty() or _viewport == null or _viewport.get_ref() == null: return false
	if _consumers.has(consumer): return true
	if _consumers.is_empty():
		_intervals.resize(HISTORY)
		if _graphical:
			_timer.acquire(_viewport.get_ref())
			RenderingServer.frame_post_draw.connect(_draw)
			var viewport: Viewport = _viewport.get_ref()
			viewport.get_tree().process_frame.connect(_on_process_frame)
	_consumers[consumer] = true
	return true

func unsubscribe(consumer: StringName) -> void:
	if _consumers.erase(consumer) and _consumers.is_empty(): stop()

func stop() -> void:
	var viewport := _viewport.get_ref() as Viewport if _viewport != null else null
	if viewport != null and viewport.is_inside_tree() and viewport.get_tree().process_frame.is_connected(_on_process_frame):
		viewport.get_tree().process_frame.disconnect(_on_process_frame)
	_process_iterations = 0
	_draw_signals = 0
	_last_process_us = 0
	_process_clock_ms = null
	if RenderingServer.frame_post_draw.is_connected(_draw): RenderingServer.frame_post_draw.disconnect(_draw)
	_timer.release()
	_consumers.clear()
	_intervals.clear()
	_gauges.clear()
	_last_draw = 0
	last_gauge_us = 0
	_last_gpu = -1.0
	_last_cpu = -1.0
	_next_interval = 0
	_count = 0

func _on_process_frame() -> void:
	_process_iterations += 1
	var now := Time.get_ticks_usec()
	if _last_process_us > 0: _process_clock_ms = (now - _last_process_us) / 1000.0
	_last_process_us = now

func cadence_counters() -> Dictionary:
	if not _graphical:
		return {"process_iterations_total": null, "engine_draws_total": null, "draw_signals_total": null}
	return {"process_iterations_total": _process_iterations,
		"engine_draws_total": Engine.get_frames_drawn(),
		"draw_signals_total": _draw_signals}

func _draw() -> void:
	_draw_signals += 1
	var timestamp := Time.get_ticks_usec()
	if _last_draw > 0:
		_intervals[_next_interval] = (timestamp - _last_draw) / 1000.0
		_next_interval = (_next_interval + 1) % HISTORY
		_count = mini(_count + 1, HISTORY)
	_last_draw = timestamp
	if timestamp - last_gauge_us >= GAUGE_INTERVAL_US:
		last_gauge_us = timestamp
		_gauges = _read_gauges()
		updated.emit()
	drawn.emit(timestamp)

func history() -> PackedFloat64Array:
	var result := PackedFloat64Array()
	var start := posmod(_next_interval - _count, HISTORY)
	for index in _count:
		result.append(_intervals[(start + index) % HISTORY])
	return result

func gauges() -> Dictionary:
	return _gauges.duplicate()

func snapshot() -> Dictionary:
	var frames := history()
	return {"schema_version": 1, "boundary": "frame_post_draw" if _graphical else "unavailable_headless",
		"frame_ms": Statistics.frame_summary(frames), "current_frame_ms": _latest(frames),
		"clock": "monotonic_usec", "cadence_counters": cadence_counters(),
		"last_draw_age_ms": _age(_last_draw),
		"gauge_age_ms": _age(last_gauge_us),
		"gauges": gauges() if not _gauges.is_empty() else _read_gauges(false), "device": _device.duplicate()}

func _read_gauges(timed: bool = true) -> Dictionary:
	var viewport := _viewport.get_ref() as Viewport if _viewport != null else null
	var live := timed and _graphical and viewport != null
	var result := {
		"process_cadence_ms": _cadence(live),
		"process_ms": _positive(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0) if live else null,
		"physics_ms": _positive(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0) if live else null,
		"render_setup_cpu_ms": _positive(RenderingServer.get_frame_setup_time_cpu()) if live else null,
		"viewport_cpu_ms": null, "viewport_gpu_ms": null, "draw_calls": null, "objects": null, "primitives": null,
		"engine_static_bytes": _positive(Performance.get_monitor(Performance.MEMORY_STATIC)),
		"renderer_video_bytes": null, "renderer_texture_bytes": null, "renderer_buffer_bytes": null,
	}
	if not live: return result
	var rd := RenderingServer.get_current_rendering_method() != "gl_compatibility"
	var cpu := RenderingServer.viewport_get_measured_render_time_cpu(viewport.get_viewport_rid())
	var gpu := RenderingServer.viewport_get_measured_render_time_gpu(viewport.get_viewport_rid()) if rd else -1.0
	# Godot exposes cached timings independently of this signal, without an identity.
	result["viewport_cpu_freshness"] = _timing_status(cpu, _last_cpu)
	result["viewport_gpu_freshness"] = _timing_status(gpu, _last_gpu)
	result["viewport_cpu_readback_ms"] = _positive(cpu)
	result["viewport_gpu_readback_ms"] = _positive(gpu)
	if result.viewport_cpu_freshness == "changed_cached_readback": result.viewport_cpu_ms = cpu
	if result.viewport_gpu_freshness == "changed_cached_readback": result.viewport_gpu_ms = gpu
	_last_cpu = cpu
	_last_gpu = gpu
	result["draw_calls"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)
	result["objects"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_OBJECTS_IN_FRAME)
	result["primitives"] = viewport.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME)
	if rd:
		result["renderer_video_bytes"] = _positive(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
		result["renderer_texture_bytes"] = _positive(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
		result["renderer_buffer_bytes"] = _positive(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED))
	return result

static func _timing_status(value: float, previous: float) -> String:
	if not is_finite(value) or value <= 0.0: return "unavailable"
	if value == previous: return "equal_freshness_unknown"
	return "changed_cached_readback"

static func _positive(value: float) -> Variant:
	if is_finite(value) and value > 0.0: return value
	return null

static func device() -> Dictionary:
	var adapter := RenderingServer.get_video_adapter_name()
	var lower := adapter.to_lower()
	var software := ["llvmpipe", "lavapipe", "swiftshader", "software", "warp", "softpipe"].any(
		func(term: String) -> bool: return lower.contains(term))
	return {"os": OS.get_name(), "logical_cores": OS.get_processor_count(), "cpu": OS.get_processor_name(),
		"godot": Engine.get_version_info().get("string", ""), "renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "adapter": adapter,
		"api_version": RenderingServer.get_video_adapter_api_version(), "driver_version": null, "software": software,
		"headless": DisplayServer.get_name() == "headless"}

func _cadence(live: bool) -> Variant:
	if live: return _process_clock_ms
	return null

static func _age(timestamp: int) -> Variant:
	if timestamp > 0: return (Time.get_ticks_usec() - timestamp) / 1000.0
	return null

static func _latest(frames: PackedFloat64Array) -> Variant:
	if not frames.is_empty(): return frames[-1]
	return null
