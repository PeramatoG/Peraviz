shader_type sky;

#include "studio_environment.gdshaderinc"

void sky() {
	COLOR = studio_radiance(EYEDIR);
}
