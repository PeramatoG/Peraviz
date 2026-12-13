extends RefCounted

static func summarize(values: PackedFloat64Array, positive: bool = true) -> Dictionary:
	var sorted := PackedFloat64Array()
	var sum := 0.0
	for value in values:
		if not is_finite(value) or value < 0.0 or (positive and value == 0.0): continue
		sorted.append(value)
		sum += value
	if sorted.is_empty():
		return {"valid": 0, "median": null, "p95": null, "p99": null, "mean": null, "min": null, "max": null}
	sorted.sort()
	return {"valid": sorted.size(), "median": percentile(sorted, 0.5), "p95": percentile(sorted, 0.95),
		"p99": percentile(sorted, 0.99), "mean": sum / sorted.size(), "min": sorted[0], "max": sorted[-1]}

static func percentile(sorted: PackedFloat64Array, fraction: float) -> float:
	var position := (sorted.size() - 1) * fraction
	return lerpf(sorted[floori(position)], sorted[ceili(position)], position - floorf(position))

static func frame_summary(values: PackedFloat64Array) -> Dictionary:
	var summary := summarize(values)
	var duration: Variant = summary.mean * summary.valid if summary.valid > 0 else null
	summary["duration_ms"] = duration
	summary["throughput_fps"] = 1000.0 * summary.valid / duration if duration != null else null
	summary["cadence"] = _cadence(values, summary)
	return summary

# Detect separated short and long clusters using quantile anchors and a sparse gap.
static func _cadence(values: PackedFloat64Array, summary: Dictionary) -> Dictionary:
	if summary.valid < 12: return {"classification": "insufficient"}
	var sorted := PackedFloat64Array()
	for value in values:
		if is_finite(value) and value > 0.0: sorted.append(value)
	sorted.sort()
	var short := percentile(sorted, 0.2)
	var long := percentile(sorted, 0.8)
	var split := (short + long) * 0.5
	var gap := 0
	var long_intervals := 0
	for value in sorted:
		if absf(value - split) <= (long - short) * 0.25: gap += 1
		if value >= maxf(25.0, summary.median * 1.5): long_intervals += 1
	var mixed := long >= short * 1.8 and float(gap) / sorted.size() <= 0.15
	return {"classification": "mixed_intervals" if mixed else "no_separated_clusters",
		"p20_ms": short, "p80_ms": long, "long_fraction": float(long_intervals) / sorted.size()}

static func compare(before: Dictionary, candidate: Dictionary, after: Dictionary) -> Dictionary:
	var durations: Array = [before.get("mean"), candidate.get("mean"), after.get("mean")]
	if durations.has(null): return {"confidence": "insufficient_samples"}
	var baseline: float = (durations[0] + durations[2]) * 0.5
	if baseline <= 0.0: return {"confidence": "insufficient_samples"}
	var drift: float = 100.0 * (durations[2] - durations[0]) / baseline
	var delta: float = durations[1] - baseline
	return {"baseline_mean_ms": baseline, "delta_ms": delta, "delta_percent": 100.0 * delta / baseline,
		"baseline_drift_percent": drift, "confidence": "drifting_baseline" if absf(drift) > 10.0 else "stable_baseline"}
