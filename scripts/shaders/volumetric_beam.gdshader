shader_type spatial;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
#else
#ifdef PERAVIZ_EXPLICIT_EXTINCTION
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
#include "res://scripts/shaders/atmospheric_extinction.gdshaderinc"
#ifdef PERAVIZ_LOCAL_ATMOSPHERE
#define PERAVIZ_SHAFT_FIELD
#include "res://scripts/shaders/local_atmosphere.gdshaderinc"
#endif
#else
render_mode unshaded, blend_premul_alpha, cull_disabled, depth_draw_never, shadows_disabled;
#endif
#endif

// Shared presentation only; the uniform branch skips all smoke work when off.
global uniform bool peraviz_fake_smoke_enabled;
#ifndef PERAVIZ_SHAFT_FIELD
global uniform bool peraviz_fake_smoke_hold;
global uniform sampler3D peraviz_fake_smoke_noise : filter_linear_mipmap, repeat_enable;
#endif
global uniform vec3 peraviz_fake_smoke_shape; // density, variation, inverse tile metres
global uniform vec3 peraviz_fake_smoke_velocity; // world metres/second
global uniform int peraviz_fake_smoke_field_mode;
global uniform vec3 peraviz_fake_smoke_primary_rate; // tiles/second
global uniform vec3 peraviz_fake_smoke_detail_rate;
global uniform vec3 peraviz_fake_smoke_warp; // strength, two periodic rates

global uniform int peraviz_fake_smoke_sampling_quality;
global uniform float peraviz_fake_smoke_scattering_g;

#include "res://scripts/shaders/atmospheric_sampling.gdshaderinc"

uniform bool use_control_group_state = false;
uniform vec4 control_group_dynamic_state : source_color = vec4(1.0, 1.0, 1.0, 0.0);

instance uniform vec4 beam_dynamic_state : source_color = vec4(1.0, 0.95, 0.85, 0.0);
instance uniform float intensity_max = 100.0;
instance uniform float cone_height = 75.0;
instance uniform float gobo_projection_radius = 1.0;
instance uniform float topology_near_radius = 0.03;
instance uniform float topology_far_radius = 1.0;
instance uniform bool use_normalized_gobo_topology = false;
instance uniform float longitudinal_falloff = 1.0;
instance uniform float haze_density = 0.22;
global uniform float peraviz_appearance_shaft_density;
global uniform vec2 peraviz_presentation_beams;
// x = resolved exponent, y = coefficient, zw = rectangle half extents (or zero).
instance uniform vec4 profile_parameters = vec4(8.0, 2.606038, 0.0, 0.0);

// Opt-in soft particles for open soft BeamTypes only. Zero performs no depth read.
#ifdef PERAVIZ_WASH_DEPTH
uniform sampler2D scene_depth : hint_depth_texture, filter_nearest, repeat_disable;
#endif // PERAVIZ_WASH_DEPTH

uniform sampler2D gobo_coverage : filter_linear, repeat_disable;
uniform sampler2D gobo_mask : filter_nearest, repeat_disable;
uniform bool has_gobo_energy = false;
instance uniform float iris_opening = 1.0;
instance uniform float gobo_transmission = 1.0;
instance uniform float profile_feather_start = 0.86;
// Extra squared width at the source, in beam-angle units. Zero for hard profiles.
instance uniform float shaft_aperture_width_squared = 0.0;
uniform float wash_intersection_width = 0.0;

varying flat vec3 smoke_primary_phase;
varying flat vec3 smoke_detail_phase;
varying flat vec3 smoke_warp_direction;
varying flat vec3 optical_ortho_forward;

varying vec3 optical_position;
varying flat vec3 optical_camera;
varying flat float intensity_response;
varying flat float inside_volume;
#ifdef PERAVIZ_WASH_DEPTH
varying flat vec3 view_to_axial;
#endif // PERAVIZ_WASH_DEPTH

void vertex() {
	// All vertices see the same bounded world-space phase. Time and warp work
	// are independent of view direction and the fixture's optical transform.
	if (peraviz_fake_smoke_enabled && peraviz_fake_smoke_shape.y > 0.0 && peraviz_fake_smoke_field_mode != 0) {
		smoke_primary_phase = fract((peraviz_fake_smoke_hold ? 0.0 : TIME) * peraviz_fake_smoke_primary_rate);
		if (peraviz_fake_smoke_field_mode == 2) {
			smoke_detail_phase = fract((peraviz_fake_smoke_hold ? 0.0 : TIME) * peraviz_fake_smoke_detail_rate);
			if (peraviz_fake_smoke_warp.x > 0.0) {
				vec2 cycle = fract((peraviz_fake_smoke_hold ? 0.0 : TIME) * peraviz_fake_smoke_warp.yz) * TAU;
				smoke_warp_direction = vec3(sin(cycle.x), cos(cycle.y), sin(cycle.x + cycle.y)) * (0.28 * peraviz_fake_smoke_warp.x);
			}
		}
	}
	float axial = use_normalized_gobo_topology ? clamp(0.5 - VERTEX.y, 0.0, 1.0) : clamp(0.5 - VERTEX.y / cone_height, 0.0, 1.0);
	if (use_normalized_gobo_topology) {
		VERTEX.xz *= mix(topology_near_radius, topology_far_radius, axial);
	}
	// Cached topology Y is normalized; all attenuation coordinates are metres.
	optical_position = vec3(VERTEX.x, axial * cone_height, VERTEX.z);
	mat4 world_to_local = inverse(MODEL_MATRIX);
	vec3 camera_local = (world_to_local * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	if (PROJECTION_MATRIX[3].w > 0.5) {
		vec3 ortho_local = mat3(world_to_local) * -INV_VIEW_MATRIX[2].xyz;
		optical_ortho_forward = vec3(ortho_local.x, -ortho_local.y * (use_normalized_gobo_topology ? cone_height : 1.0), ortho_local.z);
	}
	#ifdef PERAVIZ_WASH_DEPTH
	vec3 local_y = vec3(world_to_local[0].y, world_to_local[1].y, world_to_local[2].y);
	view_to_axial = -(local_y * mat3(INV_VIEW_MATRIX)) * (use_normalized_gobo_topology ? cone_height : 1.0);
	#endif // PERAVIZ_WASH_DEPTH
	float camera_axial = use_normalized_gobo_topology ? (0.5 - camera_local.y) * cone_height : 0.5 * cone_height - camera_local.y;
	optical_camera = vec3(camera_local.x, camera_axial, camera_local.z);
	float camera_radius = mix(topology_near_radius, topology_far_radius, camera_axial / cone_height);
	vec2 camera_point = optical_camera.xz / max(camera_radius, 0.0001);
	float camera_metric = length(camera_point);
	if (profile_parameters.z > 0.0) {
		vec2 rectangle_point = abs(camera_point / profile_parameters.zw);
		camera_metric = max(rectangle_point.x, rectangle_point.y);
	}
	inside_volume = camera_axial >= 0.0 && camera_axial <= cone_height && camera_metric < 1.0 ? 1.0 : 0.0;
	if (has_gobo_energy && inside_volume > 0.5) {
		vec4 mask = textureLod(gobo_mask, camera_point * 0.5 + 0.5, 0.0);
		inside_volume = dot(mask.rgb, vec3(0.299, 0.587, 0.114)) * mask.a >= 0.5 ? 1.0 : 0.0;
	}
	float intensity = max((use_control_group_state ? control_group_dynamic_state : beam_dynamic_state).a, 0.0);
	intensity_response = intensity / 20.0;
}

// PR1 reference keeps its implicit derivatives. Adaptive positions receive
// gradients computed once before any fragment-local interval decision.
float atmosphere_field(vec3 world_sample, vec3 dx, vec3 dy, bool use_gradients) {
	if (peraviz_fake_smoke_field_mode == 0) {
		vec3 field = (world_sample - peraviz_fake_smoke_velocity * (peraviz_fake_smoke_hold ? 0.0 : TIME)) * peraviz_fake_smoke_shape.z;
		return textureLod(peraviz_fake_smoke_noise, field, 0.0).r;
	}
	vec3 field = world_sample * peraviz_fake_smoke_shape.z;
	vec3 primary = field - smoke_primary_phase;
	float value = use_gradients ? textureGrad(peraviz_fake_smoke_noise, primary, dx, dy).r
		: texture(peraviz_fake_smoke_noise, primary).r;
	if (peraviz_fake_smoke_field_mode == 2) {
		vec3 detail = field * 2.0 - smoke_detail_phase + vec3(0.37, 0.11, 0.67);
		if (peraviz_fake_smoke_warp.x > 0.0) {
			detail += (value - 0.5134344) * smoke_warp_direction;
		}
		float secondary = use_gradients ? textureGrad(peraviz_fake_smoke_noise, detail, dx * 2.0, dy * 2.0).r
			: texture(peraviz_fake_smoke_noise, detail).r;
		value = mix(value, secondary, 0.35);
	}
	return value;
}

float atmosphere_column(vec3 shell_world, vec3 world_sample, vec3 world_forward, vec3 optical_forward, vec2 interval) {
	vec3 field = world_sample * peraviz_fake_smoke_shape.z;
	vec3 dx = dFdx(field);
	vec3 dy = dFdy(field);
	float length_m = interval.y - interval.x;
	if (length_m <= 1e-5 || length_m > 1e7) {
		return atmosphere_field(world_sample, dx, dy, true);
	}
	float nearest = -dot(optical_position.xz, optical_forward.xz) / max(dot(optical_forward.xz, optical_forward.xz), 1e-7);
	float anchor = clamp(nearest, interval.x, interval.y);
	float weight = smoothstep(0.10, 0.40, length_m * peraviz_fake_smoke_shape.z);
	if (weight <= 0.0) {
		return atmosphere_field(shell_world + world_forward * anchor, dx, dy, true);
	}
	float midpoint = (interval.x + interval.y) * 0.5;
	float center = mix(anchor, midpoint, weight);
	bool high = peraviz_fake_smoke_sampling_quality == 2;
	float offset = weight * length_m * (high ? 0.3872983346 : 0.2886751346);
	float left = atmosphere_field(shell_world + world_forward * (center - offset), dx, dy, true);
	float right = atmosphere_field(shell_world + world_forward * (center + offset), dx, dy, true);
	if (high) {
		float middle = atmosphere_field(shell_world + world_forward * center, dx, dy, true);
		return (5.0 * (left + right) + 8.0 * middle) / 18.0;
	}
	return 0.5 * (left + right);
}

#include "res://scripts/shaders/wheel_filters.gdshaderinc"

#include "res://scripts/shaders/optical_masks.gdshaderinc"

// Keep the radius as a homogeneous coordinate. Each filter edge is then
// a plane, so two wheels divide the visible chord into at most three spans.
vec3 filter_coordinate(vec3 pos, float spread) {
	vec2 p = vec2(pos.x, -pos.z);
	return vec3(dot(wheel_basis.xy,p), dot(wheel_basis.zw,p), topology_near_radius + spread*pos.y);
}

float filter_cut(vec3 start, vec3 delta, vec4 a, vec4 b) {
	if (a.w <= 0.0) { return 1.0; }
	vec3 plane = vec3(cos(b.w),sin(b.w),2.0*a.w-1.0);
	float rate = dot(plane,delta);
	return abs(rate) < 1e-7 ? 1.0 : clamp(-dot(plane,start)/rate,0.0,1.0);
}

vec3 filter_span(vec3 start, vec3 delta, float lo, float hi) {
	if (hi <= lo) { return vec3(0.0); }
	vec3 middle = start + delta * ((lo+hi)*0.5);
	return wheel_gain(middle.xy / max(middle.z,0.0001)) * (hi-lo);
}

void fragment() {
	bool split = wheel_a0.w > 0.0 || wheel_a1.w > 0.0;
	if (iris_opening <= 0.0) { discard; }
	bool clipped = iris_opening < 1.0;
	// One analytic closest-axis sample estimates the smooth column envelope of
	// the shell. Sampling density only at shell vertices would give r=1 everywhere.
	// This sample remains the authority for shaft optics and longitudinal decay.
	vec3 ray = optical_position - optical_camera;
	float spread = (topology_far_radius - topology_near_radius) / cone_height;
	float camera_radius = topology_near_radius + spread * optical_camera.y;
	// Godot's clockwise front faces are the inward-facing exit walls. Outside
	// cameras use entry walls so the cap-free terminal opening cannot occlude
	// the shaft; inside cameras use exit walls. Never accumulate both orientations.
	if (FRONT_FACING != (inside_volume > 0.5)) { discard; }
	float topology_gain = 1.0;
	if (has_gobo_energy) {
		vec2 direction = ray.xz * camera_radius - optical_camera.xz * spread * ray.y;
		vec2 normal = vec2(-direction.y, direction.x) / max(length(direction), 0.000001);
		float angle = atan(normal.y, normal.x);
		if (angle < 0.0) { normal = -normal; angle += 3.14159265; }
		float fragment_radius = topology_near_radius + spread * optical_position.y;
		float offset = dot(normal, optical_position.xz / max(fragment_radius, 0.0001));
		topology_gain = texture(gobo_coverage, vec2(offset / 3.0 + 0.5, angle / 3.14159265)).r;
	}
	vec3 sample_origin = optical_camera;
	vec3 sample_ray = ray;
	vec3 scene_view = vec3(0.0);
	bool has_scene_depth = false;
	float intersection_feather = 1.0;
	#ifdef PERAVIZ_WASH_DEPTH
	if (mask_pair || split || clipped || wash_intersection_width > 0.0) {
		float depth = textureLod(scene_depth, SCREEN_UV, 0.0).r;
		// Forward+ Vulkan Reverse-Z: zero is background, NDC Z is [0,1].
		if (depth > 0.0) {
			vec4 scene_h = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
			scene_view = scene_h.xyz / scene_h.w;
			has_scene_depth = true;
		}
		// In orthographic views the ray starts at this pixel on the camera plane.
		if (PROJECTION_MATRIX[3].w > 0.5) {
			sample_ray = optical_ortho_forward * -VERTEX.z;
			sample_origin = optical_position - sample_ray;
		}
	}
	#endif // PERAVIZ_WASH_DEPTH
	float transverse_sq = dot(sample_ray.xz, sample_ray.xz);
	float t = max(-dot(sample_origin.xz, sample_ray.xz) / max(transverse_sq, 0.000001), 0.0);
	if (abs(sample_ray.y) > 0.0001) {
		float t0 = -sample_origin.y / sample_ray.y;
		float t1 = (cone_height - sample_origin.y) / sample_ray.y;
		t = max(clamp(t, min(t0, t1), max(t0, t1)), 0.0);
	}
	#ifdef PERAVIZ_WASH_DEPTH
	// t=1 at the shell. Both projected points share a pixel, so their view Z
	// ratio bounds the closest-axis sample to the visible side of the receiver.
	if (has_scene_depth) {
		t = min(t, scene_view.z / min(VERTEX.z, -0.000001));
	}
	#endif // PERAVIZ_WASH_DEPTH
	vec3 sample_pos = sample_origin + sample_ray * t;
	vec3 direction = vec3(0.0);
	vec2 interval = vec2(0.0);
	float chord_fraction = 1.0;
	if (mask_pair || split || clipped) {
		// Integrate transmission along the visible ray through the finite
		// envelope. A closest-axis sample alone misses side-view openings.
		vec3 view_dir = -normalize(VERTEX);
		direction = ray / max(length(VERTEX), 1e-6);
		if (PROJECTION_MATRIX[3].w > 0.5) {
			view_dir = vec3(0.0,0.0,1.0);
			direction = optical_ortho_forward;
		}
		float near_plane = (PROJECTION_MATRIX[3].w - PROJECTION_MATRIX[3].z)
			/ (PROJECTION_MATRIX[2].z - PROJECTION_MATRIX[2].w);
		float begin = (VERTEX.z - near_plane) / max(view_dir.z,1e-6);
		float end = has_scene_depth ? dot(VERTEX - scene_view,view_dir) : 1e8;
		interval = atmosphere_interval(optical_position,direction,vec2(begin,end),
			vec2(topology_near_radius,topology_far_radius),cone_height,profile_parameters.zw);
		if (interval.y <= interval.x) { discard; }
		// Intersect the ray with a concentric diaphragm. Keep all artwork and
		// radial coordinates in the original unscaled optical frame.
		if (clipped) {
			float full_length = interval.y - interval.x;
			interval = atmosphere_interval(optical_position,direction,interval,
				iris_opening * vec2(topology_near_radius,topology_far_radius),cone_height,vec2(0.0));
			if (interval.y <= interval.x) { discard; }
			chord_fraction = (interval.y - interval.x) / full_length;
		}
		// A terminal cap has zero tail weight. Shade the interior instead.
		sample_pos = optical_position + direction * (interval.x + interval.y) * 0.5;
	}
	float axial = clamp(sample_pos.y, 0.0, cone_height);
	float section_radius = mix(topology_near_radius, topology_far_radius, axial / cone_height);
	if (!use_normalized_gobo_topology) {
		section_radius = mix(topology_near_radius, gobo_projection_radius, axial / cone_height);
	}
	vec2 point = sample_pos.xz / max(section_radius, 0.0001);
	float radius = length(point);
	if (profile_parameters.z > 0.0) {
		point /= profile_parameters.zw;
		radius = max(abs(point.x), abs(point.y));
	}
	float angular_metric = radius;
	float feather_start = profile_feather_start;
	if (shaft_aperture_width_squared > 0.0 && !has_gobo_energy && use_normalized_gobo_topology) {
		// Add a bounded spatial width in quadrature with the existing angular
		// width. Its relative influence decays as the square of R0 / support.
		// The chord and rim still use the unwarped geometric cross-section.
		float aperture_fraction = clamp(topology_near_radius / max(section_radius, 0.0001), 0.0, 1.0);
		float spatial_weight = aperture_fraction * aperture_fraction;
		angular_metric *= inversesqrt(1.0 + shaft_aperture_width_squared * spatial_weight);
		feather_start = mix(profile_feather_start, max(profile_feather_start, 0.82), spatial_weight);
	}
	float radial = exp2(-1.44269504 * profile_parameters.y * pow(clamp(angular_metric, 0.0, 1.0), profile_parameters.x));
	radial *= 1.0 - smoothstep(feather_start, 1.0, radius);
	float d = axial;
	float strength = max(longitudinal_falloff, 0.0);
	float decay = exp2(-0.07934823 * strength * d) / (1.0 + 0.015 * strength * d * d);
	float tail = (1.0 - smoothstep(0.72, 0.98, d / cone_height)) * (mask_pair ? 1.0 : 1.0 - smoothstep(0.72, 0.98, optical_position.y / cone_height));
	if (!has_gobo_energy) { topology_gain = sqrt(max(1.0 - radius * radius, 0.0)); }
	float medium_density = peraviz_appearance_shaft_density >= 0.0 ? peraviz_appearance_shaft_density : haze_density;
	float density = chord_fraction * radial * decay * tail * max(medium_density, 0.0) * intensity_response * 0.8 * gobo_transmission * topology_gain;
	#ifdef PERAVIZ_WASH_DEPTH
	if (has_scene_depth && !mask_pair && wash_intersection_width > 0.0) {
		vec4 shell_h = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, FRAGCOORD.z, 1.0);
		vec3 shell_view = shell_h.xyz / shell_h.w;
		// Samples share a pixel. The view-space distance is valid for both
		// perspective and orthographic cameras, with Reverse-Z resolved above.
		vec3 delta = scene_view - shell_view;
		float feather = delta.z > 0.0 ? 0.0 : smoothstep(0.0, wash_intersection_width, length(delta));
		// A shallow band behind the optical plane can be the emitting
		// fixture itself. Release its feather near the aperture while
		// opaque depth testing continues to occlude the complete shaft.
		float protected_length = clamp(topology_near_radius * 2.0, 0.015, 0.20);
		if (delta.z <= 0.0 && d < protected_length) {
			float scene_axial = optical_position.y + dot(delta, view_to_axial);
			float band = clamp(topology_near_radius * 0.5, 0.004, 0.025);
			float at_origin = smoothstep(-band, -band * 0.35, scene_axial)
				* (1.0 - smoothstep(0.0, 0.0005, scene_axial));
			float release = at_origin * (1.0 - smoothstep(protected_length * 0.35, protected_length, d));
			feather = mix(feather, 1.0, release);
		}
		intersection_feather = feather;
	}
	#endif // PERAVIZ_WASH_DEPTH
	#ifdef PERAVIZ_LOCAL_ATMOSPHERE
	if (density <= 0.0) { discard; }
	bool local_ortho = PROJECTION_MATRIX[3].w > 0.5;
	vec3 local_view_forward = local_ortho ? vec3(0.0, 0.0, -1.0) : normalize(VERTEX);
	vec3 local_optical_forward = local_ortho ? optical_ortho_forward : ray / max(length(VERTEX), 1e-6);
	float local_near = (PROJECTION_MATRIX[3].w - PROJECTION_MATRIX[3].z)
		/ (PROJECTION_MATRIX[2].z - PROJECTION_MATRIX[2].w);
	float start_view = (local_near - VERTEX.z) / min(local_view_forward.z, -1e-6);
	float end_view = has_scene_depth ? dot(scene_view - VERTEX, local_view_forward) : 1e8;
	float along = local_ortho ? -dot(optical_position.xz, local_optical_forward.xz) / max(dot(local_optical_forward.xz, local_optical_forward.xz), 1e-6)
		: length(VERTEX) * (t - 1.0);
	if (local_ortho && abs(local_optical_forward.y) > 0.0001) {
		vec2 ends = (vec2(0.0, cone_height) - optical_position.y) / local_optical_forward.y;
		along = clamp(along, min(ends.x, ends.y), max(ends.x, ends.y));
	}
	vec3 local_sample_view = VERTEX + local_view_forward * max(along, start_view);
	vec2 local_chord = vec2(0.0);
	if (!has_gobo_energy) {
		local_chord = atmosphere_interval(optical_position, local_optical_forward, vec2(start_view, end_view),
			vec2(topology_near_radius, topology_far_radius), cone_height, profile_parameters.zw);
	}
	bool point_only = has_gobo_energy || local_chord.y <= local_chord.x + 1e-5;
	vec3 first_view = point_only ? local_sample_view : VERTEX + local_view_forward * local_chord.x;
	vec3 last_view = point_only ? local_sample_view : VERTEX + local_view_forward * local_chord.y;
	vec3 first = (INV_VIEW_MATRIX * vec4(first_view, 1.0)).xyz;
	vec3 last = (INV_VIEW_MATRIX * vec4(last_view, 1.0)).xyz;
	vec2 medium = local_shaft_medium(first, last, point_only, peraviz_fake_smoke_noise, peraviz_fake_smoke_hold ? 0.0 : TIME);
	float local_density = peraviz_local_atmosphere.x + medium.x;
	if (local_density <= 0.0) { discard; }
	if (peraviz_local_atmosphere.x <= 0.0 && !point_only) {
		local_sample_view = mix(first_view, last_view, medium.y);
	}
	float local_energy = density * medium.x;
	density *= peraviz_local_atmosphere.x;
	if (!peraviz_fake_smoke_enabled) { density += local_energy; }
	#endif
	if (peraviz_fake_smoke_enabled) {
		float modulation = 1.0;
		bool integrate_density = peraviz_fake_smoke_sampling_quality > 0 && !has_gobo_energy && peraviz_fake_smoke_shape.y > 0.0;
		bool scatter = peraviz_fake_smoke_scattering_g > 0.0;
		bool orthographic = PROJECTION_MATRIX[3].w > 0.5;
		vec3 outgoing_view = vec3(0.0, 0.0, 1.0);
		if ((integrate_density || scatter) && !orthographic) {
			outgoing_view = -normalize(VERTEX);
		}
		if (density > 0.0 && peraviz_fake_smoke_shape.y > 0.0) {
			vec3 shell_world = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
			vec3 world_sample = mix(CAMERA_POSITION_WORLD, shell_world, t);
			#ifdef PERAVIZ_LOCAL_ATMOSPHERE
			world_sample = (INV_VIEW_MATRIX * vec4(local_sample_view, 1.0)).xyz;
			#endif
			float atmosphere;
			if (integrate_density) {
				vec3 world_forward = mat3(INV_VIEW_MATRIX) * (-outgoing_view);
				vec3 optical_forward = orthographic ? optical_ortho_forward : ray / max(length(VERTEX), 1e-6);
				// Reverse-Z near depth is +1. Solve clip_z = clip_w for view Z.
				float near_z = (PROJECTION_MATRIX[3].w - PROJECTION_MATRIX[3].z)
					/ (PROJECTION_MATRIX[2].z - PROJECTION_MATRIX[2].w);
				float begin = (VERTEX.z - near_z) / max(outgoing_view.z, 1e-6);
				float visible_end = has_scene_depth ? dot(VERTEX - scene_view, outgoing_view) : 1e8;
				vec2 smoke_interval = atmosphere_interval(optical_position, optical_forward, vec2(begin, visible_end),
					vec2(topology_near_radius, topology_far_radius), cone_height, profile_parameters.zw);
				atmosphere = atmosphere_column(shell_world, world_sample, world_forward, optical_forward, smoke_interval);
			} else {
				atmosphere = atmosphere_field(world_sample, vec3(0.0), vec3(0.0), false);
			}
			modulation = mix(1.0, 0.25 + 1.5 * atmosphere, peraviz_fake_smoke_shape.y);
		}
		density *= peraviz_fake_smoke_shape.x * modulation;
		#ifdef PERAVIZ_LOCAL_ATMOSPHERE
		density += local_energy;
		#endif
		if (scatter) {
			// A homothetic ray through the finite aperture follows the local
			// optical axis plus the representative point's radial fan slope.
			vec2 slope = sample_pos.xz * (spread / max(section_radius, 0.0001));
			float model_y = use_normalized_gobo_topology ? -1.0 / cone_height : -1.0;
			vec3 incident = normalize(mat3(VIEW_MATRIX) * mat3(MODEL_MATRIX) * vec3(slope.x, model_y, slope.y));
			density *= atmosphere_phase_gain(dot(incident, outgoing_view), peraviz_fake_smoke_scattering_g);
		}
	}
	#ifdef PERAVIZ_WASH_DEPTH
	density *= intersection_feather;
	#endif // PERAVIZ_WASH_DEPTH
	// The default is additive: premultiply by the original source weight and
	// use zero coverage so the destination passes through unchanged.
	vec3 beam_rgb = (use_control_group_state ? control_group_dynamic_state : beam_dynamic_state).rgb;
	if (mask_pair) {
		vec3 integral = vec3(0.0);
		for (int k=0; k<12; ++k) {
			vec3 pos = optical_position + direction * mix(interval.x,interval.y,(float(k)+0.5)/12.0);
			// Rectangular profiles clip the aperture without stretching artwork relative to the receiver.
			vec2 artwork = pos.xz / max(topology_near_radius + spread*pos.y,0.0001);
			integral += optical_pair(artwork) * wheel_transmission(vec2(artwork.x,-artwork.y));
		}
		beam_rgb *= integral / 12.0;
	} else if (split) {
		vec3 start = filter_coordinate(optical_position + direction*interval.x,spread);
		vec3 delta = filter_coordinate(optical_position + direction*interval.y,spread) - start;
		float first = filter_cut(start,delta,wheel_a0,wheel_b0);
		float second = filter_cut(start,delta,wheel_a1,wheel_b1);
		float lo = min(first,second);
		float hi = max(first,second);
		beam_rgb *= filter_span(start,delta,0.0,lo) + filter_span(start,delta,lo,hi)
			+ filter_span(start,delta,hi,1.0);
	}
	float coverage = 0.0;
	if (peraviz_presentation_beams.x > 1.0) {
		float peak = max(max(beam_rgb.r, beam_rgb.g), beam_rgb.b);
		float neutral = min(min(beam_rgb.r, beam_rgb.g), beam_rgb.b);
		float chroma = smoothstep(0.025, 0.38, (peak - neutral) / max(peak, 0.0001));
		float luma = dot(beam_rgb, vec3(0.2126, 0.7152, 0.0722));
		beam_rgb = max(mix(vec3(luma), beam_rgb, 1.0 + 0.45 * chroma), vec3(0.0));
		float remaining_neutral = min(min(beam_rgb.r, beam_rgb.g), beam_rgb.b);
		beam_rgb -= vec3(remaining_neutral * chroma * peraviz_presentation_beams.y);
		density *= peraviz_presentation_beams.x;
		// Chromatic shafts absorb some of a bright background through the haze.
		// White and nearly neutral cues keep their additive appearance.
		coverage = min(density * 0.60, 0.34) * chroma;
	}
	float response = sqrt(max(density, 0.0));
	#ifdef PERAVIZ_EXPLICIT_EXTINCTION
	#ifdef PERAVIZ_LOCAL_ATMOSPHERE
	beam_rgb *= atmospheric_transmission(local_sample_view) * local_transmission(local_sample_view, INV_VIEW_MATRIX, local_ortho);
	#else
	vec3 extinction_sample = VERTEX * t;
	if (PROJECTION_MATRIX[3].w > 0.5) {
		// Choose the closest point on the parallel pixel ray. Bound it to
		// the shaft's finite axial range and keep it in front of the camera.
		vec3 forward = optical_ortho_forward;
		float along = -dot(optical_position.xz, forward.xz) / max(dot(forward.xz, forward.xz), 1e-6);
		if (abs(forward.y) > 0.0001) {
			vec2 ends = (vec2(0.0, cone_height) - optical_position.y) / forward.y;
			along = clamp(along, min(ends.x, ends.y), max(ends.x, ends.y));
		}
		extinction_sample = vec3(VERTEX.xy, min(VERTEX.z - along, 0.0));
	}
	beam_rgb *= atmospheric_transmission(extinction_sample);
	#endif
	#endif
	ALBEDO = beam_rgb * response;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	ALPHA = min(response, 1.0);
	#else
	PREMUL_ALPHA_FACTOR = min(response, 1.0);
	ALPHA = coverage;
	#endif
}
