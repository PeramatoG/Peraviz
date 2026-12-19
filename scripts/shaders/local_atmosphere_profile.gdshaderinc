// The same bounded density profile is used by the froxel writer and analytic rays.
float local_atmosphere_weight(vec3 point, vec3 half_size, float feather, float ground_falloff, float upper_m) {
	vec3 wall = half_size - abs(point);
	if (min(wall.x, min(wall.y, wall.z)) < 0.0) { return 0.0; }
	float edge = ground_falloff > 0.0 ? min(wall.x, wall.z) : min(wall.x, min(wall.y, wall.z));
	float weight = feather > 0.0 ? smoothstep(0.0, feather, edge) : 1.0;
	if (ground_falloff > 0.0) {
		float above_base = point.y + half_size.y;
		weight *= pow(clamp(1.0 - above_base / (2.0 * half_size.y), 0.0, 1.0), ground_falloff);
		if (upper_m > 0.0) { weight *= smoothstep(0.0, min(upper_m, 2.0 * half_size.y), half_size.y - point.y); }
	}
	return weight;
}
