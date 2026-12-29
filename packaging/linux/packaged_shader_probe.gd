extends RefCounted

const Renderer = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd")
const Volume = preload("res://scripts/beam_renderers/custom_footprint_volume.gd")
const Clay = preload("res://scripts/rendering/appearance_surfaces.gd")
const Extinction = preload("res://scripts/runtime/atmospheric_extinction.gd")
const Local = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const Smoke = preload("res://scripts/runtime/shared_fake_smoke.gd")

# Run after the exported Viewer handoff using actual material owners and pixels.
static func run(tree: SceneTree) -> bool:
	if not ClassDB.class_exists("PeravizPresentationState"): return false
	var native: Object = ClassDB.instantiate("PeravizPresentationState")
	if native == null or not native.has_method("get_sizes"): return false
	if RenderingServer.get_current_rendering_method() != "forward_plus": return false
	var viewport := SubViewport.new()
	viewport.size = Vector2i(320, 220)
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	tree.root.add_child(viewport)
	var passed := _performance_controls(viewport) and await _exercise(viewport)
	viewport.free()
	return passed

static func _performance_controls(viewport: SubViewport) -> bool:
	var service = load("res://scripts/runtime/performance_settings.gd").new()
	var preferences := UserPreferences.new()
	preferences.fps_limit = Engine.max_fps
	var baseline := viewport.scaling_3d_scale
	var baseline_aa := viewport.screen_space_aa
	var native_size := viewport.size
	service.configure(preferences, viewport)
	preferences.performance.profile = "performance"
	service.compose({})
	var valid := is_equal_approx(viewport.scaling_3d_scale, 0.8) and viewport.screen_space_aa == Viewport.SCREEN_SPACE_AA_FXAA and viewport.size == native_size
	preferences.performance.profile = "custom"
	service.compose({})
	if not valid or viewport.scaling_3d_scale != baseline or viewport.screen_space_aa != baseline_aa:
		return _failure("live performance settings and restoration")
	return true

static func _exercise(viewport: SubViewport) -> bool:
	var camera := Camera3D.new()
	viewport.add_child(camera)
	camera.position = Vector3(3.2, 1.4, 2.6)
	camera.look_at(Vector3(0, 0, -2.0))
	camera.current = true
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color(0.01, 0.01, 0.01)
	world.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	world.environment.ambient_light_color = Color.WHITE
	world.environment.ambient_light_energy = 0.25
	viewport.add_child(world)
	var receiver := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(3.0, 3.0, 0.2)
	receiver.mesh = box
	viewport.add_child(receiver)
	receiver.position.z = -4.0
	var bare := await _frame(viewport)
	var clay := Clay.new()
	clay.apply(receiver, "clay")
	var neutral := await _frame(viewport)
	if bare == neutral: return _failure("Clay pixels")

	var renderer := Renderer.new()
	renderer.configure(camera, {"beam_presentation": 1, "wash_intersection_width_m": 0.35})
	var light := SpotLight3D.new()
	light.light_energy = 0.0
	viewport.add_child(light)
	var params := {"beam_type": "Spot", "beam_angle": 28.0, "field_angle": 42.0,
		"beam_range": 6.0, "beam_visual_length_m": 6.0, "lens_radius": 0.08,
		"scaled_intensity": 20.0, "beam_color": Color(0.4, 0.72, 1.0), "haze_density": 0.45}
	renderer.update_beam(light, params)
	var shaft: MeshInstance3D = renderer.get_beam_resource(light)
	if shaft == null or shaft.mesh == null: return false
	var ordinary := await _frame(viewport)
	if ordinary == neutral: return _failure("ordinary shaft pixels")

	params["beam_type"] = "Wash"
	renderer.update_beam(light, params)
	if shaft.material_override.shader != Renderer.soft_intersection_shader(): return false
	var wash := await _frame(viewport)
	if wash == ordinary or wash == neutral: return _failure("depth shaft pixels")

	shaft.hide()
	var footprint := Volume.new()
	light.add_child(footprint)
	footprint.configure(light.get_meta(&"peraviz_optical_projection_state"), 6.0)
	footprint.material_override.set_shader_parameter("emission_energy", 8.0)
	var projected := await _frame(viewport)
	if projected == neutral: return _failure("Custom Footprint pixels")
	footprint.hide()
	shaft.show()

	var smoke := Smoke.new()
	for mode in [Smoke.FieldMode.LEGACY, Smoke.FieldMode.PERFORMANCE]:
		smoke.apply({"fake_smoke_enabled": true, "fake_smoke_field_mode": mode, "fake_smoke_variation": 0.9,
			"fake_smoke_wind_speed": 0.0, "fake_smoke_animation_speed": 0.0, "fake_smoke_scale_m": 2.0,
			"fake_smoke_sampling_quality": Smoke.SamplingQuality.HIGH if mode == Smoke.FieldMode.PERFORMANCE else Smoke.SamplingQuality.SINGLE})
		var diagnostics := smoke.diagnostics()
		var expected := 32 if mode == Smoke.FieldMode.LEGACY else 64
		var atmosphere := await _frame(viewport)
		if diagnostics.atmosphere_field_mode != mode or diagnostics.atmosphere_texture_dimensions != expected or atmosphere == wash:
			smoke.release()
			return _failure("density field %d" % mode)
	smoke.release()
	if not await _extinction_frames(viewport, world.environment, shaft, footprint, wash, projected):
		return false
	if not await _local_frames(viewport, world.environment, light, shaft, footprint, wash, projected):
		return false
	print("[PeravizPackage] rendered Clay, Custom Footprint, ordinary and depth shafts, 32/64 cubed density volumes, atmospheric extinction, and local volumes; native presentation available")
	return true

static func _extinction_frames(viewport: SubViewport, environment: Environment, shaft: MeshInstance3D,
		footprint: Node3D, wash: PackedByteArray, projected: PackedByteArray) -> bool:
	var extinction := Extinction.new()
	if not extinction.apply(environment, {Extinction.ENABLED: true, Extinction.COEFFICIENT: 0.075, Extinction.AMBIENT: 0.0}):
		return _failure("extinction setup")
	var attenuated_wash := await _frame(viewport)
	shaft.hide()
	footprint.show()
	var attenuated_projected := await _frame(viewport)
	extinction.apply(environment, {})
	var restored_projected := await _frame(viewport)
	footprint.hide()
	shaft.show()
	var restored_wash := await _frame(viewport)
	extinction.release()
	if attenuated_wash == wash or attenuated_projected == projected or restored_wash != wash or restored_projected != projected:
		return _failure("extinction and exact legacy restoration")
	return true

static func _local_frames(viewport: SubViewport, environment: Environment, owner: Node3D,
		shaft: MeshInstance3D, footprint: Node3D, wash: PackedByteArray, projected: PackedByteArray) -> bool:
	var extinction := Extinction.new()
	var row := Local.create(2, AABB())
	row.position_m = [0.0, 3.0, -1.5]
	row.size_m = [3.0, 4.0, 3.0]
	row.rotation_deg = [0.0, 0.0, 15.0]
	var local := Local.DEFAULTS.merged({"enabled": true, "surface_extinction": false, "background_shaft": 0.0, "regions": [row]}, true)
	var settings := {Local.KEY: local, "volumetric_fog_length": 22.0, "fake_smoke_enabled": false}
	var field := Smoke.new()
	field.apply_changed(settings, {Local.KEY: true})
	if field._bound_texture == null: return _failure("local density texture")
	if not extinction.apply(environment, settings, owner) or not extinction._local.has_layer(row.id):
		return _failure("lightweight ground layer setup")
	if await _frame(viewport) == wash: return _failure("lightweight ground layer frame")
	local.surface_extinction = true
	if not extinction.apply(environment, settings, owner) or not extinction.is_local():
		return _failure("local atmosphere setup")
	var local_shaft := await _frame(viewport)
	shaft.hide()
	footprint.show()
	var local_projection := await _frame(viewport)
	local.enabled = false
	extinction.apply(environment, settings, owner)
	var restored_projection := await _frame(viewport)
	footprint.hide()
	shaft.show()
	var restored_shaft := await _frame(viewport)
	field.release()
	extinction.release()
	if local_shaft == wash or local_projection == projected or restored_shaft != wash or restored_projection != projected:
		return _failure("local shaft, footprint and exact homogeneous restoration")
	return true

static func _failure(check: String) -> bool:
	push_error("Packaged shader probe failed at " + check)
	return false

static func _frame(viewport: SubViewport) -> PackedByteArray:
	for frame in 4: await RenderingServer.frame_post_draw
	return viewport.get_texture().get_image().get_data()
