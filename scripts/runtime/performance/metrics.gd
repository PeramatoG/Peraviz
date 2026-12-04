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
	_consumers[consumer] = true
	return true

func unsubscribe(consumer: StringName) -> void:
	if _consumers.erase(consumer) and _consumers.is_empty(): stop()

func stop() -> void:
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

func _draw() -> void:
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
		"frame_ms": Statistics.frame_summary(frames), "current_frame_ms": frames[-1] if not frames.is_empty() else null,
		"gauges": gauges() if not _gauges.is_empty() else _read_gauges(false), "device": _device.duplicate()}

func _read_gauges(timed: bool = true) -> Dictionary:
	var viewport := _viewport.get_ref() as Viewport if _viewport != null else null
	var live := timed and _graphical and viewport != null
	var result := {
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
	# Godot exposes cached timestamps without a sequence number. Equal values cannot prove freshness.
	if cpu != _last_cpu: result.viewport_cpu_ms = _positive(cpu)
	if gpu != _last_gpu: result.viewport_gpu_ms = _positive(gpu)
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

static func _positive(value: float) -> Variant:
	return value if is_finite(value) and value > 0.0 else null

static func device() -> Dictionary:
	var adapter := RenderingServer.get_video_adapter_name()
	var lower := adapter.to_lower()
	var software := ["llvmpipe", "lavapipe", "swiftshader", "software", "warp", "softpipe"].any(
		func(term: String) -> bool: return lower.contains(term))
	return {"os": OS.get_name(), "logical_cores": OS.get_processor_count(), "cpu": OS.get_processor_name(),
		"godot": Engine.get_version_info().get("string", ""), "renderer": RenderingServer.get_current_rendering_method(),
		"driver": RenderingServer.get_current_rendering_driver_name(), "adapter": adapter,
		"api_version": RenderingServer.get_video_adapter_api_version(), "software": software,
		"headless": DisplayServer.get_name() == "headless"}
