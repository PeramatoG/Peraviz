@tool
extends Window

class_name VisualSettingsWindow

signal manage_local_atmosphere
signal project_dmx_reset
const AppearanceProfiles = preload("res://scripts/rendering/appearance_profiles.gd")

signal settings_changed(settings: Dictionary)

const VisualSettingsMigration = preload("res://scripts/visual_settings_migration.gd")
const GoboShakeLimitsScript = preload("res://scripts/gobo_shake_limits.gd")
const UiVisibilityPolicyScript = preload("res://scripts/ui/ui_visibility_policy.gd")
const RendererSettingsPanelScript = preload("res://scripts/ui/visual/renderer_settings_panel.gd")
const EnvironmentSettingsPanelScript = preload("res://scripts/ui/visual/environment_settings_panel.gd")
const DebugGoboSettingsPanelScript = preload("res://scripts/ui/visual/debug_gobo_settings_panel.gd")
const BeamPresentationOptionsScript = preload("res://scripts/ui/visual/beam_presentation_options.gd")
const CUSTOM_PRESET_NAME := "Modified settings"

const LOCAL_ATMOSPHERE = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const EXTINCTION = preload("res://scripts/runtime/atmospheric_extinction.gd")
const SMOKE_DEFAULTS := preload("res://scripts/runtime/shared_fake_smoke.gd").DEFAULTS

const DEFAULT_SETTINGS := {
	LOCAL_ATMOSPHERE.KEY: LOCAL_ATMOSPHERE.DEFAULTS,
	EXTINCTION.ENABLED: EXTINCTION.DEFAULTS[EXTINCTION.ENABLED],
	EXTINCTION.COEFFICIENT: EXTINCTION.DEFAULTS[EXTINCTION.COEFFICIENT],
	EXTINCTION.AMBIENT: EXTINCTION.DEFAULTS[EXTINCTION.AMBIENT],
	"fake_smoke_enabled": SMOKE_DEFAULTS.fake_smoke_enabled,
	"fake_smoke_density": SMOKE_DEFAULTS.fake_smoke_density,
	"fake_smoke_variation": SMOKE_DEFAULTS.fake_smoke_variation,
	"fake_smoke_scale_m": SMOKE_DEFAULTS.fake_smoke_scale_m,
	"fake_smoke_animation_speed": SMOKE_DEFAULTS.fake_smoke_animation_speed,
	"fake_smoke_wind_direction_deg": SMOKE_DEFAULTS.fake_smoke_wind_direction_deg,
	"fake_smoke_wind_speed": SMOKE_DEFAULTS.fake_smoke_wind_speed,
	"fake_smoke_field_mode": SMOKE_DEFAULTS.fake_smoke_field_mode,
	"fake_smoke_turbulence": SMOKE_DEFAULTS.fake_smoke_turbulence,
	"fake_smoke_sampling_quality": SMOKE_DEFAULTS.fake_smoke_sampling_quality,
	"fake_smoke_directional_scattering_enabled": SMOKE_DEFAULTS.fake_smoke_directional_scattering_enabled,
	"fake_smoke_anisotropy": SMOKE_DEFAULTS.fake_smoke_anisotropy,

	"ambient_multiplier": 0.08,
	"spot_multiplier": 1.0,
	"footprint_multiplier": 0.6,
	"beam_multiplier": 20.0,
	"lens_emission_multiplier": 1.0,
	"bloom_multiplier": 0.0,
	"beam_render_mode": 0,
	"enable_realtime_spotlights": false,
	"beam_presentation": 1,
	"footprint_backend": "custom",
	"footprint_max_range": 40.0,
	"beam_haze_density": 0.17,
	"beam_anisotropy": 0.62,
	"beam_noise_amount": 0.06,
	"beam_noise_scale": 1.4,
	"beam_softness": 0.32,
	"wash_intersection_width_m": 0.5,
	"beam_radial_falloff": 1.0,
	"beam_longitudinal_falloff": 1.0,
	"haze_density_multiplier": 0.22,
	"footprint_softness": 0.10,
	"gobo_scale": 1.0,
	"gobo_rotation_deg": 0.0,
	"beam_gobo_alignment_rotation_deg": 0.0,
	"beam_gobo_mirror_x": true,
	"beam_gobo_mirror_z": false,
	"lens_offset_m": 0.0,
	"near_offset": 0.0,
	"lens_shift_x": 0.0,
	"lens_shift_y": 0.0,
	"beam_debug_optics": false,
	"ambient_fog_density": 0.0,
	"volumetric_fog_density": 0.0,
	"shared_haze_density": 0.015,
	"shared_haze_margin": 5.0,
	"volumetric_fog_length": 110.0,
	"volumetric_fog_fade": 0.02,
	"light_volumetric_fog_energy": 12.0,
	"use_native_fog_projector_gobos": true,
	"background_color": Color(0.129412, 0.137255, 0.156863, 1.0),
	"environment_enabled": true,
	"environment_use_continuous_cycle": false,
	"environment_current_preset": 1,
	"environment_time_of_day": 0.4,
	"environment_auto_advance": false,
	"environment_cycle_speed": 0.02,
	"environment_allow_blackout_night": true,
	"environment_day_light_intensity": 0.7,
	"environment_dusk_light_intensity": 0.18,
	"environment_night_light_intensity": 0.02,
	"environment_moon_light_intensity": 0.012,
	"environment_ambient_energy_day": 0.08,
	"environment_ambient_energy_night": 0.008,
	"environment_horizon_warmth": 0.6,
	"environment_horizon_intensity": 1.0,
	"gobo_debug_override_enabled": false,
	"gobo_debug_comparison_mode": 0,
	"gobo_debug_shake_enabled": false,
	"gobo_debug_shake_amplitude_deg": GoboShakeLimitsScript.DEFAULT_DEBUG_SHAKE_AMPLITUDE_DEG,
	"gobo_debug_shake_frequency_hz": 1.0,
	"gobo_debug_shake_waveform": 0,
}

const OPTICAL_PRESET_KEYS := [
	"beam_presentation", "beam_render_mode", "footprint_backend", "enable_realtime_spotlights",
	"wash_intersection_width_m", "lens_emission_multiplier", "beam_multiplier", "footprint_multiplier", "footprint_softness", "footprint_max_range",
	"beam_softness", "beam_radial_falloff", "beam_longitudinal_falloff", "haze_density_multiplier",
]

const QUICK_PRESETS := {
	"Shared Haze": {
		"beam_presentation": 0,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 1.0,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 350.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
	"Vector Prism": {
		"beam_presentation": 1,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 1.0,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 0.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
	"Vector Prism + Custom Footprints": {
		"beam_presentation": 1,
		"lens_emission_multiplier": 1.0,
		"beam_render_mode": 0,
		"footprint_backend": "custom",
		"enable_realtime_spotlights": false,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 0.6,
		"footprint_softness": 0.10,
		"footprint_max_range": 40.0,
		"beam_softness": 0.32,
		"wash_intersection_width_m": 0.5,
		"beam_radial_falloff": 1.0,
		"beam_longitudinal_falloff": 1.0,
		"haze_density_multiplier": 0.22,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 12.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
	"Vector Prism + Native Footprints": {
		"beam_presentation": 1,
		"lens_emission_multiplier": 1.0,
		"beam_render_mode": 0,
		"footprint_backend": "native",
		"enable_realtime_spotlights": false,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 0.6,
		"footprint_softness": 0.10,
		"footprint_max_range": 40.0,
		"beam_softness": 0.32,
		"wash_intersection_width_m": 0.5,
		"beam_radial_falloff": 1.0,
		"beam_longitudinal_falloff": 1.0,
		"haze_density_multiplier": 0.22,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 0.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
	"Shared Haze + Gobo Shadow": {
		"beam_presentation": 2,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 1.0,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 500.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
	"Shader Beam Proxy": {
		"beam_presentation": 3,
		"beam_multiplier": 20.0,
		"spot_multiplier": 1.0,
		"footprint_multiplier": 1.0,
		"bloom_multiplier": 0.0,
		"volumetric_fog_density": 0.0,
		"volumetric_fog_length": 110.0,
		"light_volumetric_fog_energy": 0.0,
		"shared_haze_density": 0.015,
		"shared_haze_margin": 5.0,
		"environment_current_preset": 1,
	},
}

var _settings: Dictionary = DEFAULT_SETTINGS.duplicate(true)
var _ui_visibility_policy = UiVisibilityPolicyScript
var _fake_smoke_panel: RendererSettingsPanel
var _tabs: TabContainer
var _preset_option: OptionButton
var _backend_status: Label
var _applying_controls: bool = false
var _dmx_policy_panel: Control
var _advanced_mode_toggle: CheckBox
var _renderer_panel: RendererSettingsPanel
var _environment_panel: EnvironmentSettingsPanel
var _debug_panel: DebugGoboSettingsPanel

func _init() -> void:
	title = "Visual Settings"
	size = Vector2i(620, 760)
	unresizable = false

func _ready() -> void:
	preload("res://scripts/ui/window_modes.gd").install_escape(self)
	close_requested.connect(_on_close_requested)
	_build_ui()
	_apply_settings_to_controls()

var _appearance: RefCounted
var _displayed_haze := ""

func bind_appearance(appearance: RefCounted, clock: DayNightEnvironmentController) -> void:
	_appearance = appearance
	_appearance.changed.connect(_sync_appearance)
	clock.ambient_changed.connect(func() -> void:
		if visible: _environment_panel.sync_appearance(_appearance.profile, _appearance.ambient(), _appearance.has_custom_cycle()))
	_sync_appearance()

func bind_performance(service: RefCounted) -> void:
	var panel = preload("res://scripts/ui/visual/performance_panel.gd").new()
	_tabs.add_child(panel)
	panel.configure(service)
	var indication := Label.new()
	indication.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_backend_status.get_parent().add_child(indication)
	_backend_status.get_parent().move_child(indication, _backend_status.get_index() + 1)
	var refresh := func() -> void:
		var state: Dictionary = service.snapshot()
		var restrictions: PackedStringArray = []
		for key in state.get("parameters", {}):
			var row: Dictionary = state.parameters[key]
			if row.authored != row.effective and panel.Registry.PARAMETERS[key].has("key"):
				restrictions.append("%s · %s (%s)" % [panel.Registry.PARAMETERS[key].label, panel._format(key, row.effective), preload("res://scripts/ui/visual/performance_panel.gd").reason_label(row.source)])
		indication.visible = not restrictions.is_empty()
		indication.text = tr("Local restrictions apply. See effective values in Performance.")
		indication.tooltip_text = "\n".join(restrictions)
	service.snapshot_changed.connect(refresh)
	refresh.call()

func _sync_appearance() -> void:
	if _appearance == null or _environment_panel == null: return
	_environment_panel.sync_appearance(_appearance.profile, _appearance.ambient(), _appearance.has_custom_cycle())
	var values := {}
	var key: String = _appearance.haze_key()
	if _displayed_haze != key and not _displayed_haze.is_empty():
		values[_displayed_haze] = _settings[_displayed_haze]
	if not key.is_empty(): values[key] = _appearance.haze_value(key)
	_displayed_haze = key
	for gain_key in AppearanceProfiles.GAINS: values[gain_key] = _appearance.gain(gain_key)
	_renderer_panel.sync_sliders(values)

func sync_local_atmosphere(settings: Dictionary) -> void:
	_settings[LOCAL_ATMOSPHERE.KEY] = settings
	if is_node_ready(): _fake_smoke_panel.sync_local_atmosphere(settings)

func configure(initial_settings: Dictionary) -> void:
	initial_settings = VisualSettingsMigration.migrate(initial_settings)
	if initial_settings.is_empty():
		return
	for key in DEFAULT_SETTINGS.keys():
		if initial_settings.has(key):
			_settings[key] = initial_settings[key]
	if is_node_ready():
		_apply_settings_to_controls()

func set_ui_visibility_policy(policy_script: Variant) -> void:
	if policy_script != null:
		_ui_visibility_policy = policy_script
	if is_node_ready() and _debug_panel != null:
		_debug_panel.visible = _is_debug_visible()

func popup_settings() -> void:
	_sync_appearance()
	popup_centered()
	grab_focus()

func _build_ui() -> void:
	var root: MarginContainer = MarginContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("margin_left", 12)
	root.add_theme_constant_override("margin_top", 12)
	root.add_theme_constant_override("margin_right", 12)
	root.add_theme_constant_override("margin_bottom", 12)
	add_child(root)

	var layout: VBoxContainer = VBoxContainer.new()
	layout.set_anchors_preset(Control.PRESET_FULL_RECT)
	layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_theme_constant_override("separation", 10)
	root.add_child(layout)

	var mode_row: HBoxContainer = HBoxContainer.new()
	layout.add_child(mode_row)

	_advanced_mode_toggle = CheckBox.new()
	_advanced_mode_toggle.text = "Advanced mode"
	_advanced_mode_toggle.button_pressed = false
	_advanced_mode_toggle.toggled.connect(_on_advanced_mode_toggled)
	mode_row.add_child(_advanced_mode_toggle)

	var preset_row := HBoxContainer.new()
	preset_row.add_theme_constant_override("separation", 8)
	layout.add_child(preset_row)
	var presets_label := Label.new()
	presets_label.text = "Quick preset"
	preset_row.add_child(presets_label)
	_preset_option = OptionButton.new()
	_preset_option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for preset_name in BeamPresentationOptionsScript.PRESET_NAMES:
		_preset_option.add_item(preset_name)
	_preset_option.add_item(CUSTOM_PRESET_NAME)
	_preset_option.select(BeamPresentationOptionsScript.PRESET_NAMES.find("Vector Prism + Custom Footprints"))
	_preset_option.item_selected.connect(func(index: int) -> void:
		if index >= BeamPresentationOptionsScript.PRESET_NAMES.size():
			return
		_apply_quick_preset(BeamPresentationOptionsScript.PRESET_NAMES[index])
	)
	_preset_option.tooltip_text = "Modified settings means no exact preset match. It does not change the footprint backend."
	preset_row.add_child(_preset_option)
	_backend_status = Label.new()
	_backend_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(_backend_status)

	_tabs = TabContainer.new()
	_tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	layout.add_child(_tabs)

	_renderer_panel = RendererSettingsPanelScript.new()
	_renderer_panel.name = "Graphics and Beams"
	_renderer_panel.setting_changed.connect(_on_panel_setting_changed)
	_tabs.add_child(_renderer_panel)

	_environment_panel = EnvironmentSettingsPanelScript.new()
	_environment_panel.name = "Environment"
	_environment_panel.setting_changed.connect(_on_panel_setting_changed)
	_tabs.add_child(_environment_panel)

	_debug_panel = DebugGoboSettingsPanelScript.new()
	_debug_panel.name = "Diagnostics"
	_debug_panel.setting_changed.connect(_on_panel_setting_changed)
	_debug_panel.visible = _is_debug_visible()
	_tabs.add_child(_debug_panel)

	_fake_smoke_panel = preload("res://scripts/ui/visual/fake_smoke_settings_panel.gd").new()
	_fake_smoke_panel.name = tr("Atmospheric Smoke")
	_fake_smoke_panel.setting_changed.connect(_on_panel_setting_changed)
	_fake_smoke_panel.manage_local_atmosphere.connect(func() -> void: manage_local_atmosphere.emit())
	_tabs.add_child(_fake_smoke_panel)

	var actions_row: HBoxContainer = HBoxContainer.new()
	actions_row.alignment = BoxContainer.ALIGNMENT_END
	layout.add_child(actions_row)

	var reset_button: Button = Button.new()
	reset_button.text = "Reset project visual settings"
	reset_button.pressed.connect(_on_reset_pressed)
	actions_row.add_child(reset_button)

func _apply_settings_to_controls() -> void:
	_applying_controls = true
	if _fake_smoke_panel != null: _fake_smoke_panel.apply_settings(_settings)
	if _renderer_panel != null:
		_renderer_panel.apply_settings(_settings)
	if _environment_panel != null:
		_environment_panel.apply_settings(_settings)
	if _debug_panel != null:
		_debug_panel.apply_settings(_settings)
	_applying_controls = false
	_apply_mode_to_panels()
	_sync_quick_preset_selection()
	_sync_appearance()

func _sync_quick_preset_selection() -> void:
	if _backend_status != null:
		_backend_status.text = "Footprints: Custom (Spot, Wash and gobos)" if str(_settings.get("footprint_backend", "custom")) == "custom" else "Footprints: Native reference (gobos only; open lights need the explicit diagnostic)"
		var active: int = int(_settings.get("beam_presentation", 1))
		var beam_label: String = BeamPresentationOptionsScript.LABELS[active] if active >= 0 and active < BeamPresentationOptionsScript.LABELS.size() else "Unknown (%d)" % active
		_backend_status.text = "Beam: %s\n%s" % [beam_label, _backend_status.text]
	if _preset_option == null:
		return
	for index in range(BeamPresentationOptionsScript.PRESET_NAMES.size()):
		var preset_name: String = BeamPresentationOptionsScript.PRESET_NAMES[index]
		var matches: bool = true
		# Match the optical presentation contract, independent of environment controls.
		for key in OPTICAL_PRESET_KEYS:
			if _settings.get(key) != (QUICK_PRESETS[preset_name] as Dictionary).get(key):
				matches = false
				break
		if matches:
			_preset_option.select(index)
			return
	_preset_option.select(BeamPresentationOptionsScript.PRESET_NAMES.size())

func install_dmx_policy_panel(panel: Control) -> void:
	_dmx_policy_panel = panel
	_tabs.add_child(panel)
	_apply_mode_to_panels()

func _apply_mode_to_panels() -> void:
	var advanced_enabled: bool = _advanced_mode_toggle != null and _advanced_mode_toggle.button_pressed
	if _dmx_policy_panel != null:
		_tabs.set_tab_hidden(_dmx_policy_panel.get_index(), not advanced_enabled)
	if _renderer_panel != null:
		_renderer_panel.set_advanced_mode(advanced_enabled)
	if _environment_panel != null:
		_environment_panel.set_advanced_mode(advanced_enabled)
	if _fake_smoke_panel != null:
		_fake_smoke_panel.set_advanced_mode(advanced_enabled)
	if _debug_panel != null:
		_tabs.set_tab_hidden(_debug_panel.get_index(), not advanced_enabled)
		_debug_panel.set_advanced_mode(advanced_enabled)


func set_advanced_mode_enabled(enabled: bool) -> void:
	if _advanced_mode_toggle == null:
		return
	_advanced_mode_toggle.button_pressed = enabled
	_apply_mode_to_panels()

func is_advanced_mode_enabled() -> bool:
	return _advanced_mode_toggle != null and _advanced_mode_toggle.button_pressed

func set_active_tab_index(tab_index: int) -> void:
	if _tabs == null:
		return
	if _tabs.get_tab_count() <= 0:
		return
	_tabs.current_tab = clampi(tab_index, 0, _tabs.get_tab_count() - 1)

func get_active_tab_index() -> int:
	if _tabs == null:
		return 0
	return _tabs.current_tab

func _apply_quick_preset(preset_name: String) -> void:
	if not QUICK_PRESETS.has(preset_name):
		return
	var preset_values: Dictionary = QUICK_PRESETS[preset_name]
	for key in preset_values.keys():
		_settings[key] = preset_values[key]
	_apply_settings_to_controls()
	_emit_settings_changed()

func _on_panel_setting_changed(key: String, value: Variant) -> void:
	if _applying_controls: return
	if _appearance != null:
		if key == "appearance_ambient":
			_appearance.set_ambient(float(value))
			return
		if key == _appearance.haze_key() and _appearance.has_haze_override():
			_appearance.set_haze(float(value) / AppearanceProfiles.haze_max(key))
			return
		if AppearanceProfiles.GAINS.has(key) and _appearance.has_gain_override(key):
			_appearance.set_gain(float(value), key)
			return
	_settings[key] = value
	if _fake_smoke_panel != null and key in ["beam_render_mode", "beam_presentation"]:
		_fake_smoke_panel.apply_settings(_settings)
	_sync_quick_preset_selection()
	_emit_settings_changed()

func _on_advanced_mode_toggled(_enabled: bool) -> void:
	_apply_mode_to_panels()

func _on_reset_pressed() -> void:
	project_dmx_reset.emit()
	_settings = DEFAULT_SETTINGS.duplicate(true)
	_apply_settings_to_controls()
	_emit_settings_changed(true)

func _emit_settings_changed(reset_project := false) -> void:
	var changes := _settings.duplicate(true)
	if not reset_project: changes.erase(LOCAL_ATMOSPHERE.KEY)
	settings_changed.emit(changes)

func _is_debug_visible() -> bool:
	return _ui_visibility_policy != null and _ui_visibility_policy.is_module_visible(_ui_visibility_policy.MODULE_DEBUG)

func _on_close_requested() -> void:
	hide()
