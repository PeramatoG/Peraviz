// The supplied ray is parameterized in world metres from the raster shell.
// Its optical Y axis points along emission and its radial coordinates use
// the same metric as the existing shaft support.

bool atmosphere_clip_plane(inout vec2 interval, float offset, float rate) {
	if (abs(rate) <= 1e-7) {
		return offset <= 1e-6;
	}
	float hit = -offset / rate;
	if (rate < 0.0) {
		interval.x = max(interval.x, hit);
	} else {
		interval.y = min(interval.y, hit);
	}
	return interval.y > interval.x;
}

vec2 atmosphere_interval(vec3 shell, vec3 forward, vec2 visible, vec2 apertures, float height, vec2 rectangle) {
	vec2 interval = visible;
	if (interval.y <= interval.x || height <= 1e-6 || dot(forward, forward) <= 1e-14) {
		return vec2(0.0);
	}
	if (!atmosphere_clip_plane(interval, -shell.y, -forward.y) ||
		!atmosphere_clip_plane(interval, shell.y - height, forward.y)) {
		return vec2(0.0);
	}
	float spread = (apertures.y - apertures.x) / height;
	float radius = apertures.x + spread * shell.y;
	float rate = spread * forward.y;
	if (rectangle.x > 0.0) {
		vec2 extent = radius * rectangle;
		vec2 expansion = rate * rectangle;
		if (atmosphere_clip_plane(interval, shell.x - extent.x, forward.x - expansion.x) &&
			atmosphere_clip_plane(interval, -shell.x - extent.x, -forward.x - expansion.x) &&
			atmosphere_clip_plane(interval, shell.z - extent.y, forward.z - expansion.y) &&
			atmosphere_clip_plane(interval, -shell.z - extent.y, -forward.z - expansion.y)) {
			return interval;
		}
		return vec2(0.0);
	}

	// Solve a*u²+2*b*u+c <= 0. The stable root pair avoids subtracting
	// nearly equal terms for shallow rays or very narrow frusta.
	float a = dot(forward.xz, forward.xz) - rate * rate;
	float b = dot(shell.xz, forward.xz) - radius * rate;
	float c = dot(shell.xz, shell.xz) - radius * radius;
	if (abs(a) <= 1e-7) {
		return atmosphere_clip_plane(interval, c, 2.0 * b) ? interval : vec2(0.0);
	}
	float discriminant = b * b - a * c;
	if (discriminant <= 0.0) {
		return a < 0.0 ? interval : vec2(0.0);
	}
	float q = -b - (b < 0.0 ? -1.0 : 1.0) * sqrt(discriminant);
	float r0 = q / a;
	float r1 = abs(q) > 1e-12 ? c / q : 0.0;
	vec2 roots = vec2(min(r0, r1), max(r0, r1));
	if (a > 0.0) {
		return vec2(max(interval.x, roots.x), min(interval.y, roots.y));
	}
	// The axial planes retain only the positive-radius cone. Of the two
	// exterior polynomial intervals, at most one has positive length here.
	vec2 left = vec2(interval.x, min(interval.y, roots.x));
	vec2 right = vec2(max(interval.x, roots.y), interval.y);
	return left.y - left.x >= right.y - right.x ? left : right;
}

float atmosphere_phase_gain(float cosine, float anisotropy) {
	float base = max(1.0 + anisotropy * anisotropy - 2.0 * anisotropy * clamp(cosine, -1.0, 1.0), 0.16);
	float phase_delta = (1.0 - anisotropy * anisotropy) * inversesqrt(base) / base - 1.0;
	// Compress the isotropic-relative HG response to keep side views legible.
	return 1.0 + 0.65 * phase_delta / (1.0 + abs(phase_delta));
}
