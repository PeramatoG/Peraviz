shader_type spatial;
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

// Keep the same projected surface and resolve coincident depth by a small
// reverse-Z bias. Moving along mesh normals can push inward or leave gaps.
void vertex() {
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	clip.z += clip.w * 0.000001;
	POSITION = clip;
}

void fragment() {
	float rim = 1.0 - clamp(abs(dot(normalize(NORMAL), normalize(VIEW))), 0.0, 1.0);
	rim *= rim;
	ALBEDO = mix(vec3(1.0, 0.32, 0.0), vec3(1.0, 0.86, 0.12), rim);
	ALPHA = 0.30 + 0.28 * rim;
}
