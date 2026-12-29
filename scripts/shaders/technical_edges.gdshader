shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled, depth_draw_never, depth_test_disabled;

uniform sampler2D scene_depth : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D scene_normals : hint_normal_roughness_texture, repeat_disable, filter_nearest;
uniform vec4 line_color : source_color = vec4(0.27, 0.27, 0.27, 0.65);

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 view_position(vec2 uv, float depth, mat4 inverse_projection) {
	// Forward+ uses reverse Z and a [0, 1] NDC depth range.
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
	return point.xyz / point.w;
}

float edge(vec2 uv, vec3 center, vec3 normal, mat4 inverse_projection) {
	float depth = texture(scene_depth, uv).r;
	if (depth <= 0.000001) {
		return 1.0;
	}
	vec3 offset = view_position(uv, depth, inverse_projection) - center;
	float distance = max(-center.z, 1.0);
	float separation = -offset.z / distance;
	vec3 neighbor = texture(scene_normals, uv).rgb * 2.0 - 1.0;
	// Draw depth silhouettes on their foreground side only. A nearer neighbor
	// can own its own edge instead of painting a duplicate line on the floor.
	float depth_edge = smoothstep(0.035, 0.085, separation)
		* smoothstep(0.014, 0.035, abs(dot(normal, offset)) / distance);
	float normal_edge = smoothstep(0.28, 0.52, 1.0 - dot(normal, neighbor));
	return max(depth_edge, normal_edge * (1.0 - smoothstep(0.025, 0.05, abs(separation))));
}

void fragment() {
	float depth = texture(scene_depth, SCREEN_UV).r;
	ALBEDO = line_color.rgb;
	ALPHA = 0.0;
	if (depth > 0.000001) {
		vec3 center = view_position(SCREEN_UV, depth, INV_PROJECTION_MATRIX);
		float distance = -center.z;
		if (distance < 220.0) {
			vec2 pixel = 1.0 / VIEWPORT_SIZE;
			vec3 normal = texture(scene_normals, SCREEN_UV).rgb * 2.0 - 1.0;
			float horizontal = max(edge(SCREEN_UV + vec2(pixel.x, 0.0), center, normal, INV_PROJECTION_MATRIX),
				edge(SCREEN_UV - vec2(pixel.x, 0.0), center, normal, INV_PROJECTION_MATRIX));
			float vertical = max(edge(SCREEN_UV + vec2(0.0, pixel.y), center, normal, INV_PROJECTION_MATRIX),
				edge(SCREEN_UV - vec2(0.0, pixel.y), center, normal, INV_PROJECTION_MATRIX));
			ALPHA = line_color.a * max(horizontal, vertical) * (1.0 - smoothstep(160.0, 220.0, distance));
		}
	}
}
