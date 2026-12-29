uniform vec4 studio_cool : source_color;
uniform vec4 studio_upper : source_color;
uniform vec4 studio_horizon : source_color;
uniform vec4 studio_warm : source_color;
uniform vec2 studio_warm_direction = vec2(0.707107, -0.707107);
uniform float studio_energy = 0.65;

vec3 studio_radiance(vec3 direction) {
	vec2 horizontal = direction.xz / max(length(direction.xz), 0.0001);
	float heading = dot(horizontal, studio_warm_direction);
	vec3 cool_warm = mix(studio_cool.rgb, studio_warm.rgb, smoothstep(-1.0, 1.0, heading));
	vec3 horizon = mix(studio_horizon.rgb, cool_warm, 0.9);
	vec3 upper = mix(studio_upper.rgb, cool_warm, 0.35);
	vec3 gradient = mix(horizon, upper, smoothstep(0.0, 0.85, abs(direction.y)));
	return mix(gradient, studio_upper.rgb, smoothstep(0.85, 1.0, abs(direction.y))) * studio_energy;
}
