shader_type spatial;
render_mode specular_schlick_ggx;

uniform float ground_roughness = 0.42;
uniform float ground_specular = 0.45;

uniform vec4 floor_horizon : source_color = vec4(0.56, 0.59, 0.63, 1.0);
uniform vec4 ground_color : source_color = vec4(0.4, 0.4, 0.4, 1.0);
#include "studio_environment.gdshaderinc"
uniform bool horizon_enabled = true;
uniform float studio_stage_clearance = 20.0;
uniform float studio_stage_fade = 150.0;
uniform vec2 stage_min = vec2(-100.0);
uniform vec2 stage_max = vec2(100.0);
varying vec3 ground_world_position;

void vertex() {
	ground_world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 camera_ray = ground_world_position - CAMERA_POSITION_WORLD;
	if (PROJECTION_MATRIX[3][3] > 0.5) {
		camera_ray = -INV_VIEW_MATRIX[2].xyz;
	}
	vec2 outside_stage = max(max(stage_min - ground_world_position.xz,
		ground_world_position.xz - stage_max), vec2(0.0));
	// Protect the entire imported show and its margin, even when viewed from far away.
	float blend = horizon_enabled ? smoothstep(studio_stage_clearance, studio_stage_fade, length(outside_stage)) : 0.0;
	// The distant floor picks up the sky tint while keeping a distinct horizon.
	// No ALPHA, discard, vertex displacement, depth override or normal override.
	ALBEDO = ground_color.rgb * (1.0 - blend);
	ROUGHNESS = mix(ground_roughness, 1.0, blend);
	METALLIC = 0.10 * (1.0 - blend);
	SPECULAR = ground_specular * (1.0 - blend);
	EMISSION = mix(floor_horizon.rgb, studio_radiance(normalize(camera_ray)), 0.16) * blend;
}
