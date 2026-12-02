extends RefCounted
class_name BeamPresentationDiagnostics

var _ids: Dictionary = {"vector": {}, "proxy": {}, "fog_allocated": {}, "fog_visible": {}, "mask": {}, "projector": {}, "shadow": {}, "gobo_visible": {}, "open_visible": {}}
var _fog_totals_by_light: Dictionary = {}
var _fog_creations: int = 0
var _fog_parameter_writes: int = 0

func update(loader: Node, light: SpotLight3D) -> Dictionary:
	var light_id: int = light.get_instance_id()
	var beam: MeshInstance3D = light.get_meta("peraviz_volumetric_beam") as MeshInstance3D if light.has_meta("peraviz_volumetric_beam") else null
	var beam_visible: bool = beam != null and is_instance_valid(beam) and beam.visible
	var physical_visible: bool = bool(light.get_meta("peraviz_physical_output_visible")) if light.has_meta("peraviz_physical_output_visible") else false
	var proxy: MeshInstance3D = light.get_meta("peraviz_shader_beam_proxy") as MeshInstance3D if light.has_meta("peraviz_shader_beam_proxy") else null
	var flags: Dictionary = {
		"vector": beam_visible,
		"proxy": proxy != null and is_instance_valid(proxy) and proxy.visible,
		"fog_allocated": light.get_node_or_null("PeravizFogVolumeGoboBeam") != null,
		"fog_visible": light.get_node_or_null("PeravizFogVolumeGoboBeam") is FogVolume and (light.get_node_or_null("PeravizFogVolumeGoboBeam") as FogVolume).visible,
		"mask": light.has_meta("peraviz_gobo_plane"),
		"projector": light.light_projector != null,
		"shadow": light.shadow_enabled,
		"gobo_visible": light.has_meta("peraviz_gobo_texture") and physical_visible,
		"open_visible": not light.has_meta("peraviz_gobo_texture") and physical_visible,
	}
	for key in flags.keys():
		var category: Dictionary = _ids[key]
		if bool(flags[key]):
			category[light_id] = true
		else:
			category.erase(light_id)
	var fog_totals := Vector2i(int(light.get_meta("peraviz_fog_volume_creations", 0)), int(light.get_meta("peraviz_fog_parameter_writes", 0)))
	var previous_fog_totals: Vector2i = _fog_totals_by_light.get(light_id, Vector2i.ZERO)
	_fog_creations += max(fog_totals.x - previous_fog_totals.x, 0)
	_fog_parameter_writes += max(fog_totals.y - previous_fog_totals.y, 0)
	_fog_totals_by_light[light_id] = fog_totals
	var settings: Variant = loader.get("_visual_settings") if loader != null else null
	return {
		"beam_presentation": int((settings as Dictionary).get("beam_presentation", 1)) if settings is Dictionary else 1,
		"active_vector_prisms": (_ids["vector"] as Dictionary).size(),
		"active_shader_proxies": (_ids["proxy"] as Dictionary).size(),
		"allocated_fog_volumes": (_ids["fog_allocated"] as Dictionary).size(),
		"active_fog_volumes": (_ids["fog_visible"] as Dictionary).size(),
		"fog_volume_creations": _fog_creations,
		"fog_parameter_writes": _fog_parameter_writes,
		"active_shadow_masks": (_ids["mask"] as Dictionary).size(),
		"active_light_projectors": (_ids["projector"] as Dictionary).size(),
		"shadow_enabled_spotlights": (_ids["shadow"] as Dictionary).size(),
		"gobo_visible_beams": (_ids["gobo_visible"] as Dictionary).size(),
		"open_visible_beams": (_ids["open_visible"] as Dictionary).size(),
	}

# This selector is independent of beam_debug_optics so native admission remains active.
static func aperture_filter() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--peraviz-aperture-overlay="):
			return arg.trim_prefix("--peraviz-aperture-overlay=").to_lower()
	return ""

static func aperture_overlay(light: SpotLight3D, geometry_key: String, aperture: Dictionary, params: Dictionary) -> void:
	if light.has_node("PeravizApertureOverlay"): return
	var origin := Transform3D.IDENTITY
	if light.has_meta("peraviz_optical_projection_state"):
		var projection: RefCounted = light.get_meta("peraviz_optical_projection_state")
		origin = light.transform.affine_inverse() * projection.base_transform
	var mesh := ImmediateMesh.new()
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true
	mesh.surface_begin(Mesh.PRIMITIVE_LINES, material)
	if aperture.get("official_beam_radius_valid", false):
		_ring(mesh, origin, Vector3.ZERO, aperture.official_beam_radius_m, Color.DODGER_BLUE)
	if float(aperture.get("measurement_confidence", 0.0)) >= BeamGeometryCalculator.RELIABLE_MEASUREMENT:
		var center: Vector2 = aperture.measurement_center_xz
		_ring(mesh, origin, Vector3(center.x, -center.y, aperture.measurement_output_y), aperture.measured_model_aperture_radius_m, Color.GOLD)
	var aggregate := bool(light.get_meta("peraviz_aggregate_shaft", false))
	var radius: float = aperture.render_near_radius_m
	_ring(mesh, Transform3D.IDENTITY, Vector3.ZERO, radius, Color.MEDIUM_PURPLE if aggregate else Color.SPRING_GREEN)
	mesh.surface_set_color(Color.WHITE)
	mesh.surface_add_vertex(Vector3.ZERO)
	mesh.surface_add_vertex(Vector3.FORWARD * minf(radius * 1.5, 0.5))
	mesh.surface_end()
	var rings := MeshInstance3D.new()
	rings.name = "PeravizApertureOverlay"
	rings.mesh = mesh
	rings.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.add_child(rings)
	var beam: MeshInstance3D = light.get_meta("peraviz_volumetric_beam") if light.has_meta("peraviz_volumetric_beam") else null
	var width := 0.0
	if beam != null and beam.material_override is ShaderMaterial:
		width = float(beam.material_override.get_shader_parameter("wash_intersection_width"))
	print("[PeravizAperture] ", geometry_key, " ", aperture, " BeamType=", params.get("beam_type", "Wash"),
		" BeamAngle=", params.get("beam_angle"), " FieldAngle=", params.get("field_angle"),
		" origin_light_local=", origin.origin, " shaft_near_m=", radius,
		" offset_m=", params.get("lens_offset_m", 0.0), " intersection_configured_m=", params.get("wash_intersection_width_m", 0.0), " intersection_applied_m=", width)

static func _ring(mesh: ImmediateMesh, basis_transform: Transform3D, center: Vector3, radius: float, color: Color) -> void:
	if radius <= 0.0 or radius > BeamGeometryCalculator.RESOURCE_GUARD_RADIUS_M: return
	for segment in range(48):
		for step in range(2):
			var angle := TAU * float(segment + step) / 48.0
			mesh.surface_set_color(color)
			mesh.surface_add_vertex(basis_transform * (center + Vector3(cos(angle), sin(angle), 0.0) * radius))
