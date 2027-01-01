extends BeamRendererBase

class_name VolumetricBeamRenderer

const BoundBeamStateScript = preload("res://scripts/beam_renderers/bound_beam_state.gd")

const GoboRotationPresentationScript = preload("res://scripts/runtime/gobo_indexed_rotation_presentation.gd")
const BEAM_META_KEY: String = "peraviz_volumetric_beam"
const DEBUG_AXIS_KEY: String = "peraviz_beam_debug_axis"
const SHAPE_MODE_GOBO_PRISM: String = "gobo_prism"
const SHAPE_MODE_CONE: String = "cone"
const DYNAMIC_STATE_META_KEY: String = "peraviz_beam_dynamic_state"
const DYNAMIC_STATE_APPLIED_META_KEY: String = "peraviz_beam_dynamic_state_applied"
const INTENSITY_MAX_DESIRED_META_KEY: String = "peraviz_beam_intensity_max_desired"
const INTENSITY_MAX_META_KEY: String = "peraviz_beam_intensity_max"
const PRESENTATION_FOG_VOLUME: int = 0
const PRESENTATION_VECTOR_PRISM: int = 1
const PRESENTATION_NATIVE_SHADOW: int = 2
const PRESENTATION_SHADER_PROXY: int = 3
const FogVolumeControllerScript = preload("res://scripts/fog_volume_gobo_beam_controller.gd")
const ShaderBeamProxyControllerScript = preload("res://scripts/beam_renderers/shader_beam_proxy_controller.gd")

const OpticalProjection = preload("res://scripts/runtime/optical_projection_state.gd")
const FootprintCache = preload("res://scripts/beam_renderers/footprint_profile_cache.gd")
const SurfacePolicy = preload("res://scripts/runtime/surface_light_policy.gd")
var _diagnostic_open_surface_lights: bool = SurfacePolicy.open_lights_from_arguments(OS.get_cmdline_user_args())
var _footprint_cache: RefCounted = FootprintCache.new()

var _beam_material_template: ShaderMaterial
var _camera: Camera3D
var _settings: Dictionary = {}
var _beam_settings_hash: int = 0
var _shape_providers: Dictionary = {}
var _active_shape_provider: VolumetricBeamShapeProvider
const DEFERRED_SHAFT: StringName = &"peraviz_deferred_aggregate_shaft"
var _resource_revision: int = 0
var _member_created: int = 0
var _lazy_created: int = 0
var _rehydrated: int = 0
var _member_retired: int = 0
var _aggregate_created: int = 0
var _aggregate_retired: int = 0
var _last_parameter_write_count: int = 0
var _presentation_mode: int = PRESENTATION_VECTOR_PRISM
var _fog_controller: FogVolumeGoboBeamController = FogVolumeControllerScript.new()
var _proxy_controller: ShaderBeamProxyController = ShaderBeamProxyControllerScript.new()

const BEAM_SHADER_PATH := "res://scripts/shaders/volumetric_beam.gdshader"
static var _soft_intersection_shader: Shader
static var _mask_depth_shader: Shader
static var _base_shader_code := ""
static var _explicit_extinction := false
static var _local_atmosphere := false

# Change the two shared shader programs only at the ownership boundary.
# Existing materials, parameters, meshes, and native target RIDs stay installed.
static func set_explicit_extinction(enabled: bool, local_atmosphere: bool = false) -> void:
	if _explicit_extinction == enabled and _local_atmosphere == local_atmosphere: return
	var beam_shader: Shader = load(BEAM_SHADER_PATH)
	if _base_shader_code.is_empty(): _base_shader_code = beam_shader.code
	_explicit_extinction = enabled
	_local_atmosphere = local_atmosphere
	var defines := "#define PERAVIZ_EXPLICIT_EXTINCTION\n" if enabled else ""
	if local_atmosphere: defines += "#define PERAVIZ_LOCAL_ATMOSPHERE\n"
	beam_shader.code = defines + _base_shader_code
	if _mask_depth_shader != null:
		_mask_depth_shader.code = _mask_shader_code(beam_shader.code)
	if _soft_intersection_shader != null:
		_soft_intersection_shader.code = _depth_shader_code(beam_shader.code)

static func _depth_shader_code(code: String) -> String:
	return code.replace("#ifdef PERAVIZ_WASH_DEPTH", "").replace("#endif // PERAVIZ_WASH_DEPTH", "")

# Eligible open Wash/Fresnel/PC shafts use the existing depth variant.
# Split filters also need the receiver depth, even with zero feather.
static func soft_intersection_shader() -> Shader:
	if _soft_intersection_shader == null:
		_soft_intersection_shader = Shader.new()
		var beam_shader: Shader = load(BEAM_SHADER_PATH)
		_soft_intersection_shader.code = _depth_shader_code(beam_shader.code)
	return _soft_intersection_shader

# The exit face can be behind an opaque receiver when the camera is inside.
# Clip the ray against scene depth in the shader instead of rejecting the shell.
static func _mask_shader_code(code: String) -> String:
	return _depth_shader_code(code).replace("depth_draw_never,", "depth_draw_never, depth_test_disabled,")

static func mask_depth_shader() -> Shader:
	if _mask_depth_shader == null:
		_mask_depth_shader = Shader.new()
		_mask_depth_shader.code = _mask_shader_code(load(BEAM_SHADER_PATH).code)
	return _mask_depth_shader

# Switch only on split transitions. Paired masks already own a depth variant.
static func sync_split_depth(material: ShaderMaterial, active: bool) -> void:
	if RenderingServer.get_current_rendering_method() != "forward_plus": return
	if active and material.shader != null and material.shader.resource_path == BEAM_SHADER_PATH:
		material.shader = soft_intersection_shader()
	elif not active and _soft_intersection_shader != null and material.shader == _soft_intersection_shader:
		if material.get_shader_parameter(&"wash_intersection_width") in [null, 0.0]:
			material.shader = load(BEAM_SHADER_PATH)

func _compatible_shader(shader: Shader) -> bool:
	if _mask_depth_shader != null and shader == _mask_depth_shader: return true
	return shader == _beam_material_template.shader or (_soft_intersection_shader != null and shader == _soft_intersection_shader)

func _init() -> void:
	_beam_material_template = ShaderMaterial.new()
	_beam_material_template.shader = load(BEAM_SHADER_PATH)
	_shape_providers[SHAPE_MODE_GOBO_PRISM] = VolumetricGoboPrismShapeProvider.new()
	_shape_providers[SHAPE_MODE_CONE] = VolumetricConeShapeProvider.new()
	_active_shape_provider = _shape_providers[SHAPE_MODE_GOBO_PRISM] as VolumetricBeamShapeProvider

func configure(view_camera: Camera3D, settings: Dictionary) -> void:
	var next_mode := int(settings.get("beam_presentation", PRESENTATION_VECTOR_PRISM))
	var next_shape := str(settings.get("volumetric_shape_mode", SHAPE_MODE_GOBO_PRISM))
	if next_mode != _presentation_mode or next_shape != str(_settings.get("volumetric_shape_mode", SHAPE_MODE_GOBO_PRISM)):
		_resource_revision += 1
	_camera = view_camera
	_settings = settings.duplicate(true)
	_presentation_mode = int(settings.get("beam_presentation", PRESENTATION_VECTOR_PRISM))
	_beam_settings_hash = _compute_beam_settings_hash()
	_active_shape_provider = _select_shape_provider()

var first_shaft: Callable

func ensure_beam(light: SpotLight3D) -> void:
	if is_member_deferred(light): return
	if _presentation_mode != PRESENTATION_VECTOR_PRISM:
		return
	if light.has_meta(BEAM_META_KEY):
		return
	if first_shaft.is_valid():
		first_shaft.call()
		first_shaft = Callable()
	if light.get_meta("peraviz_aggregate_shaft", false): _aggregate_created += 1
	else:
		_member_created += 1
		if light.get_meta("peraviz_shaft_was_deferred", false): _lazy_created += 1
		if light.get_meta("peraviz_shaft_was_aggregate", false): _rehydrated += 1
	var beam := MeshInstance3D.new()
	beam.name = "PeravizVolumetricBeam"
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The template has no overrides. Share the shader without enumerating
	# and duplicating all its default uniforms for every new emitter.
	var material := ShaderMaterial.new()
	material.shader = _beam_material_template.shader
	beam.material_override = material
	beam.rotation_degrees.x = 90.0
	_set_bound_visibility(beam, false)
	light.add_child(beam)
	light.set_meta(BEAM_META_KEY, beam)
	_apply_static_beam_params(beam, {})

func update_beam(light: SpotLight3D, params: Dictionary) -> void:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM:
		_update_experimental_beam(light, params)
		return
	if is_member_deferred(light):
		# Keep physical optical/footprint metadata ready while omitting only the graphical shaft.
		params["smooth_light_profile"] = true
		var deferred_projection: RefCounted = OpticalProjection.resolve(light)
		deferred_projection.configure(params, light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null)
		if not params.has("profile_beam_angle"): params["profile_beam_angle"] = deferred_projection.base_beam_angle_deg
		deferred_projection.apply_footprint(light)
		refresh_surface_profile(light)
		return
	ensure_beam(light)
	var beam: MeshInstance3D = light.get_meta(BEAM_META_KEY) as MeshInstance3D
	if beam == null:
		return
	params["smooth_light_profile"] = true
	BoundBeamStateScript.invalidate_resource(beam)
	var beam_type: String = str(params.get("beam_type", "Wash")).to_lower()
	if beam_type == "none" or beam_type == "glow":
		_set_bound_visibility(beam, false)
		_sync_debug_axis(light, false)
		return

	# Surface geometry/photometry must resolve even when the shaft gain is zero.
	var projection: RefCounted = OpticalProjection.resolve(light)
	projection.configure(params, light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null)
	if not params.has("profile_beam_angle"): params["profile_beam_angle"] = projection.base_beam_angle_deg
	projection.apply_footprint(light)
	refresh_surface_profile(light)

	var intensity_max: float = max(float(params.get("intensity_max", 100.0)), 0.01)
	var intensity: float = clamp(float(params.get("scaled_intensity", 0.0)), 0.0, intensity_max)
	var threshold: float = float(params.get("intensity_visibility_threshold", 0.015))
	var beam_range: float = max(float(params.get("beam_range", 0.1)), 0.01)
	var beam_angle: float = max(float(params.get("beam_angle", 1.0)), 0.1)

	# Keep cold dark emitters lazy; an already-initialized shaft must still
	# consume optical changes while black so intensity-only reactivation is safe.
	if intensity <= threshold and beam.mesh == null:
		_set_bound_visibility(beam, false)
		_store_dynamic_state(beam, params.get("beam_color", Color.WHITE), intensity)
		beam.set_meta(INTENSITY_MAX_DESIRED_META_KEY, intensity_max)
		_sync_debug_axis(light, false)
		return
	_sync_debug_axis(light, bool(params.get("beam_debug_optics", false)))

	var beam_color: Color = params.get("beam_color", Color.WHITE)
	if not params.has("profile_beam_angle"):
		params["profile_beam_angle"] = beam_angle
	var shape_result: Dictionary = _active_shape_provider.apply_shape(beam, light, params)
	var gobo_projection_radius: float = max(float(shape_result.get("gobo_projection_radius", 0.1)), 0.001)
	params["gobo_projection_radius"] = gobo_projection_radius
	var beam_rotation_deg: float = float(shape_result.get("beam_rotation_deg", 0.0))


	_set_bound_visibility(beam, intensity > threshold)
	if intensity <= threshold: _sync_debug_axis(light, false)

	_apply_intensity_max(beam, intensity_max)
	_store_dynamic_state(beam, beam_color, intensity)
	_apply_dynamic_state(beam, beam_color, intensity)
	_apply_static_beam_params(beam, params)
	if not beam.has_meta(&"peraviz_optical_projection_state"):
		GoboRotationPresentationScript.reapply_after_base_alignment(beam, beam_rotation_deg)
	_set_bound_shader_parameter(beam, "cone_height", max(beam_range, 0.001))
	_set_bound_shader_parameter(beam, "gobo_projection_radius", gobo_projection_radius)
	if light.has_meta(&"peraviz_optical_projection_state"):
		_apply_shaft_profile(beam, projection.radial_profile)
		refresh_surface_profile(light)

# A selection can arrive without a dense intensity or Zoom row. Refresh
# initialized geometry without overwriting native intensity or visibility.
func refresh_seated_gobo(light: SpotLight3D, beam: MeshInstance3D) -> void:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM or _active_shape_provider.shape_mode() != SHAPE_MODE_GOBO_PRISM: return
	if not is_instance_valid(beam) or beam.mesh == null: return
	_active_shape_provider.apply_shape(beam, light, light.get_meta("peraviz_beam_last_params", {}))

# Cold gobo/setup bridge; roll and repeated Zoom only compare typed identities.
func refresh_surface_profile(light: SpotLight3D) -> void:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM or not light.has_meta(&"peraviz_optical_projection_state"): return
	var projection: RefCounted = light.get_meta(&"peraviz_optical_projection_state")
	if not projection.configured: return
	_sync_intersection_policy(get_beam_resource(light), light.get_meta("peraviz_beam_last_params", {}))
	if SurfacePolicy.custom_light(light):
		projection.set_pattern(light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null)
		projection.apply_footprint(light)
		# Custom consumes original cached artwork and the profile in its shader.
		if light.light_projector != null: light.light_projector = null
		if light.has_meta("peraviz_pre_projector_shadow_enabled"):
			light.shadow_enabled = bool(light.get_meta("peraviz_pre_projector_shadow_enabled"))
			light.remove_meta("peraviz_pre_projector_shadow_enabled")
		projection.surface_source_id = -1 # Native re-entry must rebuild its presentation binding.
		return
	var source: Texture2D = light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null
	var source_id: int = source.get_instance_id() if source != null else 0
	var open_owner: bool = SurfacePolicy.owns_realtime_light(bool(_settings.get("enable_realtime_spotlights", false)), _presentation_mode, false, _diagnostic_open_surface_lights, projection.has_projected_surface_profile)
	var uses_projector: bool = source != null or (projection.radial_profile.rectangular and open_owner)
	if projection.surface_source_id == source_id and projection.surface_profile_revision == projection.profile_revision and projection.surface_softness == projection.footprint_softness and projection.surface_uses_projector == uses_projector: return
	projection.surface_source_id = source_id
	projection.surface_profile_revision = projection.profile_revision
	projection.surface_softness = projection.footprint_softness
	projection.surface_uses_projector = uses_projector
	# Circular open profiles use native unshadowed angular attenuation. Rectangle
	# needs a mask because a native circular cone cannot represent its corners.
	projection.surface_texture = _footprint_cache.texture_for(projection.radial_profile, source, projection.footprint_softness) if uses_projector else null
	if source == null:
		if light.has_meta("peraviz_pre_projector_shadow_enabled"):
			light.shadow_enabled = bool(light.get_meta("peraviz_pre_projector_shadow_enabled"))
			light.remove_meta("peraviz_pre_projector_shadow_enabled")
		if uses_projector:
			light.set_meta("peraviz_pre_projector_shadow_enabled", light.shadow_enabled)
			light.shadow_enabled = true
		light.light_projector = projection.surface_texture
	if source != null and light.light_projector != null:
		light.light_projector = projection.surface_texture

func _compute_beam_settings_hash() -> int:
	var hash_value: int = 2166136261
	for key in ["beam_softness", "beam_radial_falloff", "beam_longitudinal_falloff"]:
		hash_value = int((hash_value ^ hash(_settings.get(key, null))) * 16777619)
	return hash_value

# Value-only profile uniforms retain geometry, control groups and gobo phase.
func update_profile_uniforms(light: SpotLight3D, params: Dictionary) -> void:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM:
		update_beam(light, params)
		return
	var projection: RefCounted = OpticalProjection.resolve(light)
	var previous_geometry: int = projection.geometry_revision
	projection.configure(params, projection.pattern_texture)
	if previous_geometry != projection.geometry_revision:
		update_beam(light, params)
		return
	var beam: MeshInstance3D = get_beam_resource(light)
	if beam != null:
		_apply_static_beam_params(beam, params)
		_apply_shaft_profile(beam, projection.radial_profile)
	refresh_surface_profile(light)

func _apply_shaft_profile(beam: MeshInstance3D, profile: RefCounted) -> void:
	_set_bound_shader_parameter(beam, "profile_parameters", profile.signature)
	_set_bound_shader_parameter(beam, "profile_feather_start", profile.feather_start)
	_set_bound_shader_parameter(beam, "shaft_aperture_width_squared", profile.shaft_aperture_width_squared())

# Actual selected artwork, not RF coverage topology, determines open-shaft policy.
func _sync_intersection_policy(beam: MeshInstance3D, params: Dictionary) -> void:
	if beam == null: return
	var light := beam.get_parent() as SpotLight3D
	var artwork: bool = light != null and light.has_meta("peraviz_gobo_texture") and light.get_meta("peraviz_gobo_texture") != null
	var kind: String = str(params.get("beam_type", "Wash")).to_lower()
	var width: float = clampf(float(_settings.get("wash_intersection_width_m", 0.5)), 0.0, 0.5) if kind in ["wash", "fresnel", "pc"] and RenderingServer.get_current_rendering_method() == "forward_plus" else 0.0
	if artwork: width = 0.0
	var material: ShaderMaterial = beam.material_override as ShaderMaterial
	if material != null and _compatible_shader(material.shader):
		var expected: Shader = soft_intersection_shader() if width > 0.0 and not artwork else _beam_material_template.shader
		if artwork and RenderingServer.get_current_rendering_method() == "forward_plus" and light.has_meta(&"peraviz_mask_envelope"):
			expected = mask_depth_shader()
		elif RenderingServer.get_current_rendering_method() == "forward_plus":
			var first: Variant = material.get_shader_parameter(&"wheel_a0")
			var second: Variant = material.get_shader_parameter(&"wheel_a1")
			if (first is Vector4 and first.w > 0.0) or (second is Vector4 and second.w > 0.0):
				expected = soft_intersection_shader()
		if material.shader != expected: material.shader = expected
		if material.get_shader_parameter("wash_intersection_width") != width:
			material.set_shader_parameter("wash_intersection_width", width)
			renderer_shader_parameter_writes += 1

func _apply_static_beam_params(beam: MeshInstance3D, params: Dictionary) -> void:
	_sync_intersection_policy(beam, params)
	var haze_density: float = max(float(params.get("haze_density", params.get("haze_density_multiplier", 0.22))), 0.0)
	var static_hash: int = _beam_settings_hash
	static_hash = int((static_hash ^ hash(_settings.get("wash_intersection_width_m", 0.5))) * 16777619)
	static_hash = int((static_hash ^ hash(haze_density)) * 16777619)
	static_hash = int((static_hash ^ hash(float(params.get("beam_radial_falloff", 1.0)))) * 16777619)
	static_hash = int((static_hash ^ hash(float(params.get("beam_longitudinal_falloff", 1.0)))) * 16777619)
	static_hash = int((static_hash ^ hash(float(params.get("beam_softness", 0.32)))) * 16777619)
	if int(beam.get_meta("peraviz_static_beam_hash", 0)) == static_hash:
		return
	beam.set_meta("peraviz_static_beam_hash", static_hash)
	_set_bound_shader_parameter(beam, "haze_density", haze_density)
	_set_bound_shader_parameter(beam, "longitudinal_falloff", max(float(params.get("beam_longitudinal_falloff", 1.0)), 0.0))

func update_beam_intensity(light: SpotLight3D, params: Dictionary) -> int:
	_last_parameter_write_count = 0
	if _presentation_mode != PRESENTATION_VECTOR_PRISM:
		var result: Dictionary = _update_experimental_beam(light, params)
		_last_parameter_write_count = int(result.get("parameter_write_count", 0))
		return INTENSITY_CHANGED if bool(result.get("changed", false)) else INTENSITY_UNCHANGED
	if not light.has_meta(BEAM_META_KEY):
		return INTENSITY_UNRESOLVED
	var beam: MeshInstance3D = light.get_meta(BEAM_META_KEY) as MeshInstance3D
	if beam == null or not is_instance_valid(beam):
		return INTENSITY_UNRESOLVED
	if beam.has_meta(BoundBeamStateScript.META_KEY):
		return update_bound_intensity(light, beam, params, BoundBeamStateScript.resolve(beam))

	var intensity_max: float = max(float(params.get("intensity_max", 100.0)), 0.01)
	var intensity: float = clamp(float(params.get("scaled_intensity", 0.0)), 0.0, intensity_max)
	var threshold: float = float(params.get("intensity_visibility_threshold", 0.015))
	var beam_type: String = str(params.get("beam_type", "Wash")).to_lower()
	if beam_type == "none" or beam_type == "glow":
		_set_bound_visibility(beam, false)
		_sync_debug_axis(light, false)
		return INTENSITY_UNCHANGED
	if intensity > threshold and not is_beam_dynamic_ready(light):
		return INTENSITY_UNRESOLVED
	var beam_color: Color = params.get("beam_color", Color.WHITE)
	var dynamic_state := Color(beam_color.r, beam_color.g, beam_color.b, intensity)
	var signature := Color(dynamic_state.r, dynamic_state.g, dynamic_state.b, threshold)
	if beam.get_meta("peraviz_intensity_signature", Color(-1.0, -1.0, -1.0, -1.0)) == signature and float(beam.get_meta(DYNAMIC_STATE_META_KEY, Color(0.0, 0.0, 0.0, 0.0)).a) == intensity and float(beam.get_meta(INTENSITY_MAX_DESIRED_META_KEY, -1.0)) == intensity_max:
		return INTENSITY_UNCHANGED
	beam.set_meta("peraviz_intensity_signature", signature)
	_store_dynamic_state(beam, beam_color, intensity)
	beam.set_meta(INTENSITY_MAX_DESIRED_META_KEY, intensity_max)
	if intensity <= threshold:
		_set_bound_visibility(beam, false)
		_sync_debug_axis(light, false)
		return INTENSITY_CHANGED

	_apply_intensity_max(beam, intensity_max)
	_set_bound_visibility(beam, true)
	_apply_dynamic_state(beam, beam_color, intensity)
	return INTENSITY_CHANGED

func _store_dynamic_state(beam: MeshInstance3D, color: Color, intensity: float) -> void:
	beam.set_meta(DYNAMIC_STATE_META_KEY, Color(color.r, color.g, color.b, intensity))

func _apply_dynamic_state(beam: MeshInstance3D, color: Color, intensity: float) -> void:
	if beam.has_meta(&"peraviz_control_group_material"): return
	var dynamic_state := Color(color.r, color.g, color.b, intensity)
	if beam.has_meta(BoundBeamStateScript.META_KEY):
		var bound := BoundBeamStateScript.resolve(beam)
		if bound.applied_dynamic == dynamic_state: return
		bound.applied_dynamic = dynamic_state
	else:
		if beam.get_meta(DYNAMIC_STATE_APPLIED_META_KEY, Color(-1.0, -1.0, -1.0, -1.0)) == dynamic_state: return
		beam.set_meta(DYNAMIC_STATE_APPLIED_META_KEY, dynamic_state)
	_set_bound_shader_parameter(beam, "beam_dynamic_state", dynamic_state)
	renderer_dynamic_parameter_writes += 1
	_last_parameter_write_count += 1

func _apply_intensity_max(beam: MeshInstance3D, intensity_max: float) -> void:
	if beam.has_meta(BoundBeamStateScript.META_KEY):
		var bound := BoundBeamStateScript.resolve(beam)
		if is_equal_approx(bound.applied_max, intensity_max): return
		bound.applied_max = intensity_max
	else:
		if is_equal_approx(float(beam.get_meta(INTENSITY_MAX_META_KEY, -1.0)), intensity_max): return
		beam.set_meta(INTENSITY_MAX_META_KEY, intensity_max)
	_set_bound_shader_parameter(beam, "intensity_max", intensity_max)
	_last_parameter_write_count += 1

func get_last_parameter_write_count() -> int:
	return _last_parameter_write_count

func is_beam_dynamic_ready(light: SpotLight3D) -> bool:
	var beam: MeshInstance3D = get_beam_resource(light)
	return beam != null and beam.mesh != null

func apply_beam_optics(light: SpotLight3D, params: Dictionary) -> Dictionary:
	update_beam(light, params)
	return {"applied": true, "beam_instance_resolved": get_beam_resource(light) != null, "topology_rebuilt": true, "parametric_update_performed": false, "failure_reason": "volumetric backend rebuilds optics as a compatibility path"}

func get_beam_optics_state(light: SpotLight3D) -> Dictionary:
	if light != null and light.has_meta("peraviz_beam_optics_state"):
		return light.get_meta("peraviz_beam_optics_state", {}) as Dictionary
	return {}

func get_beam_resource(light: SpotLight3D) -> MeshInstance3D:
	if _presentation_mode == PRESENTATION_SHADER_PROXY:
		return _proxy_controller.get_proxy(light)
	if not light.has_meta(BEAM_META_KEY):
		return null
	var beam: MeshInstance3D = light.get_meta(BEAM_META_KEY) as MeshInstance3D
	return beam if beam != null and is_instance_valid(beam) else null

func cleanup_beam(light: SpotLight3D) -> void:
	if light.get_meta("peraviz_aggregate_shaft", false) and get_beam_resource(light) != null: _aggregate_retired += 1
	_fog_controller.clear_for_light(light)
	_proxy_controller.clear_for_light(light)
	if light.has_meta(BEAM_META_KEY):
		var beam: MeshInstance3D = light.get_meta(BEAM_META_KEY) as MeshInstance3D
		if beam != null and is_instance_valid(beam):
			beam.queue_free()
		light.remove_meta(BEAM_META_KEY)
	_cleanup_debug_axis(light)

func _update_experimental_beam(light: SpotLight3D, params: Dictionary) -> Dictionary:
	params["smooth_light_profile"] = false
	if light.has_meta(&"peraviz_optical_projection_state"):
		var projection: RefCounted = light.get_meta(&"peraviz_optical_projection_state")
		projection.configure(params, light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null)
		projection.apply_footprint(light)
	var visibility_before: int = _proxy_controller.renderer_visibility_writes
	var shader_before: int = _proxy_controller.renderer_shader_parameter_writes
	var result := {"changed": false, "resource_created": false, "visibility_changed": false, "parameter_write_count": 0}
	var existing: MeshInstance3D = get_beam_resource(light)
	# Only hide the vector resource when an experimental renderer owns the current update.
	if _presentation_mode != PRESENTATION_SHADER_PROXY and existing != null and existing.visible:
		_set_bound_visibility(existing, false)
		result["changed"] = true
		result["visibility_changed"] = true
	_fog_controller.clear_for_light(light)
	if _presentation_mode == PRESENTATION_SHADER_PROXY:
		var texture: Texture2D = light.get_meta("peraviz_gobo_texture") as Texture2D if light.has_meta("peraviz_gobo_texture") else null
		result = _proxy_controller.update_for_light(light, params, texture)
	else:
		_proxy_controller.hide_for_light(light)
	light.set_meta("peraviz_beam_last_params", params)
	_last_parameter_write_count = int(result.get("parameter_write_count", 0))
	renderer_visibility_writes += _proxy_controller.renderer_visibility_writes - visibility_before
	renderer_shader_parameter_writes += _proxy_controller.renderer_shader_parameter_writes - shader_before
	return result

func get_proxy_diagnostics() -> Dictionary:
	return _proxy_controller.counters()

func _select_shape_provider() -> VolumetricBeamShapeProvider:
	var requested_mode: String = str(_settings.get("volumetric_shape_mode", SHAPE_MODE_GOBO_PRISM)).to_lower()
	if _shape_providers.has(requested_mode):
		return _shape_providers[requested_mode] as VolumetricBeamShapeProvider
	return _shape_providers[SHAPE_MODE_GOBO_PRISM] as VolumetricBeamShapeProvider

func _ensure_debug_axis(light: SpotLight3D) -> MeshInstance3D:
	if light.has_meta(DEBUG_AXIS_KEY):
		var existing: MeshInstance3D = light.get_meta(DEBUG_AXIS_KEY) as MeshInstance3D
		if existing != null and is_instance_valid(existing):
			return existing
	var axis := MeshInstance3D.new()
	axis.name = "PeravizBeamDebugAxis"
	axis.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := BoxMesh.new()
	mesh.size = Vector3(0.03, 0.03, 2.0)
	axis.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1.0, 0.1, 0.1, 0.95)
	material.emission_enabled = true
	material.emission = Color(1.0, 0.0, 0.0, 1.0)
	axis.material_override = material
	axis.position = Vector3(0.0, 0.0, -1.0)
	_set_debug_visibility(axis, false)
	light.add_child(axis)
	light.set_meta(DEBUG_AXIS_KEY, axis)
	return axis

func _sync_debug_axis(light: SpotLight3D, enabled: bool) -> void:
	var axis: MeshInstance3D = null
	if enabled:
		axis = _ensure_debug_axis(light)
	elif light.has_meta(DEBUG_AXIS_KEY):
		axis = light.get_meta(DEBUG_AXIS_KEY) as MeshInstance3D
	if axis != null and is_instance_valid(axis):
		_set_debug_visibility(axis, enabled)

func _cleanup_debug_axis(light: SpotLight3D) -> void:
	if not light.has_meta(DEBUG_AXIS_KEY):
		return
	var axis: MeshInstance3D = light.get_meta(DEBUG_AXIS_KEY) as MeshInstance3D
	if axis != null and is_instance_valid(axis):
		axis.queue_free()
	light.remove_meta(DEBUG_AXIS_KEY)

func reset_scene_state() -> void:
	_member_created = 0
	_lazy_created = 0
	_rehydrated = 0
	_member_retired = 0
	_aggregate_created = 0
	_aggregate_retired = 0
	for provider in _shape_providers.values():
		provider.clear_cache()
	_proxy_controller.reset_scene_state()
	_footprint_cache.clear()

# Retains Vector Gobo Prism shading with directly bound beam resources.
func update_bound_intensity(light: SpotLight3D, beam: MeshInstance3D, params: Dictionary, bound: RefCounted = null) -> int:
	_last_visibility_write_count = 0
	if _presentation_mode != PRESENTATION_VECTOR_PRISM:
		var before: bool = is_instance_valid(beam) and beam.visible
		var result: int = update_beam_intensity(light, params)
		var current: MeshInstance3D = get_beam_resource(light)
		_last_visibility_write_count = 1 if is_instance_valid(current) and current.visible != before else 0
		return result
	_last_parameter_write_count = 0
	if not is_instance_valid(beam):
		return INTENSITY_UNRESOLVED
	var intensity_max: float = maxf(float(params.get("intensity_max", 100.0)), 0.01)
	var intensity: float = clampf(float(params.get("scaled_intensity", 0.0)), 0.0, intensity_max)
	var visible: bool = intensity > float(params.get("intensity_visibility_threshold", 0.015))
	if visible and beam.mesh == null:
		return INTENSITY_UNRESOLVED
	var state: RefCounted = BoundBeamStateScript.resolve(beam, bound)
	if beam.visible != visible:
		_set_bound_visibility(beam, visible)
		_last_visibility_write_count = 1
	if not visible:
		return INTENSITY_CHANGED if _last_visibility_write_count > 0 else INTENSITY_UNCHANGED
	var color: Color = params.get("beam_color", Color.WHITE)
	var dynamic := Color(color.r, color.g, color.b, intensity)
	if state.applied_max != intensity_max:
		_set_bound_shader_parameter(beam, "intensity_max", intensity_max)
		state.applied_max = intensity_max
		_last_parameter_write_count += 1
	if not beam.has_meta(&"peraviz_control_group_material") and state.applied_dynamic != dynamic:
		_set_bound_shader_parameter(beam, "beam_dynamic_state", dynamic)
		renderer_dynamic_parameter_writes += 1
		state.applied_dynamic = dynamic
		_last_parameter_write_count += 1
	return INTENSITY_CHANGED if _last_visibility_write_count + _last_parameter_write_count > 0 else INTENSITY_UNCHANGED

# Setup-only resource binding. Geometry and all static optical instance uniforms stay physical.
func bind_control_group(beams: Array) -> ShaderMaterial:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM or beams.size() < 2: return null
	for beam in beams:
		if not is_instance_valid(beam) or not beam.material_override is ShaderMaterial: return null
		if not _compatible_shader(beam.material_override.shader): return null
		if beam.material_override.next_pass != null: return null
		if beam.material_override.render_priority != beams[0].material_override.render_priority: return null
		if beam.material_override.get_shader_parameter("mask_pair") == true: return null
		if beam.material_override.get_shader_parameter("has_gobo_energy") == true: return null
		if beam.material_override.get_shader_parameter("gobo_coverage") != null: return null
		if beam.material_override.get_shader_parameter("gobo_mask") != null: return null
	var material: ShaderMaterial = beams[0].material_override.duplicate(false)
	material.set_shader_parameter("use_control_group_state", true)
	for beam in beams:
		beam.material_override = material
		beam.set_meta(&"peraviz_control_group_material", material)
	return material

# Retires sharing before renderer/settings replacement; normal independent APIs remain valid.
func unbind_control_group(beam: MeshInstance3D) -> void:
	if not is_instance_valid(beam) or not beam.has_meta(&"peraviz_control_group_material"): return
	var material: ShaderMaterial = beam.material_override.duplicate(false)
	material.set_shader_parameter("use_control_group_state", false)
	beam.material_override = material
	beam.remove_meta(&"peraviz_control_group_material")
	BoundBeamStateScript.invalidate_resource(beam)

# Cold admission for exact native Dimmer/Color application. Optics still use this renderer.
func supports_native_dynamic(light: SpotLight3D, beam: MeshInstance3D) -> bool:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM or not is_instance_valid(light) or not is_instance_valid(beam) or beam.mesh == null: return false
	if not beam.material_override is ShaderMaterial: return false
	var material := beam.material_override as ShaderMaterial
	return _compatible_shader(material.shader) and material.get_shader_parameter("mask_pair") != true and material.next_pass == null and not beam.has_meta(&"peraviz_control_group_material") and material.get_shader_parameter("has_gobo_energy") != true and material.get_shader_parameter("gobo_coverage") == null and material.get_shader_parameter("gobo_mask") == null

# Immutable standard-resource description; unknown/custom resources retain their eager path.
func shaft_compatibility(light: SpotLight3D) -> PackedInt64Array:
	if _presentation_mode != PRESENTATION_VECTOR_PRISM: return PackedInt64Array()
	if bool(_settings.get("enable_realtime_spotlights", false)) or bool(_settings.get("beam_debug_optics", false)) or _diagnostic_open_surface_lights: return PackedInt64Array()
	if light.light_projector != null or (light.has_meta("peraviz_gobo_texture") and light.get_meta("peraviz_gobo_texture") != null): return PackedInt64Array()
	var beam: MeshInstance3D = get_beam_resource(light)
	if beam != null:
		if not beam.material_override is ShaderMaterial: return PackedInt64Array()
		var material: ShaderMaterial = beam.material_override
		if not _compatible_shader(material.shader) or material.next_pass != null or material.render_priority != _beam_material_template.render_priority: return PackedInt64Array()
		if material.get_shader_parameter("has_gobo_energy") == true or material.get_shader_parameter("gobo_coverage") != null or material.get_shader_parameter("gobo_mask") != null: return PackedInt64Array()
	elif not is_member_deferred(light):
		return PackedInt64Array()
	return PackedInt64Array([get_instance_id(), _resource_revision, _beam_material_template.shader.get_instance_id(), _beam_material_template.render_priority])

# Native membership is provisional until renderer layout and control-authority checks finish.
func prepare_deferred_member(light: SpotLight3D, profile: Dictionary) -> void:
	if OS.get_environment("PERAVIZ_LAZY_AGGREGATE_SHAFTS") == "0":
		ensure_beam(light)
		return
	if get_beam_resource(light) != null or not bool(profile.get("has_projected_beam", true)): return
	var already_deferred: bool = is_member_deferred(light)
	light.set_meta(DEFERRED_SHAFT, true)
	var description := shaft_compatibility(light)
	if description.is_empty():
		# Keep prior deferral identity so a newly incompatible policy is explicitly rehydrated.
		if not already_deferred: light.remove_meta(DEFERRED_SHAFT)
		return
	light.set_meta(DEFERRED_SHAFT, description)
	light.set_meta("peraviz_shaft_was_deferred", true)

func is_member_deferred(light: SpotLight3D) -> bool:
	return light.has_meta(DEFERRED_SHAFT)

# Accepted groups retain anchors/lenses but release unnecessary real nodes and materials immediately.
func defer_member_shaft(light: SpotLight3D) -> bool:
	if OS.get_environment("PERAVIZ_LAZY_AGGREGATE_SHAFTS") == "0": return false
	var description := shaft_compatibility(light)
	if description.is_empty(): return false
	var beam: MeshInstance3D = get_beam_resource(light)
	light.set_meta(DEFERRED_SHAFT, description)
	light.set_meta("peraviz_shaft_was_deferred", true)
	light.set_meta("peraviz_shaft_was_aggregate", true)
	if beam != null:
		light.remove_meta(BEAM_META_KEY)
		beam.free()
		_member_retired += 1
	return true

# Cold allocation stays hidden until dense held-state replay configures all uniforms and geometry.
func rehydrate_member_shaft(light: SpotLight3D) -> void:
	light.remove_meta(DEFERRED_SHAFT)
	ensure_beam(light)

func shaft_resource_counters() -> Dictionary:
	return {"member_shafts_created": _member_created, "individual_shafts_created_lazily": _lazy_created,
		"rehydrated_member_shafts": _rehydrated, "retired_member_shafts": _member_retired, "aggregate_shafts_created": _aggregate_created, "aggregate_shafts_retired": _aggregate_retired}
