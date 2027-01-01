extends VolumetricBeamShapeProvider
class_name VolumetricGoboPrismShapeProvider

const OpticalProjectionScript = preload("res://scripts/runtime/optical_projection_state.gd")


const GOBO_TEXTURE_META_KEY: String = "peraviz_gobo_texture"

# An inward-facing closed shell gives the shader one entry or exit fragment
# even when looking straight down the axis or standing inside the beam.
static var _mask_envelope: CylinderMesh

static func mask_envelope() -> CylinderMesh:
	if _mask_envelope == null:
		_mask_envelope = CylinderMesh.new()
		_mask_envelope.top_radius = 1.0
		_mask_envelope.bottom_radius = 1.0
		_mask_envelope.height = 1.0
		_mask_envelope.rings = 0
		_mask_envelope.flip_faces = true
	return _mask_envelope

var _mesh_builder: GoboPrismMeshBuilder = GoboPrismMeshBuilder.new()

func shape_mode() -> String:
	return "gobo_prism"

func apply_shape(beam: MeshInstance3D, light: SpotLight3D, params: Dictionary) -> Dictionary:
	var projection = OpticalProjectionScript.resolve(light)
	var gobo_texture: Texture2D = light.get_meta(GOBO_TEXTURE_META_KEY) as Texture2D if light.has_meta(GOBO_TEXTURE_META_KEY) else null
	if not projection.configured:
		projection.set_roll(float(beam.get_meta("peraviz_gobo_indexed_rotation_deg", params.get("gobo_rotation_deg", 0.0))))
	projection.configure(params, gobo_texture)
	projection.apply_footprint(light)
	var lens_radius: float = projection.lens_radius
	var bottom_radius: float = projection.far_radius
	var beam_rotation_deg: float = projection.alignment_roll_deg
	var mirror_x: bool = projection.mirror_x
	var mirror_z: bool = projection.mirror_z
	if int(beam.get_meta("peraviz_projection_geometry_revision", -1)) != projection.geometry_revision:
		# Two independent masks require an unobstructed envelope.
		if projection.masks != null: gobo_texture = null
		var prism_mesh: Mesh
		if projection.masks != null:
			prism_mesh = mask_envelope()
		elif gobo_texture != null and gobo_texture.has_meta(&"peraviz_normalized_prism"):
			# Reuse the registry's exact mesh and coverage for this artwork.
			prism_mesh = gobo_texture.get_meta(&"peraviz_normalized_prism")
		elif projection.radial_profile.rectangular and gobo_texture == null:
			prism_mesh = _mesh_builder.build_normalized_rectangle_mesh(float(params.get("rectangle_ratio", 1.0)))
		else:
			prism_mesh = _mesh_builder.build_normalized_beam_mesh(gobo_texture)
		light.set_meta("peraviz_last_beam_gobo_consumed", gobo_texture != null)
		light.set_meta("peraviz_last_beam_renderer_mode", shape_mode())
		if prism_mesh != null:
			beam.mesh = prism_mesh
			var material: ShaderMaterial = beam.material_override as ShaderMaterial
			var coverage: Texture2D = prism_mesh.get_meta("peraviz_shaft_coverage") if prism_mesh.has_meta("peraviz_shaft_coverage") else null
			material.set_shader_parameter("gobo_coverage", coverage)
			material.set_shader_parameter("gobo_mask", gobo_texture)
			material.set_shader_parameter("has_gobo_energy", coverage != null)
			beam.set_instance_shader_parameter("gobo_transmission", float(coverage.get_meta("transmission", 1.0)) if coverage != null else 1.0)
		var near_radius: float = lens_radius
		var scaled_far: float = max(bottom_radius, 0.001)
		beam.set_instance_shader_parameter("use_normalized_gobo_topology", true)
		beam.set_instance_shader_parameter("topology_near_radius", near_radius)
		beam.set_instance_shader_parameter("topology_far_radius", scaled_far)
		beam.set_meta("peraviz_gobo_normalized_near_ratio", near_radius / scaled_far)
		# CPU culling must include the shader-expanded shoulder, including Rectangle.
		var aspect: Vector2 = projection.radial_profile.aspect
		var extent := Vector2(maxf(near_radius, scaled_far), maxf(near_radius, scaled_far)) * aspect
		beam.custom_aabb = AABB(Vector3(-extent.x, -0.5, -extent.y), Vector3(extent.x * 2.0, 1.0, extent.y * 2.0))
		beam.set_meta("peraviz_projection_geometry_revision", projection.geometry_revision)
	projection.apply_shaft(beam)
	return {
		"gobo_projection_radius": max(bottom_radius, 0.001),
		"beam_rotation_deg": beam_rotation_deg,
		"mirror_x": mirror_x,
		"mirror_z": mirror_z,
	}

func clear_cache() -> void:
	_mesh_builder.clear_cache()
