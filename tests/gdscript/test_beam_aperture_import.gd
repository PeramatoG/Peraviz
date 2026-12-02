extends SceneTree

const Aperture = preload("res://scripts/beam_geometry_calculator.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")

var test = TestCase.new()

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var source := ProjectSettings.globalize_path("user://beam-aperture-%d.mvr" % OS.get_process_id())
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_beam_aperture_fixture.py")
	test.check(OS.execute("python3", PackedStringArray([generator, source])) == 0, "Generate aperture provenance fixtures")
	var loader: Node = load("res://test.tscn").instantiate()
	root.add_child(loader)
	var result: Dictionary = await loader._load_mvr_scene(source, "mvr", false)
	test.check(result.ok, "Open aperture fixture in production runtime")
	if result.ok: await _check_import(loader)
	loader._clear_scene()
	loader.free()
	DirAccess.remove_absolute(source)
	test.finish(self)

func _check_import(loader: Node) -> void:
	var records: Dictionary = loader._native_target_registry._beam_output_records_by_id
	var expected := {
		"Spot": ["explicit", "0.025", true],
		"Wash": ["gdtf-default", "", true],
		"Fresnel": ["explicit", "0", false],
		"PC": ["explicit", "-0.012", false],
		"Rectangle": ["explicit", "0.075", true],
		"Malformed": ["malformed", "0.05mm", false],
		"Nonfinite": ["explicit", "NaN", false],
	}
	var checked := 0
	var radius_by_light := {}
	for record: Dictionary in records.values():
		var profile: Dictionary = record.beam_optical_profile
		var token: String = profile.get("beam_radius_raw", "")
		var beam_type: String = profile.beam_type
		if beam_type in ["Glow", "None"]:
			test.check(not profile.has_projected_beam, "Emission-only geometry has no projecting aperture")
			continue
		var fixture_type := "Malformed" if token == "0.05mm" else ("Nonfinite" if token == "NaN" else beam_type)
		test.check(expected.has(fixture_type), "Imported beam has a known provenance case")
		if not expected.has(fixture_type): continue
		checked += 1
		var reference: Array = expected[fixture_type]
		test.check(profile.beam_radius_source == reference[0] and token == reference[1], "Native aperture %s expects %s, got %s (%s)" % [fixture_type, reference, token, profile.beam_radius_source])
		for light: SpotLight3D in record.emitter_anchors:
			var resolved: Dictionary = light.get_meta(Aperture.APERTURE_META)
			var params: Dictionary = light.get_meta("peraviz_beam_last_params")
			test.check(resolved.official_beam_radius_valid == reference[2] and is_equal_approx(params.lens_radius, resolved.render_near_radius_m),
				"Native binding consumes the resolved aperture")
			if reference[2]:
				test.check(is_equal_approx(resolved.render_near_radius_m, profile.official_beam_radius_m), "Valid GDTF aperture stays authoritative")
			radius_by_light[light] = resolved.render_near_radius_m
	test.check(checked == expected.size(), "All valid and invalid projecting cases reach the runtime")
	loader._apply_visual_settings({"beam_render_mode": 1})
	await process_frame
	for light: SpotLight3D in radius_by_light:
		var aperture: Dictionary = light.get_meta(Aperture.APERTURE_META)
		test.check(aperture.render_near_radius_m == radius_by_light[light], "Changing the renderer retains the resolved aperture")
