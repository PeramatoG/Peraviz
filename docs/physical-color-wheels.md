# Physical color wheels

## Evidence and scope

The published reference is GDTF 1.2, DIN SPEC 15800:2022-02 per the
[standards repository](https://github.com/mvrdevelopment/spec). Consult its
[ChannelFunction and ChannelSet tables](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L1919),
[attribute definitions](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf_attributes_with_description.json#L863)
and [Annex E](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#L3280).
The Markdown copy is a development reference. The published specification takes precedence.

At b253667 the live selector seated each set regardless of relative position.
Index supplied neighbor metadata but receivers showed the mean. Spin and random
resolved to the first palette slot. Held input produced no wheel updates in
the benchmark below. Placement applied as a phase would also select the wrong
filter when only the mounting orientation changed.

### Examples checked

* The [reference implementation and fixtures](https://github.com/mvrdevelopment/libMVRgdtf/tree/9f5a6420c72f24fdd249cfe8133f257026c5590b)
  include a Robe BMFL Spot with two 16-bit wheels at 7/8 and 9/10. On 7/8 the
  function starts are 0 (index), 33410 (selection), 48830 (spin), 62708
  (audio) and 64250 (random). Its allWorking example gates a subtractive
  channel with a Color2 function. See also GetEndAdress and overlap checks in
  src/GDTFManager.cpp and [pygdtf](https://github.com/open-stage/python-gdtf/blob/5252bccfc9f4c6b2c08056c21c94df226b248697/pygdtf/__init__.py#L2011).
* The supplied MAC Axiom Hybrid Basic profile combines continuous selection
  (0–162), fixed sets (163–192), signed spin (193–243, including a stop at
  215–221) and random (244–255, 7 to 1 Hz) on a single byte. The live runtime
  on fixture 401 returned 1/2 at 50% for 5 and seated slot 2 for 9 and 163.
  At 193 it moved between samples, 215 held the partial position and 243
  resumed in the opposite direction. At 244 the first random selection seated
  slot 17 in this run. The profile also exercises CMY and temperature controls.
* The supplied Quantum Wash BeamColorWheel has 37 preset entries, repeated
  centered selections and spin. A wheel-shaped preset list alone cannot
  establish a mechanical travel time. Unlinked macros receive no inferred
  palette. Linked presets use their supplied colors and zero default travel
  time. There is no general virtual preset to additive emitter mapping.

These observations verify authored profiles and software behavior. The proxy
denied the manufacturer manual, Capture, BlenderDMX and hosted how-to links.
Physical direction, open crossing, blackout and real motor curves still need
manual or bench confirmation. No vendor files are distributed here.

## Activation and position

Evaluate the ordered source bytes at the channel resolution. Each function
ends before the next greater DMXFrom or at the resolution maximum. Equal
starts can describe alternatives. Apply the inclusive ModeFrom and ModeTo
guard on the referenced DMXChannel or ChannelFunction, including the latter's
own activation. A master-only change invalidates the dependent command even
across universes. Conditional color targets use coordinated evaluation so a
prefetched inactive input cannot contribute. Overlapping active wheel
functions report a warning and use stable binding order. Color(n)Mode has
meaning through authored guards. There is no universal mode-byte map.

* Color(n) uses one-based WheelSlotIndex. Interpolate each set's physical
  endpoints over its inclusive raw range, inheriting missing endpoints from
  its function. Zero centers a slot. Negative and positive half pitches lead
  toward the previous and next neighbor respectively. Fixed and descending
  ranges retain their direction. Outside ±0.5 the compatibility path reports
  PVZ-WHEEL-RELATIVE-RANGE and seats the linked slot. Invalid slot references
  cannot establish a position.
* Color(n)WheelIndex uses degrees. Assume N equally spaced centers, slot one
  at zero, increasing angles in authored order. Use modulo N for lookup,
  including negative values and the last-to-first split. This geometry is an
  estimate. PlacementOffset rotates the optical boundary normal in projector
  space. The default is 270 degrees. Fixed main attribute, operation attribute
  and local SubChannelSet values apply in that order. Variable placement is
  diagnosed and deferred.
* Color(n)WheelSpin uses signed degrees per second. Zero holds the exact
  position immediately. Color(n)WheelRandom uses a seeded per-authority
  sequence and an independent Hz clock, limited to 1000 Hz. After more than
  1024 missed intervals the clock resynchronizes to bound catch-up work.
  Audio and linked unsupported effects retain a diagnosed first-slot fallback.
  Unlinked effects leave the source alone.

## Native mechanics

The first valid position seeds the motor. Pre-input presentation keeps the
existing scene defaults. General simulation of pre-input InitialFunction
positions is deferred. Snap updates the command immediately. RealFade is
full-range seconds and RealAcceleration is time to maximum speed. Missing
timing defaults to zero. No positive fade means immediate positioning.
The estimated full travel is N−1 pitches for selection or the authored angular
span for index. A symmetric trapezoid limits ramp time to half the fade.
Short moves use a triangle. Retargeting samples actual position and restarts
the ramp there. Velocity continuity during positional reversals is approximate.
Nonzero spin changes ramp from the current speed with authored acceleration.

A linked ColorWheelShortcutMode master function with a fixed physical
Boolean selects bounded travel (0) or shortest travel (1), a compatibility
convention. Otherwise shortest circular travel is deterministic. Timed
functions without a function master report PVZ-WHEEL-PATH-ESTIMATE. Other
function masters can also leave policy unknown. Standalone proprietary
switches, mechanical end stops and motion blackout controls need explicit
semantics in a follow-up. The independent shutter and dimmer remain in force.

A fixture palette and controlling source identify shared motor state.
Per-target commands and optical rows remain distinct. Identical packets
preserve the clock. Only moving bindings request another presentation sample.
The async pipeline uses the same native clock and never mutates Godot nodes.
Repatch and mode edits preserve unaffected state. Reinstallation rebuilds
bindings and held replay restores optical rows. See [architecture](architecture.md)
for packed setup v14 and visual protocol 2.7.

## Optical approximation

The existing source, additive mix, temperature, tint, CMY, intensity and
photometry stay upstream. For each layer native code supplies the two linear
RGB transmissions divided component-wise by their weighted mean, guarding
zero components. Multiplication by this ratio replaces that layer's mean
in the aggregate color. Successive filters multiply. The approximation
cannot reconstruct spectral interactions or information lost to clipping.

The first two ordered layers use a straight edge across normalized projector
coordinates on vector shafts and custom footprints. The offset is twice the
fraction minus one, with a smooth transition over ±0.02. The basis accounts
for projector orientation. The fraction measures travel, not illuminated
disc area. No per-region cones, materials, lights or textures are created.

The filter radius includes the lens radius on both the shaft and the receiver.
For a split shaft, Forward+ bounds the visible ray by scene depth and the
finite aperture. Each filter edge can cut this interval once. The shader
weights up to three midpoint transmissions by segment length. This estimates
the color of a uniform column of haze. The paired mask path retains its
joint twelve-sample integration of artwork and filters.

Centered slots bypass spatial sampling. Compatible seated groups remain
eligible for reduction. Different spatial or temporal authorities prevent
grouping even if mean colors match. The existing instancing path is retained.
Lens emission, native spots and further layers use the aggregate
(PVZ-WHEEL-SPATIAL-LIMITS). Annex E single-slot patterned media require
separate image, alpha and color-profile handling. They remain deferred.
Gobo artwork is never inferred to be a wheel filter.

### Holds

Ordinary unchanged input keeps the current target while motion continues.
Consumer isolation, shutter-only, gobo-only, smoke and daylight diagnostics
do not pause the wheel clock. DMX application hold, receiver-off and the
combined held comparison drain native work and hold the displayed position
when DMX pumping stops. While draining, outstanding DMX can finish without
adding clock-only generations. On resumption the next sample uses elapsed
monotonic time. The held interval is included in travel. A scene replacement
retires the old state.

## Validation and cost

Use CTest in native/build and the repository Godot test runner. The native
runtime regression drives a shared 16-bit source with a separate universe
master, timestamps, reversal, stop and random cadence. The parallel test
compares physical and typed rows under the same test clock. The Godot scene
test changes just the master on three fixtures, checks inherited orientation
and inspects bound materials. At full subtractive input it also verifies that
changing just the master from 127 to 128 replaces cyan with magenta.

The standalone native/tests/wheel_playback_benchmark.cpp links against
the visual runtime test objects without the test main. Linux debug build,
median of three runs, 1000 outputs, one initial publication then 120 held
consumes with timestamps 1/60 s apart. Independent owners can share patch
bytes. Times cover native consume only. All cases started with 1000 Color
rows. Both builds evaluated zero new DMX sources during the hold. Main
produced zero subsequent wheel rows because it lacked mechanical playback.

| Workload | Moving motors | Temporal target samples | New wheel rows | Main µs/tick | PR µs/tick |
| --- | ---: | ---: | ---: | ---: | ---: |
| Seated | 0 | 0 | 0 | 0.35 | 0.36 |
| 10% spinning | 100 | 12000 | 12000 | 0.33 | 355 |
| Independent spin | 1000 | 120000 | 120000 | 0.34 | 3724 |
| 20 motors × 50 outputs | 20 | 120000 | 120000 | 0.33 | 3726 |
| Fixed half slots | 0 | 0 | 0 | 0.33 | 0.36 |
| RGB control | 0 | 0 | 0 | 0.33 | 0.36 |

Sample counts follow the configured fan-out. Shared state still incurs
per-target sampling and publication. This harness excludes renderer work.
Run Godot 4.8 with a display for the isolated shader measurement.

```sh
godot --path . --rendering-method forward_plus --rendering-driver vulkan --resolution 480x320 --script tests/manual/wheel_split_audit.gd
```

With Vulkan llvmpipe the horizontal red/blue samples were 0.412/0.408 on
the shaft and 0.926/0.922 on the receiver, with zero opposite component.
At 85% the left sample became blue (0.733). At 90 degrees the top was blue
and bottom red. Both seated and split samples reported two draws, 770
primitives for the shaft or 24 for the receiver and 8,627,200 texture bytes.
With a perpendicular yellow/cyan filter the upper-right blue and lower-left
red samples were both 0.326. The other quadrants were black.
This test drives production shaders with controlled uniforms and writes three
PNGs under user://. It does not measure a complete show. The split path
updates existing uniforms without geometry rebuilds or material creation.
Allocation counts, large-scene draws, hardware timings and FPS remain
unmeasured.

## Console verification on Windows / RTX 3070

1. Build the matching native extension, import with Godot 4.8 and run
   `python tests/integration/generate_physical_wheels.py WheelLab.mvr`.
   Open the MVR with vector beams and custom footprints, a neutral ground
   and fixed exposure. Select the console interface and map universe 1.
2. Patch three generic seven-byte controls at addresses 1, 9 and 17.
   Set offset +0 to 255. Leave other bytes zero. +1 is the wheel,
   +2 its mode master, +3/+4 a second indexed wheel (coarse/fine),
   +5 cyan (master low) or magenta (master high) and +6 zoom. The heads use 0°, 90° and 270°.
3. At +1 use 0, 16, 32, 48, 64 and 80 for open, red, green, blue, yellow
   and magenta. Head one repeats blue in place of green. At 96 expect a
   red/blue split there. Sweep 112–159 across the red center. On head
   three snap from 16 to 48 and look for green during travel (full fade
   2 s, acceleration 0.2 s). Reverse while traveling.
4. Hold 96 and change only +2 from 127 to 128. Expect an indexed
   217.36° position, between slots 4 and 5, with each orientation preserved.
   Try 160–190, 191–192, 193–223 and 224–255 for reverse, stop, forward and
   random. Stop between slots. Test second-wheel transmission, cyan, zoom,
   renderer changes, blackout, recovery, repatch and a held comparison.
5. On the MAC Axiom Hybrid Basic profile use the console's matching patch,
   dimmer 255, shutter 205 and CMY/CTO zero. Test the wheel bytes listed
   above with a stationary white target, then change pan, tilt, zoom,
   temperature and a seated gobo. Check shaft and footprint alignment
   and the aggregate lens. On BMFL Spot test the two coarse/fine pairs
   independently and together around the raw boundaries. For other modes
   verify the channel chart first. On a wash with presets check for
   unintended travel. Compare frame time, draw calls, grouping and resource
   usage on the reference GPU, including RGBW scenes and native spot fallback.

## Gobo wheel passage

[Gobo wheels](gobo-wheel-motion.md) reuse WheelMotor, timed polling, cyclic order and the seeded picker. Their spatial operation clips disjoint apertures before multiplying color filter ratios. A gobo image never enters a color palette.
