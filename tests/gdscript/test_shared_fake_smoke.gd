extends SceneTree

const TestCase = preload("res://tests/gdscript/headless_test_case.gd")
const Smoke = preload("res://scripts/runtime/shared_fake_smoke.gd")
const Updates = preload("res://scripts/runtime/visual_settings_update.gd")
const Migration = preload("res://scripts/visual_settings_migration.gd")
var test = TestCase.new()

class MissingImprovedField extends Smoke:
	var attempts := 0
	func _load_improved_field() -> Image:
		attempts += 1
		return null

func _initialize() -> void: call_deferred("run")

func run() -> void:
	var smoke := Smoke.new()
	var settings: Dictionary = VisualSettingsWindow.DEFAULT_SETTINGS.duplicate()
	test.check(not settings.fake_smoke_enabled and settings.fake_smoke_field_mode == Smoke.FieldMode.PERFORMANCE,
		"New projects default to disabled Performance smoke")
	test.check(Smoke.VOLUME.get_size() == Vector2i(32, 1024) and Smoke.VOLUME.get_data().size() == 32768,
		"Legacy preserves the original 32 cubed density data")
	for key in Smoke.KEYS:
		test.check(settings[key] == Smoke.DEFAULTS[key], "UI and application smoke defaults agree: " + key)
		test.check(not Updates.structural({key:settings[key]}) and not Updates.refresh_shaft_optics({key:settings[key]}),
			"Smoke settings preserve existing optical resources: " + key)
	_check_resource(smoke)
	smoke.apply(settings)
	test.check(smoke.diagnostics().atmosphere_texture_count == 0 and not smoke.diagnostics().atmosphere_animation_active,
		"Disabled startup allocates no atmospheric texture and has no motion")
	settings.fake_smoke_enabled = true
	settings.fake_smoke_variation = 0.0
	smoke.apply(settings)
	test.check(smoke.diagnostics().atmosphere_texture_count == 0 and smoke.diagnostics().atmosphere_sampling_budget == 0,
		"Uniform smoke skips texture creation and sampling")
	settings.fake_smoke_variation = 0.35
	settings.fake_smoke_wind_speed = 0.0
	settings.fake_smoke_animation_speed = 0.0
	smoke.apply(settings)
	var improved: ImageTexture3D = smoke._improved
	test.check(improved != null and improved.get_width() == 64 and improved.get_depth() == 64 and improved.has_mipmaps(),
		"First sampled Performance frame acquires one mipmapped 64 cubed texture")
	test.check(smoke.diagnostics().atmosphere_sampling_budget == 1 and not smoke.diagnostics().atmosphere_animation_active,
		"Static Performance smoke has a single lookup")
	settings.fake_smoke_field_mode = Smoke.FieldMode.LEGACY
	smoke.apply(settings)
	var legacy: ImageTexture3D = smoke._legacy
	test.check(legacy != null and legacy.get_depth() == 32 and not legacy.has_mipmaps(), "Legacy uses the original non-mipmapped volume")
	settings.fake_smoke_field_mode = Smoke.FieldMode.ENHANCED
	settings.fake_smoke_turbulence = 0.65
	smoke.apply(settings)
	test.check(smoke._improved == improved and smoke._legacy == legacy and smoke._bound_texture == improved,
		"Enhanced reuses the improved texture while retaining one Legacy texture")
	test.check(smoke.diagnostics().atmosphere_sampling_budget == 2 and smoke.diagnostics().atmosphere_animation_active,
		"Enhanced turbulence evolves even when wind and rise are zero")
	settings.fake_smoke_turbulence = 0.0
	smoke.apply(settings)
	test.check(not smoke.diagnostics().atmosphere_animation_active, "All zero motion settings freeze Enhanced")
	_check_motion_and_settings()
	var window := VisualSettingsWindow.new()
	root.add_child(window)
	await process_frame
	window.configure(settings)
	var panel = window._fake_smoke_panel
	test.check(panel._controls.fake_smoke_enabled.selected == 1 and panel._controls.fake_smoke_field_mode.selected == 2,
		"Smoke panel displays the restored enabled state and field mode")
	test.check(panel._controls.fake_smoke_turbulence.get_parent().visible, "Enhanced exposes Turbulence")
	window.configure({"fake_smoke_scale_m": [], "fake_smoke_enabled": "invalid"})
	test.check(panel._controls.fake_smoke_scale_m.value == Smoke.DEFAULTS.fake_smoke_scale_m
		and panel._controls.fake_smoke_enabled.selected == 0, "Invalid legacy values restore safe panel controls")
	window._on_reset_pressed()
	test.check(not window._settings.fake_smoke_enabled and window._settings.fake_smoke_field_mode == Smoke.FieldMode.PERFORMANCE
		and not panel._controls.fake_smoke_turbulence.get_parent().visible, "Reset restores disabled Performance and hides Turbulence")
	window.free()
	smoke.release()
	smoke.release()
	test.check(smoke.diagnostics().atmosphere_texture_count == 0, "Application cleanup is idempotent and releases both textures")
	var unavailable := MissingImprovedField.new()
	for i in 2: unavailable.apply(settings)
	test.check(unavailable.attempts == 1 and unavailable._mode == Smoke.FieldMode.LEGACY and unavailable._enabled,
		"Unavailable improved field falls back once and retains usable Legacy smoke")
	unavailable.release()
	test.finish(self)

func _check_resource(smoke: RefCounted) -> void:
	var atlas: Image = smoke._load_improved_field()
	if atlas == null:
		test.check(false, "Committed atmospheric density atlas loads")
		return
	test.check(atlas.get_size() == Vector2i(64, 4682) and atlas.get_format() == Image.FORMAT_L8, "Multiscale base and mip levels use linear L8 data")
	var data := atlas.get_data()
	var hash_context := HashingContext.new()
	hash_context.start(HashingContext.HASH_SHA256)
	hash_context.update(data)
	test.check(hash_context.finish().hex_encode() == "15e9ed4c148246ddfbe89d627af3623156514632d2fb96ab11e6a67853cead83",
		"Pinned generator's deterministic density bytes are preserved")
	var total := 0.0
	for i in 64 ** 3: total += data[i]
	test.check_close(total / (64 ** 3 * 255.0), 0.5134344, 0.0001, "Improved base mean matches Legacy")
	# The wrap step should look like an ordinary neighbour step on all three axes.
	for axis_stride: int in [1, 64, 4096]:
		var edge := 0.0
		var inner := 0.0
		for i in 64 ** 3:
			var coordinate := (i / float(axis_stride))
			if floori(coordinate) % 64 != 0: continue
			edge += abs(data[i] - data[i + 63 * axis_stride])
			inner += abs(data[i] - data[i + axis_stride])
		test.check(edge < 1.5 * inner, "Periodic interpolation crosses this atlas boundary without a density discontinuity")

func _check_motion_and_settings() -> void:
	var period := 3600.0
	var rate := Smoke.periodic_rate(Vector3(0.0071, -0.0243, 0.1435), period)
	var end := rate * period
	test.check(end.distance_to(end.round()) < 0.0001, "Each translated component wraps after a whole number of tiles")
	test.check(rate.distance_to(Vector3(0.0071, -0.0243, 0.1435)) < 0.0003, "Velocity quantization is bounded")
	test.check(Smoke.periodic_rate(Vector3.ZERO, period) == Vector3.ZERO, "Zero wind remains exact")
	test.check(Migration.migrate_saved({}).fake_smoke_field_mode == Smoke.FieldMode.LEGACY, "Old projects restore the original field")
	var saved := Migration.migrate_saved({"fake_smoke_field_mode": 2.0, "fake_smoke_turbulence": 0.0, "fake_smoke_wind_speed": 0.0})
	test.check(saved.fake_smoke_field_mode == Smoke.FieldMode.ENHANCED and saved.fake_smoke_turbulence == 0.0 and saved.fake_smoke_wind_speed == 0.0,
		"Serialized integer identifiers and explicit zero values survive restoration")
	var invalid := Migration.migrate_saved({"fake_smoke_field_mode": "future", "fake_smoke_turbulence": INF})
	test.check(invalid.fake_smoke_field_mode == Smoke.FieldMode.LEGACY and invalid.fake_smoke_turbulence == Smoke.DEFAULTS.fake_smoke_turbulence,
		"Unknown mode and non-finite turbulence fall back safely")
	test.check(Smoke.turbulence_value(-1) == 0.0 and Smoke.turbulence_value(5) == 1.0, "Finite turbulence clamps to the UI range")
