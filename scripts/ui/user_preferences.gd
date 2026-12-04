extends RefCounted
class_name UserPreferences

const SETTINGS_FILE_PATH: String = "user://user_preferences.cfg"
const SETTINGS_SECTION: String = "ui"
const SESSION_SETTINGS_SECTION: String = "session"
const APPEARANCES := "appearance_profiles"
const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const Snapshot = preload("res://scripts/rendering/appearance_snapshot.gd")

const KEY_SIDEBAR_OPEN: String = "sidebar_open"
const KEY_ADVANCED_MODE: String = "advanced_mode"
const KEY_LAST_SETTINGS_TAB: String = "last_settings_tab"
const KEY_MODULE_USER_VISIBLE: String = "module_user_visible"
const KEY_MODULE_ADVANCED_VISIBLE: String = "module_advanced_visible"
const KEY_MODULE_DEBUG_VISIBLE: String = "module_debug_visible"
const KEY_LAST_FILE_PATH: String = "last_file_path"
const KEY_LAST_FILE_TYPE: String = "last_file_type"
const KEY_AUTO_LOAD_LAST_FILE: String = "auto_load_last_file"
const KEY_AUTO_START_DMX: String = "auto_start_dmx"
const KEY_MVR_XCHANGE_GROUP: String = "mvr_xchange_group"
const KEY_MVR_XCHANGE_BIND_IP: String = "mvr_xchange_bind_ip"
const KEY_MVR_XCHANGE_AUTO_UPDATE: String = "mvr_xchange_auto_update"

const DEFAULT_SIDEBAR_OPEN: bool = true
const DEFAULT_ADVANCED_MODE: bool = false
const DEFAULT_LAST_SETTINGS_TAB: int = 0
const DEFAULT_MODULE_VISIBILITY := {
	"User": true,
	"Advanced": true,
	"Debug": false,
}
const DEFAULT_LAST_FILE_PATH: String = ""
const DEFAULT_LAST_FILE_TYPE: String = ""
const DEFAULT_AUTO_LOAD_LAST_FILE: bool = true
const DEFAULT_AUTO_START_DMX: bool = false
const DEFAULT_MVR_XCHANGE_GROUP: String = "Default"
const DEFAULT_MVR_XCHANGE_BIND_IP: String = ""
const DEFAULT_MVR_XCHANGE_AUTO_UPDATE: bool = false

var gdtf_model_detail: String = "default"
var fixture_casing_lod: bool = true

const PerformanceParameters = preload("res://scripts/runtime/performance_parameters.gd")
var performance := PerformanceParameters.read(null)
var fps_limit: int = 60
var show_fps: bool = false
var inspector_open: bool = true
var explorer_hierarchy := false
var explorer_sort_by_id := false
var explorer_width: int = 270
var inspector_width: int = 320
var navigation_projection: String = "hybrid"
var navigation_snap: bool = true
var transform_snap: bool = false
var transform_move_step: float = 0.1
var transform_rotate_step: float = 15.0
var navigation_compass: bool = true
var navigation_fit: bool = false
var show_object_uuids: bool = false
var tools_hidden: bool = false
var ui_scale: float = 1.0

var sidebar_open: bool = DEFAULT_SIDEBAR_OPEN
var advanced_mode: bool = DEFAULT_ADVANCED_MODE
var last_settings_tab: int = DEFAULT_LAST_SETTINGS_TAB
var module_visibility: Dictionary = DEFAULT_MODULE_VISIBILITY.duplicate(true)
var last_file_path: String = DEFAULT_LAST_FILE_PATH
var last_file_type: String = DEFAULT_LAST_FILE_TYPE
var auto_load_last_file: bool = DEFAULT_AUTO_LOAD_LAST_FILE
var auto_start_dmx: bool = DEFAULT_AUTO_START_DMX
var mvr_xchange_group: String = DEFAULT_MVR_XCHANGE_GROUP
var mvr_xchange_bind_ip: String = DEFAULT_MVR_XCHANGE_BIND_IP
var mvr_xchange_auto_update: bool = DEFAULT_MVR_XCHANGE_AUTO_UPDATE

var _custom_profiles := {}
var _settings_path: String

func _init(settings_path: String = SETTINGS_FILE_PATH) -> void:
	_settings_path = settings_path

func set_transform_increments(move: float, rotate: float) -> bool:
	if not is_finite(move) or not is_finite(rotate) or move < 1e-8 or move > 1e9 or rotate < 1e-8 or rotate > 360.0:
		return false
	transform_move_step = move
	transform_rotate_step = rotate
	return true

func load_from_disk() -> void:
	var config := ConfigFile.new()
	_custom_profiles.clear()
	if config.load(_settings_path) != OK:
		_apply_defaults()
		return

	performance = PerformanceParameters.read(config.get_value("performance", "presets", {}))
	_load_custom_profiles(config)
	gdtf_model_detail = str(config.get_value(SETTINGS_SECTION,"gdtf_model_detail","default"))
	if gdtf_model_detail not in ["default","low","high"]: gdtf_model_detail = "default"
	fixture_casing_lod = bool(config.get_value(SETTINGS_SECTION,"fixture_casing_lod",true))
	var saved_cap: Variant = config.get_value(SETTINGS_SECTION, "fps_limit", 60)
	fps_limit = saved_cap if saved_cap is int and saved_cap in PerformanceParameters.FPS_LIMITS else 60
	show_fps = bool(config.get_value(SETTINGS_SECTION, "show_fps", false))
	sidebar_open = bool(config.get_value(SETTINGS_SECTION, KEY_SIDEBAR_OPEN, DEFAULT_SIDEBAR_OPEN))
	inspector_open = bool(config.get_value(SETTINGS_SECTION, "inspector_open", true))
	explorer_hierarchy = bool(config.get_value(SETTINGS_SECTION, "explorer_hierarchy", false))
	explorer_sort_by_id = bool(config.get_value(SETTINGS_SECTION, "explorer_sort_by_id", false))
	explorer_width = clampi(int(config.get_value(SETTINGS_SECTION, "explorer_width", 270)), 180, 800)
	inspector_width = clampi(int(config.get_value(SETTINGS_SECTION, "inspector_width", 320)), 240, 800)
	navigation_projection = str(config.get_value(SETTINGS_SECTION, "navigation_projection", "hybrid"))
	if navigation_projection not in ["hybrid", "parallel", "perspective"]: navigation_projection = "hybrid"
	navigation_snap = bool(config.get_value(SETTINGS_SECTION, "navigation_snap", true))
	transform_snap = bool(config.get_value(SETTINGS_SECTION, "transform_snap", false))
	if not set_transform_increments(float(config.get_value(SETTINGS_SECTION, "transform_move_step", 0.1)),
			float(config.get_value(SETTINGS_SECTION, "transform_rotate_step", 15.0))):
		set_transform_increments(0.1, 15.0)
	navigation_compass = bool(config.get_value(SETTINGS_SECTION, "navigation_compass", true))
	navigation_fit = bool(config.get_value(SETTINGS_SECTION, "navigation_fit", false))
	show_object_uuids = bool(config.get_value(SETTINGS_SECTION, "show_object_uuids", false))
	tools_hidden = bool(config.get_value(SETTINGS_SECTION, "tools_hidden", false))
	ui_scale = clampf(float(config.get_value(SETTINGS_SECTION, "ui_scale", 1.0)), 1.0, 1.5)
	advanced_mode = bool(config.get_value(SETTINGS_SECTION, KEY_ADVANCED_MODE, DEFAULT_ADVANCED_MODE))
	last_settings_tab = max(0, int(config.get_value(SETTINGS_SECTION, KEY_LAST_SETTINGS_TAB, DEFAULT_LAST_SETTINGS_TAB)))

	module_visibility = DEFAULT_MODULE_VISIBILITY.duplicate(true)
	module_visibility["User"] = bool(config.get_value(SETTINGS_SECTION, KEY_MODULE_USER_VISIBLE, DEFAULT_MODULE_VISIBILITY["User"]))
	module_visibility["Advanced"] = bool(config.get_value(SETTINGS_SECTION, KEY_MODULE_ADVANCED_VISIBLE, DEFAULT_MODULE_VISIBILITY["Advanced"]))
	module_visibility["Debug"] = bool(config.get_value(SETTINGS_SECTION, KEY_MODULE_DEBUG_VISIBLE, DEFAULT_MODULE_VISIBILITY["Debug"]))

	last_file_path = str(config.get_value(SESSION_SETTINGS_SECTION, KEY_LAST_FILE_PATH, DEFAULT_LAST_FILE_PATH))
	last_file_type = str(config.get_value(SESSION_SETTINGS_SECTION, KEY_LAST_FILE_TYPE, DEFAULT_LAST_FILE_TYPE)).to_lower()
	auto_load_last_file = bool(config.get_value(SESSION_SETTINGS_SECTION, KEY_AUTO_LOAD_LAST_FILE, DEFAULT_AUTO_LOAD_LAST_FILE))
	auto_start_dmx = bool(config.get_value(SESSION_SETTINGS_SECTION, KEY_AUTO_START_DMX, DEFAULT_AUTO_START_DMX))
	mvr_xchange_group = str(config.get_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_GROUP, DEFAULT_MVR_XCHANGE_GROUP))
	mvr_xchange_bind_ip = str(config.get_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_BIND_IP, DEFAULT_MVR_XCHANGE_BIND_IP))
	mvr_xchange_auto_update = bool(config.get_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_AUTO_UPDATE, DEFAULT_MVR_XCHANGE_AUTO_UPDATE))

func save_to_disk() -> void:
	var config := ConfigFile.new()
	var read_error := config.load(_settings_path)
	if read_error not in [OK, ERR_FILE_NOT_FOUND]:
		push_warning("Could not read existing user preferences (error=%d)." % read_error)
		return
	config.set_value(SETTINGS_SECTION,"gdtf_model_detail",gdtf_model_detail)
	config.set_value(SETTINGS_SECTION,"fixture_casing_lod",fixture_casing_lod)
	config.set_value(SETTINGS_SECTION, "show_fps", show_fps)
	config.set_value(SETTINGS_SECTION, "fps_limit", fps_limit)
	config.set_value("performance", "presets", performance)
	for key in ["inspector_open", "explorer_hierarchy", "explorer_sort_by_id", "explorer_width", "inspector_width", "tools_hidden", "ui_scale", "show_object_uuids", "navigation_projection", "navigation_snap", "navigation_compass", "navigation_fit", "transform_snap", "transform_move_step", "transform_rotate_step"]:
		config.set_value(SETTINGS_SECTION, key, get(key))
	config.set_value(SETTINGS_SECTION, KEY_SIDEBAR_OPEN, sidebar_open)
	config.set_value(SETTINGS_SECTION, KEY_ADVANCED_MODE, advanced_mode)
	config.set_value(SETTINGS_SECTION, KEY_LAST_SETTINGS_TAB, max(0, last_settings_tab))
	config.set_value(SETTINGS_SECTION, KEY_MODULE_USER_VISIBLE, bool(module_visibility.get("User", DEFAULT_MODULE_VISIBILITY["User"])))
	config.set_value(SETTINGS_SECTION, KEY_MODULE_ADVANCED_VISIBLE, bool(module_visibility.get("Advanced", DEFAULT_MODULE_VISIBILITY["Advanced"])))
	config.set_value(SETTINGS_SECTION, KEY_MODULE_DEBUG_VISIBLE, bool(module_visibility.get("Debug", DEFAULT_MODULE_VISIBILITY["Debug"])))
	config.set_value(SESSION_SETTINGS_SECTION, KEY_LAST_FILE_PATH, last_file_path)
	config.set_value(SESSION_SETTINGS_SECTION, KEY_LAST_FILE_TYPE, last_file_type)
	config.set_value(SESSION_SETTINGS_SECTION, KEY_AUTO_LOAD_LAST_FILE, auto_load_last_file)
	config.set_value(SESSION_SETTINGS_SECTION, KEY_AUTO_START_DMX, auto_start_dmx)
	config.set_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_GROUP, mvr_xchange_group)
	config.set_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_BIND_IP, mvr_xchange_bind_ip)
	config.set_value(SETTINGS_SECTION, KEY_MVR_XCHANGE_AUTO_UPDATE, mvr_xchange_auto_update)

	var save_result: int = _publish(config, _settings_path)
	if save_result != OK:
		push_warning("Failed to save user preferences to %s (error=%d)" % [_settings_path, save_result])

func matches_custom_profile(id: String, snapshot: Dictionary) -> bool:
	return _custom_profiles.get(id, {}) == snapshot

func custom_profile(id: String) -> Dictionary:
	return _custom_profiles.get(id, {}).duplicate(true)

func write_custom_profile(id: String, snapshot: Dictionary) -> Error:
	if id not in Profiles.CUSTOM_IDS: return ERR_INVALID_PARAMETER
	var validated := Snapshot.read(snapshot)
	if not snapshot.is_empty() and validated.is_empty(): return ERR_INVALID_DATA
	var config := ConfigFile.new()
	var read_error := config.load(_settings_path)
	if read_error not in [OK, ERR_FILE_NOT_FOUND]:
		# Preserve a file that cannot be read, including an invalid ConfigFile.
		return read_error
	if validated.is_empty():
		if config.has_section_key(APPEARANCES, id): config.erase_section_key(APPEARANCES, id)
	else:
		config.set_value(APPEARANCES, id, JSON.stringify(validated, "", true, true))
	var result := _publish(config, _settings_path)
	if result == OK:
		if validated.is_empty(): _custom_profiles.erase(id)
		else: _custom_profiles[id] = validated
	return result

func _load_custom_profiles(config: ConfigFile) -> void:
	for id in Profiles.CUSTOM_IDS:
		var encoded: Variant = config.get_value(APPEARANCES, id, "")
		if encoded is not String or encoded.is_empty() or encoded.length() > 16384: continue
		var json := JSON.new()
		if json.parse(encoded) != OK: continue
		var snapshot := Snapshot.read(json.data)
		if not snapshot.is_empty(): _custom_profiles[id] = snapshot

static func _publish(config: ConfigFile, path: String) -> Error:
	var destination := ProjectSettings.globalize_path(path)
	var staged := "%s.%d.%d.tmp" % [destination, OS.get_process_id(), Time.get_ticks_usec()]
	var result := config.save(staged)
	if result == OK: result = DirAccess.rename_absolute(staged, destination)
	if result != OK and FileAccess.file_exists(staged): DirAccess.remove_absolute(staged)
	return result

func get_module_visible(module_name: StringName, default_value: bool) -> bool:
	return bool(module_visibility.get(str(module_name), default_value))

func set_module_visible(module_name: StringName, visible: bool) -> void:
	module_visibility[str(module_name)] = visible

func _apply_defaults() -> void:
	performance = PerformanceParameters.read(null)
	inspector_open = true
	explorer_hierarchy = false
	explorer_sort_by_id = false
	explorer_width = 270
	inspector_width = 320
	navigation_projection = "hybrid"
	navigation_snap = true
	transform_snap = false
	set_transform_increments(0.1, 15.0)
	navigation_compass = true
	navigation_fit = false
	show_object_uuids = false
	tools_hidden = false
	ui_scale = 1.0
	gdtf_model_detail = "default"
	fixture_casing_lod = true
	fps_limit = 60
	show_fps = false
	sidebar_open = DEFAULT_SIDEBAR_OPEN
	advanced_mode = DEFAULT_ADVANCED_MODE
	last_settings_tab = DEFAULT_LAST_SETTINGS_TAB
	module_visibility = DEFAULT_MODULE_VISIBILITY.duplicate(true)
	last_file_path = DEFAULT_LAST_FILE_PATH
	last_file_type = DEFAULT_LAST_FILE_TYPE
	auto_load_last_file = DEFAULT_AUTO_LOAD_LAST_FILE
	auto_start_dmx = DEFAULT_AUTO_START_DMX
	mvr_xchange_group = DEFAULT_MVR_XCHANGE_GROUP
	mvr_xchange_bind_ip = DEFAULT_MVR_XCHANGE_BIND_IP
	mvr_xchange_auto_update = DEFAULT_MVR_XCHANGE_AUTO_UPDATE
