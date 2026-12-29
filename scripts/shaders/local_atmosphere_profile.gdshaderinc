// The same bounded density profile is used by the froxel writer and analytic rays.
float local_atmosphere_weight(vec3 point, vec3 half_size, float feather, float ground_falloff, float upper_m) {
	vec3 wall = half_size - abs(point);
	if (min(wall.x, min(wall.y, wall.z)) < 0.0) { return 0.0; }
	float edge = ground_falloff > 0.0 ? min(wall.x, wall.z) : min(wall.x, min(wall.y, wall.z));
	float weight = feather > 0.0 ? smoothstep(0.0, feather, edge) : 1.0;
	if (ground_falloff > 0.0) {
		float above_base = point.y + half_size.y;
		weight *= pow(clamp(1.0 - above_base / (2.0 * half_size.y), 0.0, 1.0), ground_falloff);
		if (upper_m > 0.0) { weight *= smoothstep(0.0, min(upper_m, 2.0 * half_size.y), half_size.y - point.y); }
	}
	return weight;
}

global uniform sampler3D peraviz_fake_smoke_noise : filter_linear_mipmap, repeat_enable;
global uniform bool peraviz_fake_smoke_hold;
global uniform vec4 peraviz_region_field_0;
global uniform vec4 peraviz_region_field_1;
global uniform vec4 peraviz_region_field_2;
global uniform vec4 peraviz_region_field_3;
global uniform vec4 peraviz_region_flow_0;
global uniform vec4 peraviz_region_flow_1;
global uniform vec4 peraviz_region_flow_2;
global uniform vec4 peraviz_region_flow_3;

vec4 region_field(int index) {
	return index == 0 ? peraviz_region_field_0 : (index == 1 ? peraviz_region_field_1 :
		(index == 2 ? peraviz_region_field_2 : peraviz_region_field_3));
}

vec4 region_flow(int index) {
	return index == 0 ? peraviz_region_flow_0 : (index == 1 ? peraviz_region_flow_1 :
		(index == 2 ? peraviz_region_flow_2 : peraviz_region_flow_3));
}

float local_modulation(int index, vec3 position, sampler3D field_texture, float seconds) {
	vec4 field = region_field(index);
	if (field.x <= 0.0) { return 1.0; }
	vec4 flow = region_flow(index);
	vec3 uv = position * field.y - fract(flow.xyz * seconds);
	if (field.z > 0.0) {
		uv.xz += 0.06 * field.z * sin(TAU * (uv.zx + fract(seconds * field.w)));
	}
	float noise = textureLod(field_texture, uv, 0.0).r;
	return max(0.0, 1.0 + 2.6 * field.x * (noise - 0.5134344));
}
