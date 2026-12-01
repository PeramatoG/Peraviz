extends RefCounted

const VERSION := 1
const STANDARD := "standard"
const SHAFT_HAZE := "haze_density_multiplier"
const SHARED_HAZE := "shared_haze_density"
# Vector Prism density gain and neutral-component removal shared by the two presentation presets.
const PRESENTATION_BEAMS := Vector2(6.0, 0.88)

# Standard inherits the live day/night controller and the project's optical settings.
const FACTORY := {
	STANDARD: {"label": "Peraviz Standard"},
	"studio": {
		"label": "Studio", "ambient_energy": 0.18, "ground_color": Color("#CECFD0"),
		"roughness": 0.14, "specular": 0.68, "reflected_sky": true,
		"surface_style": "polished", "reflections": true, "presentation_beams": true,
		"studio_gradient": {
			"studio_cool": Color("#74A5D1"), "studio_upper": Color("#7899C3"),
			"studio_horizon": Color("#C7D2E2"), "studio_warm": Color("#F5D6B8"),
			"studio_warm_direction": Vector2(0.707107, -0.707107), "studio_energy": 0.65,
		},
		"directional_energy": 0.60, "sun_elevation_deg": 35.0, "directional_color": Color("#FFF5EA"),
		"contrast": 1.08, "saturation": 1.10,
	},
	"technical_neutral": {
		"label": "Technical Neutral", "ambient_energy": 0.35, "ground_color": Color("#DDDDDD"),
		"background_color": Color.WHITE, "background_energy": 2.4,
		"directional_energy": 0.75, "sun_elevation_deg": 45.0, "directional_color": Color.WHITE,
		"contrast": 1.08, "saturation": 1.10, "technical_edges": true,
		"surface_style": "clay", "ambient_occlusion": true, "presentation_beams": true,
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
