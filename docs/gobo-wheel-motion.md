# Gobo wheel motion

## Reproduction and references

On 862b356 the Motion Lab input below emitted selection and rotation sections for the seated controls. Sampling after 250 ms with no new packet returned an empty descriptor list. The compiled setup had lost motion ChannelSets and the installer accepted only Pos and PosRotate. The same test now emits section 17 for two distinct heads. The first wheel has travelled 0.375 pitches on each.

References are [GDTF 1.2 / DIN SPEC 15800](https://github.com/mvrdevelopment/spec/tree/098d3791f77f0895bd859adf01864b4826e2006f), [ChannelSets and SubChannelSets](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L1975), [attribute descriptions](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf_attributes_with_description.json#L192), [XML examples](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L2753) and [Annex E](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L3280). The online GDTF Share help page returned HTTP 403. The Markdown and JSON are official repository references. Hardware behavior was not verified.

The [libMVRgdtf corpus](https://github.com/mvrdevelopment/libMVRgdtf/tree/9f5a6420c72f24fdd249cfe8133f257026c5590b/unittest/files) BMFL Spot example uses channel 23 for Gobo1 at 0, SelectSpin at 32 and 130, SelectShake at 60, WheelSpin at 200, WheelAudio at 244 and WheelRandom at 250. Its 24/25 Pos and PosRotate both start at zero with different ModeMaster links. Some SelectSpin slots have a fixed zero rate. This was an XML inspection only. No manufacturer files, channel numbers or corrections enter playback.

## Data and authority

The compiler resolves selected-mode functions, linked Wheel and one-based slot order per Beam and GeometryReference. The next DMXFrom delimits the inclusive range at native byte resolution. Explicit zero, fixed and reversed physical ranges survive setup. A set inherits omitted physical endpoints from its function. Invalid slot links are diagnosed and delimit surrounding sets. Scalar functions can use sets without selecting an aperture. WheelMode can be a ModeMaster through the existing activation plan. No hardcoded mode values apply.

Setup 15 extends the selection and motion records with timing, physical set ranges and motion subunits. Older records retain their previous defaults. On installation stages requiring wheel travel join the motion dependency plan, including all source and master universes. The native coordinator evaluates changes and samples moving stages on the existing color-wheel timer. Serial and asynchronous publication use the same visual 2.8 section 17. Its nine integers are fixture, Beam, wheel, instance, first slot, first and next asset IDs, moving-mask flag and slot count. The three floats are fractional travel, placement degrees and local shake radians. Asset 0 is open. Negative IDs denote missing artwork. Sections 14 and 15 retain their layouts.

Each Beam and numbered wheel owns a motor and two oscillators. Commands use monotonic elapsed time. The stored motor separates target and actual position. Idle stages do not request ticks. Polling while input is unchanged preserves travel. The registry shares one pose with the shaft and footprint. Renderer retirement can replay a held sample. Route replacement retains motors and a mode edit preserves unrelated heads. When no selector or wheel drive remains active after a range or ModeMaster change, playback releases that layer and retains the clear state for replay. This is a presentation fallback for an unassigned range. It does not infer a physical open slot. An active zero-speed spin still holds its position. Project replacement discards old state. Blackout and DMX hold leave the optical clock running. Presentation hold suspends writes and rehydrates on resume. Art-Net and sACN enter through the same universe snapshots.

## Physical interpretation and approximations

* Gobo selects the authored slot with the same relative convention as the color wheel. Zero seats it and ±0.5 reaches the adjacent midpoint. Fixed sets remain fixed. Ranges outside ±0.5, including common inherited 0 to 1 values, use the seated compatibility path. The specification describes steps versus continuous selection via physical ranges. Peraviz does not infer a split from the number of DMX values.
* WheelIndex maps 360 degrees to one revolution. Increasing position follows slot order with cyclic wrap. WheelSpin uses signed degrees per second, including stop and reversal. The existing WheelMotor uses shortest travel and authored RealFade with RealAcceleration ramps. Snap concerns input transitions. The first position and untimed selects seat immediately. Zero spin holds the sampled position.
* SelectSpin chooses a slot and controls its local rate. A simultaneous dedicated PosRotate has priority, with an ambiguity diagnostic. Pos remains a separate indexed base. Wheel audio and manufacturer effects have no invented motion.
* SelectShake chooses the slot and moves the carrier. WheelShake oscillates around the current position. PosShake acts about the aperture centre. The XML examples express peak amplitude as 20 Percent of image size. The JSON default 0.2 is its normalized equivalent. Missing amplitude uses 20 percentage points. An explicit XML 0.2 means 0.2 percent. Divide once by 100. Main attribute, operation and linked SubChannelSet apply in increasing priority. Local subunit interpolation follows the function. Invalid units are diagnosed. Zero frequency or amplitude centres the effect. Oscillation is sinusoidal with continuous phase under rate changes. The model caps peak amplitude at one diameter and frequency at 1000 Hz. Rim travel of one diameter corresponds to two radians for PosShake. These conversions and the waveform are approximations.
* WheelRandom uses the existing seeded generator per Beam and wheel, including open positions. It picks on entry and at scheduled times. Zero holds. Repeated commands retain their deadline. A gap exceeding 1024 periods resynchronizes to the current time, so extreme stalls can skip draws.
* An equal-pitch carrier uses aperture radius 1 and adjacent chord 2.16. PlacementOffset (default 270°) rotates the travel direction in projector coordinates. Artwork rolls with the passing aperture. Independent Pos is applied about the local centre. Neither control rotates the luminaire. Two adjacent apertures form one stage. Outside both circles the carrier blocks light. Inside a circle the shader samples the matching artwork or an open white reference. Black, transparent holder and missing artwork block. Filtered RGB times alpha approximates colored transmission. No ICC processing is implied.
* Moving stages use the PR3 closed envelope and depth-clipped 12-point integration. At most two artwork samples per point contribute, one per stage. The Custom receiver uses the same stage uniforms and retains split color filters. Coarse chord sampling can alias fine detail. The carrier radius, gap, tilt and speed curves have not been calibrated to a device. Native projectors and shadows retain a single fixed reference. More than two stages freeze a static approximation with the existing overflow diagnostic. Use Forward+ Vector Prism and Custom. Iris is separate PR5 work.

## Windows RTX 3070 review

Build the matching native extension, import with Godot 4.8 and generate the original fixture from PowerShell with `python tests/integration/generate_gobo_motion.py "$env:TEMP/MotionLab.mvr"`. Import MotionLab, select Vector Prism and Custom, then send these decimal bytes starting at universe 1 address 1.

```
255 128 0 16 0 0 128 0 128 128 0 255 0 0
```

| Address | Test |
|---|---|
| 1, 12 | Dimmer and shutter. Toggle each between 0 and 255 during motion. |
| 2, 4 | Wheel selectors. Set 0 for open, 16 or 32 for asymmetric artwork, 48–63 for travel to half. Sweep 64–95 for a timed indexed turn. Use 96, 112 and 128 for −180, stop and +180°/s. |
| 2, 4 | Set 129 and 145 for opposite selected rotations. Try 161–192 for selected shake, 193–224 for wheel shake and 225–255 for random. The lower endpoints of the latter two stop. |
| 3, 5, 6 | Positions with 6 at zero. Change only 6 to 128 for signed rates on 3 and 5, centred at 128. Return 6 to zero for SelectSpin. |
| 7–11 | Split at 128, Zoom, Pan, Tilt and cyan. Compare the shaft, floor, vertical wall and inclined receiver. |
| 13, 14 | PosShake at 85 gives 1 Hz with a local 10 Percent amplitude. Zero stops. |

Hold packets, switch to No Beams and back, repatch, then reload. Check the two heads independently. Run `godot --rendering-method forward_plus --rendering-driver vulkan --resolution 480x320 --path . --script tests/manual/gobo_layer_audit.gd` for the fixed camera audit. Compare warmed GPU frame times, draws and VRAM with VSync off and identical settings. Inspect the saved `user://gobo_*.png` files.

## Measurements and reproduction

These are separate CPU microbenchmarks in a shared Linux environment. Both compare 862b356 against this branch. Baseline passage columns measure idle work because the older runtime produced no passage rows. They cannot establish a relative speedup.

Run `bash tests/manual/gobo_motion_benchmark.sh` (GCC, C++17, O2). To measure main, pass its extracted `native/src` directory as argument 1 to the same script. Each scenario warms the scene and consumes 2,400 held timestamps. The last case adds local shake. The native timer excludes the color shader, presentation bridge and Godot. Use `godot --headless --rendering-method forward_plus --path . --script tests/manual/gobo_layer_benchmark.gd -- --passage` for the registry including synthetic row input. For main use the same harness with its original registry and pair class. Omit the user argument for the original selected-rotation comparison. Each presentation case uses 240 frames and one shaft material per target. The mixed presentation adds split filter uniforms.

| Scenario | Native main → branch µs/tick | Passage registry main → branch µs/tick | Original registry main → branch µs/tick |
|---|---:|---:|---:|
| 1,000 open | 0.03 → 0.03 | 0.21 → 0.21 | 0.21 → 0.23 |
| 100 static | 0.03 → 0.03 | 0.20 → 0.20 | 0.20 → 0.20 |
| 100 single | 0.03 → 8.04 | 0.20 → 343 | 311 → 283 |
| 50 pairs | 0.03 → 8.25 | 0.20 → 387 | 93 → 96 |
| 50 pairs with effects | 0.03 → 10.02 | 0.19 → 395 | 95 → 96 |

The native moving cases emitted 240,000 rows each. Registry results are medians of five runs without concurrent builds. Each moving stage updates two transform vectors per bound material, with texture bindings changing at slot boundaries. There were zero new prism meshes, composed images or topology updates during the timed loops. The composition cache has no motion key. This does not measure renderer driver allocations.

The Godot 4.8 Forward+ audit uses Vulkan llvmpipe at 480 × 320. It imports the MVR, sends 180°/s, samples at 1/3 second and uses the resulting pair in a controlled shader rig. The first aperture is open and the next contains original asymmetric artwork. The central pixel was black. Left/right peak samples were 0.722/0.718 for the wall and floor, 0.702/0.686 for the incline, 0.290/0.278 down the axis and 0.220/0.212 inside. Four side samples ranged from 0.208 to 0.247. An opaque blocker produced four zeros. The scene reported two draws with the receiver, 258 primitives for the axial shaft and 24 for the projection. Texture memory stayed at 43,340,544 bytes across the crossing captures. The 32 KiB increase over the seated reference is the two additional 64 × 64 RGBA masks used in the original audit. Hardware GPU times, real show frame rates and RTX memory remain unmeasured.
