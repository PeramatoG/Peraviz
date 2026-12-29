# Atmospheric density field

Visual Settings → Atmospheric Smoke controls a shared world-space density field
for Vector Gobo Prism shafts. It modulates the existing representative optical
sample along the view ray after optical attenuation and before Wash intersection
attenuation. The same field and clock serve every shaft, including overlapping
beams, while the existing optical geometry, emitters, DMX and surface owners
remain authoritative. This presentation approximation uses one optical sample
per fragment. [Beam presentation](BEAM_RENDERING_MODES.md)

| Field mode | Texture | Maximum volume lookups per fragment with Variation above zero |
| --- | --- | ---: |
| Disabled | None in the shader | 0 |
| Legacy | Original 32³ L8 Simplex Smooth field, explicit LOD 0 | 1 |
| Performance | Mipmapped 64³ L8 multiscale field | 1 |
| Enhanced | Same 64³ field, two spatial scales and phases | 2 |

Density multiplies the shaft response as before. Variation blends from 1 to
the density remap `0.25 + 1.5 × sample`. With zero Variation the shader
performs uniform modulation and uses no volume samples. Density zero also
bypasses sampling. A mean matched to Legacy retains the behavior of the
existing Variation and Density controls at a representative world scale. Individual
shafts can brighten or dim when their local density changes. The practical
controls are density, variation, structure scale (metres per tile), wind
direction (degrees), wind speed and rise (m/s), and Enhanced turbulence
(0–1). [Environment tuning](ENVIRONMENT_TUNING.md)

Sampling Quality and optional directional scattering extend this field in PR2. This page records the Single Sample reference and PR1 measurements. [Sampling and scattering](ATMOSPHERIC_SAMPLING_AND_SCATTERING.md)

## Volume generation and filtering

The offline generator adds three seamless, normalized Simplex Smooth fields.
The coarse single-scale field uses seed 17041 and frequency 0.051. Mid-scale
FBM uses seed 38219, frequency 0.077, three octaves, gain 0.46 and lacunarity
2.03. Fine single-scale detail uses seed 59761 and frequency 0.191. The
weights are 0.57, 0.34 and 0.09, respectively. All layers use Godot's
seamless 3D noise sampling with a 0.25 blend skirt. A trial with cellular
noise replacing the fine layer provided little useful detail at 9% weight
in representative slices, so the committed field uses Simplex throughout.

The generator centres the weighted volume on the Legacy mean, scales deviations
by 1.28, clamps to [0,1] and rounds to linear L8. Each successive mip level
averages each 2×2×2 block so the texture stays aligned to the periodic voxel grid
down to the 1³ mip. The shader repeats on all three axes and uses trilinear
interpolation in the volume with derivative-selected mip levels and mip
blending. Legacy retains its original volume and explicitly samples LOD 0.
The mip chain limits aliasing during minification. Screen-space footprint,
contrast and the periodic tile remain visible factors when tuning a scene.

| Base level property | Value |
| --- | ---: |
| Legacy mean | 0.513434436 |
| Improved mean | 0.513437279 |
| Improved minimum | 0.015686275 |
| Improved maximum | 0.984313725 |
| Improved variance | 0.019947160 |

To regenerate the precomputed atlas, use the project's pinned Godot editor
build. The generator always reads the committed Legacy asset and only
writes the improved atlas. Use `-- --out=/tmp/atmospheric-density.res`
to generate a separate comparison file.

```sh
godot --headless --path . --script res://tests/integration/generate_fake_smoke_texture.gd
```

In Godot 4.8, requesting an edited-resource preview of the 64 × 4682 image reproduced a zero-width resize at `core/io/image.cpp:1289`. The 32 × 1024 Legacy control succeeded. The new 512 × 586 storage adds only trailing padding. The SHA-256 of the original 299,648 decoded bytes, including the original padding, is
`15e9ed4c148246ddfbe89d627af3623156514632d2fb96ab11e6a67853cead83`.
Godot's wrapper can differ when saving to another path. The atlas stacks
z-major L8 slices from 64³ through 1³ with end padding to rectangular
dimensions. The owner unpacks it once per application and supplies the
complete mip chain to `ImageTexture3D.create`. Forward+ stores the field
as linear R8 UNORM. The payload is 299,593 texel bytes for the improved
field and 32,768 for Legacy, or 332,361 when both are acquired, excluding
driver alignment and resource overhead. All fixtures share the active
texture via one global sampler. [Godot ImageTexture3D](https://docs.godotengine.org/en/stable/classes/class_imagetexture3d.html)

## Motion and lifecycle

Both improved modes use Godot shader `TIME` and derive their bounded
repeat phases in the vertex stage. Each component of the translation is
rounded to a whole number of tiles over the configured `TIME` period
(3,600 seconds by default). At the wrap boundary each axis lands on the
same repeat coordinate. At default rollover, the maximum primary speed
quantization at the largest 40 m tile is about 0.0056 m/s per component.
Very small speeds can round to zero. Enhanced samples a second frequency
at 2× the primary with a fixed offset and a faster motion vector with
a crosswind term. It blends primary and detail at 65% and 35%.

Enhanced warps the detail layer along two periodic sine/cosine cycles
(approximately 19 and 31 seconds). The primary density controls the local
deformation, so the second sample sees changing structure even with zero
wind. With turbulence zero the warp path is bypassed. With wind, rise and
turbulence all zero, Enhanced is static in world space. The shader clock
follows Godot time scale and keeps running during a SceneTree pause.
Changing the velocity or structure scale can rephase the pattern at the
edit. Legacy retains its original linear translation and associated
`TIME` rollover. [Godot spatial shader built-ins](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/spatial_shader.html)

Only a sampled field acquires a texture. Switching modes retains both
acquired textures and uses the same scene, material and native binding
resources. A failed improved acquisition selects Legacy and logs one
warning per owner lifetime. Application cleanup clears the global binding
and releases both textures. No atmospheric player, scene traversal,
additional frame request or uniform update runs per frame on the CPU.
Static and disabled settings add no render invalidation requests. Geometry
and rendering work follow the existing viewport lifecycle, including
when there are no active shafts. `--peraviz-perf-trace` reports the
effective mode, texture state, animation and configured sampling budget
after relevant settings changes.

New projects and Reset use Enhanced with Single Sample and smoke enabled. An older
PVZ missing the field mode or containing an unknown mode restores Legacy.
Explicit values such as zero turbulence, wind or variation survive
restoration. A new MVR begins with the atmosphere defaults. PVZ stores
these values in visual settings.

## Reproduction and owner validation

The existing footprint graphics probe uses real production shaft and
footprint shaders, a fixed exposure and camera, and fixed white and
colored dimmer states. It compares all three modes, frozen and evolving
haze, selected gobos, beam motion, camera orbit and opaque receivers.
It verifies identical pixels for disabled smoke and unit-density zero
Variation. The Legacy comparison uses the exact previous production
shader. The rollover probe substitutes a test clock in private shader
copies. A native blackout/reactivation check guards immediate visibility
and the receiver-only comparison guards surface projection.

```sh
godot --path . --rendering-method forward_plus --script res://tests/gdscript/test_custom_surface_footprints.gd -- --startup-isolation-probe --shared-smoke-probe --footprint-resolution=640x426 --footprint-output=./atmosphere-captures
```

Use `--legacy-reference-shader=/absolute/path/to/legacy.gdshader`
with a file obtained from the production shader at commit `7b4162d` to
include that exact pixel reference. Add `--atmospheric-benchmark
--footprint-count=20` to record the four modes under identical conditions.
Repeat for 100, 250 and 500. The probe produces JSON containing CPU and
GPU render timers, frame rate, frame time variability, fixed scene draws
and texture acquisition timings. The 20-emitter run also measures the
same scene in blackout.

For Windows hardware validation, run the same probe with Forward+ on the
RTX 3070 and the laptop with an equivalent 640×426 comparison, then repeat
at the normal working resolution. In the viewer, open a show with crossing
wash and gobo shafts, set a fixed appearance, enable Atmospheric Smoke and
compare each field with a 5 m tile, 0.55 Variation and density 1. Freeze it
by zeroing wind, rise and turbulence. Orbit the scene, then test wind at
0.12 and 1.0 m/s and turbulence at 0, 0.5 and 1 with the same camera.
Run a moving Pan/Tilt cue, a gobo rotation, a dimmer fade and a strobe.
Compare coherent structure around the overlap, distant edge stability,
gobo definition and the timing of each blackout. Save and reopen the PVZ to
check that the field mode and all explicit zero values return.

PR2 can reuse the same shared field and phase contract. Profile optical
sample placement separately so that changes in spatial integration can
be evaluated against the current one-position result and its timings.

## Validation results

![Legacy, Performance and Enhanced in the same scene](images/rendering/atmospheric-density-comparison.png)

The six-shaft test ran under Linux Vulkan Forward+ with Godot 4.7.1 and
Mesa llvmpipe. Legacy matched the previous shader's frozen pixels exactly.
The disabled and uniform zero-Variation captures also matched the original
beam image, and the Enhanced phase at the period boundary matched its
first frame. The actual shaded field evolved with turbulence and zero wind.
Returning the translated scene to its original placement restored the
static atmosphere exactly. Shaft and footprint counts stayed fixed.
Spot, Wash with depth feathering, and selected gobo shaders were exercised.
In the fixed static comparison the image-wide linear luminance means were
0.01913, 0.01979 and 0.01988 for Legacy, Performance and Enhanced
respectively. These are scene measurements with a specific field placement.

The table reports mean viewport render-thread CPU time, the Vulkan render
timer, observed frame rate and frame wall-time deviation. Each phase was
warmed for 12 frames and measured for 18 frames at 640×426. Tests used
software rendering on llvmpipe, so the Vulkan timer represents CPU-backed
rasterization. The physical-GPU targets still require hardware measurement.

| Active emitters | Mode | Viewport CPU (ms) | Vulkan timer (ms) | FPS | Frame deviation (ms) |
| ---: | --- | ---: | ---: | ---: | ---: |
| 20 | Disabled | 0.235 | 12.28 | 51.8 | 1.95 |
| 20 | Legacy | 0.221 | 13.69 | 47.7 | 2.71 |
| 20 | Performance | 0.216 | 13.30 | 48.0 | 2.51 |
| 20 | Enhanced | 0.212 | 13.60 | 48.2 | 2.65 |
| 100 | Disabled | 0.392 | 34.85 | 23.0 | 4.63 |
| 100 | Legacy | 0.421 | 39.02 | 21.4 | 5.92 |
| 100 | Performance | 0.428 | 36.18 | 22.8 | 5.48 |
| 100 | Enhanced | 0.405 | 41.32 | 20.4 | 4.89 |
| 250 | Disabled | 0.705 | 70.31 | 12.9 | 10.39 |
| 250 | Legacy | 0.767 | 85.90 | 10.5 | 12.68 |
| 250 | Performance | 0.705 | 82.67 | 10.9 | 10.85 |
| 250 | Enhanced | 0.688 | 84.89 | 10.5 | 13.39 |
| 500 | Disabled | 1.421 | 112.71 | 7.8 | 23.05 |
| 500 | Legacy | 1.395 | 117.27 | 7.7 | 13.72 |
| 500 | Performance | 1.418 | 110.63 | 8.2 | 12.22 |
| 500 | Enhanced | 1.296 | 127.47 | 7.2 | 9.89 |

The heaviest case measured Enhanced at +10.20 ms (+8.7%) and Performance
at −6.64 ms (−5.7%) relative to Legacy. Performance's lower software
timings fall within a noisy rendering workload. The largest observed
Enhanced cost occurred at 500 emitters, with the same 1,005 visible draws
in all modes. Blackout retained five receiver draws and measured 0.14–0.20
ms of viewport CPU render time and 3.84–4.91 ms on the Vulkan timer. It
issued no shaft fragments, so those timings represent the viewport's
baseline overhead and run-to-run variation.

The first Legacy acquisition took 4.22–5.39 ms on the caller, including
slice preparation and texture submission. The first improved acquisition
took 5.53–10.26 ms, including resource loading. Switching subsequently
between acquired modes took 0.05–0.08 ms. The timer measures the caller and
includes the submission, while driver-side completion can occur later.

The automated runs passed 76 GDScript tests and 18 CTests. The Godot
editor import, deterministic generator rerun, architecture and size
checks, and whitespace checks passed.

[Atmospheric Extinction](ATMOSPHERIC_EXTINCTION.md) adds an independent homogeneous camera-path transmission term. Atmospheric Smoke keeps its shared heterogeneous density field and sampling budget. Extinction alone does not acquire a density texture.

[Local Atmosphere Volumes](LOCAL_ATMOSPHERE_VOLUMES.md) share the active texture between shafts, analytic transmission and optional native fog. Each region uses local coordinates and independent motion controls.

### Startup regression

Run `tests/integration/check_atmosphere_startup.sh /absolute/path/to/godot` with a built Linux extension and a graphical Vulkan display. The harness imports a clean project copy, starts the editor and checks two application launches using isolated caches. Source builds now acquire the Viewer on the main thread once the splash draws, matching the packaged build. This avoids failed worker-thread preloads of nested SVG and shader resources. Resource acquisition may pause splash updates during this step.
