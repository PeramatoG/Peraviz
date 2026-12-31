// Artwork coordinates are right/down. Apply inverse rotation to the sample
// before multiplying linear transmission. Alpha zero denotes the holder.
uniform bool mask_pair = false;
uniform sampler2D mask_a : source_color, filter_linear, repeat_disable;
uniform sampler2D mask_b : source_color, filter_linear, repeat_disable;
uniform vec4 mask_scale = vec4(1.0);
uniform vec4 mask_pose = vec4(1.0,0.0,1.0,0.0);

vec3 optical_mask(sampler2D artwork, vec2 p, vec2 cs, vec2 fit) {
	vec2 uv = vec2(dot(p,cs),dot(p,vec2(-cs.y,cs.x))) * fit * 0.5 + 0.5;
	if (any(lessThan(uv,vec2(0.0))) || any(greaterThan(uv,vec2(1.0)))) { return vec3(0.0); }
	vec4 texel = textureLod(artwork,uv,0.0);
	return texel.rgb * texel.a;
}

vec3 optical_pair(vec2 p) {
	return optical_mask(mask_a,p,mask_pose.xy,mask_scale.xy) * optical_mask(mask_b,p,mask_pose.zw,mask_scale.zw);
}
