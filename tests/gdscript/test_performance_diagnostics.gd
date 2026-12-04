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
	if not graphics or RenderingServer.get_current_rendering_method() == "forward_plus": args.append("--gobo")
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
	if graphics: await _graphical()
	else: _headless()
	_export()
	app.queue_free()
	await process_frame
	test.finish(self)

func _math() -> void:
	var sample := Stats.frame_summary(PackedFloat64Array([10.0, 20.0, 30.0, 40.0, 0.0, -4.0, INF, NAN]))
	test.check(sample.valid == 4 and sample.median == 25.0 and sample.throughput_fps == 40.0, "Throughput uses the sum of valid intervals")
	test.check_close(sample.p95, 38.5, 0.001, "Percentile interpolates ranks")
	test.check(Stats.frame_summary(PackedFloat64Array()).throughput_fps == null, "Empty input keeps unavailable metrics null")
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
	var config := {"confirmed": true, "uncap": true, "warmup_s": 0.15, "sample_s": 0.35, "min_intervals": 3}
	var selected := ["baseline.current", "isolation.scale"]
	if forward: selected.append_array(["isolation.shafts", "isolation.footprints", "isolation.atmosphere.local_surface"])
	test.check(runner.start("custom", selected, "low_power", config), "Start actual diagnostics on the loaded scene")
	await _wait_finished()
	test.check(results.get("status") == "completed", "Graphical run completes: " + str(results.get("reason")))
	var data: Dictionary = results.duplicate(true)
	var scale := _case(data, "isolation.scale")
	test.check(scale.status == "measured" and scale.windows.candidate.display.scale < scale.windows.baseline_before.display.scale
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
		test.check(shafts.status == "measured" and shafts.windows.candidate.workload_start.visible_shafts == 0
			and shafts.windows.baseline_after.workload_start.visible_shafts == visible, "Shaft draw layers immediately restore the held cue")
		test.check(surfaces.status == "measured" and surfaces.windows.candidate.effective.footprint_layer_gate, "Footprint meshes are removed from camera layers independently")
		for result: Dictionary in [shafts, surfaces]:
			if result.status != "measured": continue
			var baseline: Variant = result.windows.baseline_before.gauges.draw_calls.median
			var candidate: Variant = result.windows.candidate.gauges.draw_calls.median
			var restored: Variant = result.windows.baseline_after.gauges.draw_calls.median
			print("DIAGNOSTICS_DRAWS ", result.id, " ", [baseline, candidate, restored])
			test.check(candidate != null and baseline != null and restored != null and candidate < baseline and candidate < restored,
				"Real draw calls fall and recover at the viewport boundary")
		test.check(local.status == "measured" and local.windows.candidate.effective.local_surface == 0 and local.windows.candidate.effective.local == 1
			and local.windows.baseline_after.effective.local_surface == 1, "Local surface isolation retains the authored shaft region and restores froxels")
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
	test.check(passive[0].skip.is_empty() and not passive[1].skip.is_empty(), "Live Art-Net is observed passively and cannot start controlled mutation")
	controller.stop_dmx()
	for index in 8: await process_frame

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
