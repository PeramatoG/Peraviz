extends Control

const CAPACITY := 120
var _wall := PackedFloat32Array()
var _cpu := PackedFloat32Array()
var _gpu := PackedFloat32Array()

func reset() -> void:
	_wall.clear()
	_cpu.clear()
	_gpu.clear()
	queue_redraw()

func record(wall: Variant, cpu: Variant, gpu: Variant) -> void:
	_append(_wall, wall)
	_append(_cpu, cpu)
	_append(_gpu, gpu)
	queue_redraw()

func _append(series: PackedFloat32Array, value: Variant) -> void:
	series.append(float(value) if value != null else -1.0)
	if series.size() > CAPACITY: series.remove_at(0)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("#101319"))
	var ceiling := 16.7
	for series: PackedFloat32Array in [_wall, _cpu, _gpu]:
		for sample in series: ceiling = maxf(ceiling, sample)
	for index in 4:
		var y := 10.0 + (size.y - 20.0) * index / 3.0
		draw_line(Vector2(50, y), Vector2(size.x - 8, y), Color("#323741"))
		var milliseconds := "%.1f" % (ceiling * (1.0 - index / 3.0))
		draw_string(ThemeDB.fallback_font, Vector2(6, y + 4), milliseconds, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#b8c0ce"))
	_plot(_wall, Color("#ffcb68"), ceiling)
	_plot(_cpu, Color("#93c9fd"), ceiling)
	_plot(_gpu, Color("#abedbf"), ceiling)

func _plot(series: PackedFloat32Array, ink: Color, ceiling: float) -> void:
	var previous := Vector2.ZERO
	var connected := false
	for index in series.size():
		var sample := series[index]
		if sample < 0:
			connected = false
			continue
		var x := 50.0 + (size.x - 58.0) * (CAPACITY - series.size() + index) / (CAPACITY - 1.0)
		var point := Vector2(x, size.y - 10.0 - (size.y - 20.0) * sample / ceiling)
		if connected: draw_line(previous, point, ink, 1.5, true)
		else: draw_circle(point, 1.4, ink)
		previous = point
		connected = true
