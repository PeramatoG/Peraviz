# Performance monitor and diagnostics

**View → Performance Monitor** shows recent frame intervals, CPU and GPU timing, and rendering and DMX counters. Use **Copy diagnostics** to copy a versioned snapshot. **Tools → Performance Diagnostics** is available with Advanced Controls enabled. The monitor also links to the diagnostics and performance settings.

Choose **Live observation**, **Dynamic isolation**, or **Controlled held-state comparison**, then select **Quick**, **Full** or **Custom**. Dynamic isolation is the default. Start while your console is sending and moving the show. Graphics cases run with reception and internal motion active. The consent boxes separately allow holding DMX application, stopping reception, suspending motion, adding a combined raster case, and adding held comparisons to Full. **Run displayed plan** confirms those changes. Keep the viewport, camera and appearance steady. Cancel or close the diagnostics window to release the session.

Live observation acquires no settings, mesh or input leases. Dynamic comparisons are exploratory even when counts and frame intervals appear similar. Motion, colors, coverage and cue contents can differ. The report retains warm-up, paired baselines, workload endpoints and the policy used in every window. A run with no usable isolation reports `observation_only`.

In a held comparison, the app drains already submitted work, holds new input application while the receiver continues ingesting, and suspends the independent temporal owners. Those policies remain in force across a case's paired windows. The report verifies the owners in effect. The held cue starts from the actual presentation. A new held case can use a newer cue. Legacy Cone has its own shader clock and offers Dynamic isolation for those comparisons. No console interaction, forced blackout or DMX replay archive is required.

## Metrics and ownership

| Metric | Unit and source | Cadence and limitations |
| --- | --- | --- |
| Frame interval and throughput | Monotonic time between consecutive `RenderingServer.frame_post_draw` signals, ms | While subscribed. This is the rendering/frame boundary, and physical display presentation is unavailable. Headless measurements are unavailable. |
| Process cadence, engine process monitor, physics and frame setup | Monotonic signal intervals and Godot engine gauges, ms | Up to 4 Hz. At the pinned revision TIME_PROCESS is a periodic maximum of the process-loop scope, including render sync and draw handling. It is not pure CPU work. Viewport timings can overlap these scopes. |
| Viewport CPU and GPU | Godot viewport timestamps, ms | Up to 4 Hz. Timing can lag the draw signal. Equal cached readbacks remain in the raw gauge sequence with unknown freshness and are excluded from timing summaries. Changed values remain cached readbacks without per-frame identity. GPU timing is unavailable on Compatibility. Software adapters are labeled. |
| Draw calls, rendered objects and primitives | Visible render pass of the 3D viewport, counts | Up to 4 Hz. These are submissions and can differ from logical fixtures. |
| Memory | Engine static allocations and renderer video/texture/buffer bytes | Renderer allocation counters do not measure total device usage or OS resident memory. Availability depends on backend. |
| Fixture inventory | Registry count, native physical output/render row counts, aggregate groups, active Custom Footprint bindings, and temporal authorities | Every two seconds in the monitor. Advanced mode adds bound/visible shaft and visible realtime spot counts from the existing binding inventory. Visible is renderer eligibility, not pixel occlusion. |
| Art-Net and native work | Accepted packets, relevant updates, consumed native universe states, trace-dependent source/timing counters and lifetime RX/apply latency in µs | Explicit allowlist, every two seconds in the monitor. CLI retains its interval-reset semantics. RX-to-apply timing ends at renderer submission. Transport history alone cannot prove a displayed held cue. |
| Appearance and environment | Selected local profile, requested/authored/effective constraints, scale and cap readback, actual smoke lookup budget, global coefficient in m⁻¹, local volumes and native fog activity | Lightweight owner snapshot. The registry records resolved requests. The actual consumer readback determines if an isolation case changed. |

In the original Godot 4.7.1 audit, `Main::iteration` advances the drawn counter when it submits renderer work. `RenderingServerDefault` emits `frame_post_draw` from its drawn callback path. Resource processing and multiple windows prevent interpreting either as a hardware present timestamp. Reports include independent process iteration, draw-signal and engine-draw deltas. Keep the window visible during validation. No physical display timing is assumed. The owner report used Godot 4.7.2. The audited 4.7.2 source retains these timing accessors and draw-boundary semantics. The executable tests use the repository pin. [Godot 4.7.1 main loop](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/main/main.cpp) · [Render callback](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/servers/rendering/rendering_server_default.cpp)

The monitor keeps the latest 300 draw intervals and plots up to 120 quarter-second updates. Its limit hints use timing headroom and the configured cap or VSync. A wait, a cache hit and a present limit can look similar. Headless and unavailable hardware counters stay absent. The unmeasured state of the application has no performance monitor subscription, draw callback or viewport timing lease.

## Comparison cases and restoration

| Cases | Live mechanism and prerequisites |
| --- | --- |
| Current scene and DMX observation | The loaded view and current lighting continue as-is. Results show the state at both ends of each window. The optional dark observation only checks projection inventory at its endpoints and cannot certify continuous blackout. |
| Render scale, AA, directional shadows and bloom | PR1 lease, actual viewport or environment readback. Scale reductions target 75% and 50% when the baseline is higher and preserves the 2D viewport. AA follows backend support. Shadow filtering uses the directional light filter API and can have limited impact without visible directional shadows. |
| Smoke, field, sampling and scattering | PR1 permission or ceiling. The current effect, field or lookup budget must change. Use static smoke for controlled comparisons. |
| Homogeneous extinction | PR1 permission, owning environment and shared shader path. Applied only with effective extinction. |
| Local atmosphere and local surface extinction | Local owner gates all regions, or only froxel and analytic surface extinction with shaft contribution retained. Definitions remain in the project. Restoring can recreate fog volumes and reselect shared shader variants. |
| Vector Prism shafts and Custom Footprints | Dense renderer layer gates on actual MeshInstance3D consumers, including aggregate shaft meshes when installed. Other optics, native state, material updates and temporal playback retain their owners. The test attributes raster work, not the cost of disabling the entire renderer. Restores each target's previous render layers. |
| Edited profile comparison | Resolves the selected profile’s render settings, including explicit inheritance, through the same lease. The run controls the FPS cap consistently across paired windows. The saved active profile and edits remain unchanged. |
| DMX application hold | Stops pumping the scene mailbox and drains already submitted native work without joining the coordinator. RX keeps only the latest dirty state per universe. Output remains held and the usual generation-aware pump consumes the latest available state on release. |
| Receiver off | One interruption window per case. The real Art-Net controller stops the socket after the drain and restarts its usual binding. Downtime and first post-resume packet age are recorded where observed. Packets sent during downtime are unavailable. A failed restart is a restoration failure. |
| Gobo, shutter, daylight and smoke motion | Stops autonomous gobo and shutter publication while keeping program definitions. On release the wall-clock phase can advance. Commands received in an animation-only case still update the show. Daylight resumes from its held clock. The smoke shader uses its zero-time reference phase during hold and resumes engine time. |
| Combined raster selection | Applies reduced scale and optional effect and mesh gates together. This gives a combined result and does not add individual deltas. |
| Camera orbit, cue injection, forced blackout, lenses, artwork, native lights, geometry, shadow suppression and reflections | Skipped with the prerequisite or missing safe owner boundary. For a blackout or known static cue, set it in the console and observe passively, or stop reception yourself to compare the held view. Existing restart-only CLI render isolation remains available for unsupported shaft and footprint paths. |

Restoration compares presentation owners, renderer settings, viewport, input state and generation. Cue-derived counts are kept in workload evidence. A passive run reports `not_modified`; external edits, failed restoration and unverifiable generations get separate states.

Normal comparisons preserve the current cap and VSync. **Request uncapped comparisons** uses the FPS lease plus temporary VSync disable when supported. A CLI cap or fixed FPS takes priority. The export records effective cap and VSync. Platform throttling can still limit draw cadence. On exit, VSync and the lease return control to existing owners. Camera properties are observed and checked for changes, without rewriting the controller's state. Scene retirement aborts synchronously before disposing of resources.

The sampling sequence is A/B/A for each change. Full extends this to A/B/A/B/A except receiver-off, which interrupts once. Each candidate has adjacent baselines. The selected warm-up begins at the first subsequent draw. Recording starts at the next draw anchor, then counts completed monotonic intervals. Total measured time is the sum of those intervals and throughput is interval count divided by this duration. The benchmark records at most 8,192 intervals per window, with a five-second extension if the requested minimum count has not arrived. Median, p95 and p99 use linear interpolation of ordered intervals. Delta is the candidate mean interval less the mean of the neighboring baseline means. Over 10% baseline drift marks an unstable comparison. Cold setup time and latency to the first later draw are recorded separately. A window allows up to 20 seconds for its first draw by default, before applying the chosen warm-up. Neither is an isolated shader compile timing. A mix of short and long intervals is flagged when p80 is at least 1.8× p20 with no more than 15% between their middle quartiles. That pattern does not determine a pacing cause. Capped comparisons describe that capped workload. Feature deltas interact and are not additive.

## Export and privacy

**Export diagnostic bundle** writes a temporary ZIP beside the chosen filename and publishes it only after all three entries close successfully. Cancelled and failed runs can be exported, including a partial window. Export errors can be retried from the same run.

- `peraviz_diagnostics.json` contains schema version 1, UTC, run status, original device/build/settings and render workload, requested configuration, per-window owner policy, bounded draw-interval samples and timestamped gauges, bounded one-second workload counters, counter deltas/rates and epochs, paired deltas, events and restoration readback. The schema-1 keys remain and these fields are additive. Lifetime RX/apply latency remains lifetime data. Use `-- --peraviz-perf-trace` in a separate run for detailed native timing. Tracing itself has overhead.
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

Run `godot --headless --rendering-method gl_compatibility --script res://tests/gdscript/test_performance_diagnostics.gd` with the pinned engine. With a graphical display, omit `--headless` and append `-- --performance-diagnostics-graphics`. The graphical test opens a generated canonical show, uses loopback Art-Net, measures actual render submissions, verifies exact scale/cap/VSync restoration, tests cancellation and scene retirement, and validates the export. Add `--performance-diagnostics-async` for the forced parallel production path or `--performance-diagnostics-temporal` for a moving gobo and shutter cue. In a Forward+ software Vulkan run at 640 × 420, the per-window median draw count went from 152 to 102 and back to 152 for each of the separate shaft and Custom Footprint comparisons. That result verifies that each gate changes real submissions and restores them. Software-renderer measurements describe the test machine and cannot establish physical GPU gains.

On Windows with the RTX 3070, open the animated PVZ, leave the console running, enable Advanced Controls, and choose Full → Dynamic isolation. Approve input application hold, receiver interruption and animation holds if the show can tolerate them. Keep the camera and window still, run, then export a diagnostic ZIP. Repeat with Controlled held-state comparison and the application hold and animation permissions. Compare renderer version, build revision, viewport, cap, requested and effective policy, availability, and drift. Test the same way on the laptop. For an uncapped run explicitly opt in and confirm actual cap and VSync values in the export. Cancel during a new run to verify cleanup and current live feed. Physical GPU performance remains unmeasured by these software-renderer checks.

Future PR3 consumers can call the per-viewer sampler's `subscribe(owner)`, `unsubscribe(owner)` and `snapshot()` without depending on the monitor window. The benchmark exposes `is_active()` and `active_changed`. The viewport timing helper shares ownership with the existing CLI trace. Neither the monitor nor the benchmark consumes the CLI trace's resetting counters. PR3 still owns policy, hysteresis, power and adaptive scheduling.

## Controlled atmospheric comparisons

Use the existing synthetic show test with Godot 4.8 and the native extension. Run in an isolated session with the Art-Net port free. This opt-in test generates one canonical fixture with 51 outputs, sends the same public loopback cue, stops its own receiver, then acquires the diagnostic motion holds. It never uses an operator's loaded show. Ordinary live tests still need explicit permission to hold input, motion or reception.

```sh
godot --path . --rendering-method forward_plus --script tests/gdscript/test_performance_diagnostics.gd -- --performance-diagnostics-graphics --atmosphere-matrix > atmosphere.log
```

Add `--matrix-case=local1` to repeat one configuration under both pacing policies. The test prints one `ATMOSPHERE_MATRIX` record per configuration and pacing policy. Each contains the label, requested uncap flag and full diagnostic JSON. Compare effective display, camera, receiver, held-state and workload readbacks first. The five windows alternate reference, candidate, reference, candidate, reference. They have one second of warm-up and at least three seconds and 20 intervals of measurement per window. The short `--matrix-smoke-test` option only checks software-rendered integration at a smaller viewport. It uses 100 ms warm-up, 200 ms sampling and at least three intervals. Its frame and gauge distributions are too sparse for optimization decisions.

- Off measures the footprint layer gate with smoke off. Legacy, Performance, Enhanced, Balanced and High compare the configured field against smoke off. Balanced and High use Enhanced.
- Extinction isolates homogeneous extinction. Local 1/2/4 isolate Dense Smoke shafts with global Enhanced retained. Surface removes only local scene extinction. Ground removes a Ground Fog layer including extinction.
- The first pass preserves current pacing. The second requests zero cap and disabled VSync. Inspect effective settings, especially with a command-line cap or compositor. Both use the same camera and cue. The runner compares owner and display readbacks on restoration, including cancellation and failure.

### Interpretation of capture a806a497

The supplied Windows Debug capture on RTX 3070 used 1908 × 1007, VSync and a 60 FPS cap, with live Art-Net, 82 fixtures, 1,095 outputs, about 1,042 active Custom Footprints and initially 62 visible shafts. All atmospheric paths under investigation were inactive. The 34 cases yielded two observations, seven exploratory comparisons and 25 skips. Restoration had no discrepancies.

The initial 39.78 FPS corresponded to a 25.14 ms mean interval, 30.48 ms median, 8.46 ms p20 and 31.19 ms p80. The 3.79 ms CPU and 7.43 ms GPU viewport medians measure different scopes and can overlap. Reducing render scale cut GPU time with little throughput change. At about 75 Hz, one refresh takes 13.3 ms while the cap targets 16.7 ms. Compositor pacing, waits, debug overhead and changing cues could all contribute. A post-draw interval measures engine cadence. Determining actual presentation and queue waits requires a display trace such as PresentMon and engine thread profiling on matched Debug and Release builds.

Hiding footprints gave about 49.6 FPS and 20.78% / 18.57% lower bracketed mean intervals. That gate removes both submission and fragment work. The changing lighting prevents attributing a speedup to a specific implementation. Projectors already share a circumscribed mesh, cache profile state, skip unchanged uniforms and reject background and out-of-range pixels before normal sampling. The profile texture cache is a separate surface composition path. A newly tested range-sphere rejection eliminates an entire outside receiver case that passed the raster AABB. Its frequency in real shows is unknown. Use GPU pipeline counters and captures to separate overdraw, texture bandwidth, shader cost and submission before considering instancing or tile lists. Preserve independent emitter optics.

### Software validation

The [Godot 4.8 short matrix](measurements/atmosphere-matrix-llvmpipe.csv) records the mean, median, p95 and throughput per window, median viewport gauges, and actual display and workload readbacks. Linux Vulkan Forward+ ran on llvmpipe at 320 × 220 under Xvfb with other tests sharing the CPU. The 60 FPS / VSync pass and zero-cap / disabled VSync pass both held 50 visible shafts and 50 active footprints at the reference boundary. The footprint gate reduced the draw count from 141 to 91 and restoration returned it to 141. This measures the diagnostic gate, not the new receiver rejection.

All 24 runs restored their owners. The initial capped one-region run recorded only two intervals in one window before its deadline. Both pacing variants of that case were repeated separately and passed the minimum sample check. The CSV retains the insufficient window. Most brackets drifted. These data check the instrumentation and cannot establish a hardware performance ranking.
