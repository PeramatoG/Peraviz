extends RefCounted
class_name BeamGeometryCalculator

const DEFAULT_VISUAL_LENGTH_M: float = 75.0
const MIN_VISUAL_LENGTH_M: float = 1.0
const MAX_VISUAL_LENGTH_M: float = 150.0
const SAFE_MAX_ANGLE_DEG: float = 179.0
const RESOURCE_GUARD_RADIUS_M: float = 250.0
const SAFE_FALLBACK_RADIUS_M: float = 0.03
const GDTF_DEFAULT_RADIUS_M := 0.05
const MISMATCH_REPORT_RATIO := 2.0
const RELIABLE_MEASUREMENT := 0.8
const APERTURE_META := &"peraviz_beam_radius_diagnostics"

static func clamp_visual_length(length_m: float) -> float:
	if not is_finite(length_m):
		return DEFAULT_VISUAL_LENGTH_M
	return clamp(length_m, MIN_VISUAL_LENGTH_M, MAX_VISUAL_LENGTH_M)

static func far_radius_for_full_angle(near_radius_m: float, full_angle_deg: float, visual_length_m: float) -> Dictionary:
	var near_radius: float = max(near_radius_m, 0.001)
	var length_m: float = clamp_visual_length(visual_length_m)
	var angle_deg: float = full_angle_deg
	var safety_guard_reached: bool = false
	if not is_finite(angle_deg) or angle_deg < 0.0 or angle_deg >= 180.0:
		angle_deg = clamp(angle_deg if is_finite(angle_deg) else 0.0, 0.0, SAFE_MAX_ANGLE_DEG)
		safety_guard_reached = true
	var far_radius: float = near_radius + tan(deg_to_rad(angle_deg * 0.5)) * length_m
	if not is_finite(far_radius) or far_radius < near_radius:
		far_radius = near_radius
		safety_guard_reached = true
	if far_radius > RESOURCE_GUARD_RADIUS_M:
		far_radius = RESOURCE_GUARD_RADIUS_M
		safety_guard_reached = true
	return {"near_radius_m": near_radius, "near_diameter_m": near_radius * 2.0, "full_angle_deg": angle_deg, "visual_length_m": length_m, "far_radius_m": far_radius, "safety_guard_reached": safety_guard_reached}

# Setup only. Both native manifest and legacy scene photometry use this owner.
static func cache_aperture(light: SpotLight3D, profile: Dictionary, manifest: bool = false) -> Dictionary:
	var cached: Dictionary = light.get_meta(APERTURE_META, {})
	if not cached.is_empty() and (not manifest or cached.get("compiled_manifest", false)): return cached
	var aperture := select_render_near_radius(profile, light.get_meta("peraviz_aperture_measurement", {}))
	aperture["compiled_manifest"] = manifest
	light.set_meta(APERTURE_META, aperture)
	return aperture

static func select_render_near_radius(profile: Dictionary, measurement: Dictionary) -> Dictionary:
	var provenance: String = profile.get("beam_radius_source", "explicit" if profile.get("beam_radius_from_gdtf", false) else "gdtf-default")
	var official: float = float(profile.get("official_beam_radius_m", profile.get("beam_radius", GDTF_DEFAULT_RADIUS_M)))
	var valid := provenance != "malformed" and is_finite(official) and official > 0.0
	var measured: float = measurement.get("measured_model_aperture_radius_m", 0.0)
	var confidence: float = measurement.get("measurement_confidence", 0.0)
	var reliable := is_finite(measured) and measured > 0.0 and confidence >= RELIABLE_MEASUREMENT
	var ratio := maxf(official, measured) / minf(official, measured) if valid and measured > 0.0 else 1.0
	var unit_scale := ratio >= 900.0 and ratio <= 1100.0
	var selected := official if valid else SAFE_FALLBACK_RADIUS_M
	var source := provenance if valid else "safe_fallback"
	# Only a reliable, centred output slice can justify a presentation-only repair.
	if reliable and (not valid or (provenance == "explicit" and unit_scale)):
		selected = measured
		source = "measured_model_aperture"
	var diagnostic := ""
	if not valid: diagnostic = "Invalid authored BeamRadius; using " + source
	elif ratio >= MISMATCH_REPORT_RATIO: diagnostic = "Source/model aperture mismatch; using " + source
	var radius := clampf(selected, 0.001, RESOURCE_GUARD_RADIUS_M)
	if radius != selected: diagnostic += " Presentation radius clamped to renderer limits."
	return {"official_beam_radius_m": official, "official_beam_radius_explicit": provenance in ["explicit", "malformed"],
		"official_beam_radius_valid": valid, "gdtf_default_radius_m": GDTF_DEFAULT_RADIUS_M, "official_beam_radius_source": provenance, "official_beam_radius_raw": profile.get("beam_radius_raw", ""),
		"measured_model_aperture_radius_m": measured, "measurement_confidence": confidence,
		"measurement_provenance": measurement.get("measurement_provenance", "unavailable"),
		"measured_aperture_half_width_m": measurement.get("measured_aperture_half_width_m", 0.0),
		"measured_aperture_half_height_m": measurement.get("measured_aperture_half_height_m", 0.0),
		"measurement_center_xz": measurement.get("measurement_center_xz", Vector2.ZERO),
		"measurement_output_y": measurement.get("measurement_output_y", 0.0),
		"render_near_radius_m": radius, "render_near_diameter_m": 2.0 * radius, "render_near_radius_source": source,
		"radius_mismatch_ratio": ratio, "diagnostic": diagnostic, "likely_1000x_mismatch": unit_scale}
