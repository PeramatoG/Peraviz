shader_type fog;
#include "res://scripts/shaders/local_atmosphere_profile.gdshaderinc"

uniform float extinction_coefficient;
uniform float edge_feather_m;
uniform float ground_falloff;
uniform float upper_m;
uniform float ambient_radiance;

void fog() {
	// Reading SDF gives this shader full control of the box edge instead of the
	// engine's default 10 cm smoothing. UVW carries the oriented local position.
	float weight = SDF <= 0.0 ? local_atmosphere_weight((UVW - 0.5) * SIZE, SIZE * 0.5, edge_feather_m, ground_falloff, upper_m) : 0.0;
	DENSITY = weight * extinction_coefficient;
	ALBEDO = vec3(0.0);
	EMISSION = vec3(ambient_radiance);
}
