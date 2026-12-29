extends RefCounted

signal requested_changed
signal snapshot_changed

const Registry = preload("res://scripts/runtime/performance_parameters.gd")
const FrameLimit = preload("res://scripts/ui/frame_rate_limit.gd")
var _prefs: UserPreferences
var _viewport: Viewport
var _baseline := {}
var _snapshot := {}
var _owner := ""
var _temporary := {}
var _cli := false
var _applied_shadow := 0

func configure(preferences: UserPreferences, viewport: Viewport) -> void:
	_prefs = preferences
	_viewport = viewport
	_applied_shadow = int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", 3))
	_baseline = {"scale": viewport.scaling_3d_scale * 100.0, "aa": int(viewport.screen_space_aa), "shadow": _applied_shadow}
	_cli = FrameLimit.has_command_line_override()

func snapshot() -> Dictionary:
	return _snapshot.duplicate(true)

func descriptors() -> Dictionary:
	return Registry.PARAMETERS.duplicate(true)

func select_profile(profile: String) -> void:
	if not Registry.PROFILES.has(profile) or _prefs.performance.profile == profile: return
	var next := _prefs.performance.duplicate(true)
	next.profile = profile
	_save(next)

func edit(key: String, value: Variant) -> void:
	if not Registry.valid(key, value): return
	var next := _prefs.performance.duplicate(true)
	var profile: String = next.profile
	if not next.edits.has(profile): next.edits[profile] = {}
	next.edits[profile][key] = value
	_save(next)

func reset_profile() -> void:
	var next := _prefs.performance.duplicate(true)
	next.edits.erase(next.profile)
	_save(next)

func set_auto_configuration(value: Dictionary) -> void:
	var next := _prefs.performance.duplicate(true)
	next.auto = value
	_save(next)

func _save(value: Dictionary, baseline_changed: bool = false) -> void:
	var next := Registry.read(value)
	if next == _prefs.performance and not baseline_changed: return
	_prefs.performance = next
	_prefs.save_to_disk()
	requested_changed.emit()

func set_menu_cap(limit: int) -> void:
	if _cli or limit not in Registry.FPS_LIMITS: return
	if _prefs.performance.profile == "custom":
		# Preserve the legacy local cap as the inherited Custom baseline.
		var next := _prefs.performance.duplicate(true)
		if next.edits.has("custom"): next.edits.custom.erase("fps")
		var changed := _prefs.fps_limit != limit
		_prefs.fps_limit = limit
		_save(next, changed)
	else:
		edit("fps", limit)

func validate_overrides(values: Dictionary) -> bool:
	for key in values:
		if not key is String or not Registry.valid(key, values[key]): return false
	return true

# Exclusive leases sit above manual settings and below hardware and CLI.
# Release recomposes the latest project and local state through the same path.
func apply_temporary(owner: String, values: Dictionary) -> bool:
	if owner.is_empty() or (not _owner.is_empty() and _owner != owner) or not validate_overrides(values): return false
	if owner == "adaptive":
		for key in values:
			var allowed: Array = _prefs.performance.auto.ranges.get(key, Registry.PARAMETERS[key].values)
			if not Registry.PARAMETERS[key].auto or _prefs.performance.auto.locks.has(key) or (values[key] != null and values[key] not in allowed):
				return false
	if _owner == owner and _temporary == values: return true
	_owner = owner
	_temporary = values.duplicate(true)
	requested_changed.emit()
	return true

func release_temporary(owner: String) -> bool:
	if _owner.is_empty() or _owner != owner: return false
	_owner = ""
	_temporary.clear()
	requested_changed.emit()
	return true

func resolve(visual: Dictionary, overrides: Dictionary) -> Dictionary:
	if not validate_overrides(overrides): return {}
	var copy := visual.duplicate(true)
	return {"visual": copy, "parameters": _resolve(copy, overrides, "preview")}

# Include explicit inheritance so another profile never inherits the current profile's edits.
func profile_requests(profile: String) -> Dictionary:
	if not Registry.PROFILES.has(profile): return {}
	var values := {}
	for key in Registry.PARAMETERS:
		values[key] = Registry.FACTORY[profile].get(key)
	values.merge(_prefs.performance.edits.get(profile, {}), true)
	return values

func _resolve(visual: Dictionary, overrides: Dictionary, owner: String) -> Dictionary:
	var profile: String = _prefs.performance.profile
	var edits: Dictionary = _prefs.performance.edits.get(profile, {})
	var requests: Dictionary = Registry.FACTORY[profile].merged(edits, true)
	var method := RenderingServer.get_current_rendering_method()
	var rows := {}
	for key in Registry.PARAMETERS:
		var descriptor: Dictionary = Registry.PARAMETERS[key]
		var project_key: String = descriptor.get("key", "")
		var authored: Variant = visual.get(project_key) if not project_key.is_empty() else (_prefs.fps_limit if key == "fps" else _baseline[key])
		var request: Variant = requests.get(key)
		var use_temporary: bool = overrides.has(key)
		if use_temporary and owner == "adaptive":
			var steps: Array = _prefs.performance.auto.ranges.get(key, descriptor.values)
			use_temporary = not _prefs.performance.auto.locks.has(key) and (overrides[key] == null or overrides[key] in steps)
		var merged: Variant = overrides[key] if use_temporary else request
		var effective: Variant = authored
		var reason := "project" if not project_key.is_empty() else "local_baseline"
		var capability := Registry.capability(key, method, visual, merged)
		if capability.is_empty() and merged != null:
			reason = "temporary" if use_temporary else "preset"
			match descriptor.owner:
				"permission":
					if not merged:
						if authored is bool: effective = false
						else: effective = 0.0
				"ceiling":
					if authored != null: effective = mini(int(authored), int(merged))
				_: effective = merged
		elif not capability.is_empty():
			reason = capability
			if key == "aa": effective = 1 if method == "mobile" and merged == 2 else 0
			if key == "extinction": effective = false
		if key == "fps" and _cli:
			effective = Engine.max_fps
			reason = "command_line"
		if not project_key.is_empty() and capability.is_empty(): visual[project_key] = effective
		rows[key] = {"authored": authored, "requested": request, "effective": effective, "source": reason,
			"capability": capability, "live": true, "locked": _prefs.performance.auto.locks.has(key), "auto_eligible": descriptor.auto}
	return rows

func compose(visual: Dictionary) -> void:
	var rows := _resolve(visual, _temporary, _owner)
	var method := RenderingServer.get_current_rendering_method()
	if rows.scale.capability.is_empty():
		var scale: float = float(rows.scale.effective) / 100.0
		if not is_equal_approx(_viewport.scaling_3d_scale, scale): _viewport.scaling_3d_scale = scale
	var aa := int(rows.aa.effective) as Viewport.ScreenSpaceAA
	if _viewport.screen_space_aa != aa and method != "gl_compatibility": _viewport.screen_space_aa = aa
	var shadow := int(rows.shadow.effective)
	if rows.shadow.capability.is_empty() and shadow != _applied_shadow:
		RenderingServer.directional_soft_shadow_filter_set_quality(shadow as RenderingServer.ShadowQuality)
		_applied_shadow = shadow
	FrameLimit.apply_cap(rows.fps.effective, _cli)
	var next := {"version": 1, "profile": _prefs.performance.profile, "modified": _prefs.performance.edits.has(_prefs.performance.profile), "backend": method,
		"temporary_owner": _owner, "parameters": rows, "auto": _prefs.performance.auto.duplicate(true),
		"render_scale": _viewport.scaling_3d_scale, "fps_cap": Engine.max_fps,
		"auto_target_exceeds_cap": Engine.max_fps > 0 and int(_prefs.performance.auto.target_fps) > Engine.max_fps}
	if _snapshot != next:
		_snapshot = next
		snapshot_changed.emit()
