@tool
extends RefCounted

const EXTINCTION = preload("res://scripts/runtime/atmospheric_extinction.gd")
const LOCAL = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const SMOKE = preload("res://scripts/runtime/shared_fake_smoke.gd")

# Older archives used Spot intensity for the surface light. Explicit new values
# always win; keep spot_multiplier for experimental/native realtime lighting.
static func migrate(settings: Dictionary) -> Dictionary:
	var result := settings.duplicate(false)
	if not result.has("footprint_multiplier") and result.has("spot_multiplier"):
		result["footprint_multiplier"] = maxf(float(result.get("spot_multiplier", 1.0)), 0.0)
	if result.has("fake_smoke_field_mode"):
		result["fake_smoke_field_mode"] = SMOKE.mode_value(result.fake_smoke_field_mode)
	if result.has("fake_smoke_turbulence"):
		result["fake_smoke_turbulence"] = SMOKE.turbulence_value(result.fake_smoke_turbulence)
	if result.has("fake_smoke_sampling_quality"):
		result["fake_smoke_sampling_quality"] = SMOKE.quality_value(result.fake_smoke_sampling_quality)
	if result.has("fake_smoke_anisotropy"):
		result["fake_smoke_anisotropy"] = SMOKE.anisotropy_value(result.fake_smoke_anisotropy)
	if result.has("fake_smoke_directional_scattering_enabled"):
		result["fake_smoke_directional_scattering_enabled"] = SMOKE.scattering_enabled(result.fake_smoke_directional_scattering_enabled)
	for key in EXTINCTION.DEFAULTS:
		if result.has(key): result[key] = EXTINCTION.normalize(result[key], key)
	if result.has(LOCAL.KEY): result[LOCAL.KEY] = LOCAL.read(result[LOCAL.KEY])
	return result

# Restoration fills only missing values. Explicit selections and zero remain exact;
# partial live updates never introduce defaults or change the backend.
static func migrate_saved(settings: Dictionary) -> Dictionary:
	var result := EXTINCTION.DEFAULTS.merged(migrate(settings), true)
	if not result.has(LOCAL.KEY): result[LOCAL.KEY] = LOCAL.DEFAULTS.duplicate(true)
	# Missing pre-refinement settings retain the original project behaviour.
	result.merge({"fake_smoke_enabled": false, "fake_smoke_density": 1.0, "fake_smoke_variation": 0.35,
		"fake_smoke_scale_m": 12.0, "fake_smoke_animation_speed": 0.03,
		"fake_smoke_wind_speed": 0.12, "fake_smoke_turbulence": 0.30})
	if not result.has("fake_smoke_field_mode"): result["fake_smoke_field_mode"] = SMOKE.FieldMode.LEGACY
	if not result.has("fake_smoke_sampling_quality"): result["fake_smoke_sampling_quality"] = SMOKE.SamplingQuality.SINGLE
	if not result.has("fake_smoke_directional_scattering_enabled"): result["fake_smoke_directional_scattering_enabled"] = false
	if not result.has("lens_offset_m") and result.has("near_offset"):
		result["lens_offset_m"] = result.near_offset
	var profiles := preload("res://scripts/rendering/appearance_profiles.gd")
	if result.has("appearance"): result["appearance"] = preload("res://scripts/rendering/appearance_snapshot.gd").read_project(result.appearance)
	if not result.has("environment_ambient_energy_day"):
		var ambient: Variant = profiles.finite_value(result.get("ambient_multiplier"), 1.0)
		if ambient != null: result["environment_ambient_energy_day"] = ambient
	for key in ["environment_ambient_energy_day", "environment_ambient_energy_night", profiles.SHAFT_HAZE, profiles.SHARED_HAZE, "volumetric_fog_density", "beam_haze_density"]:
		if result.has(key) and (typeof(result[key]) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(result[key]))):
			result.erase(key)
	if not result.has("footprint_multiplier"): result["footprint_multiplier"] = 0.6
	if not result.has("footprint_softness"): result["footprint_softness"] = 0.10
	if not result.has("footprint_backend"): result["footprint_backend"] = "custom"
	if not result.has("wash_intersection_width_m"): result["wash_intersection_width_m"] = 0.5
	if not result.has("lens_emission_multiplier"): result["lens_emission_multiplier"] = 1.0
	return result

static func surface_multiplier(settings: Dictionary) -> float:
	var footprint := maxf(float(settings.get("footprint_multiplier", settings.get("spot_multiplier", 1.0))), 0.0)
	return footprint if int(settings.get("beam_presentation", 1)) == 1 else maxf(float(settings.get("spot_multiplier", 1.0)), 0.0)
