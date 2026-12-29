extends RefCounted
class_name DmxController

const DmxMonitorWindowScript = preload("res://scripts/dmx_monitor_window.gd")
const DmxFixtureRuntimeScript = preload("res://scripts/dmx_fixture_runtime.gd")
const DmxQuickPanelScript = preload("res://scripts/ui/dmx_quick_panel.gd")
const PerformanceTraceSnapshotScript = preload("res://scripts/runtime/performance_trace_snapshot.gd")
const ApplicationArgumentsScript = preload("res://scripts/runtime/application_arguments.gd")
const RenderDiagnosticPolicyScript = preload("res://scripts/runtime/render_diagnostic_policy.gd")

const AutoSpanPolicy = preload("res://scripts/project/dmx_auto_span_policy.gd")
var _auto_span_policy: String = AutoSpanPolicy.DEFAULT
var _auto_span_panel: Control
var _rebuild_active := false
var _policy_changing: bool = false
var _policy_pending: bool = false

var _owner: Node
var _get_controls_host_callback: Callable
var _apply_dmx_controls_callback: Callable

var _stopped_state_established: bool = false
var _status_known: bool = false
var _status_running: bool = false
var _status_receiving: bool = false
var _dmx_receiver = null
var _dmx_toggle_button: Button
var _dmx_monitor_button: Button
var _dmx_monitor_window: Window
var _dmx_quick_panel: DmxQuickPanel
var _protocol_picker: OptionButton
var _ip_picker: OptionButton
var _sacn := false
var _offsets := [-1, 0]
var _ips := ["0.0.0.0", "0.0.0.0"]
var _dmx_universe_offset_input: SpinBox
var _dmx_unbound_details_toggle: CheckButton
var _dmx_unbound_preview_label: Label
var _dmx_controls_panel: PanelContainer
var _dmx_fixture_runtime = null
var _last_dmx_tick_msec: int = 0
var _dmx_status_changed_callback: Callable
var _dmx_start_failed_callback: Callable
var _fixture_binding_summary: Dictionary = {}
var _last_updated_fixtures: int = 0
var _last_skipped_fixtures: int = 0
var _last_considered_fixtures: int = 0
var _last_changed_universes: int = 0
var _worst_dmx_tick_usec: int = 0
var _last_monitor_refresh_msec: int = 0
var _last_receiving_signal: bool = false
var _last_active_universes := PackedInt32Array()
var _last_packet_ms: int = -1
var _debug_force_full_apply: bool = false
var _perf_trace_enabled: bool = false
var _perf_trace_last_msec: int = 0
var _production_pump_calls: int = 0
var _perf_previous_stats: Dictionary = {}
var _perf_last_apply_stats: Dictionary = {}
var _render_diagnostic_mode: String = RenderDiagnosticPolicyScript.FULL
var _perf_previous_renderer_counters: Dictionary = {}
var _perf_previous_native_counters: Dictionary = {}
var _perf_interval: Dictionary = {}
var _perf_snapshot: RefCounted
var diagnostic_owner := ""
var diagnostic_transport := ""
var _diagnostic_target := ""
var diagnostic_receiver_epoch := 0
var diagnostic_resumed_us := 0
var diagnostic_first_packet_us := 0
var _diagnostic_stopped_us := 0
var diagnostic_downtime_us := 0
var diagnostic_restart_failed := false
var diagnostic_apply_calls := 0
var diagnostic_count_apply := false
var _diagnostic_user_intent: Variant
var _diagnostic_restart_packet_count := 0

func configure(owner: Node, get_controls_host_callback: Callable, apply_dmx_controls_callback: Callable) -> void:
	_owner = owner
	_get_controls_host_callback = get_controls_host_callback
	_apply_dmx_controls_callback = apply_dmx_controls_callback
	var diagnostics: Dictionary = ApplicationArgumentsScript.read_diagnostics()
	_perf_trace_enabled = diagnostics["perf_trace"]
	_render_diagnostic_mode = diagnostics["render_mode"]
	if diagnostics["requested"]:
		print("[peraviz-diagnostic] perf_trace=%s render_mode=%s" % [str(_perf_trace_enabled),_render_diagnostic_mode])
	if _perf_trace_enabled:
		_perf_snapshot = PerformanceTraceSnapshotScript.new()
		_perf_snapshot.configure(owner.get_viewport())
		_perf_trace_last_msec = Time.get_ticks_msec()

func install_auto_span_settings(window: Window) -> void:
	_auto_span_panel = preload("res://scripts/ui/visual/dmx_settings_panel.gd").new()
	window.install_dmx_policy_panel(_auto_span_panel)
	_auto_span_panel.set_policy(_auto_span_policy)
	_auto_span_panel.policy_changed.connect(func(policy: String) -> void: set_auto_span_policy(policy))
	window.project_dmx_reset.connect(func() -> void: set_auto_span_policy(AutoSpanPolicy.DEFAULT))

func get_auto_span_policy() -> String:
	return _auto_span_policy

# Policy changes use the existing exclusive rebuild/renderer install boundary, never packet filtering.
func set_auto_span_policy(value: String, rebuild: bool = true) -> void:
	if _document_busy():
		if _auto_span_panel != null: _auto_span_panel.set_policy(_auto_span_policy)
		return
	var policy: String = AutoSpanPolicy.normalize(value)
	var changed: bool = policy != _auto_span_policy
	_auto_span_policy = policy
	if _auto_span_panel != null: _auto_span_panel.set_policy(policy)
	if _owner._loader != null: _owner._loader.set_dmx_auto_span_policy(policy)
	if not changed or not rebuild: return
	_policy_pending = true
	if _policy_changing: return
	_policy_changing = true
	while _policy_pending:
		_policy_pending = false
		if _owner._scene_loading: break
		await refresh_fixture_bindings("auto_span_policy_changed")
		# Install the subscription and replay held transport state even with no running receiver or new packet.
		if _dmx_receiver != null and _dmx_fixture_runtime != null:
			_dmx_receiver.configure_visual_runtime(_dmx_fixture_runtime._native_visual_runtime)
			_dmx_fixture_runtime._receiver_subscription_generation = _dmx_fixture_runtime._runtime_generation
			_dmx_fixture_runtime.apply_visual_frame(_dmx_receiver, _owner, _owner._fixture_light_apply_service, 0.0)
	_policy_changing = false
	_owner._refresh_fixture_inspection_panel()

func get_render_diagnostic_mode() -> String:
	return _render_diagnostic_mode

func set_status_callbacks(dmx_status_changed_callback: Callable, dmx_start_failed_callback: Callable) -> void:
	_status_known = false
	_dmx_status_changed_callback = dmx_status_changed_callback
	_dmx_start_failed_callback = dmx_start_failed_callback

func setup_controls() -> void:
	if _dmx_toggle_button != null and is_instance_valid(_dmx_toggle_button):
		return
	var controls_host: Control = resolve_controls_host()
	if controls_host == null:
		return
	_dmx_controls_panel = PanelContainer.new()
	_dmx_controls_panel.name = "DMXControlsPanel"
	controls_host.add_child(_dmx_controls_panel)
	var controls_margin := MarginContainer.new()
	controls_margin.add_theme_constant_override("margin_left", 8)
	controls_margin.add_theme_constant_override("margin_top", 8)
	controls_margin.add_theme_constant_override("margin_right", 8)
	controls_margin.add_theme_constant_override("margin_bottom", 8)
	_dmx_controls_panel.add_child(controls_margin)
	var controls_vbox := VBoxContainer.new()
	controls_margin.add_child(controls_vbox)
	var controls_header := Label.new()
	controls_header.text = "DMX"
	controls_vbox.add_child(controls_header)
	var network := HFlowContainer.new()
	controls_vbox.add_child(network)
	_protocol_picker = OptionButton.new()
	_protocol_picker.add_item("Art-Net · UDP 6454")
	_protocol_picker.add_item("sACN · UDP 5568")
	network.add_child(_protocol_picker)
	_ip_picker = OptionButton.new()
	network.add_child(_ip_picker)
	_refresh_ip_picker()
	_protocol_picker.item_selected.connect(func(index: int) -> void: _change_input(index == 1, _ips[index]))
	_ip_picker.item_selected.connect(func(index: int) -> void: _change_input(_sacn, _ip_picker.get_item_metadata(index)))
	_ip_picker.get_popup().about_to_popup.connect(_refresh_ip_picker)
	var controls_row := HBoxContainer.new()
	controls_vbox.add_child(controls_row)
	_dmx_toggle_button = Button.new()
	_dmx_toggle_button.text = "DMX OFF"
	_dmx_toggle_button.toggle_mode = true
	controls_row.add_child(_dmx_toggle_button)
	_dmx_toggle_button.pressed.connect(_on_dmx_toggle_pressed)
	_update_dmx_toggle_color(false, false)

	_dmx_monitor_button = Button.new()
	_dmx_monitor_button.text = "Open Technical Monitor"
	_dmx_monitor_button.disabled = true
	controls_row.add_child(_dmx_monitor_button)
	_dmx_monitor_button.pressed.connect(_on_dmx_monitor_pressed)

	_dmx_universe_offset_input = SpinBox.new()
	_dmx_universe_offset_input.custom_minimum_size = Vector2(90, 24)
	_dmx_universe_offset_input.min_value = -32
	_dmx_universe_offset_input.max_value = 32
	_dmx_universe_offset_input.tooltip_text = "Universe offset · default -1"
	_dmx_universe_offset_input.step = 1
	_dmx_universe_offset_input.value = -1
	controls_row.add_child(_dmx_universe_offset_input)
	_dmx_universe_offset_input.value_changed.connect(_on_dmx_universe_offset_changed)

	_dmx_quick_panel = DmxQuickPanelScript.new()
	controls_vbox.add_child(_dmx_quick_panel)
	_dmx_quick_panel.open_technical_monitor_requested.connect(_on_dmx_monitor_pressed)
	_dmx_quick_panel.set_monitor_available(false)

	_dmx_unbound_details_toggle = CheckButton.new()
	_dmx_unbound_details_toggle.text = "Show unlinked fixture details"
	_dmx_unbound_details_toggle.button_pressed = false
	_dmx_unbound_details_toggle.disabled = true
	controls_vbox.add_child(_dmx_unbound_details_toggle)
	_dmx_unbound_details_toggle.toggled.connect(_on_dmx_unbound_details_toggled)

	_dmx_unbound_preview_label = Label.new()
	_dmx_unbound_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dmx_unbound_preview_label.visible = false
	controls_vbox.add_child(_dmx_unbound_preview_label)

	if ClassDB.class_exists("PeravizDmxReceiver"):
		_dmx_receiver = ClassDB.instantiate("PeravizDmxReceiver")
		_dmx_receiver.set_performance_trace_enabled(_perf_trace_enabled)
		_dmx_monitor_button.disabled = false
		_dmx_quick_panel.set_monitor_available(true)
	else:
		_dmx_toggle_button.disabled = true
		_dmx_toggle_button.tooltip_text = "DMX unavailable (build without PERAVIZ_ENABLE_DMX)"
		_dmx_quick_panel.set_monitor_available(false)

	_refresh_dmx_quick_panel(false, false, PackedInt32Array(), -1)

# Enumerate local IPv4 interfaces, including loopback for a console on this machine.
func _refresh_ip_picker() -> void:
	_ip_picker.clear()
	_ip_picker.add_item("IP · Automatic" if _sacn else "IP · All interfaces")
	_ip_picker.set_item_metadata(0, "0.0.0.0")
	_ip_picker.tooltip_text = "Multicast interface (unicast on all local addresses)" if _sacn else "Local bind address"
	var selected: String = _ips[int(_sacn)]
	for address in IP.get_local_addresses():
		if ":" in address or address == "0.0.0.0": continue
		_ip_picker.add_item(address)
		_ip_picker.set_item_metadata(_ip_picker.item_count - 1, address)
		if address == selected: _ip_picker.select(_ip_picker.item_count - 1)

func input_settings() -> Dictionary:
	_offsets[int(_sacn)] = get_universe_offset()
	return {"input_protocol": "sacn" if _sacn else "artnet", "universe_offset": _offsets[0], "sacn_offset": _offsets[1]}

# Restore project routing before the asynchronous scene preparation starts.
func restore_input(settings: Dictionary) -> void:
	if is_dmx_enabled(): stop_dmx()
	_offsets = [int(settings.get("universe_offset", -1)), int(settings.get("sacn_offset", 0))]
	var use_sacn: bool = settings.get("input_protocol", "artnet") == "sacn"
	_install_input(use_sacn, _ips[int(use_sacn)])

func _install_input(use_sacn: bool, address: String) -> void:
	_sacn = use_sacn
	_ips[int(_sacn)] = address
	if _dmx_receiver != null: _dmx_receiver.select_sacn(_sacn)
	if _owner._loader != null: _owner._loader.set_sacn_input(_sacn)
	if _protocol_picker != null:
		_protocol_picker.select(int(_sacn))
		_refresh_ip_picker()
		_dmx_universe_offset_input.set_block_signals(true)
		_dmx_universe_offset_input.min_value = -63998 if _sacn else -32
		_dmx_universe_offset_input.max_value = 63998 if _sacn else 32
		_dmx_universe_offset_input.set_block_signals(false)
		if _owner.app_shell != null and _owner.app_shell._receiver_button != null:
			_owner.app_shell._receiver_button.text = "sACN" if _sacn else "Art-Net"
		_dmx_universe_offset_input.tooltip_text = "Universe offset · default %d" % (0 if _sacn else -1)
	set_universe_offset(_offsets[int(_sacn)], false)

func _change_input(use_sacn: bool, address: String) -> void:
	if _rebuild_active or _policy_changing or _owner._scene_loading or _document_busy() or not diagnostic_owner.is_empty():
		_protocol_picker.select(int(_sacn))
		_refresh_ip_picker()
		return
	var restart := is_dmx_enabled()
	_offsets[int(_sacn)] = get_universe_offset()
	_set_dmx_enabled(false)
	_install_input(use_sacn, address)
	await refresh_fixture_bindings("input_changed")
	if _dmx_fixture_runtime != null and _dmx_receiver != null:
		_dmx_receiver.configure_visual_runtime(_dmx_fixture_runtime._native_visual_runtime)
	if restart and not _owner._scene_load_failed: _set_dmx_enabled(true)

func setup_fixture_runtime(native_scene_loader: Variant, scene_registry: SceneRegistry, renderer_target_registry: Variant, fixture_row_provider: FixtureRowProvider) -> Dictionary:
	_dmx_fixture_runtime = DmxFixtureRuntimeScript.new()
	_dmx_fixture_runtime.configure(native_scene_loader, scene_registry, renderer_target_registry, fixture_row_provider)
	_dmx_fixture_runtime.set_debug_force_full_apply(_debug_force_full_apply)
	_dmx_fixture_runtime.set_render_diagnostic_mode(_render_diagnostic_mode)
	_dmx_fixture_runtime.set_performance_trace_enabled(_perf_trace_enabled)
	return await refresh_fixture_bindings("initial_scene_setup")

func set_debug_force_full_apply(enabled: bool) -> void:
	_debug_force_full_apply = enabled
	if _dmx_fixture_runtime != null:
		_dmx_fixture_runtime.set_debug_force_full_apply(enabled)


# Setup can install the saved offset before compiling bindings, without rebuilding retired targets.
func set_universe_offset(value: int, refresh_bindings: bool = true) -> void:
	if _dmx_universe_offset_input == null:
		return
	if int(_dmx_universe_offset_input.value) == value:
		return
	if refresh_bindings: _dmx_universe_offset_input.value = value
	else: _dmx_universe_offset_input.set_value_no_signal(value)

func get_universe_offset() -> int:
	if _dmx_universe_offset_input == null:
		return -1
	return int(_dmx_universe_offset_input.value)

func is_dmx_enabled() -> bool:
	if _dmx_receiver == null:
		return false
	return _dmx_receiver.is_running()

func start_dmx() -> bool:
	return _set_dmx_enabled(true)

func stop_dmx() -> void:
	_set_dmx_enabled(false)

func _document_busy() -> bool:
	return _owner.app_shell != null and _owner.app_shell._configured and _owner.app_shell.document.is_busy()

func is_rebuilding() -> bool:
	return _rebuild_active or _policy_changing

func refresh_fixture_bindings(rebuild_reason: String = "explicit_fixture_binding_refresh", budget: SceneLoadBudget = null, recover_edit: bool = false) -> Dictionary:
	if _rebuild_active or (_document_busy() and not recover_edit): return {}
	if _dmx_fixture_runtime == null or _dmx_universe_offset_input == null:
		return {}
	_rebuild_active = true
	var preserve_activation: bool = _owner.app_shell != null and _owner.app_shell._configured and not _owner._scene_loading
	var summary: Dictionary = await _dmx_fixture_runtime.rebuild(int(_dmx_universe_offset_input.value), rebuild_reason, budget, preserve_activation)
	_fixture_binding_summary = summary
	if preserve_activation and not _owner.app_shell.document.reinstall_runtime_activation():
		_owner._scene_load_failed = true
		stop_dmx()
		_rebuild_active = false
		return {}
	await _prewarm_bound_fixture_lighting(budget)
	_refresh_dmx_unbound_details()
	_refresh_dmx_quick_panel(false, false, PackedInt32Array(), -1)
	_rebuild_active = false
	return summary

func _prewarm_bound_fixture_lighting(budget: SceneLoadBudget = null) -> void:
	if _dmx_fixture_runtime == null or not _apply_dmx_controls_callback.is_valid():
		return
	if budget != null:
		await budget.checkpoint(true)
		budget.phase = "fixture_prewarm"
	for fixture_uuid in _dmx_fixture_runtime.get_bound_fixture_ids():
		if _owner.app_shell != null and _owner.app_shell._configured and not _owner.app_shell.document.activation.state.effective_enabled(fixture_uuid): continue
		if budget != null and not await budget.checkpoint(): return
		_apply_dmx_controls_callback.call(str(fixture_uuid), {"prewarm_only": true})

func get_fixture_rows() -> Array:
	if _dmx_fixture_runtime == null:
		return []
	if not _dmx_fixture_runtime.has_method("get_fixture_rows"):
		return []
	return _dmx_fixture_runtime.get_fixture_rows()

func get_fixture_inspection_rows() -> Array:
	return get_fixture_rows()

func resolve_controls_host() -> Control:
	if not _get_controls_host_callback.is_valid():
		return null
	return _get_controls_host_callback.call() as Control

func exit_tree() -> void:
	if _perf_snapshot != null: _perf_snapshot.configure(null)
	if _dmx_receiver != null:
		_dmx_receiver.stop()

func _on_dmx_universe_offset_changed(_value: float) -> void:
	if _document_busy():
		_dmx_universe_offset_input.set_value_no_signal(_dmx_fixture_runtime._runtime_universe_offset)
		return
	await refresh_fixture_bindings("universe_offset_changed")
	_owner._refresh_fixture_inspection_panel()

func _on_dmx_unbound_details_toggled(_button_pressed: bool) -> void:
	_refresh_dmx_unbound_details()

func _on_dmx_toggle_pressed() -> void:
	_set_dmx_enabled(_dmx_toggle_button != null and _dmx_toggle_button.button_pressed)

func _set_dmx_enabled(enabled: bool, diagnostic: bool = false) -> bool:
	if not diagnostic and not diagnostic_owner.is_empty():
		# User intent supersedes the session, including an explicit stop during receiver-off.
		_diagnostic_user_intent = enabled
		_owner.app_shell._performance_tools.benchmark.abort("DMX input was changed by the user.")
		_diagnostic_user_intent = null
		if enabled == is_dmx_enabled(): return true
	if _dmx_receiver == null:
		_reset_stopped_dmx_state()
		return false
	if enabled:
		_stopped_state_established = false
		_dmx_receiver.stop()
		var started: bool = _dmx_receiver.start(_ips[int(_sacn)], 5568 if _sacn else 6454)
		if started: diagnostic_receiver_epoch += 1
		if not started:
			_reset_stopped_dmx_state()
			var startup_error: String = ""
			if _dmx_receiver.has_method("get_last_error"):
				startup_error = str(_dmx_receiver.get_last_error())
			if _dmx_toggle_button != null:
				_dmx_toggle_button.tooltip_text = "DMX failed to start" if startup_error.is_empty() else "DMX failed to start: %s" % startup_error
			_emit_dmx_start_failed(startup_error)
			return false
		if _dmx_toggle_button != null:
			_dmx_toggle_button.button_pressed = true
			_dmx_toggle_button.text = "DMX ON"
			_dmx_toggle_button.tooltip_text = ""
		_last_dmx_tick_msec = Time.get_ticks_msec()
		if _perf_trace_enabled:
			_perf_trace_last_msec = _last_dmx_tick_msec
			_perf_interval.clear()
			_production_pump_calls = 0
			_worst_dmx_tick_usec = 0
			_perf_previous_stats = _dmx_receiver.get_stats()
		_update_dmx_toggle_color(true, false)
		_refresh_dmx_monitor_window(true)
		_refresh_dmx_quick_panel(true, false, PackedInt32Array(), -1)
		_emit_dmx_status(true, false)
		return true

	if _dmx_receiver.is_running(): diagnostic_receiver_epoch += 1
	_dmx_receiver.stop()
	_reset_stopped_dmx_state()
	return true

func _on_dmx_monitor_pressed() -> void:
	if _dmx_receiver == null:
		return
	if _dmx_monitor_window == null or not is_instance_valid(_dmx_monitor_window):
		_dmx_monitor_window = DmxMonitorWindowScript.new()
		_owner.add_child(_dmx_monitor_window)
		_dmx_monitor_window.configure(_dmx_receiver)
		_dmx_monitor_window.close_requested.connect(_on_dmx_monitor_closed)
	if _dmx_receiver.has_method("set_monitor_capture_enabled"):
		_dmx_receiver.set_monitor_capture_enabled(true)
	_dmx_monitor_window.popup_centered_ratio(0.75)
	_refresh_dmx_monitor_window(_dmx_receiver.is_running())

func _on_dmx_monitor_closed() -> void:
	if _dmx_receiver != null and _dmx_receiver.has_method("set_monitor_capture_enabled"):
		_dmx_receiver.set_monitor_capture_enabled(false)
	if _dmx_monitor_window != null and is_instance_valid(_dmx_monitor_window):
		_dmx_monitor_window.hide()

func begin_diagnostic_transport(owner: String, target: String) -> bool:
	if owner.is_empty() or target not in ["hold", "off"] or not diagnostic_owner.is_empty() or not is_dmx_enabled() or is_rebuilding(): return false
	var adapter: RefCounted = _owner._fixture_light_apply_service._dense_adapter
	if adapter == null or not adapter.is_installed() or not adapter._native.has_method("diagnostic_input_drained"): return false
	diagnostic_owner = owner
	diagnostic_transport = "draining"
	_diagnostic_target = target
	diagnostic_restart_failed = false
	return true

func diagnostic_ready(owner: String) -> bool:
	if diagnostic_owner != owner: return false
	if diagnostic_transport != "draining": return true
	var adapter: RefCounted = _owner._fixture_light_apply_service._dense_adapter
	if adapter == null or not adapter.is_installed(): return false
	if not adapter._native.diagnostic_input_drained(): return false
	diagnostic_transport = _diagnostic_target
	_dmx_receiver.record_godot_apply_completion()
	if diagnostic_transport == "off":
		_diagnostic_stopped_us = Time.get_ticks_usec()
		diagnostic_first_packet_us = 0
		diagnostic_resumed_us = 0
		_set_dmx_enabled(false, true)
	return true

func release_diagnostic_transport(owner: String) -> bool:
	if diagnostic_owner != owner: return false
	var restart := diagnostic_transport == "off"
	diagnostic_transport = ""
	diagnostic_owner = ""
	_diagnostic_target = ""
	_last_dmx_tick_msec = Time.get_ticks_msec()
	if not restart or _diagnostic_user_intent == false: return true
	diagnostic_restart_failed = not _set_dmx_enabled(true, true)
	diagnostic_resumed_us = Time.get_ticks_usec() if not diagnostic_restart_failed else 0
	_diagnostic_restart_packet_count = int(_dmx_receiver.get_stats().get("accepted_packets", 0))
	diagnostic_downtime_us = Time.get_ticks_usec() - _diagnostic_stopped_us
	return not diagnostic_restart_failed

func process_dmx(_delta: float) -> void:
	if _dmx_receiver == null or not _dmx_receiver.is_running():
		_reset_stopped_dmx_state()
		return
	_stopped_state_established = false
	if not diagnostic_transport.is_empty():
		if diagnostic_transport == "draining":
			# Poll the last submitted generations without taking a new receiver frame.
			_owner._apply_dmx_visual_frame(_dmx_fixture_runtime, null, 0.0)
		_refresh_dmx_status_if_needed(Time.get_ticks_msec())
		return
	_production_pump_calls += 1

	var delta_sec: float = _consume_dmx_delta_sec()
	_poll_and_apply_latest_dmx_controls(delta_sec)
	_refresh_dmx_status_if_needed(_last_dmx_tick_msec)
	_emit_dmx_status(true, _last_receiving_signal)
	_report_performance_trace_if_needed()

func _report_performance_trace_if_needed() -> void:
	if not _perf_trace_enabled:
		return
	var now_msec: int = Time.get_ticks_msec()
	if now_msec - _perf_trace_last_msec < 1000:
		return
	var stats: Dictionary = _dmx_receiver.get_stats()
	var latency: Dictionary = _dmx_receiver.consume_interval_latency()
	# Sample dense visibility before fetching/reporting current counters.
	var native_runtime: Object = _dmx_fixture_runtime.get("_native_visual_runtime") if _dmx_fixture_runtime != null else null
	var stability: Dictionary = _perf_snapshot.collect(_owner, native_runtime)
	var counters: Dictionary = _perf_last_apply_stats.get("visual_apply_counters", {})
	if _owner != null:
		var service: RefCounted = _owner.get("_fixture_light_apply_service")
		if service != null: counters = service.get_visual_apply_counters()
	if _owner != null and _owner.has_method("_get_presentation_diagnostics"):
		counters = _owner._get_presentation_diagnostics(counters)
	var counter_delta: Dictionary = _counter_delta(counters, _perf_previous_renderer_counters)
	var native_counters: Dictionary = _perf_last_apply_stats.get("native_stats", {})
	var native_delta: Dictionary = _counter_delta(native_counters, _perf_previous_native_counters)
	var accepted_delta: int = int(stats.get("accepted_packets", 0)) - int(_perf_previous_stats.get("accepted_packets", 0))
	var relevant_delta: int = int(stats.get("relevant_packets", 0)) - int(_perf_previous_stats.get("relevant_packets", 0))
	print("[peraviz-perf] mode=%s dense_active=%s fps=%.1f process_ms=%.2f draws=%d objects=%d primitives=%d packets=%d relevant=%d overwrites=%d pump_hz=%d states=%d rows=%d applied=%d failed=%d output_visits=%d visible_beams=%d visible_lights=%d" % [
		_render_diagnostic_mode, str(stability.get("dense_presentation_active", false)), Performance.get_monitor(Performance.TIME_FPS), Performance.get_monitor(Performance.TIME_PROCESS)*1000.0,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)), int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
		accepted_delta, relevant_delta, _stat_delta(stats,"mailbox_overwrites"), _production_pump_calls, int(_perf_interval.get("states",0)), int(_perf_interval.get("rows",0)), int(_perf_interval.get("applied",0)), int(_perf_interval.get("failed",0)),
		int(counter_delta.get("physical_outputs_considered",0)), int(counters.get("beam_visible_count",0)), int(counters.get("spotlight_visible_count",0))])
	var emitted_rows: int = int(native_delta.get("color_rows", 0))
	var delta_mean: int = int(floor(float(native_delta.get("color_delta_sum_microunits", 0)) / float(maxi(emitted_rows, 1))))
	print("[peraviz-color-dirty] relevant_offsets=%d color_offsets=%d offset_candidates=%d fanout_hist=%d/%d/%d/%d/%d fanout_max=%d dirty_candidates=%d emitted=%d unchanged=%d delta_u_mean_max=%d/%d delta_bands=%d/%d/%d" % [int(native_delta.get("changed_relevant_offsets", 0)), int(native_delta.get("color_changed_offsets", 0)), int(native_delta.get("color_changed_offset_candidates", 0)), int(native_delta.get("color_offset_fanout_1", 0)), int(native_delta.get("color_offset_fanout_2_4", 0)), int(native_delta.get("color_offset_fanout_5_16", 0)), int(native_delta.get("color_offset_fanout_17_64", 0)), int(native_delta.get("color_offset_fanout_65_plus", 0)), int(native_counters.get("color_offset_fanout_max", 0)), int(native_delta.get("color_dirty_candidates", 0)), emitted_rows, int(native_delta.get("color_composed_unchanged", 0)), delta_mean, int(native_delta.get("color_delta_max_microunits", 0)), int(native_delta.get("color_delta_tiny", 0)), int(native_delta.get("color_delta_small", 0)), int(native_delta.get("color_delta_visible", 0))])
	print("[peraviz-presentation] beam_renderer=%d beam_presentation=%d native_outputs=%d visible_beams=%d visible_lights=%d" % [int(counters.get("beam_renderer_mode",0)), int(counters.get("beam_presentation",1)), int(counters.get("native_output_records",0)), int(counters.get("beam_visible_count",0)), int(counters.get("spotlight_visible_count",0))])
	print("[peraviz-surfaces] %s" % JSON.stringify(stability.get("dense_presentation", {}).get("surface_lights", {})))
	stability["interval_ms"] = now_msec - _perf_trace_last_msec
	stability["mode"] = _render_diagnostic_mode
	for key in ["mailbox_pending_dirty", "mailbox_pending_high_water", "mailbox_allocated_slots", "mailbox_subscribed_universes", "mailbox_approx_bytes", "active_slot_count", "approx_cache_bytes"]:
		stability[key] = int(stats.get(key, 0))
	stability["active_universes"] = stats.get("active_universes", PackedInt32Array()).size()
	for key in ["mailbox_coalesced_states", "mailbox_overwrites", "scene_dirty_states_consumed", "relevant_state_updates"]:
		stability[key] = _stat_delta(stats, key)
	for key in latency:
		stability[key] = latency[key]
	for key in stats:
		if "_lifetime_" in str(key):
			stability[key] = stats[key]
	print("[peraviz-stability] %s" % JSON.stringify(stability))
	_perf_previous_stats = stats
	_perf_previous_renderer_counters = counters
	_perf_previous_native_counters = native_counters
	_perf_interval.clear()
	_perf_trace_last_msec = now_msec
	_production_pump_calls = 0
	_worst_dmx_tick_usec = 0

func _consume_dmx_delta_sec() -> float:
	var now_msec: int = Time.get_ticks_msec()
	var delta_sec: float = 0.0
	if _last_dmx_tick_msec > 0:
		delta_sec = max(float(now_msec - _last_dmx_tick_msec) * 0.001, 0.0)
	_last_dmx_tick_msec = now_msec
	return delta_sec

func _poll_and_apply_latest_dmx_controls(delta_sec: float) -> void:
	if _dmx_fixture_runtime == null:
		_apply_fixture_time_tick(delta_sec)
		return
	var decode_phase_start: int = Time.get_ticks_usec()
	var apply_stats: Dictionary = {}
	if _owner == null or not _owner.has_method("_apply_dmx_visual_frame"):
		push_error("PeravizVisualRuntime apply hook is required for live DMX visualization.")
		_apply_fixture_time_tick(delta_sec)
		return
	if diagnostic_count_apply: diagnostic_apply_calls += 1
	apply_stats = _owner._apply_dmx_visual_frame(_dmx_fixture_runtime, _dmx_receiver, delta_sec)
	var tick_usec: int = max(Time.get_ticks_usec() - decode_phase_start, 0)
	_apply_collected_dmx_controls(apply_stats, tick_usec, delta_sec)

func _apply_collected_dmx_controls(apply_stats: Dictionary, tick_usec: int, delta_sec: float) -> void:
	if apply_stats.is_empty():
		_apply_fixture_time_tick(delta_sec)
		return
	if _perf_trace_enabled:
		if apply_stats.has("visual_apply_counters"):
			_perf_last_apply_stats = apply_stats
		_accumulate_perf_interval(apply_stats)
	var controls_batch: Array = apply_stats.get("controls", [])
	if not controls_batch.is_empty() and not _apply_dmx_controls_callback.is_valid():
		return
	for item in controls_batch:
		if item is not Dictionary:
			continue
		var fixture_uuid: String = str(item.get("fixture_uuid", ""))
		var controls: Dictionary = item.get("controls", {})
		if fixture_uuid.is_empty() or controls.is_empty():
			continue
		controls["frame_delta_sec"] = delta_sec
		_apply_dmx_controls_callback.call(fixture_uuid, controls)
	_last_updated_fixtures = int(apply_stats.get("updated", 0))
	_last_skipped_fixtures = int(apply_stats.get("skipped", 0))
	_last_considered_fixtures = int(apply_stats.get("fixtures_considered", 0))
	_last_changed_universes = int(apply_stats.get("universes_changed", 0))
	_worst_dmx_tick_usec = max(_worst_dmx_tick_usec, tick_usec)
	if _owner != null and _owner.has_method("bridge_record_dmx_decode_phase"):
		_owner.bridge_record_dmx_decode_phase(tick_usec)
	_apply_fixture_time_tick(delta_sec)

func _stat_delta(stats: Dictionary, key: String) -> int:
	return int(stats.get(key, 0)) - int(_perf_previous_stats.get(key, 0))

func _counter_delta(current: Dictionary, previous: Dictionary) -> Dictionary:
	var delta: Dictionary = {}
	for key in current.keys():
		if current[key] is int or current[key] is float:
			var value: int = int(current[key])
			var before: int = int(previous.get(key, 0))
			delta[key] = value - before if value >= before else value
	return delta

func _accumulate_perf_interval(apply_stats: Dictionary) -> void:
	var live: Dictionary = apply_stats.get("native_live_diagnostics", {})
	var diagnostics: Dictionary = live.get("skip_diagnostics", {})
	_perf_interval["frames"] = int(_perf_interval.get("frames", 0)) + (1 if int(apply_stats.get("visual_frame_size", 0)) > 0 else 0)
	_perf_interval["states"] = int(_perf_interval.get("states", 0)) + int(apply_stats.get("universes_changed", 0))
	_perf_interval["rows"] = int(_perf_interval.get("rows", 0)) + int(diagnostics.get("rows_generated", 0))
	_perf_interval["applied"] = int(_perf_interval.get("applied", 0)) + int(live.get("targets_applied", 0))
	_perf_interval["noop"] = int(_perf_interval.get("noop", 0)) + int(diagnostics.get("dimmer_unchanged", 0)) + int(diagnostics.get("rows_diagnostic_suppressed", 0))
	_perf_interval["failed"] = int(_perf_interval.get("failed", 0)) + int(live.get("targets_failed", 0))
	_accumulate_numeric_dictionary("domains", diagnostics.get("section_rows", {}))
	_accumulate_numeric_dictionary("domain_us", diagnostics.get("section_apply_usec", {}))

func _accumulate_numeric_dictionary(bucket_name: String, values: Dictionary) -> void:
	var bucket: Dictionary = _perf_interval.get(bucket_name, {})
	for key in values.keys():
		bucket[key] = int(bucket.get(key, 0)) + int(values[key])
	_perf_interval[bucket_name] = bucket

func _refresh_dmx_status_if_needed(now_msec: int) -> void:
	if now_msec - _last_monitor_refresh_msec < 125:
		return
	_last_monitor_refresh_msec = now_msec
	var stats: Dictionary = _dmx_receiver.get_stats()
	var stats_active_universes: Variant = stats.get("active_universes", PackedInt32Array())
	_last_active_universes = stats_active_universes if stats_active_universes is PackedInt32Array else PackedInt32Array()
	_last_packet_ms = int(stats.get("last_packet_ms_ago", -1))
	if diagnostic_resumed_us > 0 and diagnostic_first_packet_us == 0 and _last_packet_ms >= 0 and int(stats.get("accepted_packets", 0)) > _diagnostic_restart_packet_count:
		diagnostic_first_packet_us = maxi(1, Time.get_ticks_usec() - diagnostic_resumed_us - _last_packet_ms * 1000)
	_last_receiving_signal = _last_active_universes.size() > 0 and _last_packet_ms >= 0 and _last_packet_ms <= 2000
	_update_dmx_toggle_color(true, _last_receiving_signal)
	_refresh_dmx_monitor_window(true)
	_refresh_dmx_quick_panel(true, _last_receiving_signal, _last_active_universes, _last_packet_ms)

func _reset_stopped_dmx_state() -> void:
	if _stopped_state_established: return
	_stopped_state_established = true
	if _dmx_toggle_button != null:
		_dmx_toggle_button.set_pressed_no_signal(false)
		_dmx_toggle_button.text = "DMX OFF"
	_update_dmx_toggle_color(false, false)
	_last_updated_fixtures = 0
	_last_skipped_fixtures = 0
	_last_considered_fixtures = 0
	_last_changed_universes = 0
	_last_receiving_signal = false
	_last_active_universes = PackedInt32Array()
	_last_packet_ms = -1
	_refresh_dmx_monitor_window(false)
	_refresh_dmx_quick_panel(false, false, PackedInt32Array(), -1)
	_emit_dmx_status(false, false)

func _update_dmx_toggle_color(enabled: bool, receiving_signal: bool) -> void:
	if _dmx_toggle_button == null:
		return
	if not enabled:
		_dmx_toggle_button.modulate = Color(0.75, 0.75, 0.75)
		return
	_dmx_toggle_button.modulate = Color.GREEN if receiving_signal else preload("res://scripts/ui/ui_palette.gd").AMBER

func _refresh_dmx_monitor_window(running: bool) -> void:
	if _dmx_monitor_window == null or not is_instance_valid(_dmx_monitor_window) or not _dmx_monitor_window.visible:
		return
	_dmx_monitor_window.refresh(running)

func _refresh_dmx_quick_panel(running: bool, receiving_signal: bool, active_universes: PackedInt32Array, last_packet_ms: int) -> void:
	if _dmx_quick_panel == null or not is_instance_valid(_dmx_quick_panel):
		return
	var linked_fixtures: int = int(_fixture_binding_summary.get("bound", 0))
	var unlinked_fixtures: int = int(_fixture_binding_summary.get("unbound", 0))
	_dmx_quick_panel.refresh(running, receiving_signal, active_universes, last_packet_ms, linked_fixtures, unlinked_fixtures, _last_updated_fixtures, _last_skipped_fixtures)

func _refresh_dmx_unbound_details() -> void:
	if _dmx_unbound_preview_label == null or not is_instance_valid(_dmx_unbound_preview_label):
		return
	var unbound_preview: PackedStringArray = _fixture_binding_summary.get("unbound_preview", PackedStringArray())
	var has_unlinked_fixtures: bool = unbound_preview.size() > 0
	var show_details: bool = false
	if _dmx_unbound_details_toggle != null and is_instance_valid(_dmx_unbound_details_toggle):
		_dmx_unbound_details_toggle.disabled = not has_unlinked_fixtures
		if not has_unlinked_fixtures and _dmx_unbound_details_toggle.button_pressed:
			_dmx_unbound_details_toggle.button_pressed = false
		show_details = has_unlinked_fixtures and _dmx_unbound_details_toggle.button_pressed
	_dmx_unbound_preview_label.visible = show_details
	_dmx_unbound_preview_label.text = "Unbound fixtures:\n" + "\n".join(unbound_preview) if has_unlinked_fixtures else ""

func _apply_fixture_time_tick(delta_sec: float) -> void:
	if delta_sec <= 0.0:
		return
	if _dmx_fixture_runtime == null or not _apply_dmx_controls_callback.is_valid():
		return
	for fixture_uuid in _dmx_fixture_runtime.get_time_tick_fixture_ids():
		_apply_dmx_controls_callback.call(str(fixture_uuid), {
			"frame_delta_sec": delta_sec,
			"time_tick_only": true,
		})

func _emit_dmx_status(running: bool, receiving_signal: bool) -> void:
	if _status_known and _status_running == running and _status_receiving == receiving_signal: return
	_status_known = true
	_status_running = running
	_status_receiving = receiving_signal
	if _dmx_status_changed_callback.is_valid():
		_dmx_status_changed_callback.call(running, receiving_signal)

func _emit_dmx_start_failed(error_message: String) -> void:
	if _dmx_start_failed_callback.is_valid():
		_dmx_start_failed_callback.call(error_message)
