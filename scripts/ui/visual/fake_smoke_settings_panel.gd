@tool
extends "res://scripts/ui/visual/renderer_settings_panel.gd"

signal manage_local_atmosphere

const LOCAL = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const EXTINCTION = preload("res://scripts/runtime/atmospheric_extinction.gd")
const SMOKE = preload("res://scripts/runtime/shared_fake_smoke.gd")
const MODE_KEY := "fake_smoke_field_mode"
const TURBULENCE_KEY := "fake_smoke_turbulence"
const QUALITY_KEY := "fake_smoke_sampling_quality"
const SCATTERING_KEY := "fake_smoke_directional_scattering_enabled"
const ANISOTROPY_KEY := "fake_smoke_anisotropy"

var _visibility_reference: Label
var _local_surface := false
var _local_status: Label
var _extinction_settings: Dictionary = {}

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

	_add_option_row(tr("Sampling Quality"), QUALITY_KEY, [tr("Single Sample"), tr("Balanced"), tr("High")])
	_add_option_row(tr("Directional Scattering"), SCATTERING_KEY, [tr("Disabled"), tr("Enabled")], [false, true])
	_add_slider_row(tr("Anisotropy"), ANISOTROPY_KEY, 0.0, 0.6, 0.01)
	_controls[QUALITY_KEY].tooltip_text = tr("Controls how many positions are evaluated along a visible beam. Balanced uses up to two and High uses up to three.")
	_controls[SCATTERING_KEY].tooltip_text = tr("Varies perceived shaft intensity with viewing angle. Light aimed toward the viewer brightens.")
	_controls[ANISOTROPY_KEY].tooltip_text = tr("Controls preference for forward scattering. Zero is neutral.")
	_controls[MODE_KEY].tooltip_text = tr("Legacy recreates the original field. Performance samples the multiscale field once. Enhanced samples an additional moving layer and uses more GPU time.")
	_controls["fake_smoke_density"].tooltip_text = tr("Sets the overall density modulation of visible shafts.")
	_controls["fake_smoke_variation"].tooltip_text = tr("Sets the contrast between denser and thinner parts of the field.")
	_controls["fake_smoke_scale_m"].tooltip_text = tr("Sets the size of the repeating volume in world metres.")
	_controls[TURBULENCE_KEY].tooltip_text = tr("Deforms the detail layer over time in Enhanced mode, even with still air.")
	_controls["fake_smoke_wind_direction_deg"].tooltip_text = tr("Sets the horizontal direction of atmospheric movement.")
	_controls["fake_smoke_wind_speed"].tooltip_text = tr("Sets the horizontal speed of atmospheric movement.")
	_controls[MODE_KEY].item_selected.connect(_sync_mode)
	_controls[SCATTERING_KEY].item_selected.connect(_sync_scattering)
	add_child(HSeparator.new())
	_add_option_row(tr("Atmospheric Extinction"), EXTINCTION.ENABLED, [tr("Disabled"), tr("Enabled")], [false, true])
	_add_slider_row(tr("Extinction (m⁻¹)"), EXTINCTION.COEFFICIENT, 0.0, EXTINCTION.MAX_COEFFICIENT, 0.001)
	_add_slider_row(tr("Ambient atmosphere"), EXTINCTION.AMBIENT, 0.0, 1.0, 0.01)
	_controls[EXTINCTION.ENABLED].tooltip_text = tr("Forward+ and Vector Prism. While active, replaces Ambient fog density and native volumetric fog. Independent of Atmospheric Smoke.")
	_controls[EXTINCTION.AMBIENT].tooltip_text = tr("Scales atmospheric light by the current environment ambient light. Zero ambient stops airlight. Native light scattering requires native volumetric fog.")
	_visibility_reference = Label.new()
	add_child(_visibility_reference)
	add_child(HSeparator.new())
	_local_status = Label.new()
	_local_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_local_status)
	var manage := Button.new()
	manage.text = tr("Manage atmosphere volumes…")
	manage.pressed.connect(func() -> void: manage_local_atmosphere.emit())
	add_child(manage)
	_controls[EXTINCTION.ENABLED].item_selected.connect(func(_index: int) -> void: _sync_extinction())
	_controls[EXTINCTION.COEFFICIENT].value_changed.connect(func(_value: float) -> void: _sync_extinction())
	_sync_mode(SMOKE.DEFAULTS[MODE_KEY])
	_sync_scattering(0)
	set_advanced_mode(false)

func apply_settings(settings: Dictionary) -> void:
	# Programmatic restoration must not emit a second settings transaction.
	for key in _controls:
		var control: Control = _controls[key]
		if control is HSlider:
			control.set_value_no_signal(SMOKE.bounded_value(settings.get(key), SMOKE.DEFAULTS.get(key, EXTINCTION.DEFAULTS.get(key)), control.min_value, control.max_value))
	var enabled: Variant = settings.get("fake_smoke_enabled", SMOKE.DEFAULTS.fake_smoke_enabled)
	(_controls["fake_smoke_enabled"] as OptionButton).select(int(enabled is bool and enabled))
	var mode := SMOKE.mode_value(settings.get(MODE_KEY, SMOKE.DEFAULTS[MODE_KEY]))
	(_controls[MODE_KEY] as OptionButton).select(mode)
	_sync_mode(mode)
	(_controls[QUALITY_KEY] as OptionButton).select(SMOKE.quality_value(settings.get(QUALITY_KEY)))
	var scattering := int(SMOKE.scattering_enabled(settings.get(SCATTERING_KEY)))
	(_controls[SCATTERING_KEY] as OptionButton).select(scattering)
	_sync_scattering(scattering)
	sync_local_atmosphere(settings.get(LOCAL.KEY, LOCAL.DEFAULTS))
	_extinction_settings = settings
	(_controls[EXTINCTION.ENABLED] as OptionButton).select(int(settings.get(EXTINCTION.ENABLED, false) == true))
	_sync_extinction()
	_update_value_labels()

func _sync_extinction() -> void:
	var enabled := (_controls[EXTINCTION.ENABLED] as OptionButton).selected == 1
	var coefficient := (_controls[EXTINCTION.COEFFICIENT] as HSlider).value
	var fallback := EXTINCTION.fallback_reason(_extinction_settings, RenderingServer.get_current_rendering_method())
	(_controls[EXTINCTION.COEFFICIENT] as HSlider).editable = enabled
	(_controls[EXTINCTION.AMBIENT] as HSlider).editable = enabled or _local_surface
	if _local_surface and not enabled:
		_visibility_reference.text = tr("Local surface extinction requested. Ambient atmosphere affects local fog.")
	elif not enabled:
		_visibility_reference.text = tr("Legacy fog settings apply.")
	elif coefficient == 0.0:
		_visibility_reference.text = tr("100% transmission. Legacy fog settings apply.")
	elif not fallback.is_empty():
		_visibility_reference.text = tr("Extinction requires Forward+ and Vector Prism.")
	else:
		_visibility_reference.text = tr("Transmission at 20 m: %.0f%%") % (100.0 * EXTINCTION.transmission(coefficient, 20.0))

func _sync_mode(mode: int) -> void:
	_controls[TURBULENCE_KEY].get_parent().visible = mode == SMOKE.FieldMode.ENHANCED

func _sync_scattering(selected: int) -> void:
	(_controls[ANISOTROPY_KEY] as HSlider).editable = selected == 1

func _is_advanced(key: String) -> bool:
	return key in [SCATTERING_KEY, ANISOTROPY_KEY]

func sync_local_atmosphere(local: Dictionary) -> void:
	_local_surface = LOCAL.effective_regions(local).any(func(row: Dictionary) -> bool: return LOCAL.visible_surface(local, row))
	_sync_extinction()
	_local_status.text = tr("Local atmosphere · %d saved regions · up to %d active") % [local.regions.size(), LOCAL.MAX_ACTIVE]
