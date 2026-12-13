# Atmospheric sampling and scattering

Atmospheric Smoke continues to use the PR1 field modes and their existing
texture resources. Sampling Quality controls the number of spatial positions
used to estimate local density in the Vector Gobo Prism shaft. Single Sample
evaluates the original representative optical position, with the original
modulation and filtering. Balanced and High widen the density evaluation
within the rendered shaft. Dimmer, gobo coverage, aperture, radial and axial
falloff, lens output, and surface projection retain their existing optical and
photometric authorities. [Density field](ATMOSPHERIC_DENSITY_FIELD.md)

| Sampling quality | Maximum positions | Legacy or Performance lookups | Enhanced lookups |
| --- | ---: | ---: | ---: |
| Single Sample | 1 | 1 | 2 |
| Balanced | 2 | 2 | 4 |
| High | 3 | 3 | 6 |

Disabled smoke and zero Variation perform zero density reads. Gobo artwork
and degenerate intervals use the original representative position. The
budget describes a configured maximum. Optics, scene depth and field scale
determine the actual branch for each fragment.

## Visible optical interval

The ray is parameterized relative to the rasterized shell fragment. Positive
distance travels away from the viewer, in world metres. The optical frame has
its axial coordinate increasing along emission and transverse coordinates in
the shader's existing aperture metric. Normalized topology stretches the
mesh's Y coordinate by the visual shaft length. The orthographic direction
uses the inverse model basis and that same length conversion. Perspective
rays use the fragment's camera-to-shell direction in both metrics.
Orthographic rays start from the near plane at the individual fragment's
screen coordinates. Their directions are parallel.

The first clip intersects the ray with the finite axial slab, starting at the
camera near plane. The circular cross-section then solves
`x(u)^2 + z(u)^2 <= (R0 + spread*y(u))^2` for signed metres `u`.
A stable quadratic root pair avoids cancellation, with a linear limit for
nearly parallel rays. With negative quadratic coefficient, the axial slab
selects the branch in the positive-radius part of the cone. Rectangular
profiles instead clip against four transverse planes using the authored
aspect of the rendered support. Both cases retain the near aperture.
Intervals with no useful interior use the PR1 sample.

Depth-enabled Wash variants reuse their existing opaque depth sample and
view reconstruction to shorten the interval. The source-plane protection and
original intersection feather remain in use. The normal variant uses its
existing raster depth behavior and geometric interval, so it has no opaque
depth endpoint for sampling. This is most apparent when the entry wall is
visible and a receiver cuts through the remainder of the shaft. Cap-free
geometry, face selection and the closest-axis optical envelope stay in place,
including existing coverage limitations in tightly axial views.

A complex gobo can contain holes and disconnected wall segments. Its
normalized artwork and per-ray coverage remain authoritative. The shader
uses one PR1 density position for such shafts, given that the circular or
rectangular optical bounds alone cannot establish the lit interval.

## Adaptive integration and filtering

Balanced uses two Gauss–Legendre positions with equal weights. High uses
three with weights 5/18, 8/18 and 5/18. The integration estimates an average
of the density field. The average is independent of sample count and interval
length. For a chord shorter than 10% of the density tile, the interval uses
one clamped closest-axis position. From 10% to 40%, a smoothstep widens the
sample placement from this anchor toward the full quadrature positions.
The weights stay normalized throughout. No temporal jitter or accumulated
state is needed.

Coordinates are world-space and every sample shares the PR1 periodic phases.
The ordinary Single Sample path retains implicit derivatives for Performance
and Enhanced. Adaptive sampling takes gradients at the existing world-space
representative position before fragment-local interval decisions. These
gradients are reused through `textureGrad` with 2× scaling on the detail
layer. This approximates the filter footprint of the individual displaced
samples with a common, stable footprint. Legacy continues to use explicit
LOD zero. Live wind/scale edits can still rephase the field.

## Directional scattering

Directional Scattering optionally multiplies shaft density using one angular
evaluation. The incident vector follows the optical axis with a transverse
slope given by the sampled cross-section's position in the widening volume.
It transforms through the actual shaft basis. The outgoing vector points
from the fragment toward the camera. It is the inverse perspective ray or
the parallel orthographic view vector. A dot product of +1 represents
forward scatter, including a fixture aimed toward the observer.

The normalized Henyey–Greenstein response relative to an isotropic phase is
`P = (1-g²)/(1+g²-2g*cos(theta))^(3/2)`. The shader uses
`1 + 0.65*(P-1)/(1+abs(P-1))` as its presentation gain. Anisotropy is
limited to [0,0.6], with the denominator bounded at 0.16. The gain is
continuous, positive and bounded to (0.675,1.65), and is exactly one at
zero anisotropy. The compression retains lateral visibility. This artistic
response has no physical energy-conservation calibration. Shaft color is
preserved as the existing scalar density response changes. [Phase functions](https://pbr-book.org/4ed/Volume_Scattering/Phase_Functions)

## Settings and lifetime

Visual Settings → Atmospheric Smoke shows Sampling Quality independently of
Field Mode. Advanced settings expose Directional Scattering and Anisotropy.
Older projects restore missing quality to Single Sample and missing scattering
to disabled. New projects and Reset keep those defaults, with Performance as
the selected field and smoke disabled. Explicit anisotropy zero survives
save and restore. The controls update global shader parameters using the
existing value-only path. They share the original one or two authored texture
resources and require no new per-fixture objects, material instances, geometry
or updates. Performance traces report the maximum sample and lookup budgets.

## Validation procedure

Run the existing Forward+ graphical probe with the pinned Godot editor. Use the same
viewport, arrangement, exposure and field settings for comparisons.

```sh
git show 66d2ccc:scripts/shaders/volumetric_beam.gdshader > /tmp/peraviz-pr1.gdshader
godot --path . --rendering-method forward_plus --script res://tests/gdscript/test_custom_surface_footprints.gd -- --startup-isolation-probe --shared-smoke-probe --adaptive-sampling-probe --pr1-reference-shader=/tmp/peraviz-pr1.gdshader --footprint-resolution=640x426 --footprint-output=./atmosphere-pr2
```

Append `--atmospheric-benchmark --adaptive-sampling-benchmark
--footprint-count=20 --smoke-bench-field=1` for the Performance workload
timings. Use counts 20, 100, 250 and 500, and field 2 for Enhanced. The
benchmark measures both the source snapshot of PR1 and the unchanged Single
path using the same fixed scene. It reports mode-setting latency and the
first draw wait, plus warmed CPU/GPU timers, median and p95 frame wall
time, variability, draw counts and configured budgets. The 20-head case
also repeats in blackout. The first draw wait can include pipeline setup
and scheduler overhead.

Repeat on the RTX 3070 and the laptop at equal resolution, then at normal
working resolution. Use a fixed appearance and identical live fixture cues.
Freeze wind, rise and turbulence to compare depth, overlap and distant edge
stability across quality levels. With Variation zero, orbit a fixed white
fixture from downstream to upstream at 0°, 45°, 90°, 135° and 180° and
compare with anisotropy zero. Here 0° points down the beam from source to
observer. Test both camera projections, an opaque receiver through a Wash,
selected gobos and strobe or blackout cues. Preserve Single Sample until
physical GPU timings justify a different default.

For PR3, keep any scene-wide attenuation separate from this bounded estimate
of the shaft density. Reuse an explicit scene-depth contract and validate
blackout, luminance and surface ownership independently.

## Software rendering measurements

Vulkan Forward+ ran on Mesa llvmpipe at 640×426. The active tests ran two
18-frame windows per mode, in opposing order with a 12-frame warm-up. The
table gives mean viewport Vulkan timer milliseconds across both measurements.
The blackout is a single window on the 20-head scene with all shafts dark.
The settings edit and warm rendering measurements are available in the
[measurement CSV](measurements/atmospheric-sampling-llvmpipe.csv).

| Field | Active emitters | Disabled | Exact PR1 shader | Single | Balanced | High | Single with scattering |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Performance | 0 | 3.79 | 3.76 | 4.05 | 4.81 | 4.87 | 3.86 |
| Performance | 20 | 12.57 | 13.72 | 14.78 | 16.23 | 16.92 | 14.10 |
| Performance | 100 | 38.20 | 39.79 | 43.26 | 54.62 | 49.04 | 47.34 |
| Performance | 250 | 79.15 | 85.61 | 92.05 | 108.82 | 118.92 | 102.97 |
| Performance | 500 | 120.48 | 127.36 | 145.31 | 168.94 | 189.94 | 169.48 |
| Enhanced | 100 | 37.58 | 41.57 | 49.40 | 52.93 | 61.23 | 53.02 |
| Enhanced | 500 | 131.23 | 161.26 | 162.46 | 184.84 | 204.39 | 160.68 |

In the 500-emitter Performance run, Single, Balanced and High measured
+14.1%, +32.6% and +49.1% against the exact PR1 shader. For Enhanced, the
changes were +0.7%, +14.6% and +26.7%. The software measurements varied
between workloads, including the cost of the same Single path. Balanced
and High exceed the initial 10% and 20% physical-GPU targets in this
software workload. Single also shows a measurable regression in the
Performance run. Single and isotropic remain the defaults pending
physical GPU profiling. There are no additional draws (1,005 at 500
emitters) or atmospheric textures. The shader incorporates bounded
extra work per active fragment, particularly where shafts overlap.

At 500 emitters, the Performance viewport CPU timer averaged 1.37 ms
for PR1 and 1.41, 1.74 and 1.47 ms for Single, Balanced and High. Median
wall times were 141, 149, 176 and 205 ms and p95 wall times were 207, 193,
224 and 238 ms. The High run averaged 5.0 FPS with 17.8 ms frame deviation.
Warm mode application took about 0.01–0.02 ms in this probe. First draw
waits include the queued software frame, shader changes and scheduling;
they provide an end-to-end cold diagnostic. The benchmark cannot separate
driver compilation time from that wait. Blackout retained five receiver
draws with no fragments from active shafts. No atmosphere-specific
per-frame CPU work was introduced.

## Graphical comparisons

![Single, Balanced and High sampled with the same frozen field](images/rendering/atmospheric-sampling-comparison.png)

The Forward+ comparison matched PR1's frozen Single Sample image exactly.
The disabled and uniform paths, constant-field quadrature, opaque surface
footprints and gobo fallback passed pixel comparisons. The interval probe
executes the production intersection functions for circular and rectangular
rays, near-parallel and degenerate cases, axial planes, receiver clipping,
and perspective/orthographic ray input. High produced different spatial
structure than Balanced with the same field and camera. Captures exercised
perspective, orthographic and camera-inside views, a 2° shaft, a 68° Wash,
a Rectangle and selected gobos. The periodic High sample matched at the
clock boundary within the image test tolerance.

![Directional scattering with equivalent camera angles and held output](images/rendering/atmospheric-scattering-comparison.png)

With anisotropy 0.55 the isolated Forward+ white-shaft capture measured
1.398×, 0.902×, 0.748× and 0.719× the isotropic image luminance at nominal
0°, 45°, 90° and 135°. These are image averages over different fragment
angles, not point evaluations of the phase equation. The axial 180°
view had no visible entry wall in the cap-free topology, so its image has
no corresponding luminance ratio. The shader math test checks the phase
response at that endpoint. The tested receiver pixels and blackout
behavior retained their existing appearance.

Use the same test entry with `--rendering-method gl_compatibility` and
`-- --atmospheric-compatibility-probe` to exercise the interval shader and
ordinary shaft rendering in Compatibility. The Forward+ depth variant
and Custom Footprints are validated by the main Forward+ probe.

### PR3 review of the Single Sample path

Single Sample reaches the implicit-derivative density lookup. The adaptive path
owns the interval, explicit gradients and extra samples. The directional phase
has its own uniform gate. The vertex orthographic transform is gated by adaptive
sampling, and Wash alone binds the opaque depth sampler. The default therefore
already avoids the optional arithmetic and texture accesses at runtime. Both
branches still share a compiled fragment program, so uniform gating alone
cannot guarantee the same instruction footprint or register allocation as PR1.
The extra interpolant and transparent overdraw also remain possible contributors.
The software measurements above cannot isolate register pressure.

The earlier branch/depth deferral experiments regressed on the same software
benchmark. A split of the density program would require additional pipeline
variants and a separate cold-switch assessment. Keep the validated Single
Sample/isotropic default and the existing PR2 shader path. See
[Atmospheric Extinction](ATMOSPHERIC_EXTINCTION.md) for the independent scene-depth
measurements.

[Local Atmosphere Volumes](LOCAL_ATMOSPHERE_VOLUMES.md) clip the existing finite optical interval and retain the established density texture budget. The inactive shader compiles without region evaluation. The PR2 Single Sample specialization remains a separate optimization candidate.
