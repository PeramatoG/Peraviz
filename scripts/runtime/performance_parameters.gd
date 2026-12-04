extends RefCounted

const PROFILES := {"custom": "Custom / Follow Project", "low_power": "Low Power", "performance": "Performance",
	"balanced": "Balanced", "high_quality": "High Quality"}
const FPS_LIMITS := [30, 60, 120, 0]
# A null request inherits. Ordered choices also define the future quality steps.
const PARAMETERS := {
	"scale": {"label": "3D render scale", "group": "Display", "owner": "viewport",
		"values": [50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 100], "auto": true},
	"fps": {"label": "FPS cap", "group": "Display", "owner": "frame_rate",
		"values": FPS_LIMITS, "auto": false},
	"aa": {"label": "Screen-space AA", "group": "Rendering", "owner": "viewport",
		"values": [0, 1, 2], "labels": ["Off", "FXAA", "SMAA"], "auto": true},
	"shadow": {"label": "Directional shadow filtering", "group": "Rendering", "owner": "rendering_server",
		"values": [2, 3, 4], "labels": ["Low", "Medium", "High"], "auto": true},
	"bloom": {"label": "Allow bloom", "group": "Rendering", "owner": "permission",
		"key": "bloom_multiplier", "values": [false, true], "auto": true},
	"smoke": {"label": "Allow Atmospheric Smoke", "group": "Atmosphere", "owner": "permission",
		"key": "fake_smoke_enabled", "values": [false, true], "auto": true},
	"field": {"label": "Density field ceiling", "group": "Atmosphere", "owner": "ceiling",
		"key": "fake_smoke_field_mode", "values": [0, 1, 2], "labels": ["Legacy", "Performance", "Enhanced"], "auto": true},
	"samples": {"label": "Sampling ceiling", "group": "Atmosphere", "owner": "ceiling",
		"key": "fake_smoke_sampling_quality", "values": [0, 1, 2], "labels": ["Single", "Balanced", "High"], "auto": true},
	"scattering": {"label": "Allow directional scattering", "group": "Atmosphere", "owner": "permission",
		"key": "fake_smoke_directional_scattering_enabled", "values": [false, true], "auto": true},
	"extinction": {"label": "Allow homogeneous extinction", "group": "Atmosphere", "owner": "permission",
		"key": "atmospheric_extinction_enabled", "values": [false, true], "auto": true},
}
const FACTORY := {
	"custom": {},
	"low_power": {"scale": 60, "fps": 30, "aa": 0, "shadow": 2, "bloom": false, "smoke": false, "field": 1, "samples": 0, "scattering": false, "extinction": false},
	"performance": {"scale": 80, "fps": 60, "aa": 1, "shadow": 2, "bloom": false, "smoke": true, "field": 1, "samples": 0, "scattering": false, "extinction": false},
	"balanced": {"scale": 100, "fps": 60, "aa": 2, "shadow": 3, "bloom": true, "smoke": true, "field": 1, "samples": 0, "scattering": true, "extinction": true},
	"high_quality": {"scale": 100, "fps": 60, "aa": 2, "shadow": 4, "bloom": true, "smoke": true, "field": 2, "samples": 2, "scattering": true, "extinction": true},
}

static func valid(key: String, value: Variant) -> bool:
	if not PARAMETERS.has(key): return false
	if value == null: return true
	for candidate in PARAMETERS[key].values:
		if typeof(candidate) == typeof(value) and candidate == value: return true
	return false

static func read(value: Variant) -> Dictionary:
	var result := {"version": 1, "profile": "custom", "edits": {}, "auto": {"target_fps": 60, "locks": {}, "ranges": {}}}
	if not value is Dictionary or value.get("version") != 1: return result
	if PROFILES.has(value.get("profile")): result.profile = value.profile
	var edits: Variant = value.get("edits")
	if edits is Dictionary:
		for profile in PROFILES:
			if not edits.get(profile) is Dictionary: continue
			var overrides := {}
			for key in PARAMETERS:
				if edits[profile].has(key) and valid(key, edits[profile][key]) and FACTORY[profile].get(key) != edits[profile][key]:
					overrides[key] = edits[profile][key]
			if not overrides.is_empty(): result.edits[profile] = overrides
	var auto_state: Variant = value.get("auto")
	if auto_state is Dictionary:
		var target: Variant = auto_state.get("target_fps")
		if target is int: result.auto.target_fps = clampi(target, 15, 240)
		for key in PARAMETERS:
			if not PARAMETERS[key].auto: continue
			if auto_state.get("locks") is Dictionary and auto_state.locks.get(key) == true:
				result.auto.locks[key] = true
			var allowed: Array = []
			if auto_state.get("ranges") is Dictionary and auto_state.ranges.get(key) is Array:
				for step in PARAMETERS[key].values:
					if step in auto_state.ranges[key]: allowed.append(step)
			if not allowed.is_empty(): result.auto.ranges[key] = allowed
	return result

static func capability(key: String, method: String, visual: Dictionary, request: Variant) -> String:
	if key in ["scale", "aa", "bloom"] and method == "gl_compatibility": return "requires_rd"
	if key == "shadow" and method != "forward_plus": return "requires_forward_plus"
	if key == "aa" and request == 2 and method != "forward_plus": return "smaa_requires_forward_plus"
	if key == "extinction" and method != "forward_plus": return "requires_forward_plus"
	if key == "extinction" and (int(visual.get("beam_render_mode", 0)) != 0 or int(visual.get("beam_presentation", 1)) != 1):
		return "requires_vector_prism"
	return ""
