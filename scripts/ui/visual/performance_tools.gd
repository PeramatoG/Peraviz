extends Node

const Runner = preload("res://scripts/runtime/performance/benchmark.gd")
const Cases = preload("res://scripts/runtime/performance/cases.gd")
const Metrics = preload("res://scripts/runtime/performance/metrics.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")
const Report = preload("res://scripts/runtime/performance/report.gd")
const Profiles = preload("res://scripts/runtime/performance_parameters.gd")
const Chart = preload("res://scripts/ui/visual/performance_monitor_chart.gd")

var _viewer: Node
var metrics := Metrics.new()
var benchmark := Runner.new()
var _monitor: Window
var _diagnostics: Window
var _monitor_summary: Label
var _monitor_details: RichTextLabel
var _monitor_diagnostics: Button
var _chart: Control
var _status: Label
var _results: RichTextLabel
var _mode: OptionButton
var _workload_mode: OptionButton
var _input_hold: CheckBox
var _receiver_off: CheckBox
var _motion_hold: CheckBox
var _combined: CheckBox
var _include_held: CheckBox
var _profile: OptionButton
var _custom: MenuButton
var _warm: SpinBox
var _duration: SpinBox
var _minimum: SpinBox
var _uncap: CheckBox
var _start: Button
var _cancel: Button
var _export: Button
var _browse: FileDialog
var _report := {}
var _displayed_plan: Array[Dictionary] = []
var _workload := {}
var _next_inventory := 0

func configure(viewer: Node) -> void:
	_viewer = viewer
	metrics.configure(viewer.get_viewport())
	add_child(benchmark)
	benchmark.configure(viewer, metrics)
	benchmark.progress.connect(_progress)
	benchmark.finished.connect(_completed)
	benchmark.active_changed.connect(_active)

func open_monitor() -> void:
	if _monitor == null: _build_monitor()
	_monitor.popup_centered()

func open_diagnostics() -> void:
	if _diagnostics == null: _build_diagnostics()
	_diagnostics.popup_centered()
	if not benchmark.is_active() and _report.is_empty(): _preview()

func _window(caption: String, preferred: Vector2i) -> Window:
	var window := Window.new()
	window.title = tr(caption)
	window.size = preferred
	window.min_size = Vector2i(430, 340)
	window.theme = preload("res://scripts/ui/application_theme.tres")
	window.transient = true
	window.visible = false
	add_child(window)
	window.close_requested.connect(window.hide)
	return window

func _body(window: Window) -> VBoxContainer:
	var padding := MarginContainer.new()
	padding.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["top", "bottom", "left", "right"]: padding.add_theme_constant_override("margin_" + side, 12)
	window.add_child(padding)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 8)
	padding.add_child(body)
	return body

func _label(parent: Control, message: String = "") -> Label:
	var label := Label.new()
	label.text = tr(message)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)
	return label

func _button(parent: Control, caption: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = tr(caption)
	button.pressed.connect(action)
	parent.add_child(button)
	return button

func _scrolling_text(parent: Control) -> RichTextLabel:
	var label := RichTextLabel.new()
	label.selection_enabled = true
	label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _build_monitor() -> void:
	_monitor = _window("Performance Monitor", Vector2i(690, 590))
	var body := _body(_monitor)
	_monitor_summary = _label(body)
	_chart = Chart.new()
	_chart.custom_minimum_size = Vector2(0, 130)
	body.add_child(_chart)
	_label(body, "Last ~30 s · frame interval (amber) · viewport CPU (blue) · viewport GPU (green) · ms")
	_monitor_details = _scrolling_text(body)
	var actions := HBoxContainer.new()
	body.add_child(actions)
	_button(actions, "Copy diagnostics", _copy_snapshot)
	_button(actions, "Performance settings…", _viewer._open_visual_settings_window)
	_monitor_diagnostics = _button(actions, "Performance Diagnostics…", open_diagnostics)
	_monitor.visibility_changed.connect(_visibility)

func _visibility() -> void:
	if _monitor.visible:
		_next_inventory = 0
		_chart.reset()
		metrics.subscribe("monitor")
		metrics.updated.connect(_refresh_monitor)
		_refresh_monitor()
	else:
		if metrics.updated.is_connected(_refresh_monitor): metrics.updated.disconnect(_refresh_monitor)
		metrics.unsubscribe("monitor")

func _refresh_monitor() -> void:
	_monitor_diagnostics.visible = _viewer._user_preferences.advanced_mode
	var now := Time.get_ticks_usec()
	if now >= _next_inventory:
		_workload = Workload.snapshot(_viewer, _viewer._user_preferences.advanced_mode)
		_next_inventory = now + 2_000_000
	var current := metrics.snapshot()
	var display := Workload.display(_viewer)
	var frames: Dictionary = current.frame_ms
	var timing: Dictionary = current.gauges
	_chart.record(current.current_frame_ms, timing.viewport_cpu_ms, timing.viewport_gpu_ms)
	_monitor_summary.text = "%s FPS · %s ms median · %s / %s ms p95/p99\n%s × %s → ~%s × %s · %s%% · %s" % [
		_number(frames.throughput_fps), _number(frames.median), _number(frames.p95), _number(frames.p99),
		display.viewport_px[0], display.viewport_px[1], display.internal_estimate_px[0], display.internal_estimate_px[1],
		_number(display.scale * 100.0), current.device.renderer]
	var config: Dictionary = _viewer.performance_snapshot()
	var device: Dictionary = current.device
	var lines := PackedStringArray([device.adapter + (" · software renderer" if device.software else ""),
		tr("Cadence at the renderer draw boundary. Display presentation timing is unavailable."),
		"FPS cap %s · VSync %s · %s" % [_cap(display.fps_cap), _vsync(display.vsync), _load_hint(frames, timing, display)],
		"CPU process %s · physics %s · render setup %s ms" % [_number(timing.process_ms), _number(timing.physics_ms), _number(timing.render_setup_cpu_ms)],
		"Viewport CPU %s · GPU %s ms (separate timings)" % [_number(timing.viewport_cpu_ms), _number(timing.viewport_gpu_ms)],
		"Draw calls %s · objects %s · primitives %s" % [str(timing.draw_calls), str(timing.objects), str(timing.primitives)],
		"Renderer allocation %s · textures %s · buffers %s · engine static %s MiB" % [
			_mib(timing.renderer_video_bytes), _mib(timing.renderer_texture_bytes), _mib(timing.renderer_buffer_bytes), _mib(timing.engine_static_bytes)],
		"Fixtures %s · emitter outputs %s · aggregates %s · active Custom Footprints %s" % [
			_workload.configured_fixtures, _value(_workload.physical_emitter_outputs), _value(_workload.aggregate_groups), _value(_workload.active_custom_footprints)],
		"Art-Net %s · accepted packets %s · relevant updates %s · held motion (gobo/shutter) %s/%s" % [
			_dmx_label(_workload), _value(_workload.accepted_packets_total), _value(_workload.relevant_updates_total),
			_value(_workload.active_continuous_gobo_layers), _value(_workload.active_shutter_authorities)],
		"Atmosphere smoke %s · density lookups %s · scattering %s · extinction %s m⁻¹ · local volumes %s · native fog %s" % [
			config.smoke.atmosphere_enabled, config.smoke.atmosphere_max_density_lookups,
			config.smoke.atmosphere_directional_scattering_enabled,
			str(config.extinction.atmospheric_extinction_effective_coefficient), config.extinction.local_atmosphere_active_count, _workload.native_fog],
		"Profile %s%s" % [Profiles.PROFILES.get(config.profile, config.profile), " · temporary " + config.temporary_owner if not config.temporary_owner.is_empty() else ""]])
	if _viewer._user_preferences.advanced_mode:
		var latency: Dictionary = _workload.dmx_latency_lifetime.rx_to_apply
		lines.append("RX to apply p95 %s µs · %d samples · native packets %s" % [
			_value(latency.p95_us), latency.samples, _value(_workload.native_packets_submitted_total)])
		lines.append("Visible shaft nodes %s · visible realtime lights %s · native buffer %s MiB" % [
			_value(_workload.visible_shafts), _value(_workload.visible_realtime_lights), _mib(_workload.native_presentation_bytes)])
		for key in config.parameters:
			var row: Dictionary = config.parameters[key]
			lines.append("%s · %s → %s (%s)" % [tr(Profiles.PARAMETERS[key].label), _value(row.requested, tr("Inherit")), _value(row.effective), row.source])
	_monitor_details.text = "\n".join(lines)

func _copy_snapshot() -> void:
	var data := {"schema_version": 1, "utc": Time.get_datetime_string_from_system(true) + "Z",
		"metrics": metrics.snapshot(), "display": Workload.display(_viewer), "settings": _viewer.performance_snapshot(),
		"workload": Workload.snapshot(_viewer, true), "build": Workload.build_info(_viewer)}
	DisplayServer.clipboard_set(Report.to_json(data))

func _build_diagnostics() -> void:
	_diagnostics = _window("Performance Diagnostics", Vector2i(780, 650))
	var body := _body(_diagnostics)
	_label(body, "Compare rendering features against the loaded show, or observe the current workload. Exclusive cases temporarily change the image. Keep the camera and window still.")
	var options := HFlowContainer.new()
	body.add_child(options)
	_mode = OptionButton.new()
	for label in ["Quick test", "Full test", "Custom test"]: _mode.add_item(tr(label))
	options.add_child(_mode)
	_workload_mode = OptionButton.new()
	for choice in ["Live observation", "Dynamic isolation", "Controlled held-state comparison"]:
		_workload_mode.add_item(tr(choice))
	_workload_mode.select(1)
	options.add_child(_workload_mode)
	_workload_mode.item_selected.connect(func(_index: int) -> void: _preview())
	var consent := HFlowContainer.new()
	body.add_child(consent)
	_input_hold = _consent(consent, "Allow holding DMX application")
	_receiver_off = _consent(consent, "Allow temporary Art-Net interruption")
	_motion_hold = _consent(consent, "Allow suspending animation")
	_combined = _consent(consent, "Include combined raster case")
	_include_held = _consent(consent, "Include held comparisons in Full")
	_custom = MenuButton.new()
	_custom.text = tr("Cases")
	options.add_child(_custom)
	var popup := _custom.get_popup()
	popup.hide_on_checkable_item_selection = false
	for id in Cases.CATALOG:
		popup.add_check_item(tr(Cases.CATALOG[id].label))
		var index := popup.item_count - 1
		popup.set_item_metadata(index, id)
		popup.set_item_checked(index, Cases.CATALOG[id].get("quick", false))
	popup.add_check_item(tr("Compare edited profile"))
	popup.set_item_metadata(popup.item_count - 1, "profiles.compare")
	popup.index_pressed.connect(func(index: int) -> void:
		popup.set_item_checked(index, not popup.is_item_checked(index))
		_preview())
	_profile = OptionButton.new()
	for profile in Profiles.PROFILES:
		_profile.add_item(tr(Profiles.PROFILES[profile]))
		_profile.set_item_metadata(_profile.item_count - 1, profile)
	_profile.select(2)
	options.add_child(_profile)
	_uncap = CheckBox.new()
	_uncap.text = tr("Request uncapped comparisons")
	options.add_child(_uncap)
	var timing := HFlowContainer.new()
	body.add_child(timing)
	_warm = _spin(timing, "Warm-up (s)", 0.1, 15, 0.1, 1)
	_duration = _spin(timing, "Sample (s)", 0.2, 60, 0.1, 2)
	_minimum = _spin(timing, "Min. intervals", 3, 300, 1, 20)
	_mode.item_selected.connect(_mode_changed)
	_profile.item_selected.connect(func(_index: int) -> void: _preview())
	_uncap.toggled.connect(func(_pressed: bool) -> void: _preview())
	_status = _label(body)
	_results = _scrolling_text(body)
	var actions := HFlowContainer.new()
	body.add_child(actions)
	_start = _button(actions, "Run displayed plan", _begin)
	_cancel = _button(actions, "Cancel", func() -> void: benchmark.cancel("Cancelled by the user."))
	_export = _button(actions, "Export diagnostic bundle…", _choose_export)
	_button(actions, "Performance settings…", _viewer._open_visual_settings_window)
	_browse = FileDialog.new()
	_browse.title = tr("Export performance diagnostics")
	_browse.access = FileDialog.ACCESS_FILESYSTEM
	_browse.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_browse.add_filter("*.zip", "Diagnostic bundle")
	_diagnostics.add_child(_browse)
	_browse.file_selected.connect(_save_export)
	_diagnostics.visibility_changed.connect(func() -> void:
		if not _diagnostics.visible: benchmark.cancel("Diagnostics window closed."))
	_active(false)

func _consent(parent: Control, caption: String) -> CheckBox:
	var choice := CheckBox.new()
	choice.text = tr(caption)
	parent.add_child(choice)
	choice.toggled.connect(func(_pressed: bool) -> void: _preview())
	return choice

func _options() -> Dictionary:
	return {"workload": ["live", "dynamic", "held"][_workload_mode.selected],
		"allow_input_hold": _input_hold.button_pressed, "allow_interrupt": _receiver_off.button_pressed,
		"allow_temporal": _motion_hold.button_pressed, "include_combined": _combined.button_pressed,
		"include_held": _include_held.button_pressed}

func _spin(parent: Control, caption: String, lower: float, upper: float, step: float, value: float) -> SpinBox:
	var name_label := Label.new()
	name_label.text = tr(caption)
	parent.add_child(name_label)
	var control := SpinBox.new()
	control.min_value = lower
	control.max_value = upper
	control.step = step
	control.value = value
	control.get_line_edit().tooltip_text = name_label.text
	parent.add_child(control)
	return control

func _mode_changed(index: int) -> void:
	_warm.value = 2 if index == 1 else 1
	_duration.value = 4 if index == 1 else 2
	_minimum.value = 45 if index == 1 else 20
	_preview()

func _mode_id() -> String:
	return ["quick", "full", "custom"][_mode.selected]

func _selected_cases() -> Array:
	var choices: Array = []
	var popup := _custom.get_popup()
	for index in popup.item_count:
		if popup.is_item_checked(index): choices.append(popup.get_item_metadata(index))
	return choices

func _preview() -> void:
	if _results == null or benchmark.is_active(): return
	var plan: Array[Dictionary] = benchmark.preflight(_mode_id(), _selected_cases(), _profile.get_selected_metadata(), _options())
	_displayed_plan = plan
	var lines := PackedStringArray()
	var workload := Workload.snapshot(_viewer)
	var device := Metrics.device()
	lines.append("%s · %s · %s fixtures · Art-Net %s · %s FPS cap" % [
		device.renderer, device.adapter, workload.configured_fixtures, _dmx_label(workload), _cap(Engine.max_fps)])
	lines.append(tr("Each changed setting is measured between fresh baselines. Passive observations may include changing lighting."))
	lines.append(tr("Dynamic comparisons are exploratory. Graphics cases keep the console and internal motion active. Approved input or motion cases interrupt those owners temporarily."))
	if _uncap.button_pressed: lines.append(tr("Uncapped comparisons temporarily disable VSync where supported. Explicit CLI limits retain priority."))
	var windows := 0
	for row in plan:
		if row.skip.is_empty(): windows += 1 if row.passive else (5 if _mode_id() == "full" and row.get("gate", "") != "receiver_off" else 3)
		lines.append("• %s%s" % [tr(row.label), " — " + tr(row.skip) if not row.skip.is_empty() else ""])
	lines.append(tr("Measurement windows: %d. Each includes warm-up and sampling.") % windows)
	_results.text = "\n".join(lines)
	_start.disabled = plan.is_empty()
	_status.text = tr("Review the plan, then choose Run displayed plan to confirm.")

func _begin() -> void:
	var current: Array[Dictionary] = benchmark.preflight(_mode_id(), _selected_cases(), _profile.get_selected_metadata(), _options())
	if current != _displayed_plan:
		_preview()
		_status.text = tr("The scene or available cases changed. Review the refreshed plan.")
		return
	if not benchmark.start(_mode_id(), _selected_cases(), _profile.get_selected_metadata(),
		_options().merged({"warmup_s": _warm.value, "sample_s": _duration.value, "min_intervals": int(_minimum.value),
		"uncap": _uncap.button_pressed, "confirmed": true})):
		_status.text = tr("The scene or presentation is busy. Try again after the current operation.")

func _active(active: bool) -> void:
	_start.disabled = active
	_cancel.disabled = not active
	_export.disabled = active or _report.is_empty()
	_mode.disabled = active
	_workload_mode.disabled = active
	for choice in [_input_hold, _receiver_off, _motion_hold, _combined, _include_held]: choice.disabled = active
	_profile.disabled = active
	_custom.disabled = active
	_uncap.disabled = active
	for control in [_warm, _duration, _minimum]: control.editable = not active

func _progress(phase: String, case_label: String, intervals: int, elapsed_s: float) -> void:
	_status.text = "%s · %s · %d intervals · %.1f s" % [tr(phase), tr(case_label), intervals, elapsed_s]

func _completed(report: Dictionary) -> void:
	if _diagnostics == null: return
	_report = report
	_export.disabled = false
	_status.text = "%s · %s" % [tr(report.status), tr(report.restoration.state)]
	var lines := PackedStringArray(["%s · %.1f s" % [tr(report.status), report.elapsed_ms / 1000.0], tr(report.reason),
		tr("Negative delta means a shorter frame interval. Effect changes can interact.")])
	var measured: Array[Dictionary] = []
	for result: Dictionary in report.cases:
		for item: Dictionary in result.get("comparisons", []):
			if item.confidence == "stable_baseline" and item.delta_ms < 0:
				measured.append({"label": result.label, "delta_ms": item.delta_ms})
	measured.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.delta_ms < b.delta_ms)
	if not measured.is_empty():
		lines.append(tr("Largest observed reduction: %s (%s ms).") % [tr(measured[0].label), _number(measured[0].delta_ms)])
	for result: Dictionary in report.cases:
		lines.append("%s · %s" % [tr(result.status), tr(result.label)])
		if result.has("reason"): lines.append("    " + tr(result.reason))
		for item: Dictionary in result.get("comparisons", []):
			var window: Dictionary = result.windows[item.candidate]
			lines.append("    %s → %s ms · Δ %s ms (%s%%) · %s%s" % [
				_number(item.get("baseline_mean_ms")), _number(window.frame_ms.mean), _number(item.get("delta_ms")),
				_number(item.get("delta_percent")), tr(item.confidence), " · cap/VSync" if item.capped_or_vsync else ""])
		if result.windows.has("observation"):
			var frames: Dictionary = result.windows.observation.frame_ms
			lines.append("    %s FPS · %s ms median · %d intervals" % [_number(frames.throughput_fps), _number(frames.median), frames.valid])
	_results.text = "\n".join(lines)

func _choose_export() -> void:
	_browse.current_file = "Peraviz-diagnostics-" + _report.run_id.left(8) + ".zip"
	_browse.popup_centered_ratio(0.7)

func _save_export(path: String) -> void:
	var status := Report.export_zip(path, _report)
	_status.text = tr("Diagnostic bundle saved.") if status == OK else tr("Export failed. You can retry without rerunning the test.") + " " + error_string(status)

func _dmx_label(workload: Dictionary) -> String:
	if workload.receiving_signal: return tr("Receiving")
	return tr("Listening") if workload.receiver_running else tr("Stopped")

func _load_hint(frames: Dictionary, gauges: Dictionary, display: Dictionary) -> String:
	if frames.mean == null: return tr("Limit unknown")
	if frames.cadence.classification == "mixed_intervals": return tr("Mixed cadence · bottleneck unknown")
	if display.fps_cap > 0 and absf(frames.throughput_fps / display.fps_cap - 1.0) < 0.08: return tr("Near FPS cap")
	if display.vsync != DisplayServer.VSYNC_DISABLED: return tr("Pacing or workload limit unknown · VSync enabled")
	if gauges.viewport_gpu_ms == null or gauges.viewport_cpu_ms == null: return tr("Limit unknown")
	if gauges.viewport_gpu_ms > frames.mean * 0.8 and gauges.viewport_cpu_ms < gauges.viewport_gpu_ms * 0.7: return tr("Possibly GPU limited")
	if gauges.viewport_cpu_ms > frames.mean * 0.8 and gauges.viewport_gpu_ms < gauges.viewport_cpu_ms * 0.7: return tr("Possibly render CPU limited")
	return tr("Mixed or waiting")

func _cap(value: int) -> String:
	return tr("Unlimited") if value == 0 else str(value)

func _vsync(value: Variant) -> String:
	if value == null: return "—"
	return tr(["Disabled", "Enabled", "Adaptive", "Mailbox"][clampi(int(value), 0, 3)])

func _number(value: Variant) -> String:
	return "—" if value == null else "%.2f" % float(value)

func _mib(value: Variant) -> String:
	return "—" if value == null else _number(float(value) / 1048576.0)

func _value(value: Variant, missing: String = "—") -> String:
	return missing if value == null else str(value)

func _exit_tree() -> void:
	shutdown()

func shutdown() -> void:
	benchmark.abort("Viewer closed or the scene was retired.")
	metrics.stop()
