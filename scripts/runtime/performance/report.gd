extends RefCounted

const CSV_COLUMNS := ["id", "status", "reason", "window", "paired_baseline_before", "paired_baseline_after",
	"valid_intervals", "duration_ms", "throughput_fps", "median_ms", "p95_ms", "p99_ms",
	"cpu_valid", "cpu_median_ms", "gpu_valid", "gpu_median_ms", "fps_cap", "vsync",
	"cold_switch_ms", "first_draw_ms", "delta_ms", "delta_percent", "drift_percent", "confidence", "workload_policy", "consumer_gate", "held_verified", "window_validity", "receiver_epoch"]

static func export_zip(path: String, report: Dictionary) -> Error:
	var temporary := path + "." + Crypto.new().generate_random_bytes(8).hex_encode() + ".partial"
	var zip := ZIPPacker.new()
	var status := zip.open(temporary)
	if status == OK:
		var files := {"peraviz_diagnostics.json": to_json(report), "peraviz_benchmark.csv": to_csv(report),
			"peraviz_diagnostics.log": to_log(report)}
		for name in files:
			status = zip.start_file(name)
			if status == OK: status = zip.write_file(files[name].to_utf8_buffer())
			if status == OK: status = zip.close_file()
			if status != OK: break
		var closed := zip.close()
		if status == OK: status = closed
	if status == OK: status = DirAccess.rename_absolute(temporary, path)
	if status != OK and FileAccess.file_exists(temporary): DirAccess.remove_absolute(temporary)
	return status

static func to_json(report: Dictionary) -> String:
	return JSON.stringify(_finite(report), "\t") + "\n"

static func _finite(value: Variant) -> Variant:
	if value is float and not is_finite(value): return null
	if value is Dictionary:
		var object := {}
		for key in value: object[key] = _finite(value[key])
		return object
	if value is Array or value is PackedFloat64Array:
		var items := []
		for item in value: items.append(_finite(item))
		return items
	return value

static func _csv_row(values: Array) -> String:
	var cells := PackedStringArray()
	for value in values:
		var cell := "" if value == null else str(value)
		if value is String and not cell.is_empty() and cell.strip_edges().left(1) in ["=", "+", "-", "@"]:
			cell = "'" + cell
		cells.append('"' + cell.replace('"', '""') + '"')
	return ",".join(cells) + "\r\n"

static func to_csv(report: Dictionary) -> String:
	var lines := PackedStringArray([_csv_row(CSV_COLUMNS)])
	for result: Dictionary in report.get("cases", []):
		var windows: Dictionary = result.get("windows", {})
		if windows.is_empty():
			var skipped: Array = [result.id, result.status, result.get("reason", "")]
			skipped.resize(CSV_COLUMNS.size())
			lines.append(_csv_row(skipped))
		for key in windows:
			var window: Dictionary = windows[key]
			var frame: Dictionary = window.get("frame_ms", {})
			var gauges: Dictionary = window.get("gauges", {})
			var cpu: Dictionary = gauges.get("viewport_cpu_ms", {})
			var gpu: Dictionary = gauges.get("viewport_gpu_ms", {})
			var comparison := {}
			for item: Dictionary in result.get("comparisons", []):
				if item.candidate == key: comparison = item
			lines.append(_csv_row([result.id, window.status, "", key, comparison.get("before"), comparison.get("after"),
				frame.get("valid"), frame.get("duration_ms"), frame.get("throughput_fps"), frame.get("median"), frame.get("p95"),
				frame.get("p99"), cpu.get("valid"), cpu.get("median"), gpu.get("valid"), gpu.get("median"), window.display.fps_cap,
				window.display.vsync, window.get("cold_switch_ms"), window.get("first_draw_ms"), comparison.get("delta_ms"),
				comparison.get("delta_percent"), comparison.get("baseline_drift_percent"), comparison.get("confidence"), window.get("workload_policy"),
				window.get("consumer_gate"), window.get("held_verified"), window.status, window.get("workload_start", {}).get("receiver_epoch")]))
	return "".join(lines)

static func to_log(report: Dictionary) -> String:
	var original: Dictionary = report.original
	var lines := PackedStringArray(["Peraviz performance diagnostics · schema 1", "%s  %s  %s" % [report.utc, report.run_id, report.status],
		str(report.get("reason", "")), "Build " + JSON.stringify(original.build), "Device " + JSON.stringify(original.metrics.device),
		"Display " + JSON.stringify(original.display), "Workload " + JSON.stringify(original.workload),
		"Method: " + report.method, "Frame post-draw cadence measures the renderer, not the physical display.",
		"Effect isolation can change visible quality. Deltas interact and are not additive. Capped results do not estimate uncapped throughput.",
		"GPU timings are delayed and may be absent. Software-rendered results do not represent physical GPU performance."])
	for result: Dictionary in report.get("cases", []):
		lines.append("%s · %s · %s %s" % [result.id, result.status, result.get("workload_policy", result.get("lighting_policy", "")), result.get("reason", "")])
		for item: Dictionary in result.get("comparisons", []): lines.append("  " + JSON.stringify(item))
		for window: Dictionary in result.get("windows", {}).values():
			lines.append("  %s · frames %s · cold %s ms · first draw %s ms" % [
				window.kind, JSON.stringify(window.frame_ms), window.get("cold_switch_ms"), window.get("first_draw_ms")])
	for event: Dictionary in report.get("events", []): lines.append("%8.1f ms  %s %s" % [event.offset_ms, event.event, event.case])
	lines.append("Restoration " + JSON.stringify(report.get("restoration", {})))
	return "\n".join(lines) + "\n"
