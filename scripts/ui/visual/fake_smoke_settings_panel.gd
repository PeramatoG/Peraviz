@tool
extends "res://scripts/ui/visual/renderer_settings_panel.gd"

const SMOKE = preload("res://scripts/runtime/shared_fake_smoke.gd")
const MODE_KEY := "fake_smoke_field_mode"
const TURBULENCE_KEY := "fake_smoke_turbulence"

func _build_ui() -> void:
	add_theme_constant_override("separation", 10)
	_add_option_row(tr("Atmospheric Smoke"), "fake_smoke_enabled", [tr("Disabled"), tr("Enabled")], [false, true])
	_add_option_row(tr("Field Mode"), MODE_KEY, [tr("Legacy"), tr("Performance"), tr("Enhanced")])
	_add_slider_row(tr("Density"), "fake_smoke_density", 0.0, 2.0, 0.01)
	_add_slider_row(tr("Variation"), "fake_smoke_variation", 0.0, 1.0, 0.01)
	_add_slider_row(tr("Structure scale (m)"), "fake_smoke_scale_m", 2.0, 40.0, 0.1)
	_add_slider_row(tr("Turbulence (0–1)"), TURBULENCE_KEY, 0.0, 1.0, 0.01)
	_add_slider_row(tr("Vertical rise (m/s)"), "fake_smoke_animation_speed", 0.0, 0.5, 0.01)
	_add_slider_row(tr("Wind direction (°)"), "fake_smoke_wind_direction_deg", 0.0, 360.0, 1.0)
	_add_slider_row(tr("Wind speed (m/s)"), "fake_smoke_wind_speed", 0.0, 2.0, 0.01)

	_controls[MODE_KEY].tooltip_text = tr("Legacy recreates the original field. Performance samples the multiscale field once. Enhanced samples an additional moving layer and uses more GPU time.")
	_controls["fake_smoke_density"].tooltip_text = tr("Sets the overall density modulation of visible shafts.")
	_controls["fake_smoke_variation"].tooltip_text = tr("Sets the contrast between denser and thinner parts of the field.")
	_controls["fake_smoke_scale_m"].tooltip_text = tr("Sets the size of the repeating volume in world metres.")
	_controls[TURBULENCE_KEY].tooltip_text = tr("Deforms the detail layer over time in Enhanced mode, even with still air.")
	_controls["fake_smoke_wind_direction_deg"].tooltip_text = tr("Sets the horizontal direction of atmospheric movement.")
	_controls["fake_smoke_wind_speed"].tooltip_text = tr("Sets the horizontal speed of atmospheric movement.")
	_controls[MODE_KEY].item_selected.connect(_sync_mode)
	_sync_mode(SMOKE.FieldMode.PERFORMANCE)

func apply_settings(settings: Dictionary) -> void:
	# Programmatic restoration must not emit a second settings transaction.
	for key in _controls:
		var control: Control = _controls[key]
		if control is HSlider:
			control.set_value_no_signal(SMOKE.bounded_value(settings.get(key), SMOKE.DEFAULTS[key], control.min_value, control.max_value))
	var enabled: Variant = settings.get("fake_smoke_enabled", false)
	(_controls["fake_smoke_enabled"] as OptionButton).select(int(enabled is bool and enabled))
	var mode := SMOKE.mode_value(settings.get(MODE_KEY, SMOKE.DEFAULTS[MODE_KEY]))
	(_controls[MODE_KEY] as OptionButton).select(mode)
	_sync_mode(mode)
	_update_value_labels()

func _sync_mode(mode: int) -> void:
	_controls[TURBULENCE_KEY].get_parent().visible = mode == SMOKE.FieldMode.ENHANCED

func _is_advanced(_key: String) -> bool:
	return false
