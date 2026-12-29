vec3 technical_highlight(vec3 rgb) {
	// Compress each fixture contribution by its peak so bright spots retain hue.
	float peak = max(max(rgb.r, rgb.g), rgb.b);
	return rgb / (1.0 + peak / 0.32);
}
