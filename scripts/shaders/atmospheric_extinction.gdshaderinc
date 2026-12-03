// Forward+ exponential fog uses the radial view-space metric, including in
// orthographic projection. Explicit additive contributors share that metric.
global uniform float peraviz_extinction_coefficient;

float atmospheric_transmission(vec3 view_position) {
	return exp(-peraviz_extinction_coefficient * length(view_position));
}
