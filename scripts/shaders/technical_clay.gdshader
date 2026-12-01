shader_type spatial;
render_mode specular_disabled, cull_disabled;

uniform vec4 paper : source_color = vec4(0.65, 0.65, 0.65, 1.0);

void fragment() {
	// Use rasterized triangle faces for sketch lighting, including mirrored meshes.
	vec3 face = cross(dFdx(VERTEX), dFdy(VERTEX));
	float face_area = length(face);
	if (face_area > 0.0) {
		NORMAL = (dot(face, NORMAL) < 0.0 ? -face : face) / face_area;
	}
	ALBEDO = paper.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}

#include "technical_lighting.gdshaderinc"
