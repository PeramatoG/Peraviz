#include "res://scripts/shaders/local_atmosphere_profile.gdshaderinc"

// Four immutable slots between project edits. The matrix columns store three
// inverse transform rows and (half extents, feather), the vector stores optics.
global uniform int peraviz_region_count;
global uniform vec2 peraviz_local_atmosphere; // background shaft visibility, fog reach in view metres
global uniform mat4 peraviz_region_0;
global uniform mat4 peraviz_region_1;
global uniform mat4 peraviz_region_2;
global uniform mat4 peraviz_region_3;
global uniform vec4 peraviz_region_optics_0;
global uniform vec4 peraviz_region_optics_1;
global uniform vec4 peraviz_region_optics_2;
global uniform vec4 peraviz_region_optics_3;

mat4 local_region(int index) {
	if (index == 0) { return peraviz_region_0; }
	if (index == 1) { return peraviz_region_1; }
	if (index == 2) { return peraviz_region_2; }
	return peraviz_region_3;
}

vec4 local_region_optics(int index) {
	if (index == 0) { return peraviz_region_optics_0; }
	if (index == 1) { return peraviz_region_optics_1; }
	if (index == 2) { return peraviz_region_optics_2; }
	return peraviz_region_optics_3;
}

vec3 local_region_point(mat4 region, vec3 point) {
	vec4 homogeneous = vec4(point, 1.0);
	return vec3(dot(region[0], homogeneous), dot(region[1], homogeneous), dot(region[2], homogeneous));
}

// Clip the finite segment parameter [0,1] against three slabs. Parallel
// components use a separate predicate so a face contact never produces NaN.
vec2 local_box_segment(vec3 origin, vec3 delta, vec3 half_size) {
	vec2 interval = vec2(0.0, 1.0);
	for (int axis = 0; axis < 3; axis++) {
		if (abs(delta[axis]) <= 1e-6) {
			if (abs(origin[axis]) > half_size[axis]) { return vec2(0.0); }
		} else {
			vec2 limits = (vec2(-half_size[axis], half_size[axis]) - origin[axis]) / delta[axis];
			interval = vec2(max(interval.x, min(limits.x, limits.y)), min(interval.y, max(limits.x, limits.y)));
			if (interval.x >= interval.y) { return vec2(0.0); }
		}
	}
	return interval;
}

// Mean weight and centroid on the clipped interval. Keep the hard box exact.
vec2 local_moments(vec3 origin, vec3 delta, vec2 interval, vec4 box, vec2 vertical) {
	float center = (interval.x + interval.y) * 0.5;
	if (box.w <= 0.0 && vertical.x <= 0.0) { return vec2(1.0, center); }
	float step = (interval.y - interval.x) * 0.3872983346;
	vec3 middle = origin + delta * center;
	float a = local_atmosphere_weight(middle - delta * step, box.xyz, box.w, vertical.x, vertical.y);
	float b = local_atmosphere_weight(middle, box.xyz, box.w, vertical.x, vertical.y);
	float c = local_atmosphere_weight(middle + delta * step, box.xyz, box.w, vertical.x, vertical.y);
	float total = 5.0 * (a + c) + 8.0 * b;
	return vec2(total / 18.0, center + step * 5.0 * (c - a) / max(total, 1e-8));
}

float local_optical_depth(vec3 start, vec3 end) {
	float tau = 0.0;
	float metres = length(end - start);
	for (int index = 0; index < 4; index++) {
		if (index >= peraviz_region_count) { break; }
		vec4 optics = local_region_optics(index);
		if (optics.y <= 0.0) { continue; }
		mat4 region = local_region(index);
		vec3 origin = local_region_point(region, start);
		vec3 delta = local_region_point(region, end) - origin;
		vec2 interval = local_box_segment(origin, delta, region[3].xyz);
		float span = interval.y - interval.x;
		if (span <= 0.0) { continue; }
		float mean = local_moments(origin, delta, interval, region[3], optics.zw).x;
		tau += optics.y * metres * span * mean;
	}
	return tau;
}

float local_transmission(vec3 sample_view, mat4 view_to_world, bool orthographic) {
	if (peraviz_local_atmosphere.y <= 0.0) { return 1.0; }
	vec3 origin_view = orthographic ? vec3(sample_view.xy, 0.0) : vec3(0.0);
	float reach = min(1.0, peraviz_local_atmosphere.y / max(-sample_view.z, 1e-6));
	vec3 start = (view_to_world * vec4(origin_view, 1.0)).xyz;
	vec3 end = (view_to_world * vec4(mix(origin_view, sample_view, reach), 1.0)).xyz;
	return exp(-local_optical_depth(start, end));
}

#ifdef PERAVIZ_SHAFT_FIELD
global uniform vec4 peraviz_region_field_0;
global uniform vec4 peraviz_region_field_1;
global uniform vec4 peraviz_region_field_2;
global uniform vec4 peraviz_region_field_3;
global uniform vec4 peraviz_region_flow_0;
global uniform vec4 peraviz_region_flow_1;
global uniform vec4 peraviz_region_flow_2;
global uniform vec4 peraviz_region_flow_3;

float local_modulation(int index, vec3 position, sampler3D field_texture, float seconds) {
	vec4 field = index == 0 ? peraviz_region_field_0 : (index == 1 ? peraviz_region_field_1 :
		(index == 2 ? peraviz_region_field_2 : peraviz_region_field_3));
	if (field.x <= 0.0) { return 1.0; }
	vec4 flow = index == 0 ? peraviz_region_flow_0 : (index == 1 ? peraviz_region_flow_1 :
		(index == 2 ? peraviz_region_flow_2 : peraviz_region_flow_3));
	vec3 uv = position * field.y - fract(flow.xyz * seconds);
	if (field.z > 0.0) {
		uv.xz += 0.06 * field.z * sin(TAU * (uv.zx + fract(seconds * field.w)));
	}
	float noise = textureLod(field_texture, uv, 0.0).r;
	return max(0.0, 1.0 + 2.6 * field.x * (noise - 0.5134344));
}

vec2 local_shaft_medium(vec3 first, vec3 last, bool point_only, sampler3D field_texture, float seconds) {
	float density = 0.0;
	float weighted_position = 0.0;
	for (int index = 0; index < 4; index++) {
		if (index >= peraviz_region_count) { break; }
		vec4 optics = local_region_optics(index);
		if (optics.x <= 0.0) { continue; }
		mat4 region = local_region(index);
		vec3 origin = local_region_point(region, first);
		vec2 interval = vec2(0.0, 1.0);
		vec3 delta = vec3(0.0);
		if (!point_only) {
			delta = local_region_point(region, last) - origin;
			interval = local_box_segment(origin, delta, region[3].xyz);
		}
		float span = interval.y - interval.x;
		if (span <= 0.0) { continue; }
		vec2 moments = point_only
			? vec2(local_atmosphere_weight(origin, region[3].xyz, region[3].w, optics.z, optics.w), 0.0)
			: local_moments(origin, delta, interval, region[3], optics.zw);
		if (moments.x <= 0.0) { continue; }
		float weight = optics.x * span * moments.x * local_modulation(index, origin + delta * moments.y, field_texture, seconds);
		density += weight;
		weighted_position += weight * moments.y;
	}
	return vec2(density, weighted_position / max(density, 1e-6));
}
#endif
