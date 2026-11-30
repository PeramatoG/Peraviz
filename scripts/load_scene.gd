@tool
extends Node3D

@onready var proxies_root: Node3D = $Proxies
@onready var status_label: Label = $UIRoot/RootVBox/StatusBar/StatusRow/StatusLabel
@onready var picker: FileDialog = $UIRoot/FileDialog
@onready var camera: Camera3D = $Camera3D
@onready var world_environment: WorldEnvironment = $WorldEnvironment
@onready var day_night_environment_controller: DayNightEnvironmentController = $DayNightEnvironmentController
@onready var user_module: VBoxContainer = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/User
@onready var advanced_module: VBoxContainer = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Advanced
@onready var auto_load_last_project_toggle: CheckButton = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow/AutoLoadLastProjectToggle
@onready var auto_start_dmx_project_toggle: CheckButton = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Advanced/AutoStartDmxProjectToggle
@onready var debug_module: VBoxContainer = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug
@onready var manual_fixture_toggle: CheckButton = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/ManualFixtureToggle
@onready var fixture_debug_panel: PanelContainer = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel
@onready var fixture_list: ItemList = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/FixtureList
@onready var fixture_selected_label: Label = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/SelectedFixtureLabel
@onready var fixture_axis_label: Label = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/AxisAnchorsLabel
@onready var fixture_emitter_label: Label = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/EmitterAnchorsLabel
@onready var pan_min_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/PanMin
@onready var pan_max_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/PanMax
@onready var pan_value_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/PanValue
@onready var tilt_min_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/TiltMin
@onready var tilt_max_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/TiltMax
@onready var tilt_value_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/TiltValue
@onready var dimmer_min_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/DimmerMin
@onready var dimmer_max_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/DimmerMax
@onready var dimmer_value_input: SpinBox = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/LimitsGrid/DimmerValue
@onready var pan_slider: HSlider = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/PanSlider
@onready var tilt_slider: HSlider = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/TiltSlider
@onready var dimmer_slider: HSlider = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/DimmerSlider
@onready var quick_reset_button: Button = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/Debug/FixtureDebugPanel/Margin/VBox/QuickResetButton
@onready var visual_settings_button: Button = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow/VisualSettingsButton
@onready var show_advanced_controls_toggle: CheckButton = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow/ShowAdvancedControlsToggle
@onready var visual_settings_window: VisualSettingsWindow = $UIRoot/VisualSettingsWindow
@onready var app_shell: AppShell = $UIRoot/AppShell
@onready var load_button: Button = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow/LoadButton
@onready var save_project_button: Button = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow/SaveProjectButton
@onready var dmx_controls_mount: VBoxContainer = $UIRoot/RootVBox/ContentRow/SidePanel/SidePanelMargin/ModulesVBox/User/DMXControlsMount
@onready var topbar_row: HBoxContainer = $UIRoot/RootVBox/TopBar/TopBarMargin/TopBarRow

var _scale_reference_controller

var _loader := PeravizLoader.new()
var _scene_registry := SceneRegistry.new()
var _loaded_bounds: AABB
var _has_loaded_bounds: bool = false
var _node_index: Dictionary = {}
var _asset_cache := PeravizRuntimeAssetCache.new()
var _fake_smoke = preload("res://scripts/runtime/shared_fake_smoke.gd").new()
var _debug_coords_enabled: bool = false
var _debug_asset_cache_enabled: bool = false
var _debug_gizmos_root: Node3D
var _fixture_emissive_cache: Dictionary = {}
var _fixture_emitter_light_cache: Dictionary = {}
var _fixture_geometry_nodes_cache: Dictionary = {}
var _fixture_emitter_nodes_cache: Dictionary = {}
var _fixture_axis_nodes_cache: Dictionary = {}
var _fixture_emitter_last_state: Dictionary = {}
var _fixture_emitter_photometrics: Dictionary = {}
var _fixture_gobo_projector: FixtureGoboProjector = null
var _ui_controller: UiController
var _dmx_controller: DmxController
var _mvr_xchange_controller: MvrXchangeController
var _mvr_xchange_panel
var _fixture_debug_controller: FixtureDebugController
var _fixture_inspection_panel: FixtureInspectionPanel
var _loaded_mvr_path: String = ""
var last_loaded_file_type: String = ""
var _visual_environment_baseline := {
	"ambient_light_energy": 0.2,
	"ambient_light_sky_contribution": 0.0,
	"glow_bloom": 0.05,
	"glow_intensity": 0.55,
	"glow_strength": 0.55,
	"background_color": Color(0.129412, 0.137255, 0.156863, 1.0),
}
var _cached_beam_defaults: Dictionary = {}
var _beam_params_template_cache: Dictionary = {}
var _beam_aperture_measurement_service: Variant = null
var _visual_settings := {
	"ambient_multiplier": 0.08,
	"spot_multiplier": 1.0,
	"footprint_multiplier": 0.6,
	"enable_realtime_spotlights": false,
	"beam_multiplier": 20.0,
	"lens_emission_multiplier": 1.0,
	"bloom_multiplier": 0.0,
	"beam_render_mode": 0,
	"beam_presentation": 1,
	"footprint_backend": "custom",
	"footprint_max_range": 40.0,
	"beam_quality": 2,
	"use_fog_volume_gobo_beam": false,
	"fog_volume_density_scale": 1.1,
	"fog_volume_emission_strength": 0.6,
	"fog_volume_edge_softness": 0.65,
	"fog_volume_invert_gobo": false,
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
	"lens_offset_m": 0.015,
	"near_offset": 0.015,
	"lens_shift_x": 0.0,
	"lens_shift_y": 0.0,
	"beam_debug_optics": false,
	"beam_visual_length_m": 75.0,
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
	"gobo_debug_shake_amplitude_deg": 1.0,
	"gobo_debug_shake_frequency_hz": 1.0,
	"gobo_debug_shake_waveform": 0,
}.merged(preload("res://scripts/runtime/shared_fake_smoke.gd").DEFAULTS)


var _beam_renderers: Dictionary = {}
var _fixture_light_apply_service: FixtureLightApplyService
var _live_gobo_diagnostic_keys: Dictionary = {}
var _active_beam_renderer: BeamRendererBase
var _active_beam_mode: int = -1
var _active_beam_presentation: int = 1
var _shared_haze_controller: SharedHazeController

const BeamRendererBaseScript = preload("res://scripts/beam_renderers/beam_renderer_base.gd")
const LegacyConeBeamRendererScript = preload("res://scripts/beam_renderers/legacy_cone_beam_renderer.gd")
const VolumetricBeamRendererScript = preload("res://scripts/beam_renderers/volumetric_beam_renderer.gd")
const SurfaceFootprintPresentation = preload("res://scripts/beam_renderers/surface_footprint_presentation.gd")
const VisualSettingsMigration = preload("res://scripts/visual_settings_migration.gd")
const FixtureGoboProjectorScript = preload("res://scripts/fixture_gobo_projector.gd")
const SharedHazeControllerScript = preload("res://scripts/shared_haze_controller.gd")
const BeamOpticsControllerScript = preload("res://scripts/beam_optics_controller.gd")
const BeamApertureMeasurementServiceScript = preload("res://scripts/beam_aperture_measurement_service.gd")
const BeamGeometryCalculatorScript = preload("res://scripts/beam_geometry_calculator.gd")
const FixtureLightApplyServiceScript = preload("res://scripts/runtime/fixture_light_apply_service.gd")
const UiVisibilityPolicyScript = preload("res://scripts/ui/ui_visibility_policy.gd")
const UiControllerScript = preload("res://scripts/controllers/ui_controller.gd")
const DmxControllerScript = preload("res://scripts/controllers/dmx_controller.gd")
const MvrXchangeControllerScript = preload("res://scripts/controllers/mvr_xchange_controller.gd")
const FixtureInspectionPanelScript = preload("res://scripts/ui/fixture_inspection_panel.gd")
const PeravizProjectArchiveScript = preload("res://scripts/project/peraviz_project_archive.gd")
const FixtureDebugControllerScript = preload("res://scripts/controllers/fixture_debug_controller.gd")
const StatusPresenterScript = preload("res://scripts/ui/status_presenter.gd")
const UserPreferencesScript = preload("res://scripts/ui/user_preferences.gd")
const MvrXchangePanelScript = preload("res://scripts/ui/mvr_xchange_panel.gd")
const ScaleReferenceToggleScript = preload("res://scripts/ui/scale_reference_toggle.gd")

const SUPPORTED_LAST_FILE_TYPES := ["mvr", "pvz"]

const SceneImportServiceScript = preload("res://scripts/scene_loading/scene_import_service.gd")
const NodeFactoryScript = preload("res://scripts/scene_loading/node_factory.gd")
const FixtureBindingServiceScript = preload("res://scripts/scene_loading/fixture_binding_service.gd")
const DebugOverlayServiceScript = preload("res://scripts/scene_loading/debug_overlay_service.gd")
const FixtureRowProviderScript = preload("res://scripts/scene_loading/fixture_row_provider.gd")
const NativeRendererTargetRegistryScript = preload("res://scripts/runtime/native_renderer_target_registry.gd")

var _scene_import_service := SceneImportServiceScript.new()
var _project_archive := PeravizProjectArchiveScript.new()
var _node_factory := NodeFactoryScript.new()
var _fixture_binding_service := FixtureBindingServiceScript.new()
var _debug_overlay_service := DebugOverlayServiceScript.new()
var _fixture_row_provider := FixtureRowProviderScript.new()
var _native_target_registry := NativeRendererTargetRegistryScript.new()
var _status_presenter: StatusPresenter
var _user_preferences: UserPreferences
var _debug_properties_applied: int = 0
var _debug_properties_skipped: int = 0
var _selected_fixture_badge_uuid: String = ""
var _emitter_mesh_rebuild_count: int = 0
var _emitter_parametric_update_count: int = 0

const DEBUG_TOGGLE_KEY: Key = KEY_C
const MANUAL_TEST_FLAG: String = "--peraviz_manual_fixture_test"
const DEFAULT_EMITTER_PHOTOMETRICS := {
	"luminous_flux": 10000.0,
	"color_temperature": 6000.0,
	"has_color_temperature": false,
	"beam_angle": 25.0,
	"field_angle": 25.0,
	"beam_radius": 0.05,
	"beam_radius_from_gdtf": false,
	"dominant_wavelength": 0.0,
}

# Keep emitter light direction aligned with fixture zero-position beam expectation
# (aligned with fixture lens output in runtime scenes) while still inheriting GDTF emitter transforms.
const EMITTER_LIGHT_DIRECTION_FIX: Vector3 = Vector3(-90.0, 0.0, 0.0)
const IMPORTED_CONTENT_SCALE: float = 1.0
const EMITTER_LIGHT_MIN_RANGE_M: float = 12.0
const EMITTER_LIGHT_MAX_RANGE_M: float = 150.0
const EMITTER_LIGHT_ENERGY_SCALE: float = 0.02
const EMITTER_LIGHT_MAX_BEAM_ANGLE_DEG: float = 180.0
const BEAM_COLOR_TEMPERATURE_STRENGTH: float = 0.04
const BEAM_PARAMS_TEMPLATE_CACHE_LIMIT: int = 256
const EMITTER_ZOOM_DEFAULT_MIN_BEAM_ANGLE_DEG: float = 4.0
const EMITTER_ZOOM_DEFAULT_MAX_BEAM_ANGLE_DEG: float = EMITTER_LIGHT_MAX_BEAM_ANGLE_DEG
const EMITTER_ZOOM_LENS_RANGE_REFERENCE_M: float = 12.0
const EMITTER_CONE_MAX_BASE_RADIUS_M: float = 250.0
const EMITTER_LIGHT_MAX_FOOTPRINT_RADIUS_M: float = EMITTER_CONE_MAX_BASE_RADIUS_M
const EMITTER_LIGHT_MIN_EFFECTIVE_RANGE_M: float = 0.75
const EMITTER_LIGHT_FOOTPRINT_RANGE_MULTIPLIER: float = 1.0
const EMITTER_CONE_FADE_END_RATIO: float = 0.82
const EMITTER_CONE_NEAR_ALPHA: float = 0.16
const EMITTER_CONE_FAR_ALPHA: float = 0.004
const EMITTER_CONE_NEAR_EMISSION: float = 0.45
const EMITTER_CONE_FAR_EMISSION: float = 0.04
const VISUAL_SETTINGS_PROJECT_KEY: String = "peraviz_visual_settings"
const BEAM_RENDER_MODE_VOLUMETRIC: int = 0
const BEAM_RENDER_MODE_LEGACY: int = 1
const BEAM_INTENSITY_VISIBILITY_THRESHOLD: float = 0.015
const BEAM_DISTANCE_CULL_M: float = 180.0
const BEAM_INTENSITY_MAX: float = 100.0
const EMITTER_LIGHT_STATE_EPSILON: float = 0.0001
const EMITTER_LIGHT_COLOR_EPSILON: float = 0.001

const ENV_QUALITY_PRESET_SETTING: String = "peraviz_environment_quality"
const ENV_QUALITY_PRESET_DEFAULT: String = "high"
const ENVIRONMENT_QUALITY_PRESETS := {
	"low": {
		"ssao_enabled": false,
		"glow_enabled": false,
		"glow_bloom": 0.0,
		"dof_blur_far_enabled": false,
		"dof_blur_near_enabled": false,
	},
	"medium": {
		"ssao_enabled": false,
		"ssao_radius": 0.7,
		"ssao_intensity": 0.35,
		"glow_enabled": true,
		"glow_bloom": 0.05,
		"glow_intensity": 0.55,
		"glow_strength": 0.55,
		"dof_blur_far_enabled": false,
		"dof_blur_near_enabled": false,
	},
	"high": {
		"ssao_enabled": false,
		"ssao_radius": 1.0,
		"ssao_intensity": 0.5,
		"glow_enabled": true,
		"glow_bloom": 0.1,
		"glow_intensity": 0.7,
		"glow_strength": 0.7,
		"dof_blur_far_enabled": false,
		"dof_blur_near_enabled": false,
	},
}

# The splash owns native startup sequencing. Direct loads remain synchronous.
var startup_managed: bool = false
var startup_initialized: bool = false
var _startup_file_scheduled: bool = false
var _startup_stage_started: int = 0

func _ready() -> void:
	if Engine.is_editor_hint() or startup_managed: return
	_initialize_runtime(Callable())

func initialize_for_startup(progress: Callable) -> void:
	if not startup_managed or startup_initialized:
		return
	await _initialize_runtime(progress)

func _startup_checkpoint(progress: Callable, completed: String, next: String) -> void:
	print("[PeravizStartup] Stage %s: %d ms" % [completed, Time.get_ticks_msec() - _startup_stage_started])
	if progress.is_valid():
		progress.call(next)
	# Yield to the main loop; all SceneTree work stays on its owner thread.
	await get_tree().process_frame
	await get_tree().process_frame
	_startup_stage_started = Time.get_ticks_msec()

func _initialize_runtime(progress: Callable) -> void:
	_startup_stage_started = Time.get_ticks_msec()
	_cached_beam_defaults = BeamOpticsControllerScript.BuildDefaultMasterOptics()
	_beam_params_template_cache.clear()
	_apply_imported_content_scale()
	_scene_registry.configure(proxies_root)
	_fixture_row_provider.configure(_loader, _scene_registry)
	_configure_native_target_registry()
	_scale_reference_controller = ScaleReferenceToggleScript.new()
	_scale_reference_controller.configure(self, topbar_row, load_button)
	manual_fixture_toggle.toggled.connect(_on_manual_fixture_toggle)
	show_advanced_controls_toggle.toggled.connect(_on_show_advanced_controls_toggled)
	if auto_load_last_project_toggle != null:
		auto_load_last_project_toggle.toggled.connect(_on_auto_load_last_project_toggled)
	if auto_start_dmx_project_toggle != null:
		auto_start_dmx_project_toggle.toggled.connect(_on_auto_start_dmx_project_toggled)
	if visual_settings_window != null and visual_settings_window.has_signal("settings_changed"):
		visual_settings_window.connect("settings_changed", Callable(self, "_on_visual_settings_changed"))
	else:
		push_warning("VisualSettingsWindow is missing signal 'settings_changed'; live visual updates disabled.")
	_ui_controller = UiControllerScript.new()
	_ui_controller.configure(
		load_button,
		save_project_button,
		visual_settings_button,
		picker,
		Callable(self, "_on_file_selected"),
		Callable(self, "_on_save_project_selected"),
		Callable(self, "_open_visual_settings_window")
	)
	_fixture_debug_controller = FixtureDebugControllerScript.new()
	_fixture_debug_controller.configure(
		self,
		_scene_registry,
		_fixture_row_provider,
		{
			"manual_fixture_toggle": manual_fixture_toggle,
			"fixture_debug_panel": fixture_debug_panel,
			"fixture_list": fixture_list,
			"fixture_selected_label": fixture_selected_label,
			"fixture_axis_label": fixture_axis_label,
			"fixture_emitter_label": fixture_emitter_label,
			"pan_min_input": pan_min_input,
			"pan_max_input": pan_max_input,
			"pan_value_input": pan_value_input,
			"tilt_min_input": tilt_min_input,
			"tilt_max_input": tilt_max_input,
			"tilt_value_input": tilt_value_input,
			"dimmer_min_input": dimmer_min_input,
			"dimmer_max_input": dimmer_max_input,
			"dimmer_value_input": dimmer_value_input,
			"pan_slider": pan_slider,
			"tilt_slider": tilt_slider,
			"dimmer_slider": dimmer_slider,
			"quick_reset_button": quick_reset_button,
		},
		Callable(self, "_apply_fixture_controls_from_debug"),
		app_shell.selection
	)
	if startup_managed:
		await _startup_checkpoint(progress, "scene services", "Preparing controls...")
	_dmx_controller = DmxControllerScript.new()
	_dmx_controller.configure(
		self,
		Callable(self, "_resolve_dmx_controls_host"),
		Callable(self, "_apply_dmx_controls_to_fixture")
	)
	_dmx_controller.install_auto_span_settings(visual_settings_window)
	_dmx_controller.set_status_callbacks(
		Callable(self, "_on_dmx_status_changed"),
		Callable(self, "_on_dmx_start_failed")
	)
	_status_presenter = StatusPresenterScript.new()
	_status_presenter.configure(
		self, status_label, $UIRoot/RootVBox/StatusBar/StatusRow/Notifications/ToastLabel,
		topbar_row, load_button, show_advanced_controls_toggle
	)
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.filters = PackedStringArray(["*.mvr, *.pvz ; MVR or Peraviz Project", "*.mvr ; MVR", "*.pvz ; Peraviz Project"])
	_debug_coords_enabled = bool(ProjectSettings.get_setting("peraviz_debug_coords", false))
	_debug_asset_cache_enabled = bool(ProjectSettings.get_setting("peraviz_debug_asset_cache", false))
	var manual_fixture_test_enabled: bool = _read_manual_fixture_test_setting()
	_fixture_debug_controller.set_manual_fixture_test_enabled(manual_fixture_test_enabled)
	_load_user_preferences()
	if startup_managed:
		await _startup_checkpoint(progress, "controls and preferences", "Preparing interface...")
	preload("res://scripts/ui/geometry_quality_controls.gd").install(visual_settings_window._tabs,_user_preferences,_asset_cache.derived_lods,get_viewport())
	preload("res://scripts/ui/fps_overlay.gd").install(topbar_row, $UIRoot/RootVBox/StatusBar/StatusRow/Diagnostics, _user_preferences)
	_refresh_ui_module_visibility()
	_asset_cache.configure_debug_logging(_debug_asset_cache_enabled, 100)
	_ensure_debug_gizmo_root()
	_update_debug_legend()
	_refresh_emitter_light_scalars()
	_setup_fixture_inspection_panel()
	_refresh_fixture_debug_panel()
	_setup_dmx_controls()
	_setup_mvr_xchange_panel()
	if startup_managed:
		await _startup_checkpoint(progress, "interface services", "Preparing renderers...")
	_fixture_light_apply_service = FixtureLightApplyServiceScript.new()
	_setup_dmx_fixture_runtime()
	_apply_environment_quality_preset()
	_capture_visual_environment_baseline()
	_load_visual_settings_from_project()
	_initialize_beam_renderers()
	if startup_managed:
		await _startup_checkpoint(progress, "renderer setup", "Applying visual settings...")
	_fixture_gobo_projector = FixtureGoboProjectorScript.new()
	if visual_settings_window != null and visual_settings_window.has_method("configure"):
		visual_settings_window.call("configure", _visual_settings)
		if visual_settings_window.has_method("set_ui_visibility_policy"):
			visual_settings_window.call("set_ui_visibility_policy", UiVisibilityPolicyScript)
		_apply_visual_settings_preferences_to_window()
	else:
		push_warning("VisualSettingsWindow is not ready for configure(); initial visual settings not pushed.")
	_apply_visual_settings(_visual_settings, true)
	_refresh_day_night_environment_controller()
	if startup_managed:
		await _startup_checkpoint(progress, "visual settings", "Finishing interface...")
	app_shell.configure(self, _user_preferences, _fixture_inspection_panel)
	startup_initialized = true
	if startup_managed:
		print("[PeravizStartup] Stage application shell: %d ms" % (Time.get_ticks_msec() - _startup_stage_started))
	else:
		apply_startup_ui_scale()
		release_startup_file()

func apply_startup_ui_scale() -> void:
	get_window().content_scale_factor = _user_preferences.ui_scale

# Explicit and remembered files are released once, after native handoff.
func release_startup_file() -> void:
	if not startup_initialized or _startup_file_scheduled:
		return
	_startup_file_scheduled = true
	call_deferred("_open_startup_file")


func _apply_imported_content_scale() -> void:
	if proxies_root == null:
		return
	proxies_root.scale = Vector3.ONE * IMPORTED_CONTENT_SCALE

func _apply_environment_quality_preset() -> void:
	if world_environment == null or world_environment.environment == null:
		return
	var requested_preset: String = str(ProjectSettings.get_setting(ENV_QUALITY_PRESET_SETTING, ENV_QUALITY_PRESET_DEFAULT)).to_lower()
	if not ENVIRONMENT_QUALITY_PRESETS.has(requested_preset):
		requested_preset = ENV_QUALITY_PRESET_DEFAULT
	var preset_config: Dictionary = ENVIRONMENT_QUALITY_PRESETS.get(requested_preset, {})
	for property_name in preset_config.keys():
		world_environment.environment.set(property_name, preset_config[property_name])

func _capture_visual_environment_baseline() -> void:
	if world_environment == null or world_environment.environment == null:
		return
	_visual_environment_baseline["ambient_light_energy"] = float(world_environment.environment.ambient_light_energy)
	if _environment_has_property(world_environment.environment, "ambient_light_sky_contribution"):
		_visual_environment_baseline["ambient_light_sky_contribution"] = float(world_environment.environment.ambient_light_sky_contribution)
	_visual_environment_baseline["glow_bloom"] = float(world_environment.environment.glow_bloom)
	_visual_environment_baseline["glow_intensity"] = float(world_environment.environment.glow_intensity)
	_visual_environment_baseline["glow_strength"] = float(world_environment.environment.glow_strength)
	_visual_environment_baseline["background_color"] = world_environment.environment.background_color
	_visual_settings["background_color"] = _visual_environment_baseline["background_color"]

func _load_visual_settings_from_project() -> void:
	# Debug workflow: keep visual settings ephemeral during runtime.
	# Do not read prior persisted overrides from project settings.
	return

func _save_visual_settings_to_project() -> void:
	# Debug workflow: avoid writing visual overrides to project.godot.
	return

func _initialize_beam_renderers() -> void:
	_beam_renderers[BEAM_RENDER_MODE_LEGACY] = LegacyConeBeamRendererScript.new()
	_beam_renderers[BEAM_RENDER_MODE_VOLUMETRIC] = VolumetricBeamRendererScript.new()
	_update_beam_renderer_mode(true)

var _live_settings_trace: Dictionary = {}

func _apply_visual_settings(settings: Dictionary, initialize_environment: bool = false) -> void:
	if settings.has("spot_multiplier") and not settings.has("footprint_multiplier"):
		settings = VisualSettingsMigration.migrate(settings)
	var previous_settings: Dictionary = _visual_settings.duplicate(true)
	for key in _visual_settings.keys():
		if settings.has(key):
			_visual_settings[key] = settings[key]

	var updates = preload("res://scripts/runtime/visual_settings_update.gd")
	var changed: Dictionary = updates.changed(previous_settings, _visual_settings)
	if changed.is_empty() and not initialize_environment: return
	var trace: bool = _fixture_light_apply_service._performance_trace_enabled
	var started: int = Time.get_ticks_usec() if trace else 0
	var counters_before: Dictionary = updates.counters(self) if trace else {}
	_live_settings_trace = {}
	if initialize_environment or updates.environment_changed(changed):
		if world_environment != null and world_environment.environment != null:
			if _environment_has_property(world_environment.environment, "ambient_light_source"):
				world_environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			world_environment.environment.ambient_light_color = Color(1.0, 1.0, 1.0, 1.0)
			var ambient_multiplier: float = float(_visual_settings.get("ambient_multiplier", 0.08))
			world_environment.environment.ambient_light_energy = ambient_multiplier
			if _environment_has_property(world_environment.environment, "ambient_light_sky_contribution"):
				world_environment.environment.ambient_light_sky_contribution = 0.0
			var bloom_multiplier: float = float(_visual_settings.get("bloom_multiplier", 0.0))
			world_environment.environment.glow_enabled = bloom_multiplier > 0.001
			world_environment.environment.glow_bloom = float(_visual_environment_baseline.get("glow_bloom", 0.05)) * bloom_multiplier
			world_environment.environment.glow_intensity = float(_visual_environment_baseline.get("glow_intensity", 0.55)) * bloom_multiplier
			world_environment.environment.glow_strength = float(_visual_environment_baseline.get("glow_strength", 0.55)) * bloom_multiplier
			world_environment.environment.background_color = _visual_settings.get("background_color", _visual_environment_baseline.get("background_color", Color(0.129412, 0.137255, 0.156863, 1.0)))
			var ambient_fog_density: float = max(float(_visual_settings.get("ambient_fog_density", 0.0)), 0.0)
			world_environment.environment.fog_enabled = ambient_fog_density > 0.0001
			if world_environment.environment.fog_enabled:
				world_environment.environment.fog_density = ambient_fog_density
			var volumetric_fog_density: float = max(float(_visual_settings.get("volumetric_fog_density", 0.0)), 0.0)
			var presentation_uses_fog: bool = int(_visual_settings.get("beam_presentation", 1)) in [0, 2]
			world_environment.environment.volumetric_fog_enabled = volumetric_fog_density > 0.0001 or presentation_uses_fog
			world_environment.environment.volumetric_fog_density = volumetric_fog_density
			if _environment_has_property(world_environment.environment, "volumetric_fog_length"):
				world_environment.environment.volumetric_fog_length = clamp(float(_visual_settings.get("volumetric_fog_length", 110.0)), 1.0, 500.0)
			if _environment_has_property(world_environment.environment, "volumetric_fog_fade"):
				world_environment.environment.volumetric_fog_fade = max(float(_visual_settings.get("volumetric_fog_fade", 0.02)), 0.005)
		if _shared_haze_controller == null:
			_shared_haze_controller = SharedHazeControllerScript.new()
		_shared_haze_controller.update(self, _loaded_bounds, _has_loaded_bounds and int(_visual_settings.get("beam_presentation", 1)) in [0, 2], _visual_settings)
		_refresh_day_night_environment_controller()
	_fake_smoke.apply_changed(_visual_settings, changed, initialize_environment)
	if updates.structural(changed):
		_beam_params_template_cache.clear()
		_update_beam_renderer_mode(false)
		_refresh_emitter_light_scalars()
		if updates.refresh_shaft_optics(changed): _refresh_existing_beam_material_scalars()
		_fixture_light_apply_service.refresh_dense_renderer()
	else:
		updates.apply_values(self, changed)
	_save_visual_settings_to_project()
	if trace:
		_live_settings_trace["settings_apply_us"] = Time.get_ticks_usec() - started
		_live_settings_trace["structural_refreshes"] = 1 if updates.structural(changed) else 0
		var counters_after: Dictionary = updates.counters(self)
		for key in counters_after: _live_settings_trace[key] = int(counters_after[key]) - int(counters_before.get(key, 0))
		print("[PeravizLiveSettings] ", JSON.stringify(_live_settings_trace))



func _environment_has_property(environment: Environment, property_name: String) -> bool:
	if environment == null:
		return false
	for entry in environment.get_property_list():
		if str(entry.get("name", "")) == property_name:
			return true
	return false

func _refresh_day_night_environment_controller() -> void:
	if day_night_environment_controller == null:
		return
	_apply_day_night_settings_from_visual_controls()
	day_night_environment_controller.apply_now()

func _apply_day_night_settings_from_visual_controls() -> void:
	day_night_environment_controller.enabled = bool(_visual_settings.get("environment_enabled", true))
	day_night_environment_controller.use_continuous_cycle = bool(_visual_settings.get("environment_use_continuous_cycle", false))
	day_night_environment_controller.current_preset = int(clamp(int(_visual_settings.get("environment_current_preset", 1)), 0, 4)) as DayNightEnvironmentController.EnvironmentPreset
	day_night_environment_controller.time_of_day = clampf(float(_visual_settings.get("environment_time_of_day", 0.4)), 0.0, 1.0)
	day_night_environment_controller.auto_advance = bool(_visual_settings.get("environment_auto_advance", false))
	day_night_environment_controller.cycle_speed = max(float(_visual_settings.get("environment_cycle_speed", 0.02)), 0.0)
	day_night_environment_controller.allow_blackout_night = bool(_visual_settings.get("environment_allow_blackout_night", true))
	day_night_environment_controller.day_light_intensity = max(float(_visual_settings.get("environment_day_light_intensity", 0.7)), 0.0)
	day_night_environment_controller.dusk_light_intensity = max(float(_visual_settings.get("environment_dusk_light_intensity", 0.18)), 0.0)
	day_night_environment_controller.night_light_intensity = max(float(_visual_settings.get("environment_night_light_intensity", 0.02)), 0.0)
	day_night_environment_controller.moon_light_intensity = max(float(_visual_settings.get("environment_moon_light_intensity", 0.012)), 0.0)
	day_night_environment_controller.ambient_energy_day = max(float(_visual_settings.get("environment_ambient_energy_day", 0.08)), 0.0)
	day_night_environment_controller.ambient_energy_night = max(float(_visual_settings.get("environment_ambient_energy_night", 0.008)), 0.0)
	day_night_environment_controller.horizon_warmth = clampf(float(_visual_settings.get("environment_horizon_warmth", 0.6)), 0.0, 1.0)
	day_night_environment_controller.horizon_intensity = clampf(float(_visual_settings.get("environment_horizon_intensity", 1.0)), 0.0, 2.0)

func _update_beam_renderer_mode(force_refresh: bool) -> void:
	var requested_mode: int = int(clamp(int(_visual_settings.get("beam_render_mode", BEAM_RENDER_MODE_VOLUMETRIC)), BEAM_RENDER_MODE_VOLUMETRIC, BEAM_RENDER_MODE_LEGACY))
	var requested_renderer: BeamRendererBase = _beam_renderers.get(requested_mode, null)
	if requested_renderer == null:
		requested_mode = BEAM_RENDER_MODE_LEGACY
		requested_renderer = _beam_renderers.get(requested_mode, null)
	if requested_renderer == null:
		return

	var requested_presentation: int = int(_visual_settings.get("beam_presentation", VolumetricBeamRendererScript.PRESENTATION_VECTOR_PRISM))
	var presentation_changed: bool = requested_presentation != _active_beam_presentation
	if force_refresh or requested_mode != _active_beam_mode or presentation_changed:
		var cleaned_lights: Dictionary = {}
		for fixture_uuid in _fixture_emitter_light_cache.keys():
			var lights: Array = _fixture_emitter_light_cache.get(fixture_uuid, [])
			for light_node in lights:
				if light_node is SpotLight3D and is_instance_valid(light_node):
					_cleanup_light_beam_renderers(light_node)
					cleaned_lights[light_node.get_instance_id()] = true
		for native_light_item in _native_target_registry.get_emitter_anchors():
			var native_light: SpotLight3D = native_light_item as SpotLight3D
			if native_light != null and not cleaned_lights.has(native_light.get_instance_id()):
				_cleanup_light_beam_renderers(native_light)

	_active_beam_mode = requested_mode
	_active_beam_presentation = requested_presentation
	_active_beam_renderer = requested_renderer
	if _status_presenter != null:
		var render_mode_label: String = "Volumetric" if _active_beam_mode == BEAM_RENDER_MODE_VOLUMETRIC else "Legacy"
		_status_presenter.set_render_mode_badge(render_mode_label)
	for renderer in _beam_renderers.values():
		if renderer is BeamRendererBase:
			renderer.configure(camera, _visual_settings)

func _cleanup_light_beam_renderers(light: SpotLight3D) -> void:
	for renderer in _beam_renderers.values():
		if renderer is BeamRendererBase:
			renderer.cleanup_beam(light)

func _refresh_emitter_light_scalars(budget: SceneLoadBudget = null) -> bool:
	for fixture_uuid in _fixture_emitter_light_cache.keys():
		var lights: Array = _fixture_emitter_light_cache.get(fixture_uuid, [])
		for light in lights:
			if budget != null and not await budget.checkpoint(): return false
			if light is SpotLight3D and is_instance_valid(light):
				_apply_light_scalars_to_light(light)
	return true

func _refresh_existing_beam_material_scalars() -> void:
	for fixture_uuid in _fixture_emitter_light_cache.keys():
		var lights: Array = _fixture_emitter_light_cache.get(fixture_uuid, [])
		for light in lights:
			if light is SpotLight3D and is_instance_valid(light):
				if _fixture_gobo_projector != null:
					_fixture_gobo_projector.set_shadow_mask_enabled(light, int(_visual_settings.get("beam_presentation", 1)) == 2)
				_update_existing_beam_material_scalars(light)

func _apply_light_scalars_to_light(light: SpotLight3D) -> void:
	var light_rid: RID = _get_light_base_rid(light)
	if not light_rid.is_valid():
		return
	var base_energy: float = float(light.get_meta("peraviz_base_light_energy", 0.0))
	RenderingServer.light_set_param(light_rid, RenderingServer.LIGHT_PARAM_ENERGY, base_energy * VisualSettingsMigration.surface_multiplier(_visual_settings))
	RenderingServer.light_set_param(light_rid, RenderingServer.LIGHT_PARAM_VOLUMETRIC_FOG_ENERGY, float(_visual_settings.get("light_volumetric_fog_energy", 12.0)))

func _update_existing_beam_material_scalars(light: SpotLight3D) -> void:
	var beam_params: Dictionary = light.get_meta("peraviz_beam_last_params", {}) if light.has_meta("peraviz_beam_last_params") else {}
	if beam_params.is_empty():
		return
	var base_intensity: float = float(light.get_meta("peraviz_beam_base_intensity", beam_params.get("normalized_dimmer", 0.0)))
	var beam_multiplier: float = float(_visual_settings.get("beam_multiplier", 20.0))
	beam_params["scaled_intensity"] = clamp(base_intensity * beam_multiplier, 0.0, BEAM_INTENSITY_MAX)
	beam_params["intensity_max"] = BEAM_INTENSITY_MAX
	for key in ["beam_softness", "beam_radial_falloff", "beam_longitudinal_falloff", "haze_density_multiplier", "footprint_softness"]:
		beam_params[key] = _visual_settings[key]
	beam_params["haze_density"] = _visual_settings["haze_density_multiplier"]
	var beam_phase_start: int = Time.get_ticks_usec()
	_update_beam_for_light(light, beam_params, false)
	if _fixture_light_apply_service != null:
		_fixture_light_apply_service._track_phase("beam_update", beam_phase_start)

# Cold provisional nomination; final resource acceptance belongs to the dense renderer binding transaction.
func _prepare_deferred_shaft(light: SpotLight3D, profile: Dictionary) -> void:
	if _active_beam_renderer != null and _active_beam_renderer.has_method("prepare_deferred_member"):
		_active_beam_renderer.prepare_deferred_member(light, profile)

func _rebind_native_shaft_instances(changes: Dictionary) -> void:
	_native_target_registry.rebind_shaft_instances(changes)

func _ensure_beam_runtime_for_light(light: SpotLight3D) -> void:
	if _active_beam_renderer == null or light == null or not is_instance_valid(light):
		return
	light.set_meta(&"peraviz_footprint_backend", _visual_settings.get("footprint_backend", "custom"))
	_active_beam_renderer.ensure_beam(light)

# Bulk settings changes defer dense group rebuilding until every member is updated.
func _update_beam_for_light(light: SpotLight3D, beam_params: Dictionary, rebind_dense: bool = true) -> void:
	if _fixture_light_apply_service._render_diagnostic_mode != "full":
		light.set_meta("peraviz_beam_last_params", beam_params)
		if rebind_dense: _fixture_light_apply_service.rebind_dense_light(light)
		return
	if _active_beam_renderer == null:
		return
	light.set_meta("peraviz_beam_last_params", beam_params)
	var previous_resource: MeshInstance3D = _active_beam_renderer.get_beam_resource(light)
	_active_beam_renderer.ensure_beam(light)
	_active_beam_renderer.update_beam(light, beam_params)
	_refresh_native_gobo_presentation(light)
	var current_resource: MeshInstance3D = _active_beam_renderer.get_beam_resource(light)
	if current_resource != previous_resource:
		_native_target_registry.rebind_beam_resource(light, current_resource)
	if rebind_dense: _fixture_light_apply_service.rebind_dense_light(light)

func _apply_emitter_light_dimmer_fast(light: SpotLight3D, photometric: Dictionary, normalized_dimmer: float, beam_color: Color, controls: Dictionary = {}) -> bool:
	if light == null or not is_instance_valid(light) or not light.has_meta("peraviz_beam_last_params"):
		return false
	var last_state: Dictionary = _get_or_create_emitter_last_state(light)
	_set_light_property_bool(light, "visible", normalized_dimmer > 0.0001, last_state)
	var render_ready_values: PackedFloat32Array = _get_render_ready_values(controls)
	var luminous_flux: float = max(float(photometric.get("luminous_flux", 10000.0)), 0.0)
	var base_light_energy: float = render_ready_values[0] if render_ready_values.size() >= 9 else luminous_flux * normalized_dimmer * EMITTER_LIGHT_ENERGY_SCALE
	_set_light_meta_float(light, "peraviz_base_light_energy", base_light_energy, last_state)
	_set_light_property_float(light, "light_energy", base_light_energy * VisualSettingsMigration.surface_multiplier(_visual_settings), last_state)
	_set_light_meta_float(light, "peraviz_beam_base_intensity", clamp(normalized_dimmer, 0.0, 1.0), last_state)
	var scaled_intensity_override: float = render_ready_values[7] if render_ready_values.size() >= 9 else -1.0
	return _update_beam_intensity_for_light(light, normalized_dimmer, beam_color, scaled_intensity_override) == BeamRendererBase.INTENSITY_CHANGED

func _update_beam_intensity_for_light(light: SpotLight3D, normalized_dimmer: float, beam_color: Color, scaled_intensity_override: float = -1.0) -> int:
	if _active_beam_renderer == null or not light.has_meta("peraviz_beam_last_params"):
		return BeamRendererBase.INTENSITY_UNRESOLVED
	var beam_params: Dictionary = light.get_meta("peraviz_beam_last_params", {})
	if beam_params.is_empty():
		return BeamRendererBase.INTENSITY_UNRESOLVED
	var scaled_intensity: float = clamp(scaled_intensity_override, 0.0, BEAM_INTENSITY_MAX) if scaled_intensity_override >= 0.0 else clamp(normalized_dimmer * float(_visual_settings.get("beam_multiplier", 20.0)), 0.0, BEAM_INTENSITY_MAX)
	beam_params["normalized_dimmer"] = clamp(normalized_dimmer, 0.0, 1.0)
	beam_params["scaled_intensity"] = scaled_intensity
	beam_params["beam_intensity"] = scaled_intensity
	beam_params["beam_color"] = beam_color
	beam_params["intensity_max"] = BEAM_INTENSITY_MAX
	var result: int = _active_beam_renderer.update_beam_intensity(light, beam_params)
	if result != BeamRendererBase.INTENSITY_UNRESOLVED:
		light.set_meta("peraviz_beam_last_params", beam_params)
	return result

func _get_last_beam_parameter_write_count() -> int:
	return _active_beam_renderer.get_last_parameter_write_count() if _active_beam_renderer != null else 0

func _open_visual_settings_window() -> void:
	if visual_settings_window != null and visual_settings_window.has_method("popup_settings"):
		visual_settings_window.call("popup_settings")
	else:
		push_warning("VisualSettingsWindow is not ready for popup_settings().")

func _on_visual_settings_changed(settings: Dictionary) -> void:
	_apply_visual_settings(settings)

func _on_file_selected(path: String) -> void:
	var extension: String = path.get_extension().to_lower()
	if extension == "pvz":
		_open_project(path)
		return
	_load_mvr_scene(path, "mvr")

var _scene_loading: bool = false
var _scene_load_failed: bool = false
var _scene_load_generation: int = 0
var _scene_setup_resource_metrics: Dictionary = {}

func _is_scene_load_current(generation: int) -> bool:
	return is_inside_tree() and _scene_load_generation == generation

func _load_mvr_scene(path: String, loaded_file_type: String = "mvr", remember_loaded_file: bool = true, project_context: Dictionary = {}) -> Dictionary:
	return await preload("res://scripts/scene_loading/scene_import_coordinator.gd").load_scene(self, path, loaded_file_type, remember_loaded_file, null, project_context)


func _on_save_project_selected(path: String) -> void:
	if _scene_loading or app_shell.document.is_busy() or _dmx_controller.is_rebuilding(): return
	if _loaded_mvr_path.is_empty():
		if _status_presenter != null:
			_status_presenter.show_toast("Load an MVR before saving a Peraviz project.")
		return
	var save_result: Dictionary = _project_archive.save_project(
		path,
		_loaded_mvr_path,
		_read_peraviz_version(),
		_visual_settings,
		_collect_dmx_project_settings(),
		_collect_app_state("pvz"),
		app_shell.document.native,
		app_shell.document.project_context_for_save()
	)
	if bool(save_result.get("ok", false)):
		app_shell.document.mark_saved()
		var saved_project_path: String = str(save_result.get("project_path", path))
		_remember_loaded_file(saved_project_path, "pvz")
		if _status_presenter != null:
			_status_presenter.show_toast("Saved Peraviz project: %s" % saved_project_path)
	else:
		if _status_presenter != null:
			_status_presenter.notify("Project save failed: %s" % str(save_result.get("error", "unknown error")), StatusPresenter.Severity.ERROR)

func _open_project(path: String) -> void:
	if _scene_loading or app_shell.document.is_busy() or _dmx_controller.is_rebuilding(): return
	if _status_presenter != null:
		_status_presenter.set_scene_state_loading(path)
	var project_result: Dictionary = _project_archive.open_project(path)
	if not bool(project_result.get("ok", false)):
		if _status_presenter != null:
			_status_presenter.set_scene_state_load_error(str(project_result.get("error", "unknown error")))
		return

	# Apply saved settings inside the import generation before creating renderer resources.
	project_result["source_path"] = path
	var import_result: Dictionary = await _load_mvr_scene(str(project_result.get("scene_path", "")), "pvz", true, project_result)
	if bool(import_result.get("ok", false)) and _status_presenter != null:
		_status_presenter.show_toast("Opened Peraviz project: %s" % path.get_file())

func _collect_dmx_project_settings() -> Dictionary:
	var settings: Dictionary = _project_archive.get_default_dmx_settings()
	if _dmx_controller != null:
		settings["universe_offset"] = _dmx_controller.get_universe_offset()
		settings["auto_span_policy"] = _dmx_controller.get_auto_span_policy()
		settings["dmx_enabled_when_saved"] = _dmx_controller.is_dmx_enabled()
	settings["auto_start_dmx"] = _user_preferences != null and _user_preferences.auto_start_dmx
	return settings

func _restore_dmx_project_settings(settings: Dictionary) -> void:
	if _dmx_controller == null:
		if _status_presenter != null:
			_status_presenter.notify("DMX settings could not be restored because DMX controls are unavailable.", StatusPresenter.Severity.WARNING)
		return
	if settings.has("universe_offset"):
		_dmx_controller.set_universe_offset(int(settings.get("universe_offset", -1)))
	var should_auto_start: bool = bool(settings.get("auto_start_dmx", false)) and bool(settings.get("dmx_enabled_when_saved", false))
	if should_auto_start and not _dmx_controller.start_dmx():
		if _status_presenter != null:
			_status_presenter.notify("Project opened, but DMX could not be auto-started.", StatusPresenter.Severity.WARNING)

func _restore_visual_project_settings(settings: Variant) -> void:
	if settings is not Dictionary:
		return
	var visual_settings: Dictionary = VisualSettingsWindow.DEFAULT_SETTINGS.duplicate(true)
	visual_settings.merge(VisualSettingsMigration.migrate_saved(settings as Dictionary), true)
	_apply_visual_settings(visual_settings)
	if visual_settings_window != null and visual_settings_window.has_method("configure"):
		visual_settings_window.call("configure", _visual_settings)

func _collect_app_state(file_type_for_state: String) -> Dictionary:
	return {
		"last_loaded_file_type": file_type_for_state,
	}

func _remember_loaded_file(path: String, file_type: String) -> void:
	if _user_preferences == null:
		return
	var normalized_file_type: String = _resolve_supported_file_type(path, file_type)
	if normalized_file_type.is_empty():
		return
	if app_shell != null and app_shell._configured: app_shell.set_project_name(path)
	_user_preferences.last_file_path = path
	_user_preferences.last_file_type = normalized_file_type
	_user_preferences.save_to_disk()
	_sync_session_preference_toggles()

# Explorer and CLI use the same project-open pipeline as the file picker.
func _open_startup_file() -> void:
	var request: Dictionary = preload("res://scripts/runtime/application_arguments.gd").startup_project_request(OS.get_cmdline_user_args())
	if not bool(request.get("requested", false)):
		_auto_load_last_file_from_preferences()
		return
	var path: String = str(request.get("path", ""))
	if path.is_empty() or not FileAccess.file_exists(path):
		if _status_presenter != null:
			_status_presenter.notify("Unable to open the requested Peraviz project: %s" % path, StatusPresenter.Severity.ERROR)
		push_warning("[PeravizStartup] Requested PVZ is missing or invalid.")
		return
	await _open_project(path)

func _auto_load_last_file_from_preferences() -> void:
	if _user_preferences == null or not _user_preferences.auto_load_last_file:
		return
	var last_path: String = _user_preferences.last_file_path
	if last_path.is_empty():
		return
	if not FileAccess.file_exists(last_path):
		if _status_presenter != null:
			_status_presenter.show_toast("Last project file no longer exists: %s" % last_path)
		return
	var last_file_type: String = _resolve_supported_file_type(last_path, _user_preferences.last_file_type)
	if last_file_type.is_empty():
		if _status_presenter != null:
			var stored_file_type: String = _user_preferences.last_file_type
			if stored_file_type.is_empty():
				stored_file_type = "<empty>"
			_status_presenter.show_toast("Last project file type is unsupported: %s" % stored_file_type)
		return
	match last_file_type:
		"pvz":
			_open_project(last_path)
		"mvr":
			_load_mvr_scene(last_path, "mvr")

func _resolve_supported_file_type(path: String, fallback_file_type: String) -> String:
	var extension_file_type: String = path.get_extension().to_lower()
	if SUPPORTED_LAST_FILE_TYPES.has(extension_file_type):
		return extension_file_type
	var normalized_file_type: String = fallback_file_type.to_lower()
	return normalized_file_type if SUPPORTED_LAST_FILE_TYPES.has(normalized_file_type) else ""

func _sync_session_preference_toggles() -> void:
	if _user_preferences == null:
		return
	if auto_load_last_project_toggle != null:
		auto_load_last_project_toggle.set_pressed_no_signal(_user_preferences.auto_load_last_file)
	if auto_start_dmx_project_toggle != null:
		auto_start_dmx_project_toggle.set_pressed_no_signal(_user_preferences.auto_start_dmx)

func _read_peraviz_version() -> String:
	var version_file := FileAccess.open("res://VERSION", FileAccess.READ)
	if version_file == null:
		return "unknown"
	var version: String = version_file.get_as_text().strip_edges()
	version_file.close()
	return version if not version.is_empty() else "unknown"

func _load_user_preferences() -> void:
	_user_preferences = UserPreferencesScript.new()
	_user_preferences.load_from_disk()
	UiVisibilityPolicyScript.set_advanced_controls_enabled(_user_preferences.advanced_mode)
	if show_advanced_controls_toggle != null:
		show_advanced_controls_toggle.button_pressed = _user_preferences.advanced_mode
	_sync_session_preference_toggles()

func _apply_visual_settings_preferences_to_window() -> void:
	if _user_preferences == null or visual_settings_window == null:
		return
	if visual_settings_window.has_method("set_advanced_mode_enabled"):
		visual_settings_window.call("set_advanced_mode_enabled", _user_preferences.advanced_mode)
	if visual_settings_window.has_method("set_active_tab_index"):
		visual_settings_window.call("set_active_tab_index", _user_preferences.last_settings_tab)

func _save_user_preferences() -> void:
	if _user_preferences == null:
		return
	if app_shell != null:
		_user_preferences.sidebar_open = app_shell.is_side_panel_open()
	_user_preferences.advanced_mode = UiVisibilityPolicyScript.is_advanced_controls_enabled()
	if visual_settings_window != null and visual_settings_window.has_method("get_active_tab_index"):
		_user_preferences.last_settings_tab = int(visual_settings_window.call("get_active_tab_index"))
	_user_preferences.set_module_visible(UiVisibilityPolicyScript.MODULE_USER, user_module != null and user_module.visible)
	_user_preferences.set_module_visible(UiVisibilityPolicyScript.MODULE_ADVANCED, advanced_module != null and advanced_module.visible)
	_user_preferences.set_module_visible(UiVisibilityPolicyScript.MODULE_DEBUG, debug_module != null and debug_module.visible)
	_user_preferences.save_to_disk()


func _setup_mvr_xchange_panel() -> void:
	if _mvr_xchange_panel != null and is_instance_valid(_mvr_xchange_panel):
		return
	if user_module == null:
		return
	_mvr_xchange_controller = MvrXchangeControllerScript.new()
	_mvr_xchange_controller.configure(self)
	_mvr_xchange_controller.stations_changed.connect(_on_mvr_xchange_stations_changed)
	_mvr_xchange_controller.status_changed.connect(_on_mvr_xchange_status_changed)
	_mvr_xchange_controller.state_changed.connect(_on_mvr_xchange_state_changed)
	_mvr_xchange_controller.mvr_file_received.connect(_on_mvr_xchange_file_received)
	_mvr_xchange_panel = MvrXchangePanelScript.new()
	_mvr_xchange_panel.name = "MvrXchangePanel"
	user_module.add_child(_mvr_xchange_panel)
	_mvr_xchange_panel.set_preferences(_user_preferences.mvr_xchange_group if _user_preferences != null else "Default", _user_preferences.mvr_xchange_bind_ip if _user_preferences != null else "")
	_mvr_xchange_panel.set_available(_mvr_xchange_controller.is_available())
	_mvr_xchange_panel.start_requested.connect(_on_mvr_xchange_start_requested)
	_mvr_xchange_panel.stop_requested.connect(_on_mvr_xchange_stop_requested)
	_mvr_xchange_panel.preferences_changed.connect(_on_mvr_xchange_preferences_changed)
	_mvr_xchange_panel.station_selected.connect(_on_mvr_xchange_station_selected)
	_mvr_xchange_panel.update_requested.connect(_on_mvr_xchange_update_requested)
	_on_mvr_xchange_status_changed(false, 0, "OFF")

func _on_mvr_xchange_start_requested(group: String, bind_ip: String) -> void:
	_on_mvr_xchange_preferences_changed(group, bind_ip)
	if _mvr_xchange_controller != null:
		_mvr_xchange_controller.start_discovery(group, bind_ip)

func _on_mvr_xchange_stop_requested() -> void:
	if _mvr_xchange_controller != null:
		_mvr_xchange_controller.stop_discovery()

func _on_mvr_xchange_preferences_changed(group: String, bind_ip: String) -> void:
	if _user_preferences == null:
		return
	_user_preferences.mvr_xchange_group = group if not group.is_empty() else "Default"
	_user_preferences.mvr_xchange_bind_ip = bind_ip
	_user_preferences.save_to_disk()

func _on_mvr_xchange_stations_changed(stations: Array) -> void:
	if _mvr_xchange_panel != null:
		_mvr_xchange_panel.set_stations(stations)

func _on_mvr_xchange_status_changed(is_running: bool, station_count: int, message: String) -> void:
	if _mvr_xchange_panel != null:
		_mvr_xchange_panel.set_status(is_running, station_count, message)
	if _status_presenter != null:
		_status_presenter.set_mvr_xchange_badge(is_running, station_count)

func _on_mvr_xchange_state_changed(state: String, metadata: Dictionary) -> void:
	if _mvr_xchange_panel != null:
		_mvr_xchange_panel.set_state(state, metadata)
	if _status_presenter != null:
		_status_presenter.set_mvr_xchange_badge(_mvr_xchange_controller != null and _mvr_xchange_controller.is_running(), _mvr_xchange_controller.get_stations().size() if _mvr_xchange_controller != null else 0, state)

func _on_mvr_xchange_station_selected(service_name: String) -> void:
	if _mvr_xchange_controller != null:
		_mvr_xchange_controller.select_station(service_name)

func _on_mvr_xchange_update_requested() -> void:
	if _mvr_xchange_controller != null:
		_mvr_xchange_controller.request_update()

func _on_mvr_xchange_file_received(path: String, _metadata: Dictionary) -> void:
	if path.is_empty():
		return
	var result: Dictionary = await _load_mvr_scene(path, "mvr", false)
	if not result.get("ok", false): return
	if _mvr_xchange_controller != null:
		_mvr_xchange_controller.mark_loaded(path)
	if _status_presenter != null:
		_status_presenter.show_toast("Loaded MVR from MVR-xchange")

func _on_manual_fixture_toggle(enabled: bool) -> void:
	ProjectSettings.set_setting("peraviz_manual_fixture_test", enabled)
	_refresh_fixture_debug_panel()

func _on_show_advanced_controls_toggled(enabled: bool) -> void:
	UiVisibilityPolicyScript.set_advanced_controls_enabled(enabled)
	if visual_settings_window != null and visual_settings_window.has_method("set_advanced_mode_enabled"):
		visual_settings_window.call("set_advanced_mode_enabled", enabled)
	_refresh_ui_module_visibility()

func _on_auto_load_last_project_toggled(enabled: bool) -> void:
	if _user_preferences == null:
		return
	_user_preferences.auto_load_last_file = enabled
	_user_preferences.save_to_disk()

func _on_auto_start_dmx_project_toggled(enabled: bool) -> void:
	if _user_preferences == null:
		return
	_user_preferences.auto_start_dmx = enabled
	_user_preferences.save_to_disk()

func _refresh_ui_module_visibility() -> void:
	var user_visible: bool = UiVisibilityPolicyScript.is_module_visible(UiVisibilityPolicyScript.MODULE_USER)
	var advanced_visible: bool = UiVisibilityPolicyScript.is_module_visible(UiVisibilityPolicyScript.MODULE_ADVANCED)
	var debug_visible: bool = UiVisibilityPolicyScript.is_module_visible(UiVisibilityPolicyScript.MODULE_DEBUG)
	if _user_preferences != null:
		user_visible = user_visible and _user_preferences.get_module_visible(UiVisibilityPolicyScript.MODULE_USER, true)
		advanced_visible = advanced_visible and _user_preferences.get_module_visible(UiVisibilityPolicyScript.MODULE_ADVANCED, false)
		debug_visible = debug_visible and _user_preferences.get_module_visible(UiVisibilityPolicyScript.MODULE_DEBUG, false)
	if user_module != null:
		user_module.visible = user_visible
	if advanced_module != null:
		advanced_module.visible = advanced_visible
	if debug_module != null:
		debug_module.visible = debug_visible
	if show_advanced_controls_toggle != null:
		show_advanced_controls_toggle.button_pressed = UiVisibilityPolicyScript.is_advanced_controls_enabled()

func _unhandled_input(event: InputEvent) -> void:
	if not startup_initialized: return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is TextEdit: return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == DEBUG_TOGGLE_KEY and UiVisibilityPolicyScript.is_module_visible(UiVisibilityPolicyScript.MODULE_DEBUG):
		_debug_coords_enabled = not _debug_coords_enabled
		ProjectSettings.set_setting("peraviz_debug_coords", _debug_coords_enabled)
		_rebuild_debug_gizmos()
		_update_debug_legend()
		get_viewport().set_input_as_handled()


func _ensure_debug_gizmo_root() -> void:
	_debug_overlay_service.ensure_debug_gizmo_root(self)

func _clear_debug_gizmos() -> void:
	_debug_overlay_service.clear_debug_gizmos(self)

func _rebuild_debug_gizmos() -> void:
	_debug_overlay_service.rebuild_debug_gizmos(self, _debug_coords_enabled, proxies_root, _node_index)


func _is_basis_valid(candidate_basis: Basis) -> bool:
	return _node_factory._is_basis_valid(candidate_basis)

func _safe_basis_from_data(data: Dictionary) -> Basis:
	return _node_factory._safe_basis_from_data(data)

func _safe_position(value: Vector3, context: String) -> Vector3:
	if is_finite(value.x) and is_finite(value.y) and is_finite(value.z):
		return value
	print("[PeravizCoordDebug] event=invalid_position_fallback context=", context, " pos=", value)
	return Vector3.ZERO

func _safe_scale_from_data(data: Dictionary, context: String) -> Vector3:
	return _node_factory._safe_scale_from_data(data, context)

func _safe_target_global_position(target: Node3D) -> Vector3:
	if target == null:
		return Vector3.ZERO
	var origin: Vector3 = target.global_position
	if not is_finite(origin.x) or not is_finite(origin.y) or not is_finite(origin.z):
		print("[PeravizCoordDebug] event=invalid_target_origin_fallback node=", target.name, " origin=", origin)
		return Vector3.ZERO
	return origin

func _add_debug_gizmo_for_target(target: Node3D, kind: String, origin_color: Color, length: float) -> void:
	if target == null:
		return
	var holder := Node3D.new()
	holder.name = "Gizmo_%s" % kind
	_debug_gizmos_root.add_child(holder)
	holder.global_transform = Transform3D(target.global_basis, _safe_target_global_position(target))
	holder.add_child(_create_axes_gizmo_node(origin_color, length))
	if kind == "emitter":
		holder.add_child(_create_emitter_direction_gizmo(length))

func _create_emitter_direction_gizmo(length: float) -> MeshInstance3D:
	var immediate := ImmediateMesh.new()
	var beam_material := ORMMaterial3D.new()
	beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	beam_material.albedo_color = Color(1.0, 0.55, 0.15)
	beam_material.emission_enabled = true
	beam_material.emission = Color(1.0, 0.55, 0.15)
	beam_material.emission_energy_multiplier = 2.0
	immediate.surface_begin(Mesh.PRIMITIVE_LINES, beam_material)
	immediate.surface_add_vertex(Vector3.ZERO)
	immediate.surface_add_vertex(Vector3.DOWN * (length * 1.8))
	immediate.surface_end()

	var beam := MeshInstance3D.new()
	beam.mesh = immediate
	beam.material_override = beam_material
	return beam

func _create_axes_gizmo_node(origin_color: Color, length: float) -> Node3D:
	var immediate := ImmediateMesh.new()
	var line_material := ORMMaterial3D.new()
	line_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	line_material.vertex_color_use_as_albedo = true
	immediate.surface_begin(Mesh.PRIMITIVE_LINES, line_material)
	immediate.surface_set_color(Color(1, 0, 0))
	immediate.surface_add_vertex(Vector3.ZERO)
	immediate.surface_add_vertex(Vector3.RIGHT * length)
	immediate.surface_set_color(Color(0, 1, 0))
	immediate.surface_add_vertex(Vector3.ZERO)
	immediate.surface_add_vertex(Vector3.UP * length)
	immediate.surface_set_color(Color(0, 0.4, 1))
	immediate.surface_add_vertex(Vector3.ZERO)
	immediate.surface_add_vertex(Vector3.BACK * length)
	immediate.surface_end()

	var axes_instance := MeshInstance3D.new()
	axes_instance.mesh = immediate
	axes_instance.material_override = line_material

	var marker := SphereMesh.new()
	marker.radius = max(length * 0.08, 0.01)
	marker.height = marker.radius * 2.0
	var marker_material := StandardMaterial3D.new()
	marker_material.albedo_color = origin_color
	marker_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var marker_instance := MeshInstance3D.new()
	marker_instance.mesh = marker
	marker_instance.material_override = marker_material

	var container := Node3D.new()
	container.add_child(axes_instance)
	container.add_child(marker_instance)
	return container

func _update_debug_legend() -> void:
	_debug_overlay_service.print_debug_legend(_debug_coords_enabled)

func _build_node_tree(nodes: Array) -> void:
	await _node_factory.build_node_tree(nodes, proxies_root, _node_index, Callable(self, "_rebuild_loaded_bounds"), _loader, _asset_cache)

func _apply_mesh_orientation_corrections(node: Node3D, inherited_flip: bool) -> void:
	if node == null:
		return

	var node_flip: bool = node.transform.basis.determinant() < 0.0
	var global_flip: bool = inherited_flip != node_flip
	if node is MeshInstance3D:
		_rebuild_mesh_instance_for_orientation(node as MeshInstance3D, global_flip)

	for child in node.get_children():
		if child is Node3D:
			_apply_mesh_orientation_corrections(child as Node3D, global_flip)

func _rebuild_mesh_instance_for_orientation(mesh_instance: MeshInstance3D, flip_orientation: bool) -> void:
	if mesh_instance == null:
		return

	if not mesh_instance.has_meta("peraviz_asset_path"):
		return

	var asset_path: String = str(mesh_instance.get_meta("peraviz_asset_path", ""))
	if asset_path.is_empty():
		return

	var mesh_cache_key: String = asset_path
	if flip_orientation:
		mesh_cache_key = "%s#flipped" % asset_path

	var cached_mesh: Mesh = _asset_cache.get_mesh(mesh_cache_key)
	if cached_mesh == null:
		var mesh_data: Dictionary = _loader.load_3ds_mesh_data(asset_path)
		if not bool(mesh_data.get("ok", false)):
			return
		var rebuilt_mesh: ArrayMesh = _build_3ds_mesh(mesh_data, flip_orientation)
		if rebuilt_mesh == null:
			return
		_asset_cache.store_mesh(mesh_cache_key, rebuilt_mesh)
		cached_mesh = rebuilt_mesh

	mesh_instance.mesh = cached_mesh
	mesh_instance.set_meta("peraviz_flip_orientation_applied", flip_orientation)

func _remove_redundant_dummy_meshes(root: Node) -> void:
	if root == null:
		return

	for child in root.get_children():
		_remove_redundant_dummy_meshes(child)

	if root is not Node3D:
		return

	var root_node: Node3D = root
	var placeholders_to_remove: Array[Node] = []
	for child in root_node.get_children():
		if child is MeshInstance3D and bool(child.get_meta("peraviz_dummy_placeholder", false)):
			placeholders_to_remove.push_back(child)

	if placeholders_to_remove.is_empty():
		return

	var has_real_visual: bool = _node_has_real_visual_descendants(root_node, placeholders_to_remove)
	if not has_real_visual:
		return

	for placeholder in placeholders_to_remove:
		placeholder.queue_free()

func _node_has_real_visual_descendants(root: Node, ignored_nodes: Array[Node]) -> bool:
	if root is MeshInstance3D:
		if not bool(root.get_meta("peraviz_dummy_placeholder", false)):
			return true
	elif root is MultiMeshInstance3D:
		return true

	for child in root.get_children():
		if ignored_nodes.has(child):
			continue
		if _node_has_real_visual_descendants(child, ignored_nodes):
			return true

	return false

func _set_has_loaded_bounds(value: bool) -> void:
	_has_loaded_bounds = value
	if not value:
		preload("res://scripts/rendering/ambient_ground.gd").fit($Ground, AABB(), false)

func _rebuild_loaded_bounds() -> void:
	_has_loaded_bounds = false
	for child in proxies_root.get_children():
		if child is Node3D:
			_expand_loaded_bounds_from_node(child)
	preload("res://scripts/rendering/ambient_ground.gd").fit($Ground, _loaded_bounds, _has_loaded_bounds)
	if _shared_haze_controller != null:
		_shared_haze_controller.update(self, _loaded_bounds, _has_loaded_bounds and int(_visual_settings.get("beam_presentation", 1)) in [0, 2], _visual_settings)

func _create_scene_node(data: Dictionary) -> Node3D:
	return _node_factory.create_scene_node(data, _loader, _asset_cache)

func _reparent_fixture_visual_children(geometry_node: Node3D, model_root: Node3D) -> void:
	if geometry_node == null or model_root == null:
		return

	if model_root is MeshInstance3D:
		return

	var model_root_local: Transform3D = model_root.transform
	var moved_any_child: bool = false
	for child in model_root.get_children():
		if child is not Node3D:
			continue

		var child_node: Node3D = child
		var child_local_before: Transform3D = child_node.transform
		var child_local_after: Transform3D = model_root_local * child_local_before
		model_root.remove_child(child_node)
		child_node.owner = null
		geometry_node.add_child(child_node)
		child_node.transform = child_local_after
		moved_any_child = true

	if moved_any_child:
		model_root.queue_free()

func _build_visual_node(data: Dictionary, item_type: String, item_class: String, is_fixture: bool, visual_scale_hint: float, flip_orientation: bool = false) -> Node3D:
	var asset_path: String = str(data.get("asset_path", ""))
	var asset_kind: String = _extract_asset_kind(data, asset_path)
	if not asset_path.is_empty():
		var loaded: Variant = _load_3d_asset(asset_path, asset_kind, flip_orientation)
		if loaded is Node3D:
			var loaded_node: Node3D = loaded
			_force_double_sided_materials(loaded_node)
			return loaded_node
		print("[Peraviz] Asset fallback for missing/invalid model: ", asset_path, " type=", item_type, " class=", item_class, " asset_kind=", asset_kind)

	if item_type == "fixture" or item_type == "fixture_geometry":
		if asset_kind == "primitive":
			var primitive_mesh: Node3D = _create_gdtf_primitive_mesh(data)
			_force_double_sided_materials(primitive_mesh)
			return primitive_mesh
		return null

	var dummy_mesh: Node3D = _create_dummy_mesh(is_fixture, visual_scale_hint)
	_force_double_sided_materials(dummy_mesh)
	return dummy_mesh

func _force_double_sided_materials(root: Node) -> void:
	if root == null:
		return

	if root is MeshInstance3D:
		_apply_double_sided_to_mesh_instance(root as MeshInstance3D)
	elif root is MultiMeshInstance3D:
		_apply_double_sided_to_multimesh_instance(root as MultiMeshInstance3D)

	for child in root.get_children():
		_force_double_sided_materials(child)

func _apply_double_sided_to_mesh_instance(mesh_instance: MeshInstance3D) -> void:
	if mesh_instance == null:
		return

	if mesh_instance.material_override != null:
		mesh_instance.material_override = _duplicate_as_double_sided(mesh_instance.material_override)

	_apply_double_sided_to_mesh_surfaces(mesh_instance, mesh_instance.mesh)

func _apply_double_sided_to_multimesh_instance(multimesh_instance: MultiMeshInstance3D) -> void:
	if multimesh_instance == null:
		return

	if multimesh_instance.material_override != null:
		multimesh_instance.material_override = _duplicate_as_double_sided(multimesh_instance.material_override)

	var mesh: Mesh = multimesh_instance.multimesh.mesh if multimesh_instance.multimesh != null else null
	_apply_double_sided_to_mesh_surfaces(multimesh_instance, mesh)

func _apply_double_sided_to_mesh_surfaces(geometry_instance: GeometryInstance3D, mesh: Mesh) -> void:
	if geometry_instance == null or mesh == null:
		return

	var surface_count: int = mesh.get_surface_count()
	for surface_index in range(surface_count):
		var override_material: Material = geometry_instance.get_surface_override_material(surface_index)
		if override_material != null:
			geometry_instance.set_surface_override_material(surface_index, _duplicate_as_double_sided(override_material))
			continue

		var surface_material: Material = mesh.surface_get_material(surface_index)
		if surface_material != null:
			geometry_instance.set_surface_override_material(surface_index, _duplicate_as_double_sided(surface_material))
		else:
			geometry_instance.set_surface_override_material(surface_index, _create_default_double_sided_material())

func _duplicate_as_double_sided(material: Material) -> Material:
	if material is not BaseMaterial3D:
		return material

	var base_material: BaseMaterial3D = material as BaseMaterial3D
	if base_material.cull_mode == BaseMaterial3D.CULL_DISABLED:
		return material

	var duplicated_material: BaseMaterial3D = base_material.duplicate(true)
	duplicated_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return duplicated_material

func _create_default_double_sided_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material

func _extract_visual_scale_hint(data: Dictionary) -> float:
	if bool(data.get("has_basis", false)):
		var basis_x: Vector3 = data.get("basis_x", Vector3.RIGHT)
		var basis_y: Vector3 = data.get("basis_y", Vector3.UP)
		var basis_z: Vector3 = data.get("basis_z", Vector3.BACK)
		var average_basis_length: float = (basis_x.length() + basis_y.length() + basis_z.length()) / 3.0
		return max(average_basis_length, 0.0001)

	var node_scale: Vector3 = data.get("scale", Vector3.ONE)
	var average_scale: float = (abs(node_scale.x) + abs(node_scale.y) + abs(node_scale.z)) / 3.0
	if not is_finite(average_scale):
		return 1.0
	return max(average_scale, 0.0001)

func _load_3d_asset(asset_path: String, asset_kind_hint: String = "", flip_orientation: bool = false) -> Variant:
	var resolved_asset_kind: String = asset_kind_hint.to_lower()
	if resolved_asset_kind.is_empty() or resolved_asset_kind == "none":
		resolved_asset_kind = _infer_asset_kind_from_extension(asset_path)

	var extension: String = asset_path.get_extension().to_lower()
	if resolved_asset_kind == "mesh" or extension == "3ds":
		var mesh_cache_key: String = asset_path
		if flip_orientation:
			mesh_cache_key = "%s#flipped" % asset_path
		var cached_mesh: Mesh = _asset_cache.get_mesh(mesh_cache_key)
		if cached_mesh != null:
			var cached_mesh_instance := MeshInstance3D.new()
			cached_mesh_instance.mesh = cached_mesh
			cached_mesh_instance.set_meta("peraviz_asset_path", asset_path)
			cached_mesh_instance.set_meta("peraviz_asset_kind", "mesh")
			cached_mesh_instance.set_meta("peraviz_flip_orientation_applied", flip_orientation)
			return cached_mesh_instance

		var mesh_data: Dictionary = _loader.load_3ds_mesh_data(asset_path)
		if not bool(mesh_data.get("ok", false)):
			_asset_cache.mark_failed(asset_path)
			return null
		var mesh: ArrayMesh = _build_3ds_mesh(mesh_data, flip_orientation)
		if mesh == null:
			_asset_cache.mark_failed(asset_path)
			return null
		_asset_cache.store_mesh(mesh_cache_key, mesh)
		var mesh_instance := MeshInstance3D.new()
		mesh_instance.mesh = mesh
		mesh_instance.set_meta("peraviz_asset_path", asset_path)
		mesh_instance.set_meta("peraviz_asset_kind", "mesh")
		mesh_instance.set_meta("peraviz_flip_orientation_applied", flip_orientation)
		return mesh_instance

	if resolved_asset_kind == "scene" or extension == "glb" or extension == "gltf":
		var cached_scene_instance: Node3D = _asset_cache.instantiate_scene(asset_path)
		if cached_scene_instance != null:
			return cached_scene_instance

		var gltf := GLTFDocument.new()
		var state := GLTFState.new()
		var err: int = gltf.append_from_file(asset_path, state)
		if err != OK:
			_asset_cache.mark_failed(asset_path)
			return null
		var generated: Node = gltf.generate_scene(state)
		if generated is Node3D:
			var packed_scene := PackedScene.new()
			if packed_scene.pack(generated) == OK:
				_asset_cache.store_scene(asset_path, packed_scene)
				generated.free()
				return _asset_cache.instantiate_scene(asset_path)
		if generated != null:
			generated.free()
		_asset_cache.mark_failed(asset_path)
		return null

	var scene_instance: Node3D = _asset_cache.instantiate_scene(asset_path)
	if scene_instance != null:
		return scene_instance

	var resource: Resource = load(asset_path)
	if resource is PackedScene:
		_asset_cache.store_scene(asset_path, resource)
		return _asset_cache.instantiate_scene(asset_path)

	_asset_cache.mark_failed(asset_path)
	return null


func _extract_node_class(data: Dictionary, item_type: String) -> String:
	var node_class: String = str(data.get("class", ""))
	if node_class.is_empty():
		node_class = item_type
	return node_class

func _extract_asset_kind(data: Dictionary, asset_path: String) -> String:
	var kind: String = str(data.get("asset_kind", "")).to_lower()
	if kind.is_empty() or kind == "none":
		kind = _infer_asset_kind_from_extension(asset_path)
	return kind

func _infer_asset_kind_from_extension(asset_path: String) -> String:
	var extension: String = asset_path.get_extension().to_lower()
	if extension == "3ds":
		return "mesh"
	if extension == "glb" or extension == "gltf" or extension == "obj" or extension == "dae" or extension == "fbx" or extension == "stl":
		return "scene"
	return "none"


func _build_3ds_mesh(mesh_data: Dictionary, flip_orientation: bool = false) -> ArrayMesh:
	var vertices: PackedVector3Array = mesh_data.get("vertices", PackedVector3Array())
	var normals: PackedVector3Array = mesh_data.get("normals", PackedVector3Array())
	var texcoords: PackedVector2Array = mesh_data.get("texcoords", PackedVector2Array())
	var indices: PackedInt32Array = mesh_data.get("indices", PackedInt32Array())
	var texture_path: String = str(mesh_data.get("texture_path", ""))
	var has_material_base_color: bool = bool(mesh_data.get("has_material_base_color", false))
	var material_base_color_vec: Vector3 = mesh_data.get("material_base_color", Vector3.ONE)
	var material_base_color: Color = Color(material_base_color_vec.x, material_base_color_vec.y, material_base_color_vec.z, 1.0)
	if vertices.is_empty() or indices.is_empty():
		return null

	if flip_orientation:
		if (indices.size() % 3) != 0:
			push_warning("[Peraviz] 3DS mesh index count is not divisible by 3; skipping orientation flip.")
		else:
			for i in range(0, indices.size(), 3):
				var tmp: int = indices[i + 1]
				indices[i + 1] = indices[i + 2]
				indices[i + 2] = tmp

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	if texcoords.size() == vertices.size():
		arrays[Mesh.ARRAY_TEX_UV] = texcoords
	arrays[Mesh.ARRAY_INDEX] = indices

	var array_mesh := ArrayMesh.new()
	array_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)

	if not texture_path.is_empty() and texcoords.size() == vertices.size():
		var image := Image.new()
		var image_error: Error = image.load(texture_path)
		if image_error == OK:
			if image.get_format() != Image.FORMAT_RGBA8:
				image.convert(Image.FORMAT_RGBA8)
			var texture: ImageTexture = ImageTexture.create_from_image(image)
			var material := StandardMaterial3D.new()
			material.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
			material.albedo_texture = texture
			material.cull_mode = BaseMaterial3D.CULL_DISABLED
			array_mesh.surface_set_material(0, material)
		else:
			push_warning("[Peraviz] Failed to load 3DS texture image: %s (error=%d)" % [texture_path, image_error])
	elif has_material_base_color:
		var base_color_material := StandardMaterial3D.new()
		base_color_material.albedo_color = material_base_color
		base_color_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		array_mesh.surface_set_material(0, base_color_material)
	else:
		var textured_fallback_material := StandardMaterial3D.new()
		textured_fallback_material.albedo_color = Color(0.2, 0.2, 0.2, 1.0)
		textured_fallback_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		array_mesh.surface_set_material(0, textured_fallback_material)

	return array_mesh


func _create_dummy_mesh(is_fixture: bool, visual_scale_hint: float) -> Node3D:
	var mesh_instance := MeshInstance3D.new()
	mesh_instance.set_meta("peraviz_dummy_placeholder", true)
	var world_target_size: float = 0.35
	var normalized_scale: float = max(visual_scale_hint, 0.0001)
	var local_size_multiplier: float = world_target_size / normalized_scale
	if is_fixture:
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.15 * local_size_multiplier
		cone.height = 0.4 * local_size_multiplier
		mesh_instance.mesh = cone
	else:
		var box := BoxMesh.new()
		box.size = Vector3.ONE * (0.3 * local_size_multiplier)
		mesh_instance.mesh = box

	var material_key: String = "builtin://material/dummy_fixture" if is_fixture else "builtin://material/dummy_object"
	var material: Material = _asset_cache.get_material(material_key, true)
	if material == null:
		var base_material := StandardMaterial3D.new()
		base_material.albedo_color = Color(1.0, 0.5, 0.1) if is_fixture else Color(0.2, 0.8, 1.0)
		_asset_cache.store_material(material_key, base_material)
		material = _asset_cache.get_material(material_key, true)
	mesh_instance.material_override = material
	return mesh_instance

func _create_gdtf_primitive_mesh(data: Dictionary) -> Node3D:
	var primitive_type: String = str(data.get("primitive_type", "")).to_lower()
	var primitive_shape: String = _classify_gdtf_primitive_shape(primitive_type)
	var source_size_x: float = max(float(data.get("primitive_size_x", 0.1)), 0.001)
	var source_size_y: float = max(float(data.get("primitive_size_y", 0.1)), 0.001)
	var source_size_z: float = max(float(data.get("primitive_size_z", 0.1)), 0.001)
	# GDTF dimensions are authored in fixture source axes (X,Y,Z).
	# Peraviz maps source vectors to Godot as (X, Z, -Y), so primitive dimensions
	# must be remapped before creating Godot-native meshes.
	var sx: float = source_size_x
	var sy: float = source_size_z
	var sz: float = source_size_y
	var primitive_scale: Vector3 = Vector3(sx, sy, sz)
	var mesh_instance := MeshInstance3D.new()
	if primitive_shape == "sphere":
		var sphere := SphereMesh.new()
		sphere.radius = 0.5
		sphere.height = 1.0
		mesh_instance.mesh = sphere
	elif primitive_shape == "cylinder":
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 0.5
		cylinder.bottom_radius = 0.5
		cylinder.height = 1.0
		mesh_instance.mesh = cylinder
	elif primitive_shape == "cone":
		var cone := CylinderMesh.new()
		cone.top_radius = 0.0
		cone.bottom_radius = 0.5
		cone.height = 1.0
		mesh_instance.mesh = cone
	else:
		var box := BoxMesh.new()
		box.size = Vector3.ONE
		mesh_instance.mesh = box
	mesh_instance.scale = primitive_scale

	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.2, 0.2, 0.22, 1.0)
	material.roughness = 0.3
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_instance.material_override = material
	return mesh_instance

func _classify_gdtf_primitive_shape(primitive_type: String) -> String:
	var normalized: String = primitive_type.strip_edges().to_lower()
	if normalized.is_empty() or normalized == "undefined":
		return "box"

	if normalized.contains("cone"):
		return "cone"
	if normalized.contains("cylinder"):
		return "cylinder"
	if normalized.contains("sphere"):
		return "sphere"

	if normalized in ["yoke", "scanner", "scanner1_1", "pigtail"]:
		return "cylinder"
	if normalized in ["head"]:
		return "sphere"
	if normalized in ["base", "base1_1", "conventional", "conventional1_1", "cube"]:
		return "box"

	return "box"

func _clear_scene() -> void:
	_scene_load_generation += 1
	if app_shell != null and app_shell._configured: app_shell.retire_scene()
	if _fixture_light_apply_service != null:
		_fixture_light_apply_service.reset_scene_state()
	_clear_fixture_inspection_panel()
	_clear_fixture_node_cache()
	for renderer in _beam_renderers.values():
		renderer.reset_scene_state()
	_native_target_registry.clear()
	_fixture_row_provider.clear()
	_scene_import_service.clear_scene(
		_scene_registry,
		proxies_root,
		_node_index,
		_asset_cache,
		_fixture_emissive_cache,
		_fixture_emitter_light_cache,
		_fixture_emitter_photometrics,
		_fixture_gobo_projector,
		Callable(self, "_clear_selected_fixture"),
		Callable(self, "_clear_debug_gizmos"),
		Callable(self, "_set_has_loaded_bounds")
	)

func _register_fixture_registry(nodes: Array) -> void:
	await _fixture_binding_service.register_fixture_registry(nodes, _node_index, _scene_registry, Callable(self, "_extract_emitter_photometrics"))

func _read_manual_fixture_test_setting() -> bool:
	var setting_enabled: bool = bool(ProjectSettings.get_setting("peraviz_manual_fixture_test", false))
	if setting_enabled:
		return true
	return preload("res://scripts/runtime/application_arguments.gd").has_flag(MANUAL_TEST_FLAG)

func _populate_fixture_list() -> void:
	_fixture_debug_controller.populate_fixture_list()

func _resolve_fixture_uuid_from_node(node: Node) -> String:
	return _fixture_binding_service.resolve_fixture_uuid_from_node(node)

func _attach_fixture_pick_colliders(fixture_uuid: String, fixture_node: Node3D) -> void:
	_fixture_binding_service.attach_fixture_pick_colliders(fixture_uuid, fixture_node)

func _attach_fixture_pick_colliders_recursive(fixture_uuid: String, node: Node) -> void:
	if node is MeshInstance3D:
		_attach_pick_collider_to_mesh(node as MeshInstance3D, fixture_uuid)
	if node is Node:
		node.set_meta("peraviz_fixture_uuid", fixture_uuid)
	for child in node.get_children():
		_attach_fixture_pick_colliders_recursive(fixture_uuid, child)

func _attach_pick_collider_to_mesh(mesh_instance: MeshInstance3D, fixture_uuid: String) -> void:
	if mesh_instance == null or mesh_instance.mesh == null:
		return
	var mesh_bounds: AABB = mesh_instance.get_aabb()
	if mesh_bounds.size == Vector3.ZERO:
		return

	var static_body := StaticBody3D.new()
	static_body.name = "FixturePickBody"
	static_body.set_meta("peraviz_fixture_uuid", fixture_uuid)
	mesh_instance.add_child(static_body)

	var shape := BoxShape3D.new()
	shape.size = mesh_bounds.size
	var collision := CollisionShape3D.new()
	collision.shape = shape
	collision.position = mesh_bounds.get_center()
	static_body.add_child(collision)

func _clear_selected_fixture(reason: String) -> void:
	_fixture_debug_controller.clear_selected_fixture(reason)
	_sync_selected_fixture_badge()

func _sync_selection_state(reason: String) -> void:
	_fixture_debug_controller.sync_selection_state(reason)
	_sync_selected_fixture_badge()

func _refresh_fixture_debug_panel() -> void:
	_fixture_debug_controller.set_manual_fixture_test_enabled(_read_manual_fixture_test_setting())

func _is_manual_fixture_test_enabled() -> bool:
	return manual_fixture_toggle.button_pressed

func _apply_fixture_controls_from_debug(fixture_uuid: String, values: Dictionary, reason: String) -> void:
	if app_shell != null and app_shell._configured and not app_shell.document.activation.state.effective_enabled(fixture_uuid): return
	var pan: float = float(values.get("pan", 0.0))
	var tilt: float = float(values.get("tilt", 0.0))
	var dimmer: float = float(values.get("dimmer", 100.0))
	_apply_pan_tilt_to_fixture(fixture_uuid, pan, tilt)
	_apply_dimmer_feedback_to_fixture(fixture_uuid, dimmer)
	_print_emitter_debug_vectors(fixture_uuid, reason, pan, tilt, dimmer)

func _apply_pan_tilt_to_fixture(fixture_uuid: String, pan_degrees: float, tilt_degrees: float) -> void:
	_apply_pan_tilt_components_to_fixture(fixture_uuid, true, pan_degrees, true, tilt_degrees)

func _apply_pan_tilt_components_to_fixture(fixture_uuid: String,
		has_pan: bool,
		pan_degrees: float,
		has_tilt: bool,
		tilt_degrees: float) -> void:
	var axis_entry: Dictionary = _get_fixture_axis_nodes(fixture_uuid)
	var pan_axis: Node3D = axis_entry.get("pan", null) as Node3D
	var tilt_axis: Node3D = axis_entry.get("tilt", null) as Node3D
	if has_pan and pan_axis != null:
		pan_axis.rotation_degrees.y = pan_degrees
	if has_tilt and tilt_axis != null:
		tilt_axis.rotation_degrees.x = tilt_degrees

func _configure_native_target_registry() -> void:
	_native_target_registry.configure({
		"node_index": _node_index,
		"scene_registry": _scene_registry,
		"callbacks": {
			"collect_emitter_lights": Callable(self, "_collect_fixture_emitter_lights"),
			"get_emitter_photometrics": Callable(self, "_get_fixture_emitter_photometrics"),
			"ensure_beam_runtime": Callable(self, "_ensure_beam_runtime_for_light"),
			"prepare_deferred_shaft": Callable(self, "_prepare_deferred_shaft"),
			"get_beam_resource": Callable(self, "_get_beam_resource_for_light"),
			"apply_beam_optics": Callable(self, "_apply_beam_optics_for_light"),
			"present_native_gobo": Callable(self, "_present_native_gobo"),
		},
	})

func _present_native_gobo(light: SpotLight3D, texture: Texture2D, gobo_rotation_degrees: float) -> void:
	preload("res://scripts/runtime/native_gobo_presentation.gd").present(self, light, texture, gobo_rotation_degrees)

func _refresh_native_gobo_presentation(light: SpotLight3D, texture: Texture2D = null, update_light_state: bool = true) -> void:
	SurfaceFootprintPresentation.refresh(self, light, texture, update_light_state)

func _get_presentation_diagnostics(base_counters: Dictionary) -> Dictionary:
	var result: Dictionary = base_counters.duplicate(false)
	result["beam_renderer_mode"] = _active_beam_mode
	result["beam_presentation"] = _active_beam_presentation
	var active_ids: Dictionary = _fixture_light_apply_service.get_active_physical_emitter_ids() if _fixture_light_apply_service != null else {}
	result.merge(_native_target_registry.get_presentation_ownership_diagnostics(active_ids), true)
	var cached_ids: Dictionary = {}
	for lights_item in _fixture_emitter_light_cache.values():
		for light_item in lights_item:
			if light_item is SpotLight3D and is_instance_valid(light_item):
				cached_ids[light_item.get_instance_id()] = true
	result["cached_fixture_lights"] = cached_ids.size()
	var haze: FogVolume = _shared_haze_controller.get_volume() if _shared_haze_controller != null else null
	result["shared_haze"] = haze != null and haze.visible
	result["shared_haze_density"] = float(_visual_settings.get("shared_haze_density", 0.0))
	if _active_beam_renderer != null and _active_beam_renderer.has_method("get_proxy_diagnostics"):
		result.merge(_active_beam_renderer.get_proxy_diagnostics(), true)
	return result

func _set_native_presentation_enabled(enabled: bool) -> void:
	_native_target_registry.set_presentation_enabled(enabled)

func _register_native_runtime_targets(renderer_manifest: Array, budget: SceneLoadBudget = null) -> bool:
	if _fixture_light_apply_service != null:
		_fixture_light_apply_service.reset_scene_state()
	if _dmx_controller != null:
		_fixture_light_apply_service.set_render_diagnostic_mode(_dmx_controller.get_render_diagnostic_mode())
	if budget != null:
		if not await budget.checkpoint(true): return false
		budget.phase = "godot_targets"
	var resources_start := Time.get_ticks_usec()
	await _native_target_registry.install_manifest(renderer_manifest, budget)
	_scene_setup_resource_metrics["godot_targets_ms"] = (Time.get_ticks_usec() - resources_start) / 1000.0
	resources_start = Time.get_ticks_usec()
	if budget != null and not budget.valid(): return false
	if budget != null:
		if not await budget.checkpoint(true): return false
		budget.phase = "dense_binding"
	var installed: bool = await _fixture_light_apply_service.install_dense_presentation(self, _native_target_registry, budget)
	_scene_setup_resource_metrics["aggregate_material_binding_ms"] = (Time.get_ticks_usec() - resources_start) / 1000.0
	return installed

func _install_native_gobo_assets(asset_rows: Array, budget: SceneLoadBudget = null) -> void:
	await _native_target_registry.install_gobo_assets(asset_rows, budget)

func _apply_native_gobo_selection(beam_target_id: int, wheel_id: int, wheel_instance_index: int, slot_index: int, asset_id: int, selection_mode: int) -> Dictionary:
	var result: Dictionary = _native_target_registry.apply_gobo_selection(beam_target_id, wheel_id, wheel_instance_index, slot_index, asset_id, selection_mode)
	if int(result.get("topology_updates", 0)) > 0:
		var target_record: Dictionary = _native_target_registry.get_beam_output_record(beam_target_id)
		for light_item in target_record.get("emitter_anchors", []):
			var light: SpotLight3D = light_item as SpotLight3D
			if light != null:
				_apply_beam_optics_for_light(light, light.get_meta("peraviz_beam_last_params", {}))
	return result

func _apply_native_gobo_indexed_rotation(beam_target_id: int, wheel_id: int, wheel_instance_index: int, angle_degrees: float) -> Dictionary:
	return _native_target_registry.apply_gobo_indexed_rotation(beam_target_id, wheel_id, wheel_instance_index, angle_degrees)

func _apply_native_gobo_rotation_state(beam_target_id: int, wheel_id: int, wheel_instance_index: int, rotation_mode: int, revision: int, phase_degrees: float, angular_velocity_dps: float, reference_seconds: float, native_now_seconds: float) -> Dictionary:
	return _native_target_registry.apply_gobo_rotation_state(beam_target_id, wheel_id, wheel_instance_index, rotation_mode, revision, phase_degrees, angular_velocity_dps, reference_seconds, native_now_seconds)

func _apply_native_transform_targets(pan_component_id: int, tilt_component_id: int, pan_degrees: float, tilt_degrees: float) -> Dictionary:
	return _native_target_registry.apply_transform_targets(pan_component_id, tilt_component_id, pan_degrees, tilt_degrees)

func _apply_native_transform_targets_fast(pan_component_id: int, tilt_component_id: int, pan_degrees: float, tilt_degrees: float) -> bool:
	return _native_target_registry.apply_transform_targets_fast(pan_component_id, tilt_component_id, pan_degrees, tilt_degrees)

func _has_native_dimmer_target(dimmer_target_id: int) -> bool:
	return _native_target_registry.has_dimmer_target(dimmer_target_id)

func _get_native_dimmer_target_record(dimmer_target_id: int) -> Dictionary:
	return _native_target_registry.get_dimmer_target_record(dimmer_target_id)

func _has_native_optics_target(optics_target_id: int) -> bool:
	return _native_target_registry.has_optics_target(optics_target_id)

func _has_native_color_target(color_target_id: int) -> bool:
	return _native_target_registry.has_color_target(color_target_id)

func _get_native_optics_target_record(optics_target_id: int) -> Dictionary:
	return _native_target_registry.get_optics_target_record(optics_target_id)

func _get_native_color_target_record(color_target_id: int) -> Dictionary:
	return _native_target_registry.get_color_target_record(color_target_id)

func _has_native_beam_output_record(beam_target_id: int) -> bool:
	return _native_target_registry.has_beam_output_record(beam_target_id)

func _get_native_beam_output_record(beam_target_id: int) -> Dictionary:
	return _native_target_registry.get_beam_output_record(beam_target_id)

func _get_native_target_failure(target_id: int) -> Variant:
	return _native_target_registry.get_target_failure(target_id)

func _get_native_target_registry_summary() -> Dictionary:
	return _native_target_registry.get_summary()

func _apply_beam_optics_for_light(light: SpotLight3D, beam_params: Dictionary) -> Dictionary:
	if _fixture_light_apply_service._render_diagnostic_mode != "full": return {"applied": false, "diagnostic_suppressed": true}
	if _active_beam_renderer != null and _active_beam_renderer.has_method("apply_beam_optics"):
		return _active_beam_renderer.apply_beam_optics(light, beam_params)
	return {"applied": false, "failure_reason": "active beam renderer lacks BeamOptics API"}

func _get_beam_resource_for_light(light: SpotLight3D) -> MeshInstance3D:
	if _active_beam_renderer != null and _active_beam_renderer.has_method("get_beam_resource"):
		return _active_beam_renderer.get_beam_resource(light) as MeshInstance3D
	return null

func _find_axis_for_role(axis_nodes: Array, role: String) -> Node3D:
	if axis_nodes.is_empty():
		return null

	var role_name_hints: PackedStringArray = PackedStringArray([role])
	if role == "pan":
		role_name_hints.append("yoke")
	if role == "tilt":
		role_name_hints.append("head")

	for node in axis_nodes:
		if node == null:
			continue
		var normalized: String = node.name.to_lower()
		for hint in role_name_hints:
			if normalized.contains(hint):
				return node

	if role == "pan":
		return axis_nodes[0]
	if role == "tilt" and axis_nodes.size() > 1:
		return axis_nodes[1]
	return axis_nodes[0]

func _apply_dmx_visual_frame(dmx_fixture_runtime: DmxFixtureRuntime, receiver, delta_sec: float) -> Dictionary:
	if dmx_fixture_runtime == null:
		return {"updated": 0, "skipped": 0, "universes_changed": 0, "fixtures_considered": 0, "controls": []}
	if _fixture_light_apply_service == null:
		_fixture_light_apply_service = FixtureLightApplyServiceScript.new()
	return dmx_fixture_runtime.apply_visual_frame(receiver, self, _fixture_light_apply_service, delta_sec)

func _apply_live_visual_gobo_to_light(fixture_uuid: String, light: SpotLight3D, visual_gobo_state: Dictionary, live_controls: Dictionary = {}) -> Dictionary:
	if _fixture_gobo_projector == null or light == null or not is_instance_valid(light):
		return {"applied": false, "topology_changed": false}
	var controls: Dictionary = live_controls
	if controls.is_empty():
		_record_live_gobo_diagnostic(fixture_uuid, light, visual_gobo_state, {"controls_found": false})
		return {"applied": false, "topology_changed": false, "controls_found": false}
	var resolved_gobo_controls: Dictionary = _resolve_gobo_controls(controls)
	var gobo_source_controls: Dictionary = {
		"capabilities": controls.get("capabilities", {}),
		"gobo_norm": visual_gobo_state.get("gobo_norm", controls.get("gobo_norm", 0.0)),
		"gobo_raw_value": controls.get("gobo_raw_value", 0),
		"gobo_resolution_bits": controls.get("gobo_resolution_bits", 8),
		"gobo_index_norm": visual_gobo_state.get("gobo_index_norm", controls.get("gobo_index_norm", 0.0)),
		"has_gobo_index": controls.get("has_gobo_index", false),
		"gobo_rotation_norm": visual_gobo_state.get("gobo_rotation_norm", controls.get("gobo_rotation_norm", 0.0)),
		"has_gobo_rotation": controls.get("has_gobo_rotation", false),
		"gobo_rotation_deg": controls.get("gobo_rotation_deg", float(_visual_settings.get("gobo_rotation_deg", 0.0))),
		"gobo_debug_override_enabled": controls.get("gobo_debug_override_enabled", false),
		"gobo_debug_comparison_mode": controls.get("gobo_debug_comparison_mode", 0),
		"gobo_debug_shake_enabled": controls.get("gobo_debug_shake_enabled", false),
		"gobo_debug_shake_amplitude_deg": controls.get("gobo_debug_shake_amplitude_deg", 0.0),
		"gobo_debug_shake_frequency_hz": controls.get("gobo_debug_shake_frequency_hz", 0.0),
		"gobo_debug_shake_waveform": controls.get("gobo_debug_shake_waveform", 0),
		"frame_delta_sec": visual_gobo_state.get("frame_delta_sec", controls.get("frame_delta_sec", 0.0)),
		"use_native_shadow_gobo_mask": int(_visual_settings.get("beam_presentation", 1)) == 2,
		"gobo_scale": controls.get("gobo_scale", 1.0),
		"gobo_slots": resolved_gobo_controls.get("gobo_slots", []),
		"gobo_runtime_bindings": resolved_gobo_controls.get("gobo_runtime_bindings", []),
		"has_gobo": resolved_gobo_controls.get("has_gobo", false),
		"gobo_ranges": resolved_gobo_controls.get("gobo_ranges", controls.get("gobo_ranges", [])),
	}
	var before_compositions: int = int(_fixture_gobo_projector.get_debug_counters().get("texture_compositions", 0))
	var gobo_controls: Dictionary = BeamOpticsControllerScript.BuildGoboControls(gobo_source_controls, _visual_settings, _cached_beam_defaults)
	var topology_changed: bool = _fixture_gobo_projector.apply_gobo_projection(light, gobo_controls)
	var has_texture_meta: bool = light.has_meta("peraviz_gobo_texture") and light.get_meta("peraviz_gobo_texture") != null
	var debug_counters: Dictionary = _fixture_gobo_projector.get_debug_counters()
	var projector_diagnostics: Dictionary = light.get_meta("peraviz_live_gobo_projector_diagnostics", {}) if light.has_meta("peraviz_live_gobo_projector_diagnostics") else {}
	light.set_meta("peraviz_gobo_debug_counters", debug_counters)
	_record_live_gobo_diagnostic(fixture_uuid, light, visual_gobo_state, {
		"controls_found": true,
		"has_gobo": bool(gobo_controls.get("has_gobo", false)),
		"gobo_slot_count": (gobo_controls.get("gobo_slots", []) as Array).size(),
		"gobo_range_count": (gobo_controls.get("gobo_ranges", []) as Array).size(),
		"runtime_binding_count": (gobo_controls.get("gobo_runtime_bindings", []) as Array).size(),
		"raw_gobo_value": int(gobo_controls.get("gobo_raw_value", -1)),
		"texture_meta_present_after_projector": has_texture_meta,
		"resolved_slot_index": int(projector_diagnostics.get("resolved_slot_index", -1)),
		"texture_path": str(projector_diagnostics.get("texture_path", "")),
		"texture_load_success": bool(projector_diagnostics.get("texture_load_success", false)),
	})
	return {
		"applied": true,
		"topology_changed": topology_changed,
		"motion_state_updated": bool(visual_gobo_state.get("parametric_changed", false)),
		"texture_compositions": int(debug_counters.get("texture_compositions", before_compositions)),
		"texture_meta_present_after_projector": has_texture_meta,
	}

func _record_live_gobo_diagnostic(fixture_uuid: String, light: SpotLight3D, visual_gobo_state: Dictionary, values: Dictionary) -> void:
	var diagnostics: Dictionary = visual_gobo_state.get("diagnostics", {})
	diagnostics.merge(values, true)
	if light != null and is_instance_valid(light):
		light.set_meta("peraviz_live_gobo_diagnostics", diagnostics)
	var key: String = "live_gobo:" + fixture_uuid + ":" + str(diagnostics.get("controls_found", false)) + ":" + str(diagnostics.get("texture_meta_present_after_projector", false))
	if not bool(_visual_settings.get("beam_debug_optics", false)) or _live_gobo_diagnostic_keys.has(key):
		return
	_live_gobo_diagnostic_keys[key] = true
	print("[PeravizLiveGobo] fixture=%s controls=%s has_gobo=%s slots=%d ranges=%d runtime_bindings=%d raw=%d texture_meta=%s" % [fixture_uuid, str(bool(diagnostics.get("controls_found", false))), str(bool(diagnostics.get("has_gobo", false))), int(diagnostics.get("gobo_slot_count", 0)), int(diagnostics.get("gobo_range_count", 0)), int(diagnostics.get("runtime_binding_count", 0)), int(diagnostics.get("raw_gobo_value", -1)), str(bool(diagnostics.get("texture_meta_present_after_projector", false)))])

func _record_live_visual_gobo_beam_result(_fixture_uuid: String, light: SpotLight3D) -> void:
	if light == null or not is_instance_valid(light):
		return
	var diagnostics: Dictionary = light.get_meta("peraviz_live_gobo_diagnostics", {}) if light.has_meta("peraviz_live_gobo_diagnostics") else {}
	diagnostics["beam_gobo_consumed"] = bool(light.get_meta("peraviz_last_beam_gobo_consumed", false))
	diagnostics["beam_renderer_mode"] = str(light.get_meta("peraviz_last_beam_renderer_mode", ""))
	light.set_meta("peraviz_live_gobo_diagnostics", diagnostics)

func _apply_dmx_controls_to_fixture(fixture_uuid: String, controls: Dictionary) -> void:
	if _fixture_light_apply_service == null:
		_fixture_light_apply_service = FixtureLightApplyServiceScript.new()
	_fixture_light_apply_service.apply_dmx_controls_to_fixture(self, fixture_uuid, controls)

func _resolve_capability_bucket(controls: Dictionary, capability_type: String) -> Array:
	return _fixture_light_apply_service.resolve_capability_bucket(controls, capability_type)

func _resolve_first_capability_block(controls: Dictionary, capability_type: String) -> Dictionary:
	return _fixture_light_apply_service.resolve_first_capability_block(controls, capability_type)

func _resolve_pan_tilt_controls(controls: Dictionary) -> Dictionary:
	return _fixture_light_apply_service.resolve_pan_tilt_controls(controls)

func _resolve_dimmer_controls(controls: Dictionary) -> Dictionary:
	return _fixture_light_apply_service.resolve_dimmer_controls(controls)

func _resolve_color_wheel_controls(controls: Dictionary) -> Dictionary:
	return _fixture_light_apply_service.resolve_color_wheel_controls(controls)

func _resolve_gobo_controls(controls: Dictionary) -> Dictionary:
	return _fixture_light_apply_service.resolve_gobo_controls(controls)

func _has_lighting_controls(controls: Dictionary) -> bool:
	return _fixture_light_apply_service.has_lighting_controls(controls)

func _apply_dimmer_feedback_to_fixture(fixture_uuid: String, dimmer: float, controls: Dictionary = {}) -> void:
	_fixture_light_apply_service.apply_dimmer_feedback_to_fixture(self, fixture_uuid, dimmer, controls)

func _prepare_fixture_node_cache(fixture_uuid: String) -> void:
	_get_fixture_geometry_nodes(fixture_uuid)
	_get_fixture_emitter_nodes(fixture_uuid)
	_get_fixture_axis_nodes(fixture_uuid)

func _clear_fixture_node_cache() -> void:
	_fixture_geometry_nodes_cache.clear()
	_fixture_emitter_nodes_cache.clear()
	_fixture_axis_nodes_cache.clear()

func _get_fixture_geometry_nodes(fixture_uuid: String) -> Array:
	if _fixture_geometry_nodes_cache.has(fixture_uuid):
		return _fixture_geometry_nodes_cache.get(fixture_uuid, [])
	var nodes: Array = _to_node3d_array(_scene_registry.get_anchor(fixture_uuid, "geometry_nodes"))
	_fixture_geometry_nodes_cache[fixture_uuid] = nodes
	return nodes

func _get_fixture_emitter_nodes(fixture_uuid: String) -> Array:
	if _fixture_emitter_nodes_cache.has(fixture_uuid):
		return _fixture_emitter_nodes_cache.get(fixture_uuid, [])
	var nodes: Array = _to_node3d_array(_scene_registry.get_anchor(fixture_uuid, "emitters"))
	_fixture_emitter_nodes_cache[fixture_uuid] = nodes
	return nodes

func _get_fixture_axis_nodes(fixture_uuid: String) -> Dictionary:
	if _fixture_axis_nodes_cache.has(fixture_uuid):
		return _fixture_axis_nodes_cache.get(fixture_uuid, {})
	var axis_nodes: Array = _to_node3d_array(_scene_registry.get_anchor(fixture_uuid, "axis"))
	var axis_entry: Dictionary = {
		"pan": _find_axis_for_role(axis_nodes, "pan"),
		"tilt": _find_axis_for_role(axis_nodes, "tilt"),
	}
	_fixture_axis_nodes_cache[fixture_uuid] = axis_entry
	return axis_entry

func _collect_fixture_emissive_materials(fixture_uuid: String, geometry_nodes: Array) -> Array:
	if _fixture_emissive_cache.has(fixture_uuid):
		return _fixture_emissive_cache.get(fixture_uuid, [])

	var materials: Array = []
	for geometry in geometry_nodes:
		_collect_emissive_materials_recursive(geometry, materials)
	_fixture_emissive_cache[fixture_uuid] = materials
	return materials

func _collect_fixture_emitter_lights(fixture_uuid: String, emitter_nodes: Array) -> Array:
	if _fixture_emitter_light_cache.has(fixture_uuid):
		return _fixture_emitter_light_cache.get(fixture_uuid, [])

	var lights: Array = []
	for emitter_node in emitter_nodes:
		if emitter_node == null:
			continue
		var light: SpotLight3D = _find_or_create_emitter_light(emitter_node)
		if light != null:
			lights.append(light)

	_fixture_emitter_light_cache[fixture_uuid] = lights
	return lights

func _resolve_fixture_beam_color(emitter_photometrics: Array, controls: Dictionary) -> Color:
	if emitter_photometrics.is_empty():
		return _derive_emitter_color(DEFAULT_EMITTER_PHOTOMETRICS, controls, BEAM_COLOR_TEMPERATURE_STRENGTH)

	var accumulated_color: Color = Color.BLACK
	var samples: int = 0
	for entry in emitter_photometrics:
		if entry is not Dictionary:
			continue
		accumulated_color += _derive_emitter_color(entry, controls, BEAM_COLOR_TEMPERATURE_STRENGTH)
		samples += 1
	if samples <= 0:
		return _derive_emitter_color(DEFAULT_EMITTER_PHOTOMETRICS, controls, BEAM_COLOR_TEMPERATURE_STRENGTH)
	var inverse_samples: float = 1.0 / float(samples)
	return Color(accumulated_color.r * inverse_samples, accumulated_color.g * inverse_samples, accumulated_color.b * inverse_samples, 1.0)

func _find_or_create_emitter_light(emitter_node: Node3D) -> SpotLight3D:
	var lens_radius: float = _estimate_emitter_lens_radius(emitter_node)
	for child in emitter_node.get_children():
		if child is SpotLight3D and child.name == "PeravizEmitterLight":
			# Discovery preserves a live dense-bound light, including projector roll.
			# Initial visibility, energy and optical defaults are assigned at creation.
			return child

	var light := SpotLight3D.new()
	light.name = "PeravizEmitterLight"
	light.position = Vector3.ZERO
	light.rotation_degrees = EMITTER_LIGHT_DIRECTION_FIX
	light.light_negative = false
	light.light_energy = 0.0
	light.light_projector = null
	light.visible = false
	light.shadow_enabled = false
	light.shadow_bias = 0.05
	light.shadow_normal_bias = 1.2
	light.spot_range = 60.0
	light.spot_angle = 25.0
	light.spot_attenuation = 2.0
	light.set_meta("peraviz_lens_radius", lens_radius)
	emitter_node.add_child(light)
	return light

func _estimate_emitter_lens_radius(emitter_node: Node3D) -> float:
	var default_radius: float = 0.03
	if emitter_node == null:
		return default_radius

	var hinted_radius: float = _estimate_emitter_lens_radius_from_root(emitter_node, true)
	if hinted_radius > 0.0:
		return hinted_radius

	# Some fixtures do not name the lens geometry explicitly; fallback to nearest
	# mesh around the emitter origin so we still keep beam base and lens width aligned.
	var fallback_radius: float = _estimate_emitter_lens_radius_from_root(emitter_node, false)
	if fallback_radius > 0.0:
		return fallback_radius

	if emitter_node.get_parent() is Node3D:
		var parent_node: Node3D = emitter_node.get_parent() as Node3D
		var parent_hinted_radius: float = _estimate_emitter_lens_radius_from_root(parent_node, true)
		if parent_hinted_radius > 0.0:
			return parent_hinted_radius
		var parent_fallback_radius: float = _estimate_emitter_lens_radius_from_root(parent_node, false)
		if parent_fallback_radius > 0.0:
			return parent_fallback_radius
	return default_radius

func _estimate_emitter_lens_radius_from_root(root: Node3D, require_name_hints: bool) -> float:
	if _beam_aperture_measurement_service == null:
		_beam_aperture_measurement_service = BeamApertureMeasurementServiceScript.new()
	var measurement: Dictionary = _beam_aperture_measurement_service.measure_circular_aperture(root, require_name_hints)
	return float(measurement.get("measured_model_aperture_radius_m", -1.0))

func _get_fixture_emitter_photometrics(fixture_uuid: String) -> Array:
	if _fixture_emitter_photometrics.has(fixture_uuid):
		return _fixture_emitter_photometrics.get(fixture_uuid, [])
	var entries: Variant = _scene_registry.get_anchor(fixture_uuid, "emitter_photometrics")
	if entries is Array:
		_fixture_emitter_photometrics[fixture_uuid] = entries
		return entries
	var empty: Array = []
	_fixture_emitter_photometrics[fixture_uuid] = empty
	return empty

func _extract_emitter_photometrics(item: Dictionary) -> Dictionary:
	var data: Dictionary = DEFAULT_EMITTER_PHOTOMETRICS.duplicate(true)
	for key in ["beam_type", "beam_angle", "field_angle"]:
		data[key + "_explicit"] = bool(item.get("has_" + key, false))
	if bool(item.get("has_luminous_flux", false)):
		data["luminous_flux"] = float(item.get("luminous_flux", data["luminous_flux"]))
	if bool(item.get("has_color_temperature", false)):
		data["has_color_temperature"] = true
		data["color_temperature"] = float(item.get("color_temperature", data["color_temperature"]))
	if bool(item.get("has_beam_angle", false)):
		data["beam_angle"] = float(item.get("beam_angle", data["beam_angle"]))
	if bool(item.get("has_field_angle", false)):
		data["field_angle"] = float(item.get("field_angle", data["field_angle"]))
	if bool(item.get("has_beam_radius", false)):
		data["beam_radius"] = float(item.get("beam_radius", data["beam_radius"]))
		data["official_beam_radius_m"] = data["beam_radius"]
		data["beam_radius_from_gdtf"] = true
		data["beam_radius_source"] = "explicit"
	if bool(item.get("has_beam_type", false)):
		data["beam_type"] = str(item.get("beam_type", "Spot"))
	if bool(item.get("has_throw_ratio", false)):
		data["throw_ratio"] = float(item.get("throw_ratio", 1.0))
	if bool(item.get("has_rectangle_ratio", false)):
		data["rectangle_ratio"] = float(item.get("rectangle_ratio", 1.0))
	if bool(item.get("has_dominant_wavelength", false)):
		data["dominant_wavelength"] = float(item.get("dominant_wavelength", 0.0))
	return data

func _get_render_ready_values(controls: Dictionary) -> PackedFloat32Array:
	var values: Variant = controls.get("render_ready_values", PackedFloat32Array())
	return values if values is PackedFloat32Array else PackedFloat32Array()

func _render_ready_color(values: PackedFloat32Array) -> Color:
	if values.size() < 9:
		return Color.WHITE
	return Color(clamp(values[4], 0.0, 1.0), clamp(values[5], 0.0, 1.0), clamp(values[6], 0.0, 1.0), 1.0)

func _build_cached_beam_params(light: SpotLight3D, beam_angle: float, beam_color: Color, normalized_dimmer: float, scaled_intensity: float, lens_radius: float, beam_defaults: Dictionary) -> Dictionary:
	var cache_key: String = "%.4f|%.4f|%.4f|%.4f|%.4f|%.4f|%d" % [
		beam_angle,
		beam_color.r,
		beam_color.g,
		beam_color.b,
		lens_radius,
		light.spot_range,
		1 if light.visible else 0,
	]
	var params: Dictionary
	if _beam_params_template_cache.has(cache_key):
		params = (_beam_params_template_cache.get(cache_key, {}) as Dictionary).duplicate(false)
	else:
		params = BeamOpticsControllerScript.BuildBeamParams(
			light,
			beam_angle,
			beam_color,
			0.0,
			0.0,
			lens_radius,
			_visual_settings,
			beam_defaults,
			beam_defaults
		)
		if _beam_params_template_cache.size() >= BEAM_PARAMS_TEMPLATE_CACHE_LIMIT:
			_beam_params_template_cache.clear()
		_beam_params_template_cache[cache_key] = params.duplicate(false)
	params["normalized_dimmer"] = clamp(normalized_dimmer, 0.0, 1.0)
	params["scaled_intensity"] = scaled_intensity
	params["beam_intensity"] = scaled_intensity
	return params

func _select_render_near_radius(photometric: Dictionary, measured_lens_radius: float) -> Dictionary:
	return BeamGeometryCalculatorScript.select_render_near_radius(photometric, measured_lens_radius)

func _apply_emitter_light_state(light: SpotLight3D, photometric: Dictionary, normalized_dimmer: float, controls: Dictionary = {}) -> void:
	var last_state: Dictionary = _get_or_create_emitter_last_state(light)
	var render_ready_values: PackedFloat32Array = _get_render_ready_values(controls)
	var has_render_ready: bool = render_ready_values.size() >= 9
	var luminous_flux: float = max(float(photometric.get("luminous_flux", 10000.0)), 0.0)
	var beam_angle: float = render_ready_values[3] if has_render_ready else clamp(float(photometric.get("beam_angle", 25.0)), 0.1, EMITTER_LIGHT_MAX_BEAM_ANGLE_DEG)
	var dimmer_controls: Dictionary = _resolve_dimmer_controls(controls)
	if not has_render_ready and bool(dimmer_controls.get("has_zoom", false)):
		var zoom_norm: float = clamp(float(dimmer_controls.get("zoom_norm", 0.0)), 0.0, 1.0)
		var zoom_limits: Dictionary = _resolve_zoom_beam_limits(light, controls)
		var zoom_min_angle: float = float(zoom_limits.get("min_beam_angle", EMITTER_ZOOM_DEFAULT_MIN_BEAM_ANGLE_DEG))
		var zoom_max_angle: float = float(zoom_limits.get("max_beam_angle", EMITTER_ZOOM_DEFAULT_MAX_BEAM_ANGLE_DEG))
		beam_angle = lerp(zoom_min_angle, zoom_max_angle, zoom_norm)

	_set_light_property_bool(light, "visible", normalized_dimmer > 0.0001, last_state)
	var base_light_energy: float = render_ready_values[0] if has_render_ready else luminous_flux * normalized_dimmer * EMITTER_LIGHT_ENERGY_SCALE
	_set_light_meta_float(light, "peraviz_base_light_energy", base_light_energy, last_state)
	var light_energy: float = base_light_energy * VisualSettingsMigration.surface_multiplier(_visual_settings)
	_set_light_property_float(light, "light_energy", light_energy, last_state)
	var beam_half_angle_deg: float = render_ready_values[2] if has_render_ready else beam_angle * 0.5
	# Godot 4.2 SpotLight3D.spot_angle behaves as cone half-angle in degrees.
	# Keep zoom/beam limits as full GDTF aperture, and convert here for light projection.
	_set_light_property_float(light, "spot_angle", beam_half_angle_deg, last_state)
	var spot_attenuation: float = 2.0
	var beam_visual_length_m: float = BeamGeometryCalculatorScript.clamp_visual_length(float(_visual_settings.get("beam_visual_length_m", 75.0)))
	# SpotLight3D range is an optional lighting policy; custom visible beam length is explicit and independent.
	_set_light_property_float(light, "spot_range", clamp(beam_visual_length_m * EMITTER_LIGHT_FOOTPRINT_RANGE_MULTIPLIER, EMITTER_LIGHT_MIN_EFFECTIVE_RANGE_M, EMITTER_LIGHT_MAX_RANGE_M), last_state)
	_set_light_property_float(light, "spot_attenuation", spot_attenuation, last_state)
	var light_color: Color = _render_ready_color(render_ready_values) if has_render_ready else _derive_emitter_color(photometric, controls)
	_set_light_property_color(light, "light_color", light_color, last_state)
	var beam_color: Color = light_color if has_render_ready else _derive_emitter_color(photometric, controls, BEAM_COLOR_TEMPERATURE_STRENGTH)
	var measured_lens_radius: float = max(float(light.get_meta("peraviz_lens_radius", 0.03)), 0.005)
	var radius_decision: Dictionary = _select_render_near_radius(photometric, measured_lens_radius)
	var lens_radius: float = float(radius_decision.get("render_near_radius_m", measured_lens_radius))
	light.set_meta("peraviz_beam_radius_diagnostics", radius_decision)
	_set_light_meta_float(light, "peraviz_beam_base_intensity", clamp(normalized_dimmer, 0.0, 1.0), last_state)
	_set_light_meta_variant(light, "peraviz_beam_angle_source", "gdtf_full_angle_deg", last_state)
	var scaled_intensity: float = clamp(render_ready_values[7], 0.0, BEAM_INTENSITY_MAX) if has_render_ready else clamp(normalized_dimmer * float(_visual_settings.get("beam_multiplier", 20.0)), 0.0, BEAM_INTENSITY_MAX)
	var beam_defaults: Dictionary = _cached_beam_defaults
	var beam_params: Dictionary = _build_cached_beam_params(light, beam_angle, beam_color, normalized_dimmer, scaled_intensity, lens_radius, beam_defaults)
	beam_params["beam_visual_length_m"] = BeamGeometryCalculatorScript.clamp_visual_length(float(_visual_settings.get("beam_visual_length_m", 75.0)))
	beam_params["beam_range"] = beam_params["beam_visual_length_m"]
	beam_params["beam_type"] = str(photometric.get("beam_type", "Wash"))
	for key in ["beam_type_explicit", "beam_angle_explicit", "field_angle_explicit"]:
		beam_params[key] = bool(photometric.get(key, photometric.get("has_" + key.trim_suffix("_explicit"), false)))
	beam_params["field_angle"] = float(photometric.get("field_angle", 0.0))
	beam_params["profile_beam_angle"] = float(photometric.get("beam_angle", beam_angle))
	beam_params["rectangle_ratio"] = float(photometric.get("rectangle_ratio", 1.0))
	beam_params["official_beam_radius_m"] = float(radius_decision.get("official_beam_radius_m", 0.0))
	beam_params["measured_model_aperture_radius_m"] = float(radius_decision.get("measured_model_aperture_radius_m", 0.0))
	beam_params["render_near_radius_source"] = str(radius_decision.get("render_near_radius_source", "unknown"))
	beam_params["radius_mismatch_ratio"] = float(radius_decision.get("radius_mismatch_ratio", 1.0))
	beam_params["fade_end_ratio"] = EMITTER_CONE_FADE_END_RATIO
	beam_params["intensity_visibility_threshold"] = BEAM_INTENSITY_VISIBILITY_THRESHOLD
	beam_params["distance_cull_m"] = BEAM_DISTANCE_CULL_M
	beam_params["use_native_fog_projector_gobos"] = bool(_visual_settings.get("use_native_fog_projector_gobos", true))
	beam_params["volumetric_fog_density"] = float(_visual_settings.get("volumetric_fog_density", 0.0))
	beam_params["intensity_max"] = BEAM_INTENSITY_MAX
	var gobo_topology_changed: bool = false
	var changed_capability_types: Dictionary = controls.get("changed_capability_types", {})
	var skip_gobo_projection: bool = bool(controls.get("skip_gobo_projection", false))
	var gobo_capability_changed: bool = changed_capability_types.is_empty() or bool(changed_capability_types.get("gobo", false))
	if _fixture_gobo_projector != null and gobo_capability_changed and not skip_gobo_projection:
		var resolved_gobo_controls: Dictionary = _resolve_gobo_controls(controls)
		var gobo_source_controls: Dictionary = {
			"capabilities": controls.get("capabilities", {}),
			"gobo_norm": controls.get("gobo_norm", 0.0),
			"gobo_raw_value": controls.get("gobo_raw_value", 0),
			"gobo_resolution_bits": controls.get("gobo_resolution_bits", 8),
			"gobo_index_norm": controls.get("gobo_index_norm", 0.0),
			"has_gobo_index": controls.get("has_gobo_index", false),
			"gobo_rotation_deg": controls.get("gobo_rotation_deg", 0.0),
			"gobo_debug_override_enabled": controls.get("gobo_debug_override_enabled", false),
			"gobo_debug_comparison_mode": controls.get("gobo_debug_comparison_mode", 0),
			"gobo_debug_shake_enabled": controls.get("gobo_debug_shake_enabled", false),
			"gobo_debug_shake_amplitude_deg": controls.get("gobo_debug_shake_amplitude_deg", 0.0),
			"gobo_debug_shake_frequency_hz": controls.get("gobo_debug_shake_frequency_hz", 0.0),
			"gobo_debug_shake_waveform": controls.get("gobo_debug_shake_waveform", 0),
			"frame_delta_sec": controls.get("frame_delta_sec", 0.0),
			"use_native_shadow_gobo_mask": int(_visual_settings.get("beam_presentation", 1)) == 2,
			"gobo_scale": controls.get("gobo_scale", 1.0),
			"gobo_slots": resolved_gobo_controls.get("gobo_slots", []),
			"gobo_runtime_bindings": resolved_gobo_controls.get("gobo_runtime_bindings", []),
			"has_gobo": resolved_gobo_controls.get("has_gobo", false),
			"gobo_ranges": resolved_gobo_controls.get("gobo_ranges", controls.get("gobo_ranges", [])),
		}
		var gobo_controls: Dictionary = BeamOpticsControllerScript.BuildGoboControls(gobo_source_controls, _visual_settings, beam_defaults)
		var gobo_phase_start: int = Time.get_ticks_usec()
		gobo_topology_changed = _fixture_gobo_projector.apply_gobo_projection(light, gobo_controls)
		if _fixture_light_apply_service != null:
			_fixture_light_apply_service._track_phase("gobo_update", gobo_phase_start)
		_set_light_meta_variant(light, "peraviz_last_gobo_key", str(gobo_controls.get("key", "")), last_state)
		var applied_gobo_rotation_deg: float = float(light.get_meta("peraviz_gobo_applied_rotation_deg", beam_params.get("gobo_rotation_deg", 0.0)))
		beam_params["gobo_rotation_deg"] = applied_gobo_rotation_deg
	elif _fixture_gobo_projector != null:
		var applied_rotation: float = float(light.get_meta("peraviz_gobo_applied_rotation_deg", beam_params.get("gobo_rotation_deg", 0.0)))
		beam_params["gobo_rotation_deg"] = applied_rotation
	if gobo_topology_changed:
		_emitter_mesh_rebuild_count += 1
		_cleanup_light_beam_renderers(light)
	beam_params["gobo_texture"] = light.get_meta("peraviz_gobo_texture") if light.has_meta("peraviz_gobo_texture") else null
	_set_light_property_float(light, "light_volumetric_fog_energy", float(_visual_settings.get("light_volumetric_fog_energy", 12.0)), last_state)
	var beam_phase_start: int = Time.get_ticks_usec()
	_update_beam_for_light(light, beam_params)
	if _fixture_light_apply_service != null:
		_fixture_light_apply_service._track_phase("beam_update", beam_phase_start)
	_emitter_parametric_update_count += 1
	if _fixture_gobo_projector != null:
		light.set_meta("peraviz_gobo_debug_counters", _fixture_gobo_projector.get_debug_counters())
	light.set_meta("peraviz_emitter_debug_counters", {
		"mesh_rebuilds": _emitter_mesh_rebuild_count,
		"parametric_updates": _emitter_parametric_update_count,
	})

func _get_or_create_emitter_last_state(light: SpotLight3D) -> Dictionary:
	var key: int = light.get_instance_id()
	if not _fixture_emitter_last_state.has(key):
		_fixture_emitter_last_state[key] = {}
	return _fixture_emitter_last_state.get(key, {})

func _is_close_float(a: float, b: float, epsilon: float = EMITTER_LIGHT_STATE_EPSILON) -> bool:
	return abs(a - b) < epsilon

func _is_close_color(a: Color, b: Color, epsilon: float = EMITTER_LIGHT_COLOR_EPSILON) -> bool:
	return _is_close_float(a.r, b.r, epsilon) and _is_close_float(a.g, b.g, epsilon) and _is_close_float(a.b, b.b, epsilon) and _is_close_float(a.a, b.a, epsilon)

func _track_property_change(applied: bool) -> void:
	if applied:
		_debug_properties_applied += 1
	else:
		_debug_properties_skipped += 1


func _set_light_property_float(light: SpotLight3D, property_name: String, value: float, last_state: Dictionary) -> void:
	var cache_key: String = "prop:" + property_name
	var previous: float = float(last_state.get(cache_key, INF))
	if _is_close_float(previous, value):
		_track_property_change(false)
		return
	if _apply_light_server_float(light, property_name, value):
		last_state[cache_key] = value
		_track_property_change(true)
	else:
		_track_property_change(false)

func _set_light_property_bool(light: SpotLight3D, property_name: String, value: bool, last_state: Dictionary) -> void:
	var cache_key: String = "prop:" + property_name
	var has_previous: bool = last_state.has(cache_key)
	if has_previous and bool(last_state.get(cache_key, false)) == value:
		_track_property_change(false)
		return
	if _apply_light_server_bool(light, property_name, value):
		last_state[cache_key] = value
		_track_property_change(true)
	else:
		_track_property_change(false)

func _set_light_property_color(light: SpotLight3D, property_name: String, value: Color, last_state: Dictionary) -> void:
	var cache_key: String = "prop:" + property_name
	if last_state.has(cache_key) and _is_close_color(last_state.get(cache_key, Color.BLACK), value):
		_track_property_change(false)
		return
	if _apply_light_server_color(light, property_name, value):
		last_state[cache_key] = value
		_track_property_change(true)
	else:
		_track_property_change(false)

func _apply_light_server_float(light: SpotLight3D, property_name: String, value: float) -> bool:
	var param: int = _get_light_server_float_param(property_name)
	if param == -1:
		push_warning("Unsupported light float property for RenderingServer update: %s" % property_name)
		return false
	var light_rid: RID = _get_light_base_rid(light)
	if not light_rid.is_valid():
		return false
	RenderingServer.light_set_param(light_rid, param, value)
	return true

func _get_light_server_float_param(property_name: String) -> int:
	match property_name:
		"light_energy":
			return RenderingServer.LIGHT_PARAM_ENERGY
		"light_volumetric_fog_energy":
			return RenderingServer.LIGHT_PARAM_VOLUMETRIC_FOG_ENERGY
		"spot_angle":
			return RenderingServer.LIGHT_PARAM_SPOT_ANGLE
		"spot_range":
			return RenderingServer.LIGHT_PARAM_RANGE
		"spot_attenuation":
			return RenderingServer.LIGHT_PARAM_ATTENUATION
		"spot_angle_attenuation":
			return RenderingServer.LIGHT_PARAM_SPOT_ATTENUATION
		_:
			return -1

func _apply_light_server_bool(light: SpotLight3D, property_name: String, value: bool) -> bool:
	if property_name == "visible":
		var instance_rid: RID = light.get_instance() if light != null and is_instance_valid(light) else RID()
		if not instance_rid.is_valid():
			return false
		RenderingServer.instance_set_visible(instance_rid, value)
		return true
	push_warning("Unsupported light bool property for RenderingServer update: %s" % property_name)
	return false

func _apply_light_server_color(light: SpotLight3D, property_name: String, value: Color) -> bool:
	if property_name == "light_color":
		var light_rid: RID = _get_light_base_rid(light)
		if not light_rid.is_valid():
			return false
		RenderingServer.light_set_color(light_rid, value)
		return true
	push_warning("Unsupported light color property for RenderingServer update: %s" % property_name)
	return false

func _get_light_base_rid(light: SpotLight3D) -> RID:
	if light == null or not is_instance_valid(light):
		return RID()
	return light.get_base()

func _set_light_meta_float(light: SpotLight3D, meta_key: String, value: float, last_state: Dictionary) -> void:
	var cache_key: String = "meta:" + meta_key
	var previous: float = float(last_state.get(cache_key, INF))
	if _is_close_float(previous, value):
		_track_property_change(false)
		return
	last_state[cache_key] = value
	light.set_meta(meta_key, value)
	_track_property_change(true)

func _set_light_meta_variant(light: SpotLight3D, meta_key: String, value: Variant, last_state: Dictionary) -> void:
	var cache_key: String = "meta:" + meta_key
	if last_state.has(cache_key) and last_state[cache_key] == value:
		_track_property_change(false)
		return
	last_state[cache_key] = value
	light.set_meta(meta_key, value)
	_track_property_change(true)

func _resolve_zoom_beam_limits(light: SpotLight3D, controls: Dictionary) -> Dictionary:
	# min/max beam angles are kept as full GDTF beam apertures (not half-angle).
	var min_beam_angle: float = EMITTER_ZOOM_DEFAULT_MIN_BEAM_ANGLE_DEG
	var max_beam_angle: float = EMITTER_ZOOM_DEFAULT_MAX_BEAM_ANGLE_DEG
	var dimmer_controls: Dictionary = _resolve_dimmer_controls(controls)

	if bool(dimmer_controls.get("has_zoom_physical_limits", false)):
		min_beam_angle = float(dimmer_controls.get("zoom_physical_min_degrees", min_beam_angle))
		max_beam_angle = float(dimmer_controls.get("zoom_physical_max_degrees", max_beam_angle))
	else:
		var lens_radius: float = max(float(light.get_meta("peraviz_lens_radius", 0.0)), 0.0)
		if lens_radius > 0.0:
			var lens_angle: float = rad_to_deg(2.0 * atan(lens_radius / EMITTER_ZOOM_LENS_RANGE_REFERENCE_M))
			min_beam_angle = max(lens_angle, 0.1)

	if max_beam_angle < min_beam_angle:
		var swap_value: float = min_beam_angle
		min_beam_angle = max_beam_angle
		max_beam_angle = swap_value

	min_beam_angle = clamp(min_beam_angle, 0.1, EMITTER_LIGHT_MAX_BEAM_ANGLE_DEG)
	max_beam_angle = clamp(max_beam_angle, min_beam_angle, EMITTER_LIGHT_MAX_BEAM_ANGLE_DEG)
	return {
		"min_beam_angle": min_beam_angle,
		"max_beam_angle": max_beam_angle,
	}

func _create_emitter_beam_cone() -> MeshInstance3D:
	return _create_emitter_beam_cone_with_material("PeravizBeamCone", _create_emitter_beam_material())

func _create_emitter_beam_mid_cone() -> MeshInstance3D:
	return _create_emitter_beam_cone_with_material("PeravizBeamMidCone", _create_emitter_beam_mid_material())

func _create_emitter_beam_core_cone() -> MeshInstance3D:
	return _create_emitter_beam_cone_with_material("PeravizBeamCoreCone", _create_emitter_beam_core_material())

func _create_emitter_beam_cone_with_material(cone_name: String, material: ShaderMaterial) -> MeshInstance3D:
	var cone := MeshInstance3D.new()
	cone.name = cone_name
	cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cone.visible = false
	var cone_mesh := CylinderMesh.new()
	cone_mesh.top_radius = 0.01
	cone_mesh.bottom_radius = 0.2
	cone_mesh.height = 1.0
	cone.mesh = cone_mesh
	cone.rotation_degrees.x = 90.0
	cone.material_override = material
	return cone

func _create_emitter_beam_material() -> ShaderMaterial:
	var shader_material := ShaderMaterial.new()
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, cull_back, depth_draw_opaque;

uniform sampler2D DEPTH_TEXTURE : hint_depth_texture, filter_linear_mipmap;

uniform vec4 base_color : source_color = vec4(1.0, 0.95, 0.85, 0.5);
uniform float falloff_power : hint_range(0.1, 10.0) = 8.0;

uniform float facing_boost : hint_range(0.0, 10.0) = 1.5;
uniform float facing_power : hint_range(0.1, 20.0) = 4.0;
uniform float boost_along_y : hint_range(0.0, 10.0) = 1.0;

uniform float feather_sharpness : hint_range(0.1, 20.0) = 4.0;
uniform float feather_intensity : hint_range(0.0, 1.0) = 1.0;

uniform float near_fade_start : hint_range(0.0, 50.0) = 0.01;
uniform float near_fade_end : hint_range(0.0, 50.0) = 1.0;
uniform float far_fade_start : hint_range(0.1, 100.0) = 25.0;
uniform float far_fade_end : hint_range(0.1, 100.0) = 80.0;

uniform float max_brightness : hint_range(1.0, 50.0) = 10.0;

uniform bool depth_feather_enabled = true;
uniform float depth_fade_distance : hint_range(0.01, 5.0) = 0.5;

varying vec3 vertex_view;

void vertex() {
	vertex_view = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	POSITION = PROJECTION_MATRIX * vec4(vertex_view, 1.0);
}

float get_linear_depth(float raw_depth, mat4 inv_proj_mat) {
	return 1.0 / (raw_depth * inv_proj_mat[2][3] + inv_proj_mat[3][3]);
}

void fragment() {
	float dist = length(vertex_view);

	float near_alpha = smoothstep(near_fade_start, near_fade_end, dist);
	float far_alpha = 1.0 - smoothstep(far_fade_start, far_fade_end, dist);
	float dist_fade = near_alpha * far_alpha;

	if (dist_fade < 0.001) discard;

	float apex_fade = pow(max(1.0 - UV.y, 0.001), falloff_power);
	float base_brightness = base_color.a * apex_fade;

	vec3 N = normalize(NORMAL);
	vec3 V = normalize(-vertex_view);
	float ndotv = max(0.0, dot(N, V));
	float location_weight = pow(max(1.0 - UV.y, 0.0), boost_along_y);
	float facing_multiplier = 1.0 + (facing_boost * location_weight * pow(ndotv, facing_power));

	float brightness = base_brightness * facing_multiplier;
	brightness = min(brightness, max_brightness);

	float feather_alpha = mix(1.0 - feather_intensity, 1.0, pow(ndotv, feather_sharpness));

	float depth_mult = 1.0;
	if (depth_feather_enabled) {
		float scene_depth = texture(DEPTH_TEXTURE, SCREEN_UV).r;
		if (scene_depth < 0.9999) {
			float scene_linear = get_linear_depth(scene_depth, INV_PROJECTION_MATRIX);
			float frag_linear = -vertex_view.z;
			float diff = scene_linear - frag_linear;
			depth_mult = smoothstep(0.0, depth_fade_distance, diff);
		}
	}

	float final_alpha = feather_alpha * depth_mult * dist_fade;

	ALBEDO = base_color.rgb * brightness;
	ALPHA = clamp(final_alpha * base_color.a, 0.0, 1.0);

	if (ALPHA < 0.001) {
		ALBEDO = vec3(0.0);
	}
}
"""
	shader_material.shader = shader
	return shader_material

func _create_emitter_beam_mid_material() -> ShaderMaterial:
	return _create_emitter_beam_material()

func _create_emitter_beam_core_material() -> ShaderMaterial:
	return _create_emitter_beam_material()

func _update_emitter_beam_cone(light: SpotLight3D, beam_angle: float, beam_range: float, beam_color: Color, normalized_dimmer: float, gdtf_beam_radius: float = -1.0) -> void:
	if not light.has_meta("peraviz_beam_cone"):
		light.set_meta("peraviz_beam_cone", _create_emitter_beam_cone())
	if not light.has_meta("peraviz_beam_cone_mid"):
		light.set_meta("peraviz_beam_cone_mid", _create_emitter_beam_mid_cone())
	if not light.has_meta("peraviz_beam_cone_core"):
		light.set_meta("peraviz_beam_cone_core", _create_emitter_beam_core_cone())

	var cone: MeshInstance3D = light.get_meta("peraviz_beam_cone") as MeshInstance3D
	var mid_cone: MeshInstance3D = light.get_meta("peraviz_beam_cone_mid") as MeshInstance3D
	var core_cone: MeshInstance3D = light.get_meta("peraviz_beam_cone_core") as MeshInstance3D
	if cone == null and mid_cone == null and core_cone == null:
		return
	if cone != null and cone.get_parent() == null:
		light.add_child(cone)
	if mid_cone != null and mid_cone.get_parent() == null:
		light.add_child(mid_cone)
	if core_cone != null and core_cone.get_parent() == null:
		light.add_child(core_cone)

	var intensity: float = clamp(normalized_dimmer, 0.0, 1.0)
	light.set_meta("peraviz_beam_base_intensity", intensity)
	var beam_is_visible: bool = intensity > 0.015
	if cone != null:
		cone.visible = beam_is_visible
	if mid_cone != null:
		mid_cone.visible = beam_is_visible
	if core_cone != null:
		core_cone.visible = beam_is_visible

	var beam_multiplier: float = float(_visual_settings.get("beam_multiplier", 20.0))
	var scaled_intensity: float = clamp(intensity * beam_multiplier, 0.0, BEAM_INTENSITY_MAX)
	var lens_radius: float = max(float(light.get_meta("peraviz_lens_radius", 0.03)), 0.005)
	if gdtf_beam_radius > 0.0:
		lens_radius = max(gdtf_beam_radius, 0.005)
	var bottom_radius: float = float(BeamGeometryCalculatorScript.far_radius_for_full_angle(lens_radius, beam_angle, beam_range).get("far_radius_m", lens_radius))

	_update_beam_cone_geometry(cone, lens_radius, bottom_radius, beam_range, 1.0)
	_update_beam_cone_geometry(mid_cone, lens_radius, bottom_radius, beam_range, 0.7)
	_update_beam_cone_geometry(core_cone, lens_radius, bottom_radius, beam_range, 0.45)

	var beam_color_with_alpha := Color(beam_color.r, beam_color.g, beam_color.b, 1.0)
	_update_beam_cone_material(cone, beam_color_with_alpha, scaled_intensity, beam_range, 1.0, 1.0)
	_update_beam_cone_material(mid_cone, beam_color_with_alpha, scaled_intensity, beam_range, 1.25, 1.25)
	_update_beam_cone_material(core_cone, beam_color_with_alpha, scaled_intensity, beam_range, 1.5, 1.5)

func _update_beam_cone_geometry(cone: MeshInstance3D, lens_radius: float, bottom_radius: float, beam_range: float, radius_scale: float) -> void:
	if cone == null:
		return
	var cone_mesh: CylinderMesh = cone.mesh as CylinderMesh
	if cone_mesh == null:
		return
	cone_mesh.top_radius = max(lens_radius * radius_scale, 0.003)
	cone_mesh.bottom_radius = clamp(bottom_radius * radius_scale, 0.02, EMITTER_CONE_MAX_BASE_RADIUS_M)
	cone_mesh.height = beam_range
	cone.position = Vector3(0.0, 0.0, -beam_range * 0.5)

func _update_beam_cone_material(cone: MeshInstance3D, beam_color: Color, scaled_intensity: float, beam_range: float, alpha_scale: float, brightness_scale: float) -> void:
	if cone == null:
		return
	var material: ShaderMaterial = cone.material_override as ShaderMaterial
	if material == null:
		return
	var intensity_alpha: float = lerp(0.0, 0.5 * alpha_scale, scaled_intensity)
	material.set_shader_parameter("base_color", Color(beam_color.r, beam_color.g, beam_color.b, intensity_alpha))
	material.set_shader_parameter("falloff_power", 8.0)
	material.set_shader_parameter("facing_boost", 1.5)
	material.set_shader_parameter("facing_power", 4.0)
	material.set_shader_parameter("boost_along_y", 1.0)
	material.set_shader_parameter("feather_sharpness", 4.0)
	material.set_shader_parameter("feather_intensity", 1.0)
	material.set_shader_parameter("near_fade_start", 0.01)
	material.set_shader_parameter("near_fade_end", min(max(1.0, beam_range * 0.04), 50.0))
	material.set_shader_parameter("far_fade_start", min(max(25.0, beam_range * 0.45), 100.0))
	material.set_shader_parameter("far_fade_end", min(max(80.0, beam_range * 0.9), 100.0))
	material.set_shader_parameter("depth_feather_enabled", true)
	material.set_shader_parameter("depth_fade_distance", 0.5)
	material.set_shader_parameter("max_brightness", lerp(1.0, 10.0 * brightness_scale, scaled_intensity))

func _derive_emitter_color(photometric: Dictionary, controls: Dictionary = {}, color_temperature_strength: float = 1.0) -> Color:
	var base_color: Color
	var cmy_filter: Dictionary = _resolve_cmy_filter(controls)
	if bool(cmy_filter.get("has_cmy", false)):
		# CMY color-mixing fixtures are expected to start from an approximately
		# white source. Using photometric color temperature as the base here can
		# bias the mix (e.g. weak red output on cool bases).
		base_color = Color.WHITE
	else:
		if bool(photometric.get("has_color_temperature", false)):
			base_color = _color_temperature_to_rgb(
				float(photometric.get("color_temperature", 6000.0)),
				clamp(color_temperature_strength, 0.0, 1.0)
			)
		else:
			# Keep default emitters visually neutral.
			# Dominant wavelength from photometrics is often too spectral/peaky for
			# runtime beam feedback and can introduce a persistent blue cast.
			base_color = Color.WHITE

	var filter_color: Color = cmy_filter.get("color", Color.WHITE)
	return Color(base_color.r * filter_color.r, base_color.g * filter_color.g, base_color.b * filter_color.b, 1.0)

func _resolve_cmy_filter(controls: Dictionary) -> Dictionary:
	var color_controls: Dictionary = _resolve_color_wheel_controls(controls)
	var cyan: float = clamp(float(color_controls.get("cyan_norm", 0.0)), 0.0, 1.0)
	var magenta: float = clamp(float(color_controls.get("magenta_norm", 0.0)), 0.0, 1.0)
	var yellow: float = clamp(float(color_controls.get("yellow_norm", 0.0)), 0.0, 1.0)
	var filter_color := Color(1.0 - cyan, 1.0 - magenta, 1.0 - yellow, 1.0)
	return {
		"color": filter_color,
		"has_cmy": cyan > 0.0001 or magenta > 0.0001 or yellow > 0.0001,
	}

func _color_temperature_to_rgb(temperature_kelvin: float, strength: float = 1.0) -> Color:
	var clamped_strength: float = clamp(strength, 0.0, 1.0)
	var clamped_temperature: float = clamp(temperature_kelvin, 1000.0, 12000.0)
	var warm_threshold_kelvin: float = 3200.0
	var cool_threshold_kelvin: float = 8500.0
	var warm_extreme_kelvin: float = 2000.0
	var cool_extreme_kelvin: float = 11000.0

	var warm_factor: float = inverse_lerp(warm_threshold_kelvin, warm_extreme_kelvin, clamped_temperature)
	var cool_factor: float = inverse_lerp(cool_threshold_kelvin, cool_extreme_kelvin, clamped_temperature)
	var extreme_factor: float = max(warm_factor, cool_factor)
	if extreme_factor <= 0.0 or clamped_strength <= 0.0:
		return Color.WHITE

	var t: float = clamped_temperature / 100.0
	var red: float
	var green: float
	var blue: float
	if t <= 66.0:
		red = 255.0
		green = 99.4708025861 * log(t) - 161.1195681661
		if t <= 19.0:
			blue = 0.0
		else:
			blue = 138.5177312231 * log(t - 10.0) - 305.0447927307
	else:
		red = 329.698727446 * pow(t - 60.0, -0.1332047592)
		green = 288.1221695283 * pow(t - 60.0, -0.0755148492)
		blue = 255.0
	var kelvin_color := Color(clamp(red / 255.0, 0.0, 1.0), clamp(green / 255.0, 0.0, 1.0), clamp(blue / 255.0, 0.0, 1.0))
	var tint_mix: float = clamp(extreme_factor * clamped_strength, 0.0, 1.0)
	return Color.WHITE.lerp(kelvin_color, tint_mix)

func _wavelength_to_rgb(wavelength_nm: float) -> Color:
	var wavelength: float = clamp(wavelength_nm, 380.0, 780.0)
	var red: float = 0.0
	var green: float = 0.0
	var blue: float = 0.0
	if wavelength < 440.0:
		red = -(wavelength - 440.0) / (440.0 - 380.0)
		blue = 1.0
	elif wavelength < 490.0:
		green = (wavelength - 440.0) / (490.0 - 440.0)
		blue = 1.0
	elif wavelength < 510.0:
		green = 1.0
		blue = -(wavelength - 510.0) / (510.0 - 490.0)
	elif wavelength < 580.0:
		red = (wavelength - 510.0) / (580.0 - 510.0)
		green = 1.0
	elif wavelength < 645.0:
		red = 1.0
		green = -(wavelength - 645.0) / (645.0 - 580.0)
	else:
		red = 1.0

	var factor: float = 1.0
	if wavelength < 420.0:
		factor = 0.3 + 0.7 * ((wavelength - 380.0) / (420.0 - 380.0))
	elif wavelength > 700.0:
		factor = 0.3 + 0.7 * ((780.0 - wavelength) / (780.0 - 700.0))
	return Color(clamp(red * factor, 0.0, 1.0), clamp(green * factor, 0.0, 1.0), clamp(blue * factor, 0.0, 1.0))

func _collect_emissive_materials_recursive(node: Node3D, output_materials: Array) -> void:
	if node == null:
		return
	if node is MeshInstance3D:
		var mesh_instance: MeshInstance3D = node
		for surface_index in range(mesh_instance.get_surface_override_material_count()):
			var override_material: Material = mesh_instance.get_surface_override_material(surface_index)
			_maybe_add_emissive_material(override_material, output_materials)
		if mesh_instance.material_override != null:
			_maybe_add_emissive_material(mesh_instance.material_override, output_materials)
		if mesh_instance.mesh != null:
			for surface_index in range(mesh_instance.mesh.get_surface_count()):
				var mesh_material: Material = mesh_instance.mesh.surface_get_material(surface_index)
				_maybe_add_emissive_material(mesh_material, output_materials)

	for child in node.get_children():
		if child is Node3D:
			_collect_emissive_materials_recursive(child, output_materials)

func _maybe_add_emissive_material(material: Material, output_materials: Array) -> void:
	if material == null:
		return
	if not (material is BaseMaterial3D):
		return
	var base_material: BaseMaterial3D = material
	if output_materials.has(base_material):
		return
	if base_material.emission_enabled or base_material.emission != Color.BLACK:
		output_materials.append(base_material)

func _print_emitter_debug_vectors(fixture_uuid: String, reason: String, pan: float, tilt: float, dimmer: float) -> void:
	var emitter_nodes: Array = _to_node3d_array(_scene_registry.get_anchor(fixture_uuid, "emitters"))
	for emitter in emitter_nodes:
		var emitter_direction: Vector3 = (-emitter.global_basis.z).normalized()
		print("[PeravizFixtureTest] fixture=", fixture_uuid,
			" reason=", reason,
			" emitter=", emitter.name,
			" dir=", emitter_direction,
			" pan=", pan,
			" tilt=", tilt,
			" dimmer=", dimmer)

func _to_node3d_array(value: Variant) -> Array:
	var nodes: Array = []
	if value is Node3D:
		nodes.append(value)
		return nodes
	if value is Array:
		for item in value:
			if item is Node3D and is_instance_valid(item):
				nodes.append(item)
	return nodes

func _count_valid_nodes(value: Variant) -> int:
	if value is Node:
		return 1 if is_instance_valid(value) else 0
	if value is Array:
		var total: int = 0
		for item in value:
			total += _count_valid_nodes(item)
		return total
	return 0

func _resolve_fixture_uuid(node_id: String, parent_lookup: Dictionary, type_lookup: Dictionary, cache: Dictionary) -> String:
	if cache.has(node_id):
		return str(cache.get(node_id, ""))

	var node_type: String = str(type_lookup.get(node_id, ""))
	if node_type == "fixture":
		cache[node_id] = node_id
		return node_id

	var parent_id: String = str(parent_lookup.get(node_id, ""))
	if parent_id.is_empty() or parent_id == node_id:
		cache[node_id] = ""
		return ""

	var fixture_uuid: String = _resolve_fixture_uuid(parent_id, parent_lookup, type_lookup, cache)
	cache[node_id] = fixture_uuid
	return fixture_uuid

func _expand_loaded_bounds_from_node(node: Node3D) -> void:
	if not node.visible or node is Light3D or node.has_meta(&"peraviz_selection_overlay"): return
	if node is MeshInstance3D:
		_expand_loaded_bounds(node)

	for child in node.get_children():
		if child is Node3D:
			_expand_loaded_bounds_from_node(child)

func _expand_loaded_bounds(mesh_instance: MeshInstance3D) -> void:
	var mesh_bounds: AABB = mesh_instance.get_aabb()
	var world_bounds: AABB = mesh_instance.global_transform * mesh_bounds
	if not _has_loaded_bounds:
		_loaded_bounds = world_bounds
		_has_loaded_bounds = true
		return

	_loaded_bounds = _loaded_bounds.merge(world_bounds)

func _focus_loaded_scene() -> void:
	if app_shell != null and app_shell._activation_bounds_dirty:
		app_shell._activation_bounds_dirty = false
		_rebuild_loaded_bounds()
	if not _has_loaded_bounds:
		return

	if camera.has_method("focus_on_aabb"):
		camera.call("focus_on_aabb", _loaded_bounds)


func _setup_fixture_inspection_panel() -> void:
	if _fixture_inspection_panel != null and is_instance_valid(_fixture_inspection_panel):
		return
	if user_module == null:
		return
	_fixture_inspection_panel = FixtureInspectionPanelScript.new()
	_fixture_inspection_panel.name = "FixtureInspectionPanel"
	if dmx_controls_mount != null and dmx_controls_mount.get_parent() == user_module:
		user_module.add_child(_fixture_inspection_panel)
		user_module.move_child(_fixture_inspection_panel, dmx_controls_mount.get_index())
	else:
		user_module.add_child(_fixture_inspection_panel)
	_refresh_fixture_inspection_panel()

func _refresh_fixture_inspection_panel() -> void:
	if _fixture_inspection_panel == null or not is_instance_valid(_fixture_inspection_panel):
		return
	_fixture_inspection_panel.refresh([])

func _clear_fixture_inspection_panel() -> void:
	if _fixture_inspection_panel == null or not is_instance_valid(_fixture_inspection_panel):
		return
	_fixture_inspection_panel.refresh([])

func _setup_dmx_controls() -> void:
	_dmx_controller.setup_controls()

func _resolve_dmx_controls_host() -> Control:
	if dmx_controls_mount != null and is_instance_valid(dmx_controls_mount):
		return dmx_controls_mount
	return null

func _setup_dmx_fixture_runtime() -> void:
	await _dmx_controller.setup_fixture_runtime(_loader, _scene_registry, self, _fixture_row_provider)

func _refresh_dmx_fixture_bindings(budget: SceneLoadBudget = null, recover_edit: bool = false) -> bool:
	var summary: Dictionary = await _dmx_controller.refresh_fixture_bindings("scene_refresh", budget, recover_edit)
	_refresh_fixture_inspection_panel()
	var unbound_count: int = int(summary.get("unbound", 0))
	if _status_presenter != null and unbound_count > 0:
		_status_presenter.set_scene_state_warning_unbound(unbound_count)
	return _fixture_light_apply_service.is_dense_presentation_active()

func _process(delta: float) -> void:
	if not startup_initialized or _scene_loading or _scene_load_failed or app_shell.document.is_busy(): return
	if _native_target_registry != null:
		_native_target_registry.advance_gobo_motion(delta)
	if _dmx_controller != null:
		_dmx_controller.process_dmx(delta)
	if _fixture_light_apply_service != null: _fixture_light_apply_service.advance_temporal()

# PeravizLoader extends Object; release its scene model when this owner is destroyed.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and is_instance_valid(_loader):
		_loader.free()

func _exit_tree() -> void:
	_fake_smoke.release()
	_save_user_preferences()
	if _dmx_controller != null:
		_dmx_controller.exit_tree()
	# Dense signal Callables contain RefCounted handles. Break their self-reference
	# before Godot destroys the light Nodes, just as explicit scene unload does.
	if _fixture_light_apply_service != null:
		_fixture_light_apply_service.reset_scene_state()

func _sync_selected_fixture_badge() -> void:
	if _status_presenter == null or _fixture_debug_controller == null:
		return
	var selected_fixture_uuid: String = _fixture_debug_controller.get_selected_fixture_uuid()
	if selected_fixture_uuid == _selected_fixture_badge_uuid:
		return
	_selected_fixture_badge_uuid = selected_fixture_uuid
	_status_presenter.set_selected_fixture_badge(selected_fixture_uuid)

func _on_dmx_status_changed(running: bool, receiving_signal: bool) -> void:
	if _status_presenter == null:
		return
	_status_presenter.set_dmx_badge(running, receiving_signal)
	var button := topbar_row.get_node_or_null("ArtNetToggle") as Button
	if button != null: button.set_pressed_no_signal(running)

func _on_dmx_start_failed(error_message: String) -> void:
	if _status_presenter == null:
		return
	var message: String = "DMX start failed"
	if not error_message.is_empty():
		message = "%s (%s)" % [message, error_message]
	_status_presenter.show_toast(message, true)

func bridge_get_fixture_light_phase_metrics() -> Dictionary:
	if _fixture_light_apply_service == null:
		return {}
	return _fixture_light_apply_service.get_phase_metrics()

func bridge_record_dmx_decode_phase(elapsed_usec: int) -> void:
	if _fixture_light_apply_service == null:
		_fixture_light_apply_service = FixtureLightApplyServiceScript.new()
	_fixture_light_apply_service.record_dmx_decode_elapsed(elapsed_usec)
