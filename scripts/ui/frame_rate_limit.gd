extends RefCounted

const LIMITS = preload("res://scripts/runtime/performance_parameters.gd").FPS_LIMITS

# Godot consumes engine FPS flags before exposing OS.get_cmdline_args().
static func has_command_line_override() -> bool:
	if ClassDB.class_exists("PeravizApplicationOptions"):
		return bool(ClassDB.class_call_static("PeravizApplicationOptions", "has_fps_override"))
	# A nonzero engine cap must also survive startup without the native extension.
	return Engine.max_fps != int(ProjectSettings.get_setting("application/run/max_fps", 0))

static func apply_cap(limit: int, overridden: bool) -> void:
	if not overridden and Engine.max_fps != limit: Engine.max_fps = limit

static func install(popup: PopupMenu, preferences: UserPreferences, performance: RefCounted = null) -> void:
	var overridden := has_command_line_override()
	if performance == null: apply_cap(preferences.fps_limit, overridden)
	var limits := PopupMenu.new()
	limits.name = "FrameRateLimit"
	popup.add_child(limits)
	for limit in LIMITS:
		limits.add_radio_check_item("Unlimited" if limit == 0 else "%d FPS" % limit, limit)
		limits.set_item_checked(limits.item_count - 1, preferences.fps_limit == limit)
	popup.add_submenu_item("FPS limit", limits.name, 1)
	if overridden:
		popup.set_item_disabled(popup.item_count - 1, true)
		popup.set_item_tooltip(popup.item_count - 1, "FPS controlled by Godot command-line options")
	var sync := func() -> void:
		for index in limits.item_count:
			limits.set_item_checked(index, limits.get_item_id(index) == Engine.max_fps)
	sync.call()
	if performance != null: performance.snapshot_changed.connect(sync)
	limits.id_pressed.connect(func(limit: int) -> void:
		if overridden or limit not in LIMITS: return
		if performance != null:
			performance.set_menu_cap(limit)
		else:
			preferences.fps_limit = limit
			apply_cap(limit, overridden)
			sync.call()
			preferences.save_to_disk())
