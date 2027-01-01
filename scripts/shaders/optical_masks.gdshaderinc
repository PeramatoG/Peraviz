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

uniform sampler2D next_a : source_color, filter_linear, repeat_disable;
uniform sampler2D next_b : source_color, filter_linear, repeat_disable;
uniform vec4 next_scale = vec4(1.0);
uniform vec4 centers_a = vec4(0.0);
uniform vec4 centers_b = vec4(0.0);
uniform vec4 carrier_a = vec4(0.0);
uniform vec4 carrier_b = vec4(0.0);

vec2 compose_rotation(vec2 a, vec2 b) {
	return vec2(a.x*b.x-a.y*b.y, a.x*b.y+a.y*b.x);
}

// Apertures are disjoint. Sample only the image covering this point.
vec3 stage_mask(sampler2D first, sampler2D second, vec2 p, vec2 pose, vec2 fit, vec2 other_fit, vec4 centers, vec4 carrier) {
	if (dot(carrier.xy,carrier.xy)<0.5) { return optical_mask(first,p,pose,fit); }
	vec2 q = p-centers.xy;
	if (dot(q,q)<=1.0) { return optical_mask(first,q,compose_rotation(pose,carrier.xy),fit); }
	q = p-centers.zw;
	if (dot(q,q)<=1.0) { return optical_mask(second,q,compose_rotation(pose,carrier.zw),other_fit); }
	return vec3(0.0);
}

vec3 optical_pair(vec2 p) {
	return stage_mask(mask_a,next_a,p,mask_pose.xy,mask_scale.xy,next_scale.xy,centers_a,carrier_a)
		* stage_mask(mask_b,next_b,p,mask_pose.zw,mask_scale.zw,next_scale.zw,centers_b,carrier_b);
}
