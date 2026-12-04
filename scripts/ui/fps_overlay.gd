extends Label

# One small diagnostic label, sampled by a timer instead of a per-frame callback.
func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	text = "FPS 0"
	clip_text = true
	add_theme_font_size_override("font_size", 12)
	add_theme_color_override("font_color", preload("res://scripts/ui/ui_palette.gd").AMBER)
	var timer := Timer.new()
	timer.wait_time = 0.25
	timer.timeout.connect(_sample)
	add_child(timer)
	timer.start()

func _sample() -> void:
	if is_visible_in_tree():
		text = "FPS %d" % Engine.get_frames_per_second()

# View preference belongs to the UI, independently of project and trace settings.
static func install(topbar: Control, footer_host: Control, preferences: UserPreferences, performance: RefCounted = null) -> Label:
	var overlay = load("res://scripts/ui/fps_overlay.gd").new()
	overlay.name = "FpsOverlay"
	footer_host.add_child(overlay)
	overlay.visible = preferences.show_fps
	var view_menu := MenuButton.new()
	view_menu.name = "ViewMenu"
	view_menu.text = "View"
	topbar.add_child(view_menu)
	var popup := view_menu.get_popup()
	popup.add_check_item("Show FPS", 0)
	popup.set_item_checked(0, preferences.show_fps)
	preload("res://scripts/ui/frame_rate_limit.gd").install(popup, preferences, performance)
	popup.id_pressed.connect(func(id: int) -> void:
		if id != 0: return
		preferences.show_fps = not preferences.show_fps
		popup.set_item_checked(0, preferences.show_fps)
		overlay.visible = preferences.show_fps
		preferences.save_to_disk()
	)
	return overlay
