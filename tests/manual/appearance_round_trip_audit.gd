extends RefCounted

const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")
const SLOT := "custom_1"

static func adjust(state: RefCounted) -> void:
	state.set_ambient(0.27)
	state.set_haze(0.17)
	state.set_gain(0.73, Profiles.LENS_GAIN)
	state.set_gain(23.0, Profiles.BEAM_GAIN)
	var footprint: String = state.footprint_gain_key()
	if not footprint.is_empty(): state.set_gain(0.83, footprint)

static func run(owner: SceneTree, app: Node3D, stage: Node3D, camera: Camera3D, source: String, directory: String) -> bool:
	var state: RefCounted = app._appearance
	var alternate := "studio" if source == Profiles.STANDARD else Profiles.STANDARD
	var camera_pose := camera.global_transform
	DirAccess.make_dir_recursive_absolute(directory)
	var prefix := directory.path_join(source + "-custom")
	# The audit performs real persistence without touching the user's preset file.
	state._prefs = UserPreferences.new(prefix + "-preferences.cfg")
	var baseline_image := await _capture(owner, prefix + "-working.png")
	if state.save_custom(SLOT, "Audit " + source) != OK: return false
	var saved := await _capture(owner, prefix + "-saved.png")
	state.select_profile(alternate)
	state.select_profile(SLOT)
	if stage != null: state.apply_scene_surfaces(stage)
	var recalled := await _capture(owner, prefix + "-recalled.png")
	var project := prefix + ".pvz"
	var archive: RefCounted = app._project_archive
	var written: Dictionary = archive.save_project(project, app._loaded_mvr_path, app._read_peraviz_version(),
		state.with_saved_appearance(app._project_visual_settings), app._collect_dmx_project_settings(),
		app._collect_app_state("pvz"), app.app_shell.document.native)
	if not written.ok or state.clear_custom(SLOT) != OK: return false
	state.select_profile(alternate)
	var opened: Dictionary = archive.open_project(project)
	if not opened.ok: return false
	opened["source_path"] = project
	var imported: Dictionary = await app._load_mvr_scene(opened.scene_path, "pvz", false, opened)
	if not imported.ok or state.profile != SLOT or not state.is_detached(): return false
	camera.global_transform = camera_pose
	if stage != null: state.apply_scene_surfaces(stage)
	if owner._audit_dmx != null:
		var receiver = app._dmx_controller._dmx_receiver
		if not receiver.start("127.0.0.1", 14654): return false
		owner._send_dmx(0)
	var reopened := await _capture(owner, prefix + "-reopened.png")
	var result := {"factory": source, "viewport": str(baseline_image.get_size()),
		"saved": _changed_pixels(baseline_image, saved), "recalled": _changed_pixels(baseline_image, recalled),
		"pvz_without_global_slot": _changed_pixels(baseline_image, reopened)}
	print("APPEARANCE_ROUND_TRIP ", JSON.stringify(result))
	return result.saved == 0 and result.recalled == 0 and result.pvz_without_global_slot == 0

static func _capture(owner: SceneTree, path: String) -> Image:
	for i in range(8): await owner.process_frame
	await RenderingServer.frame_post_draw
	var image := owner.root.get_texture().get_image()
	image.convert(Image.FORMAT_RGBA8)
	image.save_png(path)
	return image

static func _changed_pixels(baseline_image: Image, candidate: Image) -> int:
	if baseline_image.get_size() != candidate.get_size(): return -1
	var old := baseline_image.get_data()
	var fresh := candidate.get_data()
	var changed := 0
	for i in range(0, old.size(), 4):
		if old[i] != fresh[i] or old[i + 1] != fresh[i + 1] or old[i + 2] != fresh[i + 2]:
			changed += 1
	return changed
