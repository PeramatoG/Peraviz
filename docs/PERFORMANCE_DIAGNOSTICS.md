# Performance monitor and diagnostics

**View → Performance Monitor** shows recent frame intervals, CPU and GPU timing, and rendering and DMX counters. Use **Copy diagnostics** to copy a versioned snapshot. **Tools → Performance Diagnostics** is available with Advanced Controls enabled. The monitor also links to the diagnostics and performance settings.

Quick runs the current view and a short list of applicable render changes. Full adds further effects, repeats each comparison, and compares one local profile with its current edits. Custom lets you select individual cases. Preflight lists the active renderer, the fixture count, the FPS cap, and reasons a case will be skipped. **Run displayed plan** confirms the listed changes to the image. Keep the viewport, camera, appearance and cue steady. Cancel or close the diagnostics window to release the temporary state. The summary confirms whether readback matches the original state. A saved edit, a changed view or a new show may legitimately differ.

The baseline and DMX observation can run with reception enabled or with an empty viewport. If the receiver is running, samples are passive and may include changing cues. For repeatable comparisons use a steady show with reception stopped and without active gobo rotation, temporal shutters, advancing daylight, or moving smoke. Existing held output is allowed if the runtime exposes its temporal inventory. A static held cue does not require the receiver to restart. Port binding, subscriptions and the physical fixture state are owned by the existing runtime throughout a diagnostic session.

## Metrics and ownership

| Metric | Unit and source | Cadence and limitations |
| --- | --- | --- |
| Frame interval and throughput | Monotonic time between consecutive `RenderingServer.frame_post_draw` signals, ms | While subscribed. This is the rendering/frame boundary, and physical display presentation is unavailable. Headless measurements are unavailable. |
| CPU process, physics and frame setup | Godot engine counters, ms | Up to 4 Hz. Different scopes can overlap. Zero or unavailable timings are shown as missing. |
| Viewport CPU and GPU | Godot viewport timestamps, ms | Up to 4 Hz. Timing can lag the draw signal. Identical cached readbacks have unknown freshness and are excluded. GPU timing is unavailable on Compatibility. Software adapters are labeled. |
| Draw calls, rendered objects and primitives | Visible render pass of the 3D viewport, counts | Up to 4 Hz. These are submissions and can differ from logical fixtures. |
| Memory | Engine static allocations and renderer video/texture/buffer bytes | Renderer allocation counters do not measure total device usage or OS resident memory. Availability depends on backend. |
| Fixture inventory | Registry count, native physical output/render row counts, aggregate groups, active Custom Footprint bindings, and temporal authorities | Every two seconds in the monitor. Advanced mode adds bound/visible shaft and visible realtime spot counts from the existing binding inventory. Visible is renderer eligibility, not pixel occlusion. |
| Art-Net and native work | Accepted packets, relevant updates, consumed native universe states, trace-dependent source/timing counters and lifetime RX/apply latency in µs | Explicit allowlist, every two seconds in the monitor. CLI retains its interval-reset semantics. RX-to-apply timing ends at renderer submission. Transport history alone cannot prove a displayed held cue. |
| Appearance and environment | Selected local profile, requested/authored/effective constraints, scale and cap readback, actual smoke lookup budget, global coefficient in m⁻¹, local volumes and native fog activity | Lightweight owner snapshot. The registry records resolved requests. The actual consumer readback determines if an isolation case changed. |

The monitor keeps the latest 300 draw intervals and plots up to 120 quarter-second updates. Its limit hints use timing headroom and the configured cap or VSync. A wait, a cache hit and a present limit can look similar. Headless and unavailable hardware counters stay absent. The unmeasured state of the application has no performance monitor subscription, draw callback or viewport timing lease.

## Comparison cases and restoration

| Cases | Live mechanism and prerequisites |
| --- | --- |
| Current scene and DMX observation | The loaded view and current lighting continue as-is. Results show the state at both ends of each window. |
| Render scale, AA, directional shadows and bloom | PR1 lease, actual viewport or environment readback. Scale goes to 60% when the baseline is higher and preserves the 2D viewport. AA follows backend support. Shadow filtering uses the directional light filter API and can have limited impact without visible directional shadows. |
| Smoke, field, sampling and scattering | PR1 permission or ceiling. The current effect, field or lookup budget must change. Use static smoke for controlled comparisons. |
| Homogeneous extinction | PR1 permission, owning environment and shared shader path. Applied only with effective extinction. |
| Local atmosphere and local surface extinction | Local owner gates all regions, or only froxel and analytic surface extinction with shaft contribution retained. Definitions remain in the project. Restoring can recreate fog volumes and reselect shared shader variants. |
| Vector Prism shafts and Custom Footprints | Dense renderer layer gates on actual MeshInstance3D consumers, including aggregate shaft meshes when installed. Other optics, native state, material updates and temporal playback retain their owners. The test attributes raster work, not the cost of disabling the entire renderer. Restores each target's previous render layers. |
| Edited profile comparison | Resolves the selected profile’s render settings, including explicit inheritance, through the same lease. The run controls the FPS cap consistently across paired windows. The saved active profile and edits remain unchanged. |
| Camera orbit, cue injection, forced blackout, artwork, native lights, geometry and reflections | Skipped with the prerequisite or missing safe owner boundary. For a blackout or known static cue, set it in the console and observe passively, or stop reception yourself to compare the held view. Existing restart-only CLI render isolation remains available for unsupported shaft and footprint paths. |

Normal comparisons preserve the current cap and VSync. **Request uncapped comparisons** uses the FPS lease plus temporary VSync disable when supported. A CLI cap or fixed FPS takes priority. The export records effective cap and VSync. Platform throttling can still limit draw cadence. On exit, VSync and the lease return control to existing owners. Camera properties are observed and checked for changes, without rewriting the controller's state. Scene retirement aborts synchronously before disposing of resources.

The sampling sequence is A/B/A for each change. Full extends this to A/B/A/B/A with a fresh baseline adjacent to each candidate. The selected warm-up begins at the first subsequent draw. Recording starts at the next draw anchor, then counts completed monotonic intervals. Total measured time is the sum of those intervals and throughput is interval count divided by this duration. The benchmark records at most 8,192 intervals per window, with a five-second extension if the requested minimum count has not arrived. Median, p95 and p99 use linear interpolation of ordered intervals. Delta is the candidate mean interval less the mean of the neighboring baseline means. Over 10% baseline drift marks an unstable comparison. Cold setup time and latency to the first later draw are recorded separately. A window allows up to 20 seconds for its first draw by default, before applying the chosen warm-up. Neither is an isolated shader compile timing. Capped comparisons describe that capped workload. Feature deltas interact and are not additive.

## Export and privacy

**Export diagnostic bundle** writes a temporary ZIP beside the chosen filename and publishes it only after all three entries close successfully. Cancelled and failed runs can be exported, including a partial window. Export errors can be retried from the same run.

- `peraviz_diagnostics.json` contains schema version 1, UTC, run status, original device/build/settings and render workload, requested configuration, per-window information, bounded draw-interval samples, gauges, paired deltas, events and restoration readback.
- `peraviz_benchmark.csv` has stable columns and a row per window or skipped case. Unavailable measurements have empty cells.
- `peraviz_diagnostics.log` summarizes the device, workload, ordering, results, limitations and restoration. It does not emit a line per fixture or frame.

Exports use explicitly selected numeric and renderer-owner fields. User paths, fixture identities, addresses and packet payloads, command lines and project files are excluded. The fingerprint hashes the camera state, viewport dimensions and aggregate fixture and output counts to help check repeatability. It is not a unique identifier for a show or a cue. Packaging embeds the native build's configure-time Git revision and tracked-dirty status. Reconfigure a local native build after switching commits to keep its build record current. Release packages never run Git. An unavailable revision is `unknown`.

Synthetic excerpt from the headless export case. Runtime timing unavailable is represented with null or a skipped row.

```json
{
  "schema_version": 1,
  "status": "unavailable",
  "cases": [
    {
      "id": "baseline.current",
      "label": "Current scene",
      "reason": "Rendered frame measurement is unavailable in headless mode.",
      "status": "skipped",
      "windows": {}
    }
  ]
}
```

## Validation and PR3 interface

Run `godot --headless --rendering-method gl_compatibility --script res://tests/gdscript/test_performance_diagnostics.gd` with the pinned engine. With a graphical display, omit `--headless` and append `-- --performance-diagnostics-graphics`. The real graphical test opens a generated canonical show, uses loopback Art-Net, measures actual render submissions, verifies exact scale/cap/VSync restoration, tests cancellation and scene retirement, and validates the export. In a Forward+ software Vulkan run at 640 × 420, the per-window median draw count went from 152 to 102 and back to 152 for each of the separate shaft and Custom Footprint comparisons. That result verifies that each gate changes real submissions and restores them. Software-renderer measurements describe the test machine and cannot establish physical GPU gains.

On the Windows RTX 3070 and the laptop, use the same release/PVZ, camera, window resolution, local profile, cue and driver settings. Run one capped Quick test with DMX off, one with an already static blackout, one with stable held light, and one passive window with the receiver active. For throughput with stable held light, compare uncapped Full runs. Cancel a test and verify that the original frame and cap return. Keep other overlays and windows consistent, export each run, and compare the build commit, workload fingerprint, settings readbacks, cap, skipped reasons and bracket drift before comparing milliseconds. Physical GPU performance remains unmeasured by software-renderer validation.

Future PR3 consumers can call the per-viewer sampler's `subscribe(owner)`, `unsubscribe(owner)` and `snapshot()` without depending on the monitor window. The benchmark exposes `is_active()` and `active_changed`. The viewport timing helper shares ownership with the existing CLI trace. Neither the monitor nor the benchmark consumes the CLI trace's resetting counters. PR3 still owns policy, hysteresis, power and adaptive scheduling.
