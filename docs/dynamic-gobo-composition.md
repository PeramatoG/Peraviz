# Two independently positioned gobos

On b7479a23, selecting two seated gobos and sending different positions kept both native angles but displayed the original binary intersection. Changing only velocity left the projection fixed. The previous registry explicitly deferred the second transform. A single rotation of the intersection cannot represent two changing openings.

## Structured fixture data

Use the [GDTF 1.2 specification and attribute definitions](https://github.com/mvrdevelopment/spec/tree/098d3791f77f0895bd859adf01864b4826e2006f), particularly [DMX functions](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L1975) and [Annex E](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L3280). The linked development text is a reference for the published standard. A selection follows Wheel links and one-based WheelSlotIndex in ordered ChannelSet ranges. DMXFrom boundaries and ModeMaster windows determine active functions. Pos uses physical degrees and PosRotate uses signed degrees per second from the active ChannelSet or inherited function endpoints.

The [libMVRgdtf test corpus](https://github.com/mvrdevelopment/libMVRgdtf/tree/9f5a6420c72f24fdd249cfe8133f257026c5590b/unittest/files) includes a Robe BMFL Spot example with selectors on 23 and 26 and position channels on 24/25 and 27/28 in its first mode. Overlapping Pos and PosRotate functions start at the same value and depend on selector ranges. This was an XML inspection only. No vendor data or channel numbers enter the implementation. [Wheel passage and shake](gobo-wheel-motion.md) now extend the same mask bindings. Adjacent images count as one stage.

## Ownership and cost

* Native selection and rotation commands are keyed by Beam target and wheel instance, including repeated GeometryReferences. Dependencies can span universes. Serial and asynchronous evaluation use the same commands and held replay. The coordinator owns transitions and the main thread compensates for completed snapshot age. The original rotation record retains its layout. Section 17 supplies adjacent artwork and carrier displacement.
* The registry retains slot, resource, visibility and phase commands through opening, blackout and target replacement. At a shared presentation time each angle equals reference phase plus signed speed times elapsed time. Zero velocity freezes the angle. A diagnostic hold suspends writes and resumption samples elapsed time. Renderer rehydration rebinds resources. Retiring a mode removes its old target commands and replacing a scene clears the registry.
* One selection keeps the original parametric vector path. Unpositioned static combinations use the existing binary intersection, with at most 128 registry composition entries. A cold selection may build one before the first rotation command arrives. The first position command for either of two seated layers promotes the target to a shared closed envelope with target-specific bindings. Indexed pairs also use this path. No angle enters a cache key.
* Only continuously moving commands need ticking. One four-component pose per target contains both cosine/sine pairs. Each bound material receives one selected-rotation update per changed tick. Moving carriers add centre and orientation uniforms. There is no per-tick image composition, upload, mesh construction, viewport or material creation. Grouped outputs remain subject to existing admission rules. The slice proxy binds its own material for a pair.

## Optical approximation and limits

Given aligned right/down artwork coordinates p, each sample uses UV = 0.5 + 0.5 × aspect × R(−angle) × p. Outside artwork and transparent holder transmit zero. Black blocks, white passes and each linearly filtered source contributes RGB × alpha. Multiply both transmissions componentwise with the existing spatial color wheel factors at the same point. Source-color decoding approximates sRGB without ICC management. The registry counts this approximation under `rgb_mask_approximation`. Original images are retained. The static binary path still thresholds artwork.

Vector Prism integrates the product at 12 midpoints along the visible camera chord, clipped to opaque scene depth. This bounds mask cost at 24 texture reads per covered fragment. Narrow details can alias at grazing angles. The Custom footprint evaluates the product at the receiver. Both retain existing alignment, lens, profile and lighting controls. Native Spot projectors and shadow masks can only show the first fixed artwork for a pair (`native_mask_fallback`). Use Vector Prism with Custom in Forward+ for matching results. The proxy uses its existing slice approximation.

Missing media are counted and omitted. Open slots transmit unity. Over two valid selections trigger a warning and `mask_overflow` with a static binary intersection of all valid artwork, ignoring individual angles. No complete-wheel motion is simulated.

## Measurements

Godot 4.8 headless, microseconds per registry tick over 240 simulated frames. Run `godot --headless --rendering-method forward_plus --path . --script tests/manual/gobo_layer_benchmark.gd`. For the baseline use the same harness with the registry from b7479a23. Each output has one shaft material. The mixed case binds a split filter. This excludes DMX dispatch, setup, surface writes and GPU drawing.

| Outputs | Baseline µs | Paired implementation µs |
|---|---:|---:|
| 1000 open | 0.16 | 0.16 |
| 100 static | 0.16 | 0.17 |
| 100 rotating singles | 503.0 | 277.2 |
| 50 counter-rotating pairs | 180.4 | 87.5 |
| 50 pairs with split | 174.4 | 86.4 |

One run per case, subject to host load. The baseline skipped paired transforms. Every case recorded zero new prism meshes and composed images during playback. Each moving pair scenario recorded 11,950 pose writes across 50 materials. The first sample was unchanged. These counters do not measure driver allocations.

Forward+ Vulkan on llvmpipe at 480 × 320 recorded two draws with the test receiver before and after binding. Reported texture memory rose from 8,627,200 to 8,659,968 bytes for two 64 × 64 RGBA images and stayed constant through motion. The axial scene reported 258 primitives and the receiver scene 24. With half-plane masks the lit surface sample moved from upper left to lower left (0.682 in each case). The axial and inside lit samples were 0.314 and 0.282. The opaque blocker gave four zeros. The split produced separate red and blue samples (0.463). This shader harness supplies fixed inputs. The separate headless integration test drives an imported MVR through native DMX. Hardware GPU times and whole-show FPS remain unmeasured.

## Windows and RTX 3070 review

1. Build the matching x64 native extension and use the pinned Godot 4.8 executable. In PowerShell from the checkout run `python tests/integration/generate_gobo_layers.py "$env:TEMP/MaskLab.mvr"`. Import that file and select Forward+, Vector Gobo Prism and Custom. The two emitters are 6 m high.
2. Send universe 1 starting at address 1 with decimal values `255 64 158 64 68 0 128 0 128 128 0 255`. Check independent indexed openings. Change **only** channel 6 to 128. Channels 3 and 5 now give +30 and −60 degrees/s. Hold the packet constant. Set 3 to 128 to stop and then 98 to reverse.
3. Set 2 or 4 to 0 for open, 64 for the first image or 192 for the alternate. Watch the other wheel continue. Toggle 7 between 0 and 128 for the color split. Sweep Zoom (8), Pan/Tilt (9/10), cyan (11), dimmer (1) and shutter (12). Compare the floor, a vertical receiver and a tilted receiver, including nonzero alignment and mirrors. Switch to No Beams and back and check phase on both heads.
4. Run `godot --rendering-method forward_plus --rendering-driver vulkan --resolution 480x320 --path . --script tests/manual/gobo_layer_audit.gd` with a graphical session. Check exit code zero and inspect `user://gobo_*.png`. For rig measurements use the same camera, exposure, resolution, quality and warmed scene on each revision. Disable VSync and record GPU frame time in the visual profiler, draw calls, primitives and VRAM while changing only motion.
