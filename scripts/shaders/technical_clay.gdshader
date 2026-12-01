shader_type spatial;
render_mode specular_disabled, cull_disabled;

uniform vec4 paper : source_color = vec4(0.65, 0.65, 0.65, 1.0);

void fragment() {
	ALBEDO = paper.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "technical_lighting.gdshaderinc"
