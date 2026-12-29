# Local Atmosphere Volumes

In **Atmosphere**, choose **Ground Fog** and click **Add**. This enables local atmosphere, including any previously enabled regions, and selects **Lightweight ground layer** on the new region. The default uses Forward+ and Vector Prism with no volumetric grid. Check **Base Z** against the stage deck. **Show editing bounds** only draws an outline.

Older regions without the optional `ground_layer` flag keep their previous appearance. To try the layer on one of them, enable **Local atmosphere (experimental)** and **Lightweight ground layer**. Turn the layer off for shafts only. **Native volumetric fog (higher cost)** overrides lightweight layers across the project. Adding Ground Fog leaves that switch unchanged. Stage Haze and Dense Smoke retain both project switches on Add. Dense Smoke also offers **Add + enable native fog**.

**Background shafts** controls the visibility the Vector Prism shaft already had in PR3. Set it to zero for a clear auditorium and confine the shafts to the stage regions. The global **Atmospheric Extinction** controls the separate homogeneous transmission and ambient airlight. Stage-only haze normally uses zero background shafts and disabled global extinction. Enable **Native volumetric fog (higher cost)** to attenuate scenery, lenses and projections through the bounded media.

### Sculpting a lightweight bank

Keep **Base Z** on the floor. The outline marks the authored core. Rounded corners and a moving density field break up the sides and top. Use **Variation** to increase this breakup and **Scale** to set the size of the billows. Increasing **Feather** softens the sides and lets individual wisps recede farther inward. **Rise** animates the field while the base stays anchored.

- **Side margin (m)** allows lightweight fog to drift up to 3 m beyond each side by default, including on previously saved lightweight banks. The margin adds to the horizontal feather distance. Set it to zero for strict bounds or increase it up to 12 m. The floor, height, edit handles and saved dimensions stay fixed. Overlapping margins add optical depth.
- **Bank density** multiplies the local extinction coefficient, starting at 3. Increase it to obscure more of the floor. High values can hide lights behind the bank.
- **Light pickup** multiplies the bank contribution to Vector Prism shaft density before its square-root response. Start at 10 and reduce it for bright cues. Zero keeps ambient fill and attenuation while removing the local shaft contribution. This is an artistic approximation of scattering within the beam. It cannot spread light outside the optical cone.
- Ambient fill follows the scene ambient color and energy and the atmospheric ambient control. Dense billows receive more fill. With no ambient or active beams the bank stays dark.

The margin and both multipliers are saved per region. Existing lightweight layers without these controls use the new defaults. Native fog and shaft-only regions ignore these controls.

## Preset starting values

| Preset | Shaft | Extinction (m⁻¹) | Variation | Tile (m) | Turbulence | Wind / rise (m/s) | Feather / upper (m) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Stage Haze | 1 | .012 | .12 | 20 | .10 | .12 / .02 | 1.2 / — |
| Dense Smoke | 2 | .05 | 1 | 8 | .80 | .45 / .18 | .7 / — |
| Ground Fog | 2.6 | .075 | .80 | 10 | .35 | .28 / 0 | 1.5 / .4 |

All three start with a 35° wind from local +X toward +Y. Large slow structures and a wide transition keep Stage Haze even. Dense Smoke uses smaller, faster, deforming structures. Ground Fog trades vertical motion for horizontal flow and a falloff exponent of 1.15. The presets only initialize the controls. Vertical falloff and top fade apply to Ground Fog.

![Stage Haze, Dense Smoke and Ground Fog, each with horizontal, oblique and vertical beams](images/atmosphere-presets.png)

Each row uses the same camera and light in a separate Forward+ render with background shafts at zero, global smoke off and local motion held at phase zero. The rows follow the table order.

## Editing and persistence

A Box is an oriented rectangular region with a center, rotation, width, depth and height in metres. A Ground Fog region uses the same box, with a base elevation and a fading vertical density profile. Orientation is stored as degrees around MVR X, Y and Z, applied X then Y then Z. MVR scene coordinates map to the Godot world as `(X, Z, −Y)`. Dimensions follow the local axes. Ground Fog's base is its local bottom center, with the height extending along its rotated local Z axis. Creation fits the loaded scene bounds within editor limits. The fallback is a 20 × 7 × 5 m box and a 1.5 m high Ground Fog region. The initial base uses the elevation nearest zero within the imported bounds. A flat elevated deck uses its own elevation. Scene bounds cannot identify the intended floor on a multilevel stage. Set **Base Z** to the deck height and check the outline in side view.

Select a region by its row or by picking its editing bounds when visible. **Frame** moves the camera to the selected region. **Show bounds** displays an editing-only outline in the tab, and switching tabs or hiding the workspace also hides it. Position, rotation and size are editable numerically. Valid entries update the scene immediately. Use Undo and Redo for committed edits. Consecutive changes to one field within 0.8 seconds share a history entry until focus moves, history changes or the project is saved. Duplicates get a new UUID and start disabled. The box helper has no collision, shadow or opaque-depth output.

With **Show editing bounds** on, the selected outline is gold. Use Move for local axes, planes or view-plane dragging, Resize for six face handles and Rotate for local rings. Ground Fog rotates around its base. The upper handle leaves that base fixed and the lower handle keeps the top fixed. The scene, fields and bounds preview the drag. Release publishes one command. Escape, right click or focus loss cancels it. Decimal text accepts a dot or comma. Incomplete or invalid numbers leave the last accepted value intact. Leaving the field restores that value. Step buttons apply immediately.

Version 2 adds `variation`, `scale_m`, `turbulence`, `wind_deg`, `wind_speed`, `rise_speed` and `upper_m`. Version 1 defaults to zero additional texture variation and top fade. The corrected bottom boundary also applies to older Ground Fog.

The PVZ `visual_settings.json` stores a versioned `local_atmosphere` record with `enabled`, `surface_extinction`, `background_shaft` and `regions`. Up to 64 definitions can be saved. Validation admits unique UUIDs, bounded finite transforms, positive dimensions, and non-negative coefficients. Malformed rows are skipped and earlier PVZ projects open with local rendering disabled. A new MVR or Reset restores the default. Appearance profiles and global user preferences keep their existing ownership. The MVR included in the PVZ and standalone MVR export retain the source bytes for presentation-only changes.

Volume edits participate in the project dirty state and the common scene Undo/Redo history. Native history stores bounded before/after presentation snapshots and the viewport applies them through the existing visual settings path. Save and Save As persist the current snapshot, including explicit zeros and disabled regions.

## Rendering and evaluated alternatives

The lightweight path draws the back faces of a box before additive effects. It clips the camera segment to the box, fog range and opaque scene depth, including when the camera is inside the box. It shares density samples with the transmission model. The layer uses a separate mapping of the shared moving texture and combines ambient fill with the colored shaft contribution. A blackout yields zero airlight. No extra fullscreen pass, ray marching or native volumetric light processing is required. Cost depends on projected area, overlap and the active shaft and footprint shaders.

This approximation cannot resolve individual glass and lens depths or scatter native light inside the layer. The native mode below handles those cases. The two paths are mutually exclusive per region.

The implementation uses bounded analytic segments for Vector Prism and Custom Footprints, paired with Forward+ native **FogVolume** boxes for optional scene extinction. Native fog applies at each ordinary material fragment's own depth. It covers both ordinary glass and individual or batched emissive lenses through the same engine path. Peraviz supplies a shared density profile to the froxel writer and uses neutral 0.65 scattering albedo for native lights with volumetric energy. Sky contribution, global grid density and temporal reprojection are disabled during local scene extinction. Directional Scattering and Anisotropy in Atmospheric Smoke control shafts only. Native ambient injection uses the Ambient atmosphere setting and follows the environment color and live energy. This keeps true blackout dark and avoids stale reprojection.

An ellipsoid would add a quadratic boundary and require separate feather evaluation and calibration. This release shares one shape implementation for both profiles.

An analytic-only implementation with full transparent surface support would require instrumenting arbitrary imported materials or adding a scene compositor. An opaque, pre-transparent depth compositor would provide exact world-space attenuation but would still leave arbitrary transparent materials and lenses in need of an own-depth solution. Applying opaque depth after transparent rendering would attenuate foreground content at the wrong distance. Native FogVolumes alone already handle opaque and transparent material depth, and the explicit paths give the additive shaft and footprint appropriate optical positions. The pinned engine's [fog volume writer](https://github.com/godotengine/godot/blob/4.8-stable/servers/rendering/renderer_rd/shaders/environment/volumetric_fog.glsl), [froxel integration](https://github.com/godotengine/godot/blob/4.8-stable/servers/rendering/renderer_rd/shaders/environment/volumetric_fog_process.glsl) and [transparent material composition](https://github.com/godotengine/godot/blob/4.8-stable/servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl) define the native path.

| Contribution | Owner with native fog enabled |
| --- | --- |
| Opaque scenery, clay, Studio surfaces, native projected and reflected surface light | Native Forward+ fog at the composed receiver |
| Lenses and ordinary alpha-blended or alpha-scissored materials | Native Forward+ fog at the material fragment |
| Vector Prism Spot, Wash, and gobo shafts | Analytic medium coverage and observer transmission at the optical sample |
| Custom Footprints | Analytic transmission at the receiver reconstructed by its existing Reverse-Z depth read |
| Sky, authored background, selection outlines, editing bounds and UI | Existing presentation paths |

Unsupported renderers keep their saved volumes and their previous fog behavior. If more than four positive enabled regions are stored with local rendering enabled, the application reports the active limit for the full set and uses the prior rendering path. With no effective regions, the original PR3 programs and Environment settings are used. With shaft-only regions, the analytic path is active for shafts and the native volumetric grid stays off.

## Density and transmission

World-space coordinates are transformed into each volume's local frame by the inverse rigid transform. A point outside the render bounds has zero density. Only lightweight ground banks expand those bounds by the side margin. The interior weight falls smoothly over the selected feather distance in metres. Native and shaft-only Ground Fog feather the horizontal edges, retain full density at the base, fade over the independent upper distance, and multiply the weight by `(1 − height_fraction)^falloff`. A zero feather is useful for calibration.

The stage axes (X, Y, Z) map to Godot (X, Z, −Y). The 3D noise atlas contains XY slices ordered by Z. Ground banks sample an oblique plane in the texture, so moving one tile along either stage axis reaches a different noise slice. The same mapping transforms wind and rise before time-loop quantization. Long grazing segments starting inside the volume gradually select coarser mip levels where available. This reduces streaks without adding texture reads. The finite three-sample approximation can still stretch detail at shallow angles.

Shaft medium is the background multiplier plus the sum of non-negative region shaft multipliers. Open shafts test the existing finite optical interval against each region with a slab clip. Hard boxes use the exact clipped length. For smooth profiles the same three Gauss–Legendre sites as optical depth provide the mean and first moment. A perpendicular ray through a 5 cm quadratic layer has mean 1/3 and centroid 1/4 of its height. A single midpoint would give 1/4 and 1/2 respectively. It can contribute even when the representative position and fixture are outside the volume. In local-only mode the weighted center of the intersected chord estimates the visible sample. Complex gobos keep the conservative point sample so coverage and artwork remain tied to the existing optical contract. Global smoke modulates the background term. Lightweight banks sample a vertically compressed, offset field at up to three quadrature points per segment. Density also controls local roof height and side erosion. The effective falloff exponent is 0.68 times the authored value within this lower roof. Other variable regions add one base-level read of the shared active 3D field at its own centroid. Local velocity and periodic lateral deformation operate in the region frame. Zero local variation skips the read. The global Single/Balanced/High budget is separate. Native fog samples the field per occupied froxel. Outside the lightweight bank mode, analytic observer transmission uses one field sample at the weighted centroid of each clipped segment. These agree for uniform density. Fine detail along long paths can differ. The shape and field multiply the coefficient once. Zero variation bypasses motion, turbulence and scale on both paths. A clear shaft region returns before sampling texture density. Thin regions and widely separated contributions on the same pixel still share an optical envelope and a representative transmission sample.

For additive transmission, parallel-axis tests safely clip a finite world-space camera-to-receiver segment against the rotated box. A hard box with coefficient `k` contributes `k × length_inside`. Feathered boxes and Ground Fog integrate the local weight at three fixed Gauss–Legendre sites. The contributions add as optical depths in linear light. The final transmission is `exp(−sum(depths))`, multiplied once with PR3's homogeneous transmission. The clear part of the ray adds no local optical depth. Perspective rays originate at the camera and orthographic rays are parallel from each pixel. This preserves PR3's separate radial metric for the homogeneous term.

Native scene materials integrate the same density with Godot's view-Z froxel grid. As a result, native extinction is approximate near thin boundaries and for oblique rays, whereas additive local paths use physical world-space metres. The shared range is the existing volumetric fog length setting, evaluated in view Z on both paths. Long ranges reduce native near-scene resolution. Use a range just beyond the farthest visible region. The existing grid and detail spread of 2 are retained. Extremely thin layers may fall between samples. Godot 4.8 clamps UVW to the box, so the shader rejects outside cells with SDF before reconstructing local metres. The engine rejects densities at or below 0.001 and quantizes emission after multiplying by density. Low ambient contributions could disappear on the old emission path. Local volumes now use scattering with no emission. Transparent shaders that disable or replace native fog remain responsible for their own composition. This includes some custom imported materials. Godot integrates ordinary transparent fragments at their own depth. No atmospheric airlight is added inside the additive shaders, even for overlapping shafts. Emitter-to-receiver extinction remains outside this implementation.

Four packed slots reserve 448 bytes of region parameters, plus shared count and fog-range globals. The active renderer uses one mesh or native fog box per region with active surface extinction and the existing shared noise texture. Static regions upload only after project changes and need no per-frame callbacks. Ordinary parameter edits keep the shader variants and fixture resources. Crossing the enable boundary changes the shared sharp/Wash shader programs and, for local extinction, the shared footprint program. Active native extinction uses the engine's froxel passes and no added screen-space compositor. Empty and disabled projects dispatch zero additional passes.

## GDTF device audit

GDTF 1.2 Annex A defines the indexed `Fog(n)`, `Haze(n)`, `Fan(n)` and `Blower(n)` attribute families. The file format defines channel functions, physical ranges, DMX profiles and mode-dependent geometry context. The Beam geometry describes light output, and this feature does not use it as a fog outlet. [Normative GDTF 1.2 Annex A](https://gdtf-development.com/help/developers/gdtf_1_2/annex/index.html) · [GDTF 1.2 File Format](https://gdtf-development.com/help/developers/gdtf_1_2/file-format-definition/index.html)

The native compiler keeps general channel/function data and diagnoses families without a supported presentation binding. Atmospheric families currently have no dedicated native output domain or region binding. A future implementation needs native attribute identification, admitted geometry/context, validated physical mappings and a bounded presentation output keyed by canonical instance. A PVZ association can route that resolved output to a region with centralized, time-based emission and dissipation. Fixture names and light dimmers are outside that contract. PR4 implements static project regions.

## Validation

Run the graphical reference with the pinned Godot editor on a Forward+ display.

```sh
godot --rendering-method forward_plus --script res://tests/gdscript/test_local_atmosphere.gd -- \
  --local-atmosphere-graphics --local-atmosphere-output=/tmp/peraviz-local
```

The test scene compares an unshaded panel 20 m away, foreground glass at 4 m, an isolated shaft, and a Ground Fog strip at an authored elevation. The verified 5 m hard-box case at 0.02 m⁻¹ analytically gives 90.48% transmission. The native material probe measured 90.90% after sRGB decoding. The graphical tests also exercise rotated paths, overlap, disabling and exact restoration, and the exported probe exercises Clay, Vector Prism Wash and Custom Footprints.

For a real scene, compare one found stage region, two disjoint regions, and a low Ground Fog layer at the stage's base. Use the same camera and exposure when comparing. Test foreground glass and lenses, rotate gobos and pan/tilt through the boundary, then repeat those cues in blackout and through a strobe. Check perspective and orthographic views. Repeat the runtime benchmark on the target RTX 3070 and a lower-power laptop before choosing live-show settings. Record GPU, driver, renderer, resolution, fog range and active volume count.

### Windows release check

With the matching 4.8 extension staged in `bin`, run this in PowerShell from the checkout.

```powershell
& .\Godot_v4.8-stable_win64_console.exe --rendering-method forward_plus --rendering-driver vulkan --script res://tests/gdscript/test_local_atmosphere.gd -- --local-atmosphere-graphics "--local-atmosphere-output=$PWD\fog-check"
```

Append `--ground-layer-timing` for two short sweeps in opposite orders with motion held, 12 warmup frames and 24 viewport GPU samples per mode per sweep. Compare the ambient, prism and stage PNG pairs at the same exposure. Check the console for shader errors. In a representative show, fix camera, daylight, cue, exposure, resolution, AA and fog length. Disable VSync and frame caps for measurement. Warm each mode for 30 seconds. Record the Performance Monitor viewport GPU time over 60 seconds each with local atmosphere off, shaft-only, lightweight layer and then native fog enabled on the same Ground Fog region. Repeat in reverse order. Report the median and p95 of available readings, driver, hardware and fixture count. Leave unsupported timers unavailable. Repeat the comparison with the native lighting backend and Custom Footprints. Confirm no doubled gobos or residual light at blackout and check the Windows editor debugger after a clean import.

### Lightweight Ground Fog comparison

The overhead and interior views below use an 18 × 14 m core, a 1.5 m height, global smoke and two colored spots. The new 3 m side margin allows up to 24 × 20 m of coverage. The rectangular floor remains visible under the fog.

| Camera | Previous version | Soft margin and oblique noise |
| --- | --- | --- |
| Overhead | ![Repeating pattern](images/ground-overhead-before.png) | ![Irregular spill](images/ground-overhead-after.png) |
| Inside | ![Previous interior](images/ground-inside-before.png) | ![Filtered interior](images/ground-inside-after.png) |

### Earlier irregular bank measurements

Both captures have normal smoke enabled and use the same camera, ambient energy, two colored Vector Prism spots and Custom Footprints. Motion is held at phase zero. The first uses the initial lightweight layer and the second uses the earlier Ground Fog defaults before side margins.

![Initial flat layer](images/ground-bank-before.png)

![Irregular banks with localized red and blue scattering](images/ground-bank-after.png)

The 800 × 450 close view shows how the bank changes near the columns. The three-sample approximation can stretch detail along the floor at grazing angles. Increase Scale for broader structures or reduce Variation to smooth the effect.

The separate 320 × 220 Godot 4.8 Vulkan sweep with normal smoke enabled measured 7.77 ms off, 8.78 ms shafts only, 16.17 ms with lightweight banks and 31.15 ms with native fog (median of 48 samples per mode). These are whole viewport timer readings on llvmpipe software rendering. They do not predict performance on a show GPU.

### Initial lightweight Ground Fog comparison (before irregular banks)

| Local atmosphere off | Ground Fog added |
| --- | --- |
| ![Two spots on a clear stage](images/ground-layer-off.png) | ![Moving density held at the base of the columns](images/ground-layer-on.png) |

Godot 4.8 Forward+ with two Vector Prism spots, Custom Footprints, native spot energy at zero and ambient energy 0.08. This 320 × 220 software Vulkan test on Mesa llvmpipe exercises the default layer at a fog range of 110 m. The numbers below are viewport timer readings for the whole test view, with 48 samples per mode. Hardware performance and scaling to a full show remain unmeasured.

| Mode | Median (ms) | p95 (ms) |
| --- | ---: | ---: |
| Off | 8.17 | 15.29 |
| Shafts only | 10.00 | 16.89 |
| Lightweight ground layer | 12.03 | 16.93 |
| Native volumetric fog | 30.94 | 38.47 |

## Historical performance measurements before version 2

The software Vulkan fixture harness uses Mesa llvmpipe, Forward+, PR2 Performance / Single Sample, fixed camera, mixed Spot/Wash/gobos, Custom Footprints and PR3 homogeneous extinction. The reference shaft shader is read from the exact PR3 merge. Active cases use two trials in reversing order with 18 measured frames per trial after warm-up. Blackout is sampled once. The 0-, 20- and 100-emitter 640×426 results below are isolated follow-up runs. Early trials and the 1080p run sometimes overlapped other validation on the software-rendering host. Compare close results cautiously.

| Resolution | Emitters | PR3 | Empty | Disabled | 1 + extinction | 2 + extinction | 4 + extinction | Ground Fog + extinction | 1 shafts only | 4 shafts only |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 640×426 | 0 | 5.41 | 6.25 | 6.52 | 19.20 | 21.69 | 21.76 | 18.72 | 5.44 | 5.32 |
| 640×426 | 20 | 17.15 | 15.33 | 14.43 | 36.40 | 35.45 | 40.60 | 36.24 | 17.66 | 19.77 |
| 640×426 | 100 | 46.97 | 41.97 | 39.90 | 87.48 | 87.64 | 102.75 | 87.42 | 61.51 | 68.23 |
| 640×426 | 250 | 92.05 | 92.36 | 95.71 | 155.49 | 195.34 | 208.95 | 165.18 | — | — |
| 640×426 | 500 | 139.50 | 138.26 | 139.21 | 258.58 | 315.84 | 343.76 | 257.41 | 193.54 | 217.09 |
| 1920×1080 | 100 | 313.03 | 262.09 | 304.98 | 478.89 | 533.69 | 633.46 | 514.19 | 332.96 | 409.02 |

Values are GPU timer milliseconds. At 20 emitters, shaft-only single-volume rendering added 0.51 ms (+3.0%) in the isolated run. At 500 emitters, the inactive cases were within 1% of PR3. One shaft-only volume added 54.04 ms (+38.7%). One volume with native extinction added 119.08 ms (+85.4%), and four added 204.26 ms (+146.4%). The 5% and 15% engineering targets were exceeded, so local rendering is labeled experimental and scene extinction has its own opt-in. The 500-emitter one-volume native run averaged 1.48 ms CPU render time with a 263.25 ms wall-frame median and 335.75 ms p95 averaged across trials. It retained the same 1,005 visible draws and added about 9.84 MiB of renderer texture memory. The shader CPU ownership switch and first subsequent draw are tracked separately, up to 86.12 ms and 17.22 seconds respectively on this software setup, including shader compilation and GPU/host contention. An active transform update took at most 0.39 ms in these runs and did not request another shader variant. The [raw CSV](measurements/local-atmosphere-llvmpipe.csv) includes per-trial frame, draw, memory and toggle timing data.

To reproduce, use the graphical test harness at the selected resolution and repeat for the emitter counts in the table.

```sh
git show 8913e39:scripts/shaders/volumetric_beam.gdshader > /tmp/peraviz-pr3.gdshader
godot --rendering-method forward_plus --script res://tests/gdscript/test_custom_surface_footprints.gd -- \
  --startup-isolation-probe --shared-smoke-probe --atmospheric-benchmark \
  --adaptive-sampling-benchmark --local-atmosphere-benchmark \
  --pr3-reference-shader=/tmp/peraviz-pr3.gdshader --footprint-count=100 \
  --footprint-resolution=640x426 --footprint-output=/tmp/peraviz-local-bench
```

[Rendered comparison with the same shaft and a moved box](images/local-atmosphere-comparison.png)
