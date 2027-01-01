# GDTF iris control

## Reproduction and sources

On main `15ab3bc`, importing Iris Lab and changing address 15 from 0 to 64 at fixed Zoom produced an empty visual frame. Neither referenced head changed diameter. The same transition now emits two section 18 records with opening 0.5.

The reference is [GDTF 1.2, DIN SPEC 15800:2022-02](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md), the edition identified by the official repository's published main at review. See Attribute and SubPhysicalUnit, LogicalChannel, ChannelFunction, ChannelSet, SubChannelSet (table 62), Annexes A/B and normative Annex F. The [attribute table](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf_attributes_with_description.json) uses normalized defaults. XML Percent fields use percentage points.

The [libMVRgdtf test corpus](https://github.com/mvrdevelopment/libMVRgdtf/tree/9f5a6420c72f24fdd249cfe8133f257026c5590b/unittest/files) provided XML-only checks. The BMFL Spot example declares a 16-bit 1 to 0 Iris followed at 49344, 56540 and 63736 by opening, closing and random functions. Its label-only sets do not redefine the parent slope. Alpha Spot QWO 800 in `allWorking.gdtf` declares 0.11 to 1, three effects at 0.1 to 10 Hz and a fixed 1 at byte 252. These examples establish neither vendor firmware timing nor universal channel maps. The proxy denied both [GDTF Share](https://gdtf-share.com/help/developers/gdtf_1_2/) and the [Martin MAC 500 chart](https://www.martin.com/en/site_elements/dmx-chart) with HTTP 403. No manufacturer chart or hardware calibration was verified. The test archives contain only original generated assets.

## Native interpretation

* The exact Iris attribute specifies diameter. The unitless 0 to 1 convention follows the physical endpoints in these profiles. An explicit Percent uses 0 to 100. Partial, fixed, descending and inverted mappings retain their endpoints. No vendor labels or global DMX polarity determine opening. Missing channel function endpoints take the XML defaults 0 and 1. Until the first input the mask is open. Peraviz does not synthesize console packets from InitialFunction.
* The shared shutter range parser preserves inclusive declared byte boundaries, conditional containers with equal starts, parent interpolation for label-only sets and physical set overrides. Native source evaluation uses ordered 8–32 bit inputs, repeated geometry paths, parent-to-descendant Beam routing and the full ModeMaster dependency chain. IrisMode only participates through authored conditions. IrisMSpeed has no generic unit and no implemented speed relation. IrisReset has no inferred firmware action. Both remain metadata with `PVZ-IRIS-CONTROL-UNSUPPORTED`.
* The first static command initializes position. Later commands sample the interrupted trajectory and use noncyclic trapezoidal or triangular motion with RealFade over the declared span and acceleration capped to half that fade. Snap changes the command. Without a usable fade and span the move is instantaneous. Static entry after an effect starts at the last presented sample. Effects take over immediately.
* Under the Annex F end-offset convention a pulse of fractional width D ends at phase O. Within the wrapped interval starting at O minus D, IrisPulseOpen rises from minimum to full and IrisPulseClose falls from full to minimum. Outside it the opening is the minimum. Duration in seconds replaces D for IrisStrobe after multiplication by frequency. This square-window polarity is a presentation convention. At zero Hz the effect is open. Zero width holds minimum, a full-period periodic flash stays open and minimum 100% is stationary.
* Omitted effect parameters use 0.3 seconds for Duration, 100% for DutyCycle and TimeOffset and 0% for MinimumOpening. A present SubPhysicalUnit uses its XML endpoints (generic missing endpoints 0 and 1). A local SubChannelSet points to its Type within the function attribute, also accepting the same attribute-qualified path. An optional MainAttribute must identify Iris. Interpolation follows the parent domain even within a named set. Explicit 1% becomes 0.01 once. Duplicate, unresolved, wrong-unit, nonfinite or out-of-scope overrides are guarded.
* IrisStrobeRandom accepts Duration and MinimumOpening. IrisRandomPulseOpen and IrisRandomPulseClose accept only MinimumOpening. Random events reuse the shutter counter sampler, jittered in the middle half of each nominal period with intervals from 0.5 to 1.5 periods. Random ramps span one nominal period. Overlaps transmit the larger opening. This deterministic distribution and overlap policy are approximations. The seed includes fixture and source identity, so repeated heads on the same command move together. Sampling checks at most two events after a long pause.
* A function activation starts at phase zero. Frequency edits integrate the previous frequency up to the change. Repeated input does not restart a command. The monotonic clock advances during held DMX like wheel motion. Suppressed presentation retains the latest sample or catches up at the next poll. Deactivation drops temporal membership and waits for fresh input on every required universe on reactivation. Repatch retains clocks and reevaluates held inputs. A mode edit clears the edited aperture and preserves unrelated fixtures. Project reload starts a fresh generation.
* Unsupported physical ranges, profiles affecting the mapping, Relations, invalid units and frequencies outside 0–1000 Hz leave the affected interval open. See `PVZ-IRIS-UNSUPPORTED`, `PVZ-IRIS-PROFILE-UNSUPPORTED`, `PVZ-GDTF-RELATION-UNSUPPORTED`, `PVZ-IRIS-ACTIVATION` and `PVZ-IRIS-OVERLAP`. Invalid timing declarations use the shared wheel timing warning and zero motion time. High frequencies and short windows can alias or disappear between rendered frames. No extra flash is inserted to compensate.

## Optics and limits

A normalized opening of 0.5 clips to half radius in the unchanged optical frame. For a uniform circular disk this transmits a quarter of the area. Actual flux depends on the radial distribution, artwork and filters. There is no global compensation or energy multiplier. The surface uses an inward feather bounded by 0.01 normalized units and the pixel derivative. The shaft uses the clipped fraction of the finite visible ray chord and original optical radii. Paired masks sample the shortened interval. A static vector silhouette retains its cached coverage approximation, especially in side views. Open beams do not enter the twelve-sample pair loop. Closing transmits zero even at the center.

The finite near and far envelopes are clipped proportionally. This keeps the origin, lens model, Zoom and artwork stable but approximates the near field of an internal stop. The model omits leaf geometry, conjugate planes, diffraction, Focus and Frost. Dimmer, shutter, source color and the two spatial filters remain separate. None and Glow retain their emission-only behavior. Physical lens appearance is independent and can remain bright. The reference path is Forward+ Vector Prism plus Custom on opaque receivers. Proxy and Fog Volume use local clipping. Native Spot and shadow paths approximate a plain aperture using the half-angle tangent. Patterned native projectors retain full artwork until closure to avoid rescaling. At closure the Spot receiver mask is zero. Compatibility, fog scattering, translucent surfaces and native shadows have no spatial parity guarantee.

## Windows and RTX 3070 review

Build the matching extension and import with Godot 4.8. Generate the public scene with `python tests/integration/generate_iris.py IrisLab.mvr`. Use Test mode on 1.1, universe offset −1 for Art-Net universe 0 or use the corresponding sACN universe 1. Use Forward+, Vector Gobo Prism, Custom footprints, fixed exposure 1, no animated smoke and no automatic camera changes. For the reproducible camera run the audit below at 480 × 320 with the default perspective, camera (0,0,8) looking down −Z, wall at Z = −4, projector at the origin and tangent 0.6. For console inspection frame both heads and lock the view.

Send the complete 17-byte decimal cue `255 0 0 0 0 0 0 0 128 128 0 255 0 0 0 0 0`. Keep unspecified channels unchanged. The two references share the control. Hold each step for two seconds or longer.

| Addresses | Decimal values | Expected observation |
|---|---|---|
| 15,16 | 0,0 then 64,0 then 96,0 then 128,0 | Full, half, quarter, closed. The next fine step 128,1 selects fixed quarter. |
| 15,16 then 17 | 64,0 then 255 | Master alone selects ascending 16-bit mapping, about a quarter. Return 17 to 0. |
| 15,16 | 192,0 then 255,255 then 192,0 mid-travel | One-second full stroke, 0.2 s acceleration, continuous retarget. |
| 15,16 | 136,0 then 144,0 | 2 Hz square with 125 ms open and 25% floor, then random strobe with 1% floor. |
| 15,16 | 152,0 then 160,0 | Increasing 2 Hz ramp with 25% floor, then decreasing ramp active from phase 25% to 75%. |
| 15,16 | 168,0 then 176,0 | Random opening and closing ramps. Stop packets and observe continued movement. |
| 2,4,7 | 16,0,0 then 128,96,128 | One asymmetric gobo, then opposite wheel travel with split color. Repeat the static iris cues. |
| 8 | 0 then 255 | Zoom changes the common image size from 24° to 8° at fixed opening. |
| 1 then 12 | 0 then 255 on each | Independent Dimmer and Shutter blackouts. Restore without resetting the diaphragm. |

Toggle No Beams and return, pause and resume DMX application, switch renderers, repatch and reload. Check blackout, phase continuity where expected and unchanged fixture transforms. Generate a cross-universe case by appending `1.497 span` after the output filename for two explicit DMX breaks. Coarse and fine then occupy 1.511 and 1.512, with the master on 2.1. Append `1.1 none` for the control or `1.1 invalid` to exercise profile rejection.

## Verification

Run the native CTest suite, `tests/gdscript/test_iris.gd` and the complete headless runner. For pixel checks run `godot --rendering-method forward_plus --rendering-driver vulkan --resolution 480x320 --path . --script tests/manual/iris_audit.gd`. The harness imports the MVR for the traveling pose and samples the 2 Hz ramp at 1/3 s (opening 0.75). It then uses a fixed synthetic rig with production shaders. Captures go to `user://iris_*.png`.

Linux software Vulkan (llvmpipe, LLVM 19.1.7) measured 84, 42, 20 and 0 pixels across, with 5550, 1404, 346 and 0 transmitted pixels. The two area ratios were 0.253 and 0.062. Open and baseline images were identical, as were original and reopened artwork. Half-opening side width was 52 versus 102 pixels. Closed shaft and occluded frame had zero lit pixels. The moving carrier gap remained dark on the wall, floor, incline, axis and inside views. Split colors remained separated. With a half-open iris, two independently rotating half-plane masks shifted the lit quadrant while keeping exterior samples dark. The paired side view went from 6624 lit pixels to zero at closure. Physical RTX validation is pending.

| Full | Half | Quarter |
|---|---|---|
| ![Open](images/iris/iris_wall_100.png) | ![Half](images/iris/iris_wall_50.png) | ![Quarter](images/iris/iris_wall_25.png) |
| ![Original artwork](images/iris/iris_art.png) | ![Clipped artwork](images/iris/iris_art_half.png) | ![Color split](images/iris/iris_split.png) |

![Axial shaft during travel](images/iris/iris_axis.png) ![Corresponding receiver](images/iris/iris_crossing.png)

## Benchmark scope and cost

The same harnesses ran against `15ab3bc` and the iris change. Native numbers are medians of nine 2400-tick runs at simulated 60 Hz with unchanged input after warm-up. Run `bash tests/manual/gobo_motion_benchmark.sh native/src tests/manual/iris_benchmark.cpp` and replace the first argument with main's exported `native/src` for the control. GCC uses C++17 and O2. Color splits are fixed during the presentation workload. Native motion measures the wheel carriers, shake and aperture only.

For the draw test copy `tests/manual/iris_benchmark.gd` into the main checkout as well. Use the same Godot version and graphical command as the audit with this script. It builds a grid of shafts, binds a receiver material per light, warms six frames and measures sixty. Receiver uniforms are written but receiver volumes are not rasterized in this timing rig. The script calls the presentation registry directly. It does not import scenes or invoke the native solver. Main accepts the same gobo and filter workload and has no iris consumer. Times include software rasterization on Linux with `LP_NUM_THREADS=1` and the process pinned to one logical CPU. Frame time includes scheduling and synchronization. No hardware GPU counters were available.

| Scenario | Native µs/tick main → branch | Changed iris rows/tick | Presentation µs/frame main → branch | Frame ms main → branch | Draws both |
|---|---:|---:|---:|---:|---:|
| 1000 without iris | 0.024 → 0.023 | 0 | 1.8 → 3.3 | 355.9 → 270.1 | 1000 |
| 100 static open | 0.024 → 0.022 | 0 | 1.8 → 2.7 | 83.0 → 63.8 | 100 |
| 100 static half | 0.025 → 0.022 | 0 | 1.7 → 2.5 | 73.2 → 67.1 | 100 |
| 100 moving | 0.024 → 2.196 | 100 | 1.7 → 1164.9 | 68.5 → 70.1 | 100 |
| 50 moving pairs with split and iris | 8.425 → 9.454 | 50 | 869.2 → 1835.0 | 41.5 → 51.8 | 50 |

No absent or stationary iris receives a playback update. The empty script loop still has timer and dispatch overhead. Partial openings add fragment work. The moving cases pay for two presentation writes per target and for clipping, with the largest cost in the paired workload. A second unpinned run showed 28.5 → 29.5 ms for the paired case and 49.2 → 52.6 ms for static half, illustrating the large software variance. These numbers cannot establish a GPU speedup. Profile dispatch and material writes on the target GPU before extrapolating.

All five scenarios had zero change in live Resource count and texture memory during measurement. The test verifies stable mesh and material identity across changes. The iris update path creates no mesh, material, texture or image, keeps one state per target and reserves row storage at installation. The measurements cover growth and retained resources, not a driver allocation trace. No vendor data or runtime quality switch is required. A future prism stage can consume the same optical frame independently, with the order of replication and clipping explicitly tested when that stage exists.
