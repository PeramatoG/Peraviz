extends SceneTree

const Stats = preload("res://scripts/runtime/performance/statistics.gd")
const Timing = preload("res://scripts/runtime/performance/viewport_timing.gd")
const Workload = preload("res://scripts/runtime/performance/workload.gd")
const Export = preload("res://scripts/runtime/performance/report.gd")
const Local = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const TestCase = preload("res://tests/gdscript/headless_test_case.gd")

var test := TestCase.new()
var app: Node
var tool: Node
var runner: Node
var results := {}
var _path := ""
var _source := ""
var _changing_frame := 0
var _peer: PacketPeerUDP
var _forced_level := -1

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	_math()
	var graphics := "--performance-diagnostics-graphics" in OS.get_cmdline_user_args()
	if graphics: root.size = Vector2i(640, 420)
	_path = ProjectSettings.globalize_path("user://diagnóstico-%s" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(_path)
	_source = _path.path_join("private-source.mvr")
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_performance_diagnostics_fixture.py")
	var args := [generator, _source]
	var force_parallel := "--performance-diagnostics-async" in OS.get_cmdline_user_args()
	if force_parallel: OS.set_environment("PERAVIZ_NATIVE_EVALUATION", "parallel")
	if not force_parallel and (not graphics or RenderingServer.get_current_rendering_method() == "forward_plus"): args.append("--gobo")
	test.check(OS.execute("python3", args) == 0, "Generate canonical presentation workload")
	app = load("res://test.tscn").instantiate()
	root.add_child(app)
	await process_frame
	await process_frame
	tool = app.app_shell._performance_tools
	runner = tool.benchmark
	runner.finished.connect(func(report: Dictionary) -> void: results = report)
	test.check(not tool.metrics._consumers.has("monitor") and not runner.is_processing(), "Closed tools stay inactive")
	app.app_shell._view.id_pressed.emit(12)
	await process_frame
	test.check(tool._monitor.visible and tool.metrics._consumers.has("monitor"), "View menu opens the subscribed monitor")
	tool._monitor.close_requested.emit()
	test.check(tool.metrics._consumers.is_empty(), "Closing the monitor releases its subscription")
	var tools_menu: PopupMenu = app.app_shell._toolbar_menus.get_node("ToolsMenu").get_popup()
	var advanced: bool = app._user_preferences.advanced_mode
	app._user_preferences.advanced_mode = false
	tools_menu.about_to_popup.emit()
	test.check(tools_menu.get_item_index(5) == -1, "Diagnostics entry honors basic mode")
	app._user_preferences.advanced_mode = true
	tools_menu.about_to_popup.emit()
	test.check(tools_menu.get_item_index(5) >= 0, "Diagnostics entry appears with advanced controls")
	tools_menu.id_pressed.emit(5)
	app._user_preferences.advanced_mode = advanced
	test.check(tool._diagnostics.visible and not tool._results.text.is_empty(), "Diagnostics displays an explicit preflight")
	tool._diagnostics.hide()
	var loaded: Dictionary = await app._load_mvr_scene(_source, "mvr", false)
	test.check(loaded.get("ok", false), "Import the actual public GDTF show through the native loader")
	test.check(app._performance.apply_temporary("test-low-scale", {"scale": 50}), "Arrange a lower effective starting scale")
	var lower_cases: Array[Dictionary] = runner.preflight("custom", ["isolation.scale"], "low_power")
	test.check(lower_cases[0].skip.contains("Already at or below"), "Reduce scale never raises a lower starting scale")
	app._performance.release_temporary("test-low-scale")
	if graphics and "--atmosphere-matrix" in OS.get_cmdline_user_args():
		await _atmosphere_matrix()
	elif graphics and "--performance-diagnostics-temporal" in OS.get_cmdline_user_args():
		await _temporal_show()
	elif graphics and force_parallel:
		await _dynamic_show(true)
	elif graphics: await _graphical()
	else: _headless()
	_export()
	if graphics and Workload.ready(app):
		app._clear_scene()
		await process_frame
	app.queue_free()
	await process_frame
	test.finish(self)

func _math() -> void:
	var sample := Stats.frame_summary(PackedFloat64Array([10.0, 20.0, 30.0, 40.0, 0.0, -4.0, INF, NAN]))
	test.check(sample.valid == 4 and sample.median == 25.0 and sample.throughput_fps == 40.0, "Throughput uses the sum of valid intervals")
	test.check_close(sample.p95, 38.5, 0.001, "Percentile interpolates ranks")
	test.check(Stats.frame_summary(PackedFloat64Array()).throughput_fps == null, "Empty input keeps unavailable metrics null")
	var mixed := PackedFloat64Array()
	for i in 48: mixed.append(7.5 + (i % 3) * 0.6 if i < 13 else 29.0 + (i % 5) * 0.65)
	test.check(Stats.frame_summary(mixed).cadence.classification == "mixed_intervals", "Two separated pacing clusters are reported without assigning a cause")
	var metrics_script := preload("res://scripts/runtime/performance/metrics.gd")
	test.check(metrics_script._timing_status(6.5, 6.5) == "equal_freshness_unknown" and metrics_script._timing_status(NAN, 1.0) == "unavailable",
		"Equal timing and unavailable timing are different states")
	var rates := preload("res://scripts/runtime/performance/window_evidence.gd")
	var idle := {"accepted_packets_total": 0}
	var stopped := rates.deltas(idle, idle, 0)
	test.check(stopped.accepted_packets_total.delta == 0 and stopped.accepted_packets_total.per_second == null
		and rates.deltas(idle, idle, 500).accepted_packets_total.per_second == 0.0, "Zero counters survive missing and valid durations")
	var reset := rates.deltas({"receiver_epoch": 1, "accepted_packets_total": 10}, {"receiver_epoch": 2, "accepted_packets_total": 11}, 1000)
	test.check(reset.accepted_packets_total.state == "counter_epoch_changed", "Restart epochs invalidate even increasing counters")
	var drift := Stats.compare({"mean": 10.0}, {"mean": 8.0}, {"mean": 14.0})
	test.check(drift.confidence == "drifting_baseline" and drift.delta_ms == -4.0, "Paired comparison flags baseline drift")
	test.check(JSON.parse_string(Export.to_json({"fps": INF})).fps == null, "Export keeps non-finite numbers unavailable")
	test.check(Export._csv_row(['=HYPERLINK("test")']).begins_with("\"'="), "Formula-like text is escaped and neutralized")

func _headless() -> void:
	test.check(not runner.start("custom", ["isolation.scale"], "low_power", {}), "Exclusive cases require explicit confirmation")
	test.check(runner.start("quick", [], "low_power", {"confirmed": true}), "Headless run publishes honest unavailable results")
	test.check(results.status == "unavailable" and not runner.is_active(), "Headless measurement finishes without a fabricated frame")
	for result: Dictionary in results.cases:
		test.check(result.status == "skipped" and result.reason.contains("headless"), "Each headless case explains its skip")
	test.check(tool.metrics._consumers.is_empty(), "No timer owner leaks on headless completion")

func _graphical() -> void:
	root.size = Vector2i(640, 420)
	var trace := preload("res://scripts/runtime/performance_trace_snapshot.gd").new()
	trace.configure(root)
	tool.metrics.subscribe("test")
	test.check(root.get_meta(Timing.OWNER_COUNT, 0) == 2, "Trace and graphics subscriber share one viewport timer")
	tool.metrics.unsubscribe("test")
	test.check(root.get_meta(Timing.OWNER_COUNT, 0) == 1, "Closing the monitor leaves CLI trace timing active")
	trace.configure(null)
	test.check(not root.has_meta(Timing.OWNER_COUNT), "Last owner releases timing")
	await _light_show()
	var before: Dictionary = Workload.snapshot(app, true)
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var visible: int = before.visible_shafts
	var footprints: int = before.active_custom_footprints
	var preferences: Dictionary = app._user_preferences.performance.duplicate(true)
	var authored: Dictionary = app._project_visual_settings.duplicate(true)
	var dirty_before: bool = app.app_shell.document.state().dirty
	var revision: int = app._active_beam_renderer._resource_revision
	var source_hash := FileAccess.get_sha256(_source)
	var original_vsync := DisplayServer.window_get_vsync_mode()
	var original_scale := root.scaling_3d_scale
	var original_cap := Engine.max_fps
	var config := {"confirmed": true, "workload": "held", "allow_temporal": true, "uncap": true, "warmup_s": 0.15, "sample_s": 0.35, "min_intervals": 3}
	var selected := ["baseline.current", "isolation.scale"]
	if forward: selected.append_array(["isolation.shafts", "isolation.footprints", "isolation.atmosphere.local_surface"])
	test.check(runner.start("custom", selected, "low_power", config), "Start actual diagnostics on the loaded scene")
	await _wait_finished()
	test.check(results.get("status") == "completed", "Graphical run completes: " + str(results.get("reason")))
	var data: Dictionary = results.duplicate(true)
	var scale := _case(data, "isolation.scale")
	test.check(scale.status in ["measured", "unstable"] and scale.windows.candidate.display.scale < scale.windows.baseline_before.display.scale
		and scale.windows.candidate.frame_ms.valid > 0, "Scale case measures real draws and brackets the readback")
	test.check(is_equal_approx(root.scaling_3d_scale, original_scale) and Engine.max_fps == original_cap
		and DisplayServer.window_get_vsync_mode() == original_vsync, "Viewport, cap and VSync are restored")
	test.check(app._active_beam_renderer._resource_revision == revision and app._project_visual_settings == authored
		and app._user_preferences.performance == preferences and FileAccess.get_sha256(_source) == source_hash
		and app.app_shell.document.state().dirty == dirty_before, "Temporary tests retain renderer identity, authored data, preferences and document state")
	if forward:
		test.check(visible > 0 and footprints > 0, "Held test cue creates genuine independent shaft and footprint workloads")
		var shafts := _case(data, "isolation.shafts")
		var surfaces := _case(data, "isolation.footprints")
		var local := _case(data, "isolation.atmosphere.local_surface")
		test.check(shafts.status in ["measured", "unstable"] and shafts.windows.candidate.workload_start.visible_shafts == 0
			and shafts.windows.baseline_after.workload_start.visible_shafts == visible, "Shaft draw layers immediately restore the held cue")
		test.check(surfaces.status in ["measured", "unstable"] and surfaces.windows.candidate.effective.footprint_layer_gate, "Footprint meshes are removed from camera layers independently")
		for result: Dictionary in [shafts, surfaces]:
			if result.status not in ["measured", "unstable"]: continue
			var baseline: Variant = result.windows.baseline_before.gauges.draw_calls.median
			var candidate: Variant = result.windows.candidate.gauges.draw_calls.median
			var restored: Variant = result.windows.baseline_after.gauges.draw_calls.median
			print("DIAGNOSTICS_DRAWS ", result.id, " ", [baseline, candidate, restored])
			test.check(candidate != null and baseline != null and restored != null and candidate < baseline and candidate < restored,
				"Real draw calls fall and recover at the viewport boundary")
		test.check(local.status in ["measured", "unstable"] and local.windows.candidate.effective.local_surface == 0 and local.windows.candidate.effective.local == 1
			and local.windows.baseline_after.effective.local_surface == 1, "Local surface isolation retains the authored shaft region and restores froxels")
	await _dynamic_show()
	await _cancel_during_candidate(config)
	results = data

func _case(report: Dictionary, id: String) -> Dictionary:
	for item: Dictionary in report.cases:
		if item.id == id: return item
	return {"id": id, "status": "missing"}

func _light_show() -> void:
	var forward := RenderingServer.get_current_rendering_method() == "forward_plus"
	var region := Local.create(0, AABB())
	region.extinction_coefficient = 0.015
	app._apply_visual_settings({"footprint_backend": "custom" if forward else "native", "bloom_multiplier": 0.0,
		"fake_smoke_enabled": false, Local.KEY: {"version": Local.VERSION, "enabled": forward, "surface_extinction": forward,
			"background_shaft": 1.0, "regions": [region]}})
	# Set the public test cue through the native receiver, then retain it without network input.
	var controller: RefCounted = app._dmx_controller
	controller.set_universe_offset(-1, false)
	test.check(controller.start_dmx(), "Start loopback receiver for a public generated cue")
	await process_frame
	var peer := PacketPeerUDP.new()
	test.check(peer.connect_to_host("127.0.0.1", 6454) == OK, "Connect the test-only loopback sender")
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])
	var universe := PackedByteArray()
	universe.resize(512)
	for slot in [0, 2, 3, 4, 5, 6]: universe[slot] = 255
	universe[7] = 128
	packet.append_array(universe)
	for index in 5:
		packet[12] = index + 1
		test.check(peer.put_packet(packet) == OK, "Send a real local ArtDmx frame")
		await create_timer(0.06).timeout
	var listening: Dictionary = Workload.snapshot(app)
	test.check(listening.receiver_running and listening.accepted_packets_total > 0, "Monitor reads native receive counters")
	var passive: Array[Dictionary] = runner.preflight("custom", ["isolation.scale", "dmx.runtime"], "low_power")
	test.check(passive[0].skip.is_empty() and passive[1].skip.is_empty(), "Live Art-Net admits reversible graphics cases")
	controller.stop_dmx()
	for index in 8: await process_frame

func _send_changing_cue() -> void:
	_changing_frame += 1
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])
	var universe := PackedByteArray()
	universe.resize(512)
	universe[0] = 220 if (_changing_frame / 4.0) < 2.0 or _changing_frame % 9 < 5 else 0
	if _forced_level >= 0: universe[0] = _forced_level
	universe[1] = _changing_frame * 17 % 255
	universe[2] = _changing_frame * 19 % 255
	universe[3] = 180
	universe[4] = 255
	universe[5] = _changing_frame * 31 % 255
	universe[6] = 40
	packet.append_array(universe)
	_peer.put_packet(packet)

func _dynamic_show(expect_parallel: bool = false) -> void:
	app._apply_visual_settings({Local.KEY: Local.DEFAULTS, "fake_smoke_enabled": false})
	var controller: RefCounted = app._dmx_controller
	test.check(controller.start_dmx(), "Start a live, changing Art-Net show")
	_peer = PacketPeerUDP.new()
	test.check(_peer.connect_to_host("127.0.0.1", 6454) == OK, "Connect the generated show's loopback source")
	var sender := Timer.new()
	root.add_child(sender)
	sender.timeout.connect(_send_changing_cue)
	sender.start(0.06)
	await create_timer(0.4).timeout
	var config := {"confirmed": true, "workload": "live", "sample_s": 0.4, "warmup_s": 0.1, "min_intervals": 3}
	test.check(runner.start("custom", ["baseline.current"], "low_power", config), "Observe the live show")
	await _wait_finished()
	test.check(results.get("restoration", {}).get("state") == "not_modified" and results.restoration.same_owner_readback,
		"Passive restoration succeeds when cue, draw and transport counters change: " + str(results.get("restoration", {})))
	config.merge({"workload": "dynamic", "allow_input_hold": true, "allow_interrupt": true}, true)
	test.check(runner.start("custom", ["isolation.scale", "dmx.apply_hold", "dmx.receiver_off"], "low_power", config),
		"Run graphics, input hold and receiver interruption with the console still sending")
	await _wait_finished()
	var hold := _case(results, "dmx.apply_hold")
	var off := _case(results, "dmx.receiver_off")
	var scale := _case(results, "isolation.scale")
	test.check(scale.status in ["exploratory", "unstable"] and scale.windows.candidate.workload_start.receiver_running,
		"Graphics comparison keeps Art-Net active and remains exploratory")
	var held: Dictionary = hold.get("windows", {}).get("candidate", {})
	if expect_parallel:
		test.check(held.get("workload_start", {}).get("native_async_presentation", false), "The hold drained the asynchronous worker without retiring it")
	test.check(held.get("hold_verified", false) and held.get("rates", {}).get("accepted_packets_total", {}).get("delta", 0) > 0,
		"Hold retains incoming packets and suspends the production apply boundary")
	var stopped: Dictionary = off.get("windows", {}).get("candidate", {})
	test.check(not stopped.is_empty() and not stopped.workload_start.receiver_running and results.restoration.receiver_running
		and results.restoration.intervention.receiver_restart_ok, "Receiver-off runs one block and restores reception")
	test.check(controller.diagnostic_owner.is_empty() and app.diagnostic_temporal_owner.is_empty() and
		app._performance.snapshot().temporary_owner.is_empty(), "All session ownership is released")
	sender.stop()
	await _verify_latest_cached_cue(controller)
	if expect_parallel:
		var report: Dictionary = results.duplicate(true)
		await _verify_restart_failure(controller, config)
		results = report
	sender.queue_free()
	_peer.close()
	controller.stop_dmx()

func _verify_latest_cached_cue(controller: RefCounted) -> void:
	var adapter := Workload.adapter(app)
	var deadline := Time.get_ticks_msec() + 4000
	_forced_level = 0
	_send_changing_cue()
	while not adapter.active_ids().is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	test.check(adapter.active_ids().is_empty(), "A known dark cue is committed before the nonzero cue")
	_forced_level = 255
	_send_changing_cue()
	deadline = Time.get_ticks_msec() + 4000
	while adapter.active_ids().is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	test.check(not adapter.active_ids().is_empty(), "A known nonzero cue is committed")
	test.check(controller.begin_diagnostic_transport("replay-test", "hold"), "Acquire native hold directly")
	test.check(not controller.begin_diagnostic_transport("conflicting-test", "hold"), "Overlapping owners cannot replace a hold")
	deadline = Time.get_ticks_msec() + 4000
	while not controller.diagnostic_ready("replay-test") and Time.get_ticks_msec() < deadline: await process_frame
	test.check(controller.diagnostic_transport == "hold" and not adapter.active_ids().is_empty(),
		"The drain completes with the latest nonzero frame still displayed")
	var accepted: int = Workload.snapshot(app).accepted_packets_total
	_forced_level = 0
	_send_changing_cue()
	deadline = Time.get_ticks_msec() + 4000
	while Workload.snapshot(app).accepted_packets_total <= accepted and Time.get_ticks_msec() < deadline: await process_frame
	test.check(not adapter.active_ids().is_empty(), "Newly received dimmer zero cannot cross the hold")
	test.check(controller.release_diagnostic_transport("replay-test"), "Release hold into the unchanged running receiver")
	deadline = Time.get_ticks_msec() + 4000
	while not adapter.active_ids().is_empty() and Time.get_ticks_msec() < deadline: await process_frame
	test.check(adapter.active_ids().is_empty(), "The latest cached cue applies without any subsequent packet")
	_forced_level = -1

func _verify_restart_failure(controller: RefCounted, config: Dictionary) -> void:
	test.check(runner.start("custom", ["dmx.receiver_off"], "low_power", config), "Start the restart-failure probe")
	var deadline := Time.get_ticks_msec() + 15000
	while runner.is_active() and controller.diagnostic_transport != "off" and Time.get_ticks_msec() < deadline:
		await process_frame
	var other_socket := PacketPeerUDP.new()
	test.check(controller.diagnostic_transport == "off" and other_socket.bind(6454, "0.0.0.0") == OK,
		"The local test socket claims the temporarily released Art-Net binding")
	await _wait_finished()
	test.check(results.get("status") == "failed" and results.restoration.state == "failed"
		and not results.restoration.intervention.receiver_restart_ok and not controller.is_dmx_enabled(),
		"An actual restart failure is exported and never reported as restoration")
	other_socket.close()
	test.check(controller.start_dmx(), "Normal explicit recovery works when the socket is available again")

func _temporal_show() -> void:
	var fixture := _path.path_join("temporal.mvr")
	var generator := ProjectSettings.globalize_path("res://tests/integration/generate_shutter_fixture.py")
	test.check(OS.execute("python3", [generator, fixture, "--gobo", "--shared", "--moving"]) == 0,
		"Generate a physical shutter, rotating gobo and moving axes")
	await app._load_mvr_scene(fixture, "mvr", false)
	var controller: RefCounted = app._dmx_controller
	controller.set_universe_offset(-1, false)
	test.check(controller.start_dmx(), "Start Art-Net for temporal intervention tests")
	_peer = PacketPeerUDP.new()
	test.check(_peer.connect_to_host("127.0.0.1", 6454) == OK, "Connect the test-only temporal sender")
	await process_frame
	var packet := PackedByteArray([65,114,116,45,78,101,116,0,0,80,0,14,0,0,0,0,2,0])
	var universe := PackedByteArray()
	universe.resize(512)
	for slot in [0, 1, 2, 3]: universe[slot] = 220
	universe[6] = 52
	universe[7] = 128
	universe[8] = 128
	packet.append_array(universe)
	for index in 6:
		packet[12] = index + 1
		_peer.put_packet(packet)
		await create_timer(0.06).timeout
	var active := Workload.snapshot(app)
	test.check(active.active_continuous_gobo_layers > 0 and active.active_shutter_authorities > 0,
		"Art-Net starts both native shutter and gobo motion")
	var config := {"confirmed": true, "workload": "dynamic", "allow_temporal": true, "warmup_s": 0.1,
		"sample_s": 0.45, "min_intervals": 3}
	test.check(runner.start("custom", ["animation.gobo", "animation.shutter"], "low_power", config), "Temporal tests run with Art-Net on")
	await _wait_finished()
	var gobo := _case(results, "animation.gobo")
	var shutter := _case(results, "animation.shutter")
	var gobo_window: Dictionary = gobo.get("windows", {}).get("candidate", {})
	var shutter_window: Dictionary = shutter.get("windows", {}).get("candidate", {})
	test.check(not gobo_window.is_empty() and gobo_window.owners.gobo_held and gobo_window.owners_end.gobo_held,
		"Gobo pause is active through the entire sampled window")
	test.check(not shutter_window.is_empty() and shutter_window.rates.shutter_ticks_total.delta == 0
		and shutter.windows.baseline_after.rates.shutter_ticks_total.delta > 0, "Autonomous shutter work stops and resumes")
	test.check(results.restoration.state == "restored" and controller.is_dmx_enabled(), "Both temporal owners restore while receiver stays enabled")
	controller.stop_dmx()
	_peer.close()

func _cancel_during_candidate(config: Dictionary) -> void:
	test.check(runner.start("custom", ["isolation.scale"], "low_power", config), "Can start a second run")
	var deadline := Time.get_ticks_msec() + 30000
	while runner.is_active() and runner._step == 0 and Time.get_ticks_msec() < deadline: await process_frame
	await process_frame
	runner.cancel("Cancelled during candidate setup.")
	await _wait_finished()
	test.check(results.get("status") == "cancelled" and app._performance.snapshot().temporary_owner.is_empty()
		and tool.metrics._consumers.is_empty(), "Cancel restores settings and releases the final subscription")
	test.check(runner.start("custom", ["isolation.scale"], "low_power", config), "Can begin a run immediately before a document change")
	app._clear_scene()
	test.check(results.get("status") == "aborted" and app._performance.snapshot().temporary_owner.is_empty(), "Scene retirement aborts synchronously")

func _wait_finished() -> void:
	var deadline := Time.get_ticks_msec() + 120000
	while runner.is_active() and Time.get_ticks_msec() < deadline: await process_frame
	if runner.is_active(): runner.abort("Test watchdog")

func _export() -> void:
	var output := _path.path_join("résultats.zip")
	test.check(Export.export_zip(_path.path_join("missing/output.zip"), results) != OK, "Export failure keeps the report available for retry")
	test.check(Export.export_zip(output, results) == OK, "Export creates a ZIP at a Unicode path")
	var zip := ZIPReader.new()
	if zip.open(output) != OK:
		test.check(false, "Read the diagnostic archive")
		return
	var json := zip.read_file("peraviz_diagnostics.json").get_string_from_utf8()
	test.check(JSON.parse_string(json).schema_version == 1 and not json.contains(_path) and not json.contains("127.0.0.1")
		and not json.contains("private-source.mvr"), "JSON is versioned and excludes paths and network addresses")
	test.check(zip.read_file("peraviz_benchmark.csv").get_string_from_utf8().contains("throughput_fps")
		and zip.read_file("peraviz_diagnostics.log").get_string_from_utf8().contains("Restoration"), "Bundle includes CSV and human-readable LOG")
	zip.close()

# Opt-in only on the synthetic show. Each configuration uses the same held
# cue and camera. Each isolation removes exactly the named consumer.
func _atmosphere_matrix() -> void:
	if "--matrix-smoke-test" in OS.get_cmdline_user_args():
		root.size = Vector2i(320, 220)
		await process_frame
	await _light_show()
	var original: Dictionary = app._project_visual_settings.duplicate(true)
	var base := preload("res://scripts/runtime/shared_fake_smoke.gd").DEFAULTS.duplicate()
	base[Local.KEY] = Local.DEFAULTS
	base.atmospheric_extinction_enabled = false
	var matrix := {"off": {"fake_smoke_enabled": false}, "legacy": {"fake_smoke_field_mode": 0},
		"performance": {"fake_smoke_field_mode": 1}, "enhanced": {}, "balanced": {"fake_smoke_sampling_quality": 1},
		"high": {"fake_smoke_sampling_quality": 2}, "extinction": {"atmospheric_extinction_enabled": true}}
	var regions := []
	for i in 4:
		var row := Local.create(1, AABB())
		row.position_m[0] = i - 1.5
		regions.append(row)
		if i == 2: continue
		var local := Local.DEFAULTS.merged({"enabled": true, "regions": regions.duplicate(true)}, true)
		matrix["local%d" % (i + 1)] = {Local.KEY: local}
	matrix.surface = {Local.KEY: matrix.local1[Local.KEY].merged({"surface_extinction": true}, true)}
	matrix.ground = {Local.KEY: matrix.surface[Local.KEY].merged({"regions": [Local.create(2, AABB())]}, true)}
	var short := "--matrix-smoke-test" in OS.get_cmdline_user_args()
	var selected_case := ""
	for option in OS.get_cmdline_user_args():
		if option.begins_with("--matrix-case="): selected_case = option.trim_prefix("--matrix-case=")
	if not selected_case.is_empty():
		test.check(matrix.has(selected_case), "Unknown atmosphere matrix case " + selected_case)
		if not matrix.has(selected_case): return
		matrix = {selected_case: matrix[selected_case]}
	for uncap in [false, true]:
		for label: String in matrix:
			app._apply_visual_settings(base.merged(matrix[label], true))
			var id := "isolation.smoke"
			if label == "off": id = "isolation.footprints"
			if label == "extinction": id = "isolation.extinction.global"
			if label.begins_with("local") or label == "ground": id = "isolation.atmosphere.local"
			if label == "surface": id = "isolation.atmosphere.local_surface"
			var config := {"confirmed": true, "workload": "held", "allow_temporal": true, "uncap": uncap,
				"repeat_bracket": true, "warmup_s": 0.1 if short else 1.0, "sample_s": 0.2 if short else 3.0,
				"min_intervals": 3 if short else 20}
			var settings: Dictionary = app._project_visual_settings.duplicate(true)
			test.check(runner.start("custom", [id], "low_power", config), "Start held atmosphere " + label)
			await _wait_finished()
			var result := _case(results, id)
			print("ATMOSPHERE_MATRIX ", label, " ", int(uncap), " ", Export.to_json(results).replace("\n", ""))
			test.check(results.status == "completed" and result.get("windows", {}).size() == 5
				and result.windows.values().all(func(window: Dictionary) -> bool: return window.held_verified)
				and results.restoration.same_owner_readback and results.restoration.same_display
				and app._project_visual_settings == settings, "Repeated held brackets and restoration " + label)
	app._apply_visual_settings(original)
