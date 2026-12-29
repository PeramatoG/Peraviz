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

// Sample an oblique slice through the periodic 3D field. Crossing either
// horizontal tile advances to a different slice. Height still uses local Y.
vec3 bank_coordinates(vec3 p) {
	return vec3(p.x, 3.0 * p.y + 0.381966 * p.x - 0.276393 * p.z, p.z);
}

// A rounded footprint with a fixed base. Erode the roof and the sides using
// a vertically compressed, offset slice of the existing periodic smoke field.
float bank_weight(vec3 p, vec4 box, vec2 vertical, vec4 field, vec3 drift, float phase, float lod, sampler3D tex) {
	vec2 wall = box.xz - abs(p.xz);
	float radius = min(box.x, box.z) * 0.52;
	vec2 corner = radius - wall;
	float inset = radius - length(max(corner, vec2(0.0))) - min(max(corner.x, corner.y), 0.0);
	if (inset <= 0.0 || abs(p.y) > box.y) { return 0.0; }
	float height = p.y + box.y;
	float cloud = 0.0;
	if (field.x > 0.0) {
		vec3 uv = bank_coordinates(p) * field.y + vec3(0.37, 0.13, 0.71) - drift;
		uv.xz += field.z * 0.075 * sin(TAU * (uv.zx * 3.0 + uv.y + phase));
		cloud = field.x * clamp((textureLod(tex, uv, lod).r - 0.5134344) * 4.0, -1.0, 1.0);
	}
	float erosion = field.x - cloud;
	float feather = min(box.w, min(box.x, box.z));
	float side = smoothstep(0.0, max(0.001, feather), inset - erosion * 0.28 * feather);
	float roof = box.y * (2.0 - 0.40 * erosion);
	float top = smoothstep(0.0, max(0.001, min(vertical.y, roof)), roof - height);
	return side * top * pow(clamp(1.0 - height / roof, 0.0, 1.0), vertical.x * 0.68) * (1.0 + 0.87 * cloud);
}

// Fixed three-point quadrature. The same samples drive opacity and colored shafts.
vec2 bank_moments(int index, vec3 origin, vec3 delta, vec2 interval, vec4 box, vec2 vertical,
		vec3 velocity, sampler3D tex, float seconds) {
	vec4 field = region_field(index);
	vec3 drift = fract(velocity * seconds);
	float phase = fract(field.w * seconds);
	float center = (interval.x + interval.y) * 0.5;
	float step = (interval.y - interval.x) * 0.3872983346;
	vec3 middle = origin + delta * center;
	// From inside the layer a grazing ray can sweep a long distance between
	// samples. Filter those chords gradually as the camera enters the volume.
	vec3 clearance = box.xyz - abs(origin);
	float inside = smoothstep(0.0, min(0.45, box.y), min(clearance.x, min(clearance.y, clearance.z)));
	float lod = 1.8 * inside * smoothstep(0.15, 0.80, length(delta.xz) * (interval.y - interval.x) * field.y);
	float b = bank_weight(middle, box, vertical, field, drift, phase, lod, tex);
	if (step == 0.0) { return vec2(b, center); }
	float a = bank_weight(middle - delta * step, box, vertical, field, drift, phase, lod, tex);
	float c = bank_weight(middle + delta * step, box, vertical, field, drift, phase, lod, tex);
	float total = 5.0 * (a + c) + 8.0 * b;
	return vec2(total / 18.0, center + step * 5.0 * (c - a) / max(total, 1e-8));
}

float region_depth(int index, mat4 region, vec4 optics, vec3 origin, vec3 delta, float metres) {
	vec2 interval = local_box_segment(origin, delta, region[3].xyz);
	float span = interval.y - interval.x;
	if (span <= 0.0) { return 0.0; }
	vec4 flow = region_flow(index);
	if (flow.w > 0.0) {
		return optics.y * metres * span * bank_moments(index, origin, delta, interval, region[3], optics.zw,
			flow.xyz, peraviz_fake_smoke_noise, peraviz_fake_smoke_hold ? 0.0 : TIME).x;
	}
	vec2 moments = local_moments(origin, delta, interval, region[3], optics.zw);
	// One field sample at the density centroid, matching shaft integration.
	float mean = moments.x * local_modulation(index, origin + delta * moments.y,
		peraviz_fake_smoke_noise, peraviz_fake_smoke_hold ? 0.0 : TIME);
	return optics.y * metres * span * mean;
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
		tau += region_depth(index, region, optics, origin, delta, metres);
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
		vec4 flow = region_flow(index);
		if (flow.w > 0.0) {
			vec2 bank = bank_moments(index, origin, delta, point_only ? vec2(0.0) : interval,
				region[3], optics.zw, flow.xyz, field_texture, seconds);
			// The beam shader applies a square-root response after medium integration.
			float pickup = optics.x * span * bank.x * (flow.w - 1.0);
			density += pickup;
			weighted_position += pickup * bank.y;
			continue;
		}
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
