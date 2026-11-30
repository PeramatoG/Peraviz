extends RefCounted

const VERSION := 1
const STANDARD := "standard"
const SHAFT_HAZE := "haze_density_multiplier"
const SHARED_HAZE := "shared_haze_density"

# Standard inherits the live day/night controller and the project's optical settings.
const FACTORY := {
	STANDARD: {"label": "Peraviz Standard"},
	"studio": {
		"label": "Studio", "ambient_energy": 0.32, "ground_color": Color("#E5E4DF"),
		"roughness": 0.42, "specular": 0.45, "reflected_sky": true,
		"sky_top_color": Color("#A9BDCE"), "sky_horizon_color": Color("#F8EBDD"),
		"ground_horizon_color": Color("#E2E0DA"), "ground_bottom_color": Color("#D8D7D3"),
		"sky_curve": 0.35, "ground_curve": 0.25, "sky_energy": 1.0,
		"directional_energy": 0.85, "sun_elevation_deg": 35.0, "directional_color": Color("#FFF3E4"),
		"contrast": 1.02, "saturation": 1.02,
	},
	"technical_neutral": {
		"label": "Technical Neutral", "ambient_energy": 0.42, "ground_color": Color("#A4A7AA"),
		"roughness": 0.85, "specular": 0.15,
		"sky_top_color": Color("#81868C"), "sky_horizon_color": Color("#BFC2C5"),
		"ground_horizon_color": Color("#A2A5A8"), "ground_bottom_color": Color("#96999C"),
		"sky_curve": 0.25, "ground_curve": 0.20, "sky_energy": 0.85,
		"directional_energy": 0.50, "sun_elevation_deg": 55.0, "directional_color": Color.WHITE,
		"contrast": 1.0, "saturation": 1.0,
	},
	"programming": {
		"label": "Programming", "ambient_energy": 0.02, "ground_color": Color("#303030"),
		"background_color": Color("#050609"), "directional_energy": 0.0,
		"haze": {SHAFT_HAZE: 0.22, SHARED_HAZE: 0.015},
	},
}

static func resolve(id: Variant) -> String:
	return str(id) if id is String and FACTORY.has(id) else STANDARD

static func haze_max(key: String) -> float:
	return 0.08 if key == SHARED_HAZE else 2.0

static func finite_value(raw: Variant, maximum: float) -> Variant:
	if (raw is float or raw is int) and is_finite(float(raw)):
		return clampf(float(raw), 0.0, maximum)
	return null

static func read_saved(value: Variant) -> Dictionary:
	if not value is Dictionary or value.get("version") != VERSION or not FACTORY.has(value.get("profile")):
		return {}
	var result := {"version": VERSION, "profile": resolve(value.profile)}
	for key in ["ambient", "haze"]:
		var number: Variant = finite_value(value.get(key), 1.0)
		if number != null: result[key] = number
	return result
