extends SceneTree

const Renderer = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd")
const DIAGNOSTICS = preload("res://scripts/runtime/beam_presentation_diagnostics.gd")
const VIEWS := {
	"side": Vector3(1.15, 0.18, -0.46),
	"oblique": Vector3(0.55, 0.22, -1.32),
	"front": Vector3(0.25, 0.12, -1.7),
	"working": Vector3(2.4, 1.0, -3.2),
	"inside": Vector3(0.04, 0.05, -0.67),
}
const TYPES := ["Spot", "Wash", "Fresnel", "PC", "Rectangle", "Gobo", "Array", "ArrayIndividual"]

var _camera: Camera3D
var _source: SpotLight3D
var _lens: MeshInstance3D
var _obstacle: MeshInstance3D
var _renderer := Renderer.new()
var _array_lenses: Array[MeshInstance3D] = []
var _array_sources: Array[SpotLight3D] = []

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Beam aperture audit requires an actual render window.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if "--without-aperture-guard" in args:
		var variant: Shader = Renderer.soft_intersection_shader()
		var marker := "feather = mix(feather, 1.0, release);"
		if not marker in variant.code:
			push_error("The installed shader does not contain the aperture protection rule.")
			quit(1)
			return
		variant.code = variant.code.replace(marker, "")
	var output := "user://beam-aperture-audit"
	for arg in args:
		if arg.begins_with("--out="): output = arg.trim_prefix("--out=")
	DirAccess.make_dir_recursive_absolute(output)
	root.mode = Window.MODE_WINDOWED
	root.size = Vector2i(640, 360)
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("#171923")
	root.add_child(world)
	_camera = Camera3D.new()
	_camera.fov = 49.0
	_camera.near = 0.01
	root.add_child(_camera)
	_camera.current = true
	_source = SpotLight3D.new()
	_source.light_energy = 0.0
	root.add_child(_source)
	_lens = _shape(CylinderMesh.new(), Color("#a6bacf"))
	_lens.rotation.x = PI * 0.5
	_lens.position.z = 0.018
	var housing := BoxMesh.new()
	housing.size = Vector3(0.34, 0.34, 0.2)
	_shape(housing, Color("#32394a")).position.z = 0.122
	var barrier := BoxMesh.new()
	barrier.size = Vector3(0.17, 0.46, 0.13)
	_obstacle = _shape(barrier, Color("#7d6a64"))
	_obstacle.position = Vector3(0.13, 0.0, -0.72)
	_obstacle.hide()
	if not "--timing-only" in args:
		var widths := [0.0, 0.05, 0.10, 0.50]
		for view: String in VIEWS:
			for width: float in widths:
				await _capture(output, "Wash", view, width)
		_obstacle.show()
		for width: float in widths:
			await _capture(output, "Wash", "oblique", width, "-obstacle")
		_obstacle.hide()
		for kind: String in TYPES:
			if kind != "Wash": await _capture(output, kind, "oblique", 0.50)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	var times: Array[float] = []
	_place_camera("oblique")
	_beam("Wash", 0.5)
	for frame in range(84):
		await RenderingServer.frame_post_draw
		var elapsed := RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid())
		if frame >= 24 and elapsed > 0.0: times.append(elapsed)
	print("BEAM_APERTURE_AUDIT ", JSON.stringify({"renderer": RenderingServer.get_video_adapter_name(),
		"render_timer_ms": times.reduce(func(sum: float, item: float) -> float: return sum + item, 0.0) / maxf(times.size(), 1),
		"draw_calls": root.get_render_info(Viewport.RENDER_INFO_TYPE_VISIBLE, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME)}))
	quit()

func _shape(mesh: Mesh, appearance: Color) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = appearance
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	root.add_child(instance)
	return instance

func _place_camera(view: String) -> void:
	_camera.position = VIEWS[view]
	_camera.look_at(Vector3(0.0, 0.02, -0.48))

func _beam(kind: String, width: float) -> void:
	var array_case := kind.begins_with("Array")
	var independent := kind == "ArrayIndividual"
	var radius := 0.15 if array_case else 0.10
	_lens.visible = not array_case
	if array_case and _array_sources.is_empty(): _make_array()
	for aperture in _array_lenses: aperture.visible = array_case
	var lens := _lens.mesh as CylinderMesh
	lens.top_radius = radius
	lens.bottom_radius = radius
	lens.height = 0.02
	if kind == "Gobo":
		var pattern := Image.create_empty(32, 32, false, Image.FORMAT_RGBA8)
		pattern.fill(Color.BLACK)
		pattern.fill_rect(Rect2i(5, 6, 21, 17), Color.WHITE)
		_source.set_meta("peraviz_gobo_texture", ImageTexture.create_from_image(pattern))
	elif _source.has_meta("peraviz_gobo_texture"):
		_source.remove_meta("peraviz_gobo_texture")
	_renderer.configure(_camera, {"beam_presentation": 1, "wash_intersection_width_m": width})
	var profile := {"beam_type": "Spot" if kind == "Gobo" else ("Wash" if array_case else kind),
		"beam_angle": 29.0, "profile_beam_angle": 29.0, "field_angle": 43.0, "beam_angle_explicit": true,
		"field_angle_explicit": true, "lens_radius": radius, "render_near_radius_m": radius, "rectangle_ratio": 1.6,
		"beam_visual_length_m": 3.2, "beam_range": 3.2, "scaled_intensity": 0.0 if independent else 26.0, "intensity_max": 50.0,
		"beam_color": Color("#75ddff"), "haze_density": 0.60, "gobo_scale": 0.8}
	_renderer.update_beam(_source, profile)
	if not _array_sources.is_empty():
		var member := profile.duplicate()
		member["lens_radius"] = 0.025
		member["render_near_radius_m"] = 0.025
		member["scaled_intensity"] = 26.0 / _array_sources.size() if independent else 0.0
		for source in _array_sources: _renderer.update_beam(source, member)

func _make_array() -> void:
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.025
	mesh.bottom_radius = 0.025
	mesh.height = 0.02
	for cell in range(7):
		var angle := TAU * float(cell) / 6.0
		var offset := Vector3.ZERO if cell == 0 else Vector3(cos(angle), sin(angle), 0.0) * 0.125
		var aperture := _shape(mesh, Color("#a6bacf"))
		aperture.rotation.x = PI * 0.5
		aperture.position = offset + Vector3.BACK * 0.018
		_array_lenses.append(aperture)
		var emitter := SpotLight3D.new()
		emitter.light_energy = 0.0
		root.add_child(emitter)
		emitter.position = offset
		_array_sources.append(emitter)

func _capture(output: String, kind: String, view: String, width: float, suffix: String = "") -> void:
	_place_camera(view)
	_beam(kind, width)
	for frame in range(3): await RenderingServer.frame_post_draw
	var filename := "%s-%s-%.2f%s.png" % [kind.to_lower(), view, width, suffix]
	root.get_texture().get_image().save_png(output.path_join(filename))
