extends RefCounted

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const NAME_LIMIT := 48
const CYCLE_FIELDS := {
	"environment_enabled": true, "environment_use_continuous_cycle": true,
	"environment_current_preset": 4, "environment_time_of_day": 1.0,
	"environment_auto_advance": true, "environment_cycle_speed": 1.0,
	"environment_allow_blackout_night": true, "environment_day_light_intensity": 8.0,
	"environment_dusk_light_intensity": 8.0, "environment_night_light_intensity": 8.0,
	"environment_moon_light_intensity": 8.0, "environment_ambient_energy_day": 1.0,
	"environment_ambient_energy_night": 1.0, "environment_horizon_warmth": 1.0,
	"environment_horizon_intensity": 2.0,
}

# Shape and ranges are versioned independently of the factory calibration.
const FIXED_COMMON := {"ambient_energy": 1.0, "directional_energy": 8.0, "ground_color": "color"}
const FIXED_FIELDS := {
	"studio": {
		"roughness": 1.0, "specular": 1.0, "reflected_sky": true, "surface_style": "polished",
		"reflections": true, "presentation_beams": true, "sun_elevation_deg": "elevation", "directional_color": "color",
		"contrast": 8.0, "saturation": 8.0, "studio_gradient": {
			"studio_cool": "color", "studio_upper": "color", "studio_horizon": "color", "studio_warm": "color",
			"studio_warm_direction": "direction", "studio_energy": 8.0,
		},
	},
	"technical_neutral": {
		"background_color": "color", "background_energy": 8.0, "sun_elevation_deg": "elevation",
		"directional_color": "color", "contrast": 8.0, "saturation": 8.0,
		"technical_edges": true, "surface_style": "clay", "ambient_occlusion": true, "presentation_beams": true,
	},
	"programming": {"background_color": "color"},
}

static func _fixed_fields(source: String) -> Dictionary:
	return {} if source == Profiles.STANDARD else FIXED_COMMON.merged(FIXED_FIELDS[source])

static func valid_name(value: Variant) -> String:
	if value is not String: return ""
	var trimmed: String = value.strip_edges()
	if trimmed.length() > NAME_LIMIT or "\n" in trimmed or "\r" in trimmed or "\t" in trimmed: return ""
	return trimmed

# Encode only values from the supported appearance fields. Archive and user
# preference readers share the same validation before applying any properties.
static func encode(values: Dictionary) -> Dictionary:
	var result := {}
	for key in values:
		var value: Variant = values[key]
		if value is Color: value = [value.r, value.g, value.b, value.a]
		elif value is Vector2: value = [value.x, value.y]
		elif value is Dictionary: value = encode(value)
		result[key] = value
	return result

static func decode_fixed(snapshot: Dictionary) -> Dictionary:
	return _fixed(snapshot.fixed, _fixed_fields(snapshot.source))

static func read(value: Variant) -> Dictionary:
	if value is not Dictionary or not _has_version(value, Profiles.VERSION): return {}
	var source: Variant = value.get("source")
	var display := valid_name(value.get("name"))
	if source is not String or not Profiles.factory_ids().has(source) or display.is_empty(): return {}
	var fixed: Variant = value.get("fixed")
	var prototype := _fixed_fields(source)
	var decoded := _fixed(fixed, prototype)
	if fixed is not Dictionary or (not prototype.is_empty() and decoded.is_empty()): return {}
	var gains := _numeric_fields(value.get("gains"), Profiles.GAINS)
	var haze := read_haze(value.get("haze"))
	if gains.size() != Profiles.GAINS.size() or haze.size() != 2: return {}
	var result := {"version": Profiles.VERSION, "source": source, "name": display, "fixed": encode(decoded),
		"gains": gains, "haze": haze}
	var beam := _components(value.get("beams"), 2, 0.0, 20.0)
	if beam.is_empty() or beam[1] > 1.0: return {}
	result["beams"] = beam
	if source == Profiles.STANDARD:
		var cycle := _cycle(value.get("cycle"))
		var background := _components(value.get("background"), 4, 0.0, 1.0)
		if cycle.size() != CYCLE_FIELDS.size() or background.is_empty(): return {}
		result["cycle"] = cycle
		result["background"] = background
	var ambient: Variant = bounded(value.get("ambient"), 0.0, 1.0)
	if ambient != null: result["ambient"] = ambient
	return result

static func read_project(value: Variant) -> Dictionary:
	if value is not Dictionary: return {}
	if _has_version(value, Profiles.LEGACY_VERSION):
		var legacy := Profiles.read_saved(value)
		if not legacy.is_empty(): legacy["version"] = Profiles.VERSION
		return legacy
	if not _has_version(value, Profiles.VERSION): return {}
	var id: Variant = value.get("profile")
	if id is not String or Profiles.resolve(id) != id: return {}
	var result := {"version": Profiles.VERSION, "profile": id}
	if id in Profiles.CUSTOM_IDS:
		var snapshot := read(value.get("snapshot"))
		if snapshot.is_empty(): return {}
		result["snapshot"] = snapshot
		var clock: Variant = bounded(value.get("playhead"), 0.0, 1.0)
		if clock != null and snapshot.source == Profiles.STANDARD: result["playhead"] = clock
		var media := read_haze(value.get("haze"))
		if not media.is_empty(): result["haze"] = media
	else:
		var haze: Variant = bounded(value.get("haze"), 0.0, 1.0)
		if haze != null: result["haze"] = haze
	var ambient: Variant = bounded(value.get("ambient"), 0.0, 1.0)
	if ambient != null: result["ambient"] = ambient
	var gains := _numeric_fields(value.get("gains"), Profiles.GAINS)
	if not gains.is_empty(): result["gains"] = gains
	return result

static func _has_version(data: Dictionary, expected: int) -> bool:
	var version: Variant = data.get("version")
	return typeof(version) in [TYPE_INT, TYPE_FLOAT] and float(version) == float(expected)

static func read_haze(value: Variant) -> Dictionary:
	return _numeric_fields(value, {Profiles.SHAFT_HAZE: Profiles.haze_max(Profiles.SHAFT_HAZE),
		Profiles.SHARED_HAZE: Profiles.haze_max(Profiles.SHARED_HAZE)})

static func bounded(value: Variant, lower: float, upper: float) -> Variant:
	if typeof(value) not in [TYPE_FLOAT, TYPE_INT]: return null
	var number := float(value)
	if not is_finite(number) or number < lower or number > upper: return null
	return number

static func _components(value: Variant, count: int, lower: float, upper: float) -> Array:
	if value is not Array or value.size() != count: return []
	var result := []
	for component in value:
		var numeric: Variant = bounded(component, lower, upper)
		if numeric == null: return []
		result.append(numeric)
	return result

static func _numeric_fields(data: Variant, maxima: Dictionary) -> Dictionary:
	var result := {}
	if data is not Dictionary: return result
	for key in maxima:
		var value: Variant = bounded(data.get(key), 0.0, maxima[key])
		if value != null: result[key] = value
	return result

static func _cycle(data: Variant) -> Dictionary:
	var result := {}
	if data is not Dictionary: return result
	for key in CYCLE_FIELDS:
		var rule: Variant = CYCLE_FIELDS[key]
		var value: Variant = data.get(key)
		if rule is bool:
			if value is bool: result[key] = value
		elif bounded(value, 0.0, rule) != null:
			if rule is int:
				if float(value) == floorf(value): result[key] = int(value)
			else: result[key] = float(value)
	return result

static func _fixed(data: Variant, fields: Dictionary) -> Dictionary:
	var result := {}
	if data is not Dictionary: return result
	for key in fields:
		var rule: Variant = fields[key]
		var value: Variant = data.get(key)
		if rule is Dictionary:
			var nested := _fixed(value, rule)
			if nested.is_empty(): return {}
			result[key] = nested
		elif rule is bool:
			if value is not bool: return {}
			result[key] = value
		elif rule is String and rule == "color":
			var rgba := _components(value, 4, 0.0, 1.0)
			if rgba.is_empty(): return {}
			result[key] = Color(rgba[0], rgba[1], rgba[2], rgba[3])
		elif rule is String and rule == "direction":
			var xy := _components(value, 2, -1.0, 1.0)
			if xy.is_empty() or Vector2(xy[0], xy[1]).length_squared() < 0.0001: return {}
			result[key] = Vector2(xy[0], xy[1])
		elif rule is String and rule in ["polished", "clay"]:
			if value != rule: return {}
			result[key] = value
		else:
			var numeric: Variant = bounded(value, -90.0, 90.0) if rule is String and rule == "elevation" else bounded(value, 0.0, rule)
			if numeric == null: return {}
			result[key] = numeric
	return result
