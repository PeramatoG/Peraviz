extends RefCounted

const SETTINGS = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const FOG_SHADER_PATH := "res://scripts/shaders/local_atmosphere_fog.gdshader"
const FOOTPRINT_SHADER_PATH := "res://scripts/shaders/custom_footprint.gdshader"
const SLOT_BYTES := 112
const FOG_PROPERTIES := [&"volumetric_fog_density", &"volumetric_fog_length", &"volumetric_fog_detail_spread",
	&"volumetric_fog_ambient_inject", &"volumetric_fog_gi_inject", &"volumetric_fog_sky_affect",
	&"volumetric_fog_temporal_reprojection_enabled"]

# Session-only flags. The authored regions remain with the project settings.
var diagnostic_owner := ""
var diagnostic_suppress := false
var diagnostic_suppress_surface := false
var requested := false
var stored_count := 0
var fallback := ""
var active_count := 0
var _published_rows := {}
var _parameters := Vector2.ZERO
var _volumes := {}
var _environment: Environment
var _baseline := {}
var _base_footprint_code := ""
var _footprint: Shader

func sync(settings: Dictionary, environment: Environment, owner: Node3D, reason: String) -> void:
	var local: Dictionary = settings.get(SETTINGS.KEY, SETTINGS.DEFAULTS)
	requested = local.enabled
	stored_count = local.regions.size()
	var selected := SETTINGS.effective_regions(local)
	fallback = ""
	if not selected.is_empty():
		fallback = reason
		if environment == null or owner == null: fallback = "missing_scene"
		if selected.size() > SETTINGS.MAX_ACTIVE: fallback = "active_limit"
	if diagnostic_suppress_surface:
		selected = selected.filter(func(row: Dictionary) -> bool: return row.shaft_density > 0.0)
	var next_count := selected.size() if fallback.is_empty() and not diagnostic_suppress else 0
	var froxel_extinction: bool = next_count > 0 and not diagnostic_suppress_surface and local.surface_extinction and selected.any(
		func(row: Dictionary) -> bool: return row.extinction_coefficient > 0.0)
	if _environment != environment:
		_restore_environment()
		_environment = environment
	if (_footprint != null) != froxel_extinction: _set_footprint_variant(froxel_extinction)
	if active_count != next_count:
		active_count = next_count
		RenderingServer.global_shader_parameter_set(&"peraviz_region_count", active_count)
	if active_count == 0:
		_clear_volumes()
		_restore_environment()
		_published_rows.clear()
		_set_parameters(Vector2.ZERO)
		return

	var reach := clampf(float(settings.get("volumetric_fog_length", 64.0)), 1.0, 500.0)
	var parameters := Vector2(local.background_shaft, reach if froxel_extinction else 0.0)
	_set_parameters(parameters)
	var desired_volumes := {}
	for index in active_count:
		var row := selected[index].duplicate(true)
		row.erase("name")
		if not froxel_extinction: row.extinction_coefficient = 0.0
		if _published_rows.get(index) != row:
			_send_region(index, row)
			_published_rows[index] = row
		if row.extinction_coefficient <= 0.0: continue
		desired_volumes[row.id] = true
		var existing: FogVolume = _volumes.get(row.id)
		if not is_instance_valid(existing) or existing.get_meta(&"region", {}) != row or existing.get_meta(&"slot", -1) != index:
			_update_volume(owner, existing, row, index)
	for id in _volumes.keys():
		if not desired_volumes.has(id): _retire_volume(id)
	if _volumes.is_empty():
		_restore_environment()
	else:
		_configure_environment(reach)

func _set_parameters(parameters: Vector2) -> void:
	if _parameters == parameters: return
	_parameters = parameters
	RenderingServer.global_shader_parameter_set(&"peraviz_local_atmosphere", parameters)

func _send_region(index: int, row: Dictionary) -> void:
	var placement := SETTINGS.transform(row)
	var a := placement.basis.x
	var b := placement.basis.y
	var c := placement.basis.z
	var center := placement.origin
	var half := SETTINGS.world_size(row) * 0.5
	var geometry := Projection(Vector4(a.x, a.y, a.z, -a.dot(center)),
		Vector4(b.x, b.y, b.z, -b.dot(center)), Vector4(c.x, c.y, c.z, -c.dot(center)),
		Vector4(half.x, half.y, half.z, row.edge_feather_m))
	RenderingServer.global_shader_parameter_set("peraviz_region_%d" % index, geometry)
	RenderingServer.global_shader_parameter_set("peraviz_region_optics_%d" % index,
		Vector4(row.shaft_density, row.extinction_coefficient, row.vertical_falloff if row.shape == "ground_fog" else 0.0, row.upper_m))
	var angle := deg_to_rad(row.wind_deg)
	var velocity := Vector3(cos(angle) * row.wind_speed, row.rise_speed, -sin(angle) * row.wind_speed)
	var period := maxf(float(ProjectSettings.get_setting("rendering/limits/time/time_rollover_secs", 3600.0)), 1.0)
	var rate := preload("res://scripts/runtime/shared_fake_smoke.gd").periodic_rate(velocity / float(row.scale_m), period)
	RenderingServer.global_shader_parameter_set("peraviz_region_field_%d" % index,
		Vector4(row.variation, 1.0 / row.scale_m, row.turbulence, roundf(period / 23.0) / period))
	RenderingServer.global_shader_parameter_set("peraviz_region_flow_%d" % index, Vector4(rate.x, rate.y, rate.z, 0.0))

func _update_volume(owner: Node3D, volume: FogVolume, row: Dictionary, index: int) -> void:
	if not is_instance_valid(volume):
		volume = FogVolume.new()
		volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		volume.top_level = true
		var material := ShaderMaterial.new()
		material.shader = load(FOG_SHADER_PATH)
		volume.material = material
		owner.add_child(volume)
		_volumes[row.id] = volume
	volume.global_transform = SETTINGS.transform(row)
	volume.size = SETTINGS.world_size(row)
	var shader_material := volume.material as ShaderMaterial
	volume.set_meta(&"slot", index)
	shader_material.set_shader_parameter(&"region_slot", index)
	shader_material.set_shader_parameter(&"extinction_coefficient", row.extinction_coefficient)
	shader_material.set_shader_parameter(&"edge_feather_m", row.edge_feather_m)
	shader_material.set_shader_parameter(&"upper_m", row.upper_m)
	shader_material.set_shader_parameter(&"ground_falloff", row.vertical_falloff if row.shape == "ground_fog" else 0.0)
	volume.set_meta(&"region", row)

func _configure_environment(reach: float) -> void:
	if _baseline.is_empty():
		for property in FOG_PROPERTIES:
			_baseline[property] = _environment.get(property)
		_environment.volumetric_fog_density = 0.0
		_environment.volumetric_fog_detail_spread = 2.0
		_environment.volumetric_fog_gi_inject = 0.0
		_environment.volumetric_fog_sky_affect = 0.0
		_environment.volumetric_fog_temporal_reprojection_enabled = false
	if _environment.volumetric_fog_length != reach: _environment.volumetric_fog_length = reach

func has_volume(id: String) -> bool:
	return _volumes.has(id)

func has_fog() -> bool:
	return not _volumes.is_empty()

func _restore_environment() -> void:
	if is_instance_valid(_environment):
		for property in _baseline:
			_environment.set(property, _baseline[property])
	_baseline.clear()

func _retire_volume(id: String) -> void:
	var volume: FogVolume = _volumes[id]
	if is_instance_valid(volume):
		volume.hide()
		volume.queue_free()
	_volumes.erase(id)

func _clear_volumes() -> void:
	for id in _volumes.keys(): _retire_volume(id)

func _set_footprint_variant(active: bool) -> void:
	if active:
		_footprint = load(FOOTPRINT_SHADER_PATH)
		_base_footprint_code = _footprint.code
		_footprint.code = "#define PERAVIZ_LOCAL_ATMOSPHERE\n" + _base_footprint_code
	elif _footprint != null:
		_footprint.code = _base_footprint_code
		_footprint = null
		_base_footprint_code = ""

func release() -> void:
	_clear_volumes()
	_restore_environment()
	_environment = null
	_published_rows.clear()
	_set_parameters(Vector2.ZERO)
	if active_count > 0:
		RenderingServer.global_shader_parameter_set(&"peraviz_region_count", 0)
		_set_footprint_variant(false)
	active_count = 0

func diagnostics() -> Dictionary:
	return {"local_atmosphere_requested": requested, "local_atmosphere_effective": active_count > 0,
		"local_atmosphere_backend": ("native_froxel_and_analytic" if has_fog() else "analytic_shafts") if active_count > 0 else "inactive",
		"local_atmosphere_surface_volumes": _volumes.size(), "local_atmosphere_volume_count": stored_count, "local_atmosphere_active_count": active_count,
		"local_atmosphere_max_supported": SETTINGS.MAX_ACTIVE, "local_atmosphere_active_uniform_bytes": active_count * SLOT_BYTES,
		"local_atmosphere_uniform_capacity_bytes": SETTINGS.MAX_ACTIVE * SLOT_BYTES,
		"local_atmosphere_additional_fullscreen_passes": 0, "local_atmosphere_fallback_reason": fallback}
