shader_type fog;
#include "res://scripts/shaders/local_atmosphere_profile.gdshaderinc"

uniform int region_slot;
uniform float extinction_coefficient;
uniform float edge_feather_m;
uniform float ground_falloff;
uniform float upper_m;

void fog() {
	// Reading SDF gives this shader full control of the box edge instead of the
	// engine's default 10 cm smoothing. UVW carries the oriented local position.
	vec3 point = (UVW - 0.5) * SIZE;
	float weight = SDF <= 0.0 ? local_atmosphere_weight(point, SIZE * 0.5, edge_feather_m, ground_falloff, upper_m) : 0.0;
	if (weight > 0.0) {
		weight *= local_modulation(region_slot, point, peraviz_fake_smoke_noise, peraviz_fake_smoke_hold ? 0.0 : TIME);
	}
	DENSITY = weight * extinction_coefficient;
	ALBEDO = vec3(0.65);
}
