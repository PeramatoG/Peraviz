shader_type spatial;
render_mode unshaded, blend_mix, cull_front, depth_test_disabled, depth_draw_never, fog_disabled;
#include "res://scripts/shaders/local_atmosphere.gdshaderinc"

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform int region_slot;
uniform vec3 ambient_radiance;

void fragment() {
	// Back faces supply a finite exit even inside the box or against the sky.
	float depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	vec4 receiver = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	float distance_z = min(-VERTEX.z, peraviz_local_atmosphere.y);
	if (depth > 0.0) { distance_z = min(distance_z, -receiver.z / receiver.w); }
	bool ortho = PROJECTION_MATRIX[3].w > 0.5;
	vec3 start_view = ortho ? vec3(VERTEX.xy, 0.0) : vec3(0.0);
	vec3 segment = (VERTEX - start_view) * (distance_z / max(-VERTEX.z, 1e-6));
	mat4 region = local_region(region_slot);
	vec3 origin = local_region_point(region, (INV_VIEW_MATRIX * vec4(start_view, 1.0)).xyz);
	vec3 world_delta = mat3(INV_VIEW_MATRIX) * segment;
	vec3 delta = world_delta * mat3(region);
	float tau = region_depth(region_slot, region, local_region_optics(region_slot), origin, delta, length(segment));
	if (tau <= 0.0) { discard; }
	// Soft ambient fill on dense billows. No emission survives blackout.
	ALBEDO = ambient_radiance * (1.0 + 0.85 * smoothstep(0.0, 1.7, tau));
	ALPHA = 1.0 - exp(-tau);
}
