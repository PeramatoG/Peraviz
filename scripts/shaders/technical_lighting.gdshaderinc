#include "technical_highlights.gdshaderinc"

void light() {
	float incidence = max(dot(NORMAL, LIGHT), 0.0);
	if (LIGHT_IS_DIRECTIONAL) {
		float shadow = mix(0.42, 1.0, ATTENUATION);
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * shadow * incidence / PI;
	} else {
		DIFFUSE_LIGHT += technical_highlight(ALBEDO * LIGHT_COLOR * ATTENUATION * incidence / PI);
	}
}
