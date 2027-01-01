// The native layer ratios replace the aggregate transmission in linear space.
// The two coordinates use the projector frame, independently of camera roll.
uniform vec4 wheel_a0 = vec4(1.0,1.0,1.0,0.0);
uniform vec4 wheel_b0 = vec4(1.0,1.0,1.0,0.0);
uniform vec4 wheel_a1 = vec4(1.0,1.0,1.0,0.0);
uniform vec4 wheel_b1 = vec4(1.0,1.0,1.0,0.0);
uniform vec4 wheel_basis = vec4(1.0,0.0,0.0,1.0);

vec3 wheel_layer(vec2 p, vec4 a, vec4 b) {
	float angle = b.w;
	float distance_to_edge = dot(p, vec2(cos(angle),sin(angle))) + 2.0*a.w - 1.0;
	return mix(a.rgb,b.rgb,smoothstep(-0.02,0.02,distance_to_edge));
}

vec3 wheel_gain(vec2 p) {
	vec3 gain = vec3(1.0);
	if (wheel_a0.w > 0.0) { gain *= wheel_layer(p,wheel_a0,wheel_b0); }
	if (wheel_a1.w > 0.0) { gain *= wheel_layer(p,wheel_a1,wheel_b1); }
	return gain;
}

vec3 wheel_transmission(vec2 p) {
	if (wheel_a0.w <= 0.0 && wheel_a1.w <= 0.0) { return vec3(1.0); }
	p = vec2(dot(wheel_basis.xy,p),dot(wheel_basis.zw,p));
	return wheel_gain(p);
}
