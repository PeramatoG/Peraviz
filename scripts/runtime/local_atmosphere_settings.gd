extends RefCounted

const KEY := "local_atmosphere"
const VERSION := 2
# Label, minimum, maximum, arrow increment, historical fallback.
const FIELD := {
	"bank_margin_m": ["Side margin (m)", 0.0, 12.0, 0.1, 3.0],
	"bank_density": ["Bank density", 0.1, 8.0, 0.1, 3.0],
	"light_pickup": ["Light pickup", 0.0, 24.0, 0.1, 10.0],
	"variation": ["Variation", 0.0, 1.0, 0.01, 0.0],
	"scale_m": ["Scale (m)", 2.0, 40.0, 0.1, 12.0],
	"turbulence": ["Turbulence", 0.0, 1.0, 0.01, 0.0],
	"wind_deg": ["Wind (°)", 0.0, 360.0, 1.0, 35.0],
	"wind_speed": ["Wind (m/s)", 0.0, 2.0, 0.01, 0.12],
	"rise_speed": ["Rise (m/s)", -0.5, 0.5, 0.01, 0.0],
	"upper_m": ["Top fade (m)", 0.0, 10.0, 0.05, 0.0],
}
const MAX_ACTIVE := 4
const MAX_STORED := 64
const DEFAULTS := {"version": VERSION, "enabled": false, "surface_extinction": false, "background_shaft": 1.0, "regions": []}
const SHAPES := ["box", "ground_fog"]
const MVR_TO_WORLD := Basis(Vector3(1, 0, 0), Vector3(0, 0, -1), Vector3(0, 1, 0))

static func read(value: Variant) -> Dictionary:
	if not value is Dictionary or (value.get("version") != 1 and value.get("version") != VERSION):
		return DEFAULTS.duplicate(true)
	var rows: Array[Dictionary] = []
	var seen := {}
	var source: Variant = value.get("regions")
	if source is Array:
		for item in source:
			if rows.size() >= MAX_STORED: break
			var row := _read_region(item)
			if row.is_empty() or seen.has(row.id): continue
			rows.append(row)
			seen[row.id] = true
	return {"version": VERSION, "enabled": value.get("enabled") is bool and value.enabled,
		"surface_extinction": value.get("surface_extinction") is bool and value.surface_extinction,
		"background_shaft": _number(value.get("background_shaft"), 1.0, 0.0, 1.0), "regions": rows}

static func _read_region(value: Variant) -> Dictionary:
	if not value is Dictionary: return {}
	var id: Variant = value.get("id")
	var shape: Variant = value.get("shape")
	if not id is String or not _is_uuid(id) or shape not in SHAPES: return {}
	var position := _vector(value.get("position_m"), -10000.0, 10000.0)
	var angles := _vector(value.get("rotation_deg"), -360.0, 360.0)
	var size := _vector(value.get("size_m"), 0.05, 200.0)
	if position.is_empty() or angles.is_empty() or size.is_empty(): return {}
	var authored_name: Variant = value.get("name")
	var label: String = authored_name.strip_edges().left(64) if authored_name is String else ""
	var row := {"id": id.to_lower(), "name": label if not label.is_empty() else "Atmosphere",
		"enabled": value.get("enabled") is bool and value.enabled, "shape": shape,
		"ground_layer": value.get("ground_layer") is bool and value.ground_layer,
		"position_m": position, "rotation_deg": angles, "size_m": size,
		"shaft_density": _number(value.get("shaft_density"), 1.0, 0.0, 4.0),
		"extinction_coefficient": _number(value.get("extinction_coefficient"), 0.012, 0.0, 0.08),
		"edge_feather_m": _number(value.get("edge_feather_m"), 0.6, 0.0, 10.0),
		"vertical_falloff": _number(value.get("vertical_falloff"), 2.0, 0.25, 8.0)}
	for key in FIELD:
		var spec: Array = FIELD[key]
		row[key] = _number(value.get(key), spec[4], spec[1], spec[2])
	return row

static func _is_uuid(value: String) -> bool:
	if value.length() != 36: return false
	for index in 36:
		if index in [8, 13, 18, 23]:
			if value[index] != "-": return false
		elif not value[index].to_lower() in "0123456789abcdef":
			return false
	return true

static func new_id() -> String:
	var bytes := Crypto.new().generate_random_bytes(16)
	bytes[6] = (bytes[6] & 15) | 64
	bytes[8] = (bytes[8] & 63) | 128
	var hex := bytes.hex_encode()
	return "%s-%s-%s-%s-%s" % [hex.substr(0, 8), hex.substr(8, 4), hex.substr(12, 4), hex.substr(16, 4), hex.substr(20)]

static func _number(value: Variant, fallback: float, lower: float, upper: float) -> float:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(value)): return fallback
	return clampf(float(value), lower, upper)

static func _vector(value: Variant, lower: float, upper: float) -> Array:
	if not value is Array or value.size() != 3: return []
	var result := []
	for component in value:
		if typeof(component) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(component)): return []
		var scalar := float(component)
		if scalar < lower or scalar > upper: return []
		result.append(scalar)
	return result

static func vector(values: Array) -> Vector3:
	return Vector3(values[0], values[1], values[2])

static func coordinates(value: Vector3) -> Array:
	return [value.x, value.y, value.z]

static func create(preset: int, bounds: AABB) -> Dictionary:
	var ground := preset == 2
	var size := Vector3(20, 7, 5)
	var origin := Vector3(0, 0, 0.0 if ground else 2.5)
	if bounds.size.x > 0.0 and bounds.size.z > 0.0:
		size = Vector3(clampf(bounds.size.x, 3.0, 80.0), clampf(bounds.size.z, 3.0, 80.0), clampf(bounds.size.y, 3.0, 30.0))
		origin = MVR_TO_WORLD.inverse() * bounds.get_center()
		origin.z = bounds.position.y + size.z * 0.5
		if ground:
			# Straddling the datum often includes basements or substage structure.
			origin.z = clampf(0.0, bounds.position.y, bounds.end.y)
	if ground: size.z = 1.5
	return {"id": new_id(), "name": ["Stage Haze", "Dense Smoke", "Ground Fog"][preset],
		"enabled": true, "ground_layer": ground, "shape": "ground_fog" if ground else "box", "position_m": coordinates(origin),
		"rotation_deg": [0.0, 0.0, 0.0], "size_m": coordinates(size),
		"bank_margin_m": FIELD.bank_margin_m[4],
		"bank_density": FIELD.bank_density[4], "light_pickup": FIELD.light_pickup[4],
		"shaft_density": [1.0, 2.0, 2.6][preset], "extinction_coefficient": [0.012, 0.05, 0.075][preset],
		"edge_feather_m": [1.2, 0.7, 1.5][preset], "vertical_falloff": 1.15 if ground else 2.0,
		"variation": [0.12, 1.0, 0.8][preset], "scale_m": [20.0, 8.0, 10.0][preset],
		"turbulence": [0.1, 0.8, 0.35][preset], "wind_deg": 35.0,
		"wind_speed": [0.12, 0.45, 0.28][preset], "rise_speed": [0.02, 0.18, 0.0][preset],
		"upper_m": 0.4 if ground else 0.0}

static func transform(row: Dictionary) -> Transform3D:
	var angles := vector(row.rotation_deg) * (PI / 180.0)
	var basis := MVR_TO_WORLD * Basis.from_euler(angles, EULER_ORDER_ZYX) * MVR_TO_WORLD.inverse()
	var origin := MVR_TO_WORLD * vector(row.position_m)
	if row.shape == "ground_fog": origin += basis.y * float(row.size_m[2]) * 0.5
	return Transform3D(basis, origin)

static func world_size(row: Dictionary) -> Vector3:
	return Vector3(row.size_m[0], row.size_m[2], row.size_m[1])

static func visible_surface(settings: Dictionary, row: Dictionary) -> bool:
	return row.extinction_coefficient > 0.0 and (settings.surface_extinction or
		(row.shape == "ground_fog" and row.get("ground_layer", false)))

static func effective_regions(settings: Dictionary) -> Array[Dictionary]:
	var regions: Array[Dictionary] = []
	if not settings.enabled: return regions
	for row in settings.regions:
		if row.enabled and (row.shaft_density > 0.0 or visible_surface(settings, row)):
			regions.append(row)
	regions.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.id < b.id)
	return regions
