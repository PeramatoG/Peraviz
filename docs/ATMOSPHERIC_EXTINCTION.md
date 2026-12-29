# Atmospheric Extinction

Atmospheric Extinction adds homogeneous scene depth to **Forward+ / Vector Prism**. Open **Visual Settings → Atmospheric Smoke** to enable it. The coefficient is in inverse metres, ranges from 0 to 0.080 m⁻¹, and defaults to 0.012 m⁻¹ when enabled. The panel reports transmission at 20 m. The ambient atmosphere slider defaults to 0.08 and scales the environment's current ambient light.

The project defaults to disabled. A zero coefficient or an unsupported renderer leaves the legacy fog in effect. The Inspector and DMX pipeline use the same fixture state and resource identities throughout a change.

## Composition

In linear light, with observer-to-sample distance (d) in metres and the extinction coefficient (σ_t),

```text
T(d) = exp(-sigma_t * d)
opaque result = scene radiance * T + neutral ambient radiance * (1 - T)
additive result = source contribution * T
half-transmission distance = ln(2) / sigma_t
```

Peraviz uses Forward+ conventional fog. The original implementation audit used [Godot 4.7.1 Forward+ conventional fog](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/servers/rendering/renderer_rd/shaders/forward_clustered/scene_forward_clustered.glsl). Its exponential mode maps density directly to the Beer–Lambert coefficient. It uses the length of the view-space position and combines the fog and surface contributions before tone mapping. The renderer evaluates fog at each visible material fragment, including emission and ordinary alpha-blended materials. Native sky affect, directional scattering, aerial perspective and height attenuation are set to zero while the feature owns fog. Native volumetric fog is suspended for the same interval. Disabling extinction restores the original environment parameters and the latest saved legacy settings.

A shared opaque-depth pass was considered. It would add a full-resolution depth/color pass and need separate handling for lenses, transparent scenery, shafts and footprints. An opaque-only depth pass could implement a strictly parallel travel metric in orthographic views. Native fog already handles visible material distance, engine ordering and emission with no new pass. Native volumetric fog remains an experimental path with its existing settings and resolution/cost trade-offs.

| Contribution | Distance and owner | Ambient term |
| --- | --- | --- |
| Opaque scenery, truss, fixture bodies, floor and stage | Godot Forward+ material fragment | Native |
| Clay and Studio surfaces | Godot Forward+ material fragment, after the material response | Native |
| Realtime surface lighting and reflection | Godot Forward+ at the visible receiver | Native, once on the composed surface |
| Individual emissive lenses and instanced opaque lens batches | Godot Forward+ at the visible lens surface | Native |
| Alpha-scissored objects and ordinary alpha-blended glass | Godot Forward+ at the object's own visible fragment | Native, masked by the object's coverage |
| Vector Prism Spot, gobo and Wash shafts | Explicit transmission at a representative optical sample. The two shared shader programs bypass native fog while active | None |
| Additive Custom Footprints | Explicit transmission at the reconstructed receiver, using the existing depth read | None |
| Sky and authored background | Authored appearance; native sky affect is zero | None |
| Technical edges, selection overlays, interaction gizmos and 2D UI | Presentation overlays | None |

A perspective shaft uses the existing closest-axis sample, bounded to the finite shaft. An orthographic shaft finds the representative point on the parallel pixel ray. All participants use the same radial view-space metric as native fog. With an orthographic camera this is an approximation off-axis. For example, a point 20 m along the camera direction and 10 m off-axis evaluates at 22.36 m. Footprints use their existing Reverse-Z reconstruction and reject missing depth. Shaft samples remain independent of opaque wall depth, which still controls occlusion and Wash feathering.

Forward+ applies shaft transmission to the RGB source after its square-root response. Premultiplied intensity and chromatic coverage remain the same. Additive contributors supply no ambient airlight, including in overlapping shafts. The ambient term uses neutral color and the current ambient energy from the day/night or appearance controller. An ambient energy of zero yields zero airlight. No temporal history is involved.

The production effect covers observer-side transport. Native realtime illumination, reflections and projected lighting preserve their existing source-to-receiver response. GDTF photometrics, gobo transmission, PR1's heterogeneous local field and PR2's bounded sampling and scattering keep their prior meanings. Atmospheric Smoke and Extinction can be used independently. Extinction alone acquires no noise texture.

## Project and runtime behavior

PVZ visual settings store `atmospheric_extinction_enabled`, `atmospheric_extinction_coefficient` and `atmospheric_ambient_contribution`. Older projects migrate to disabled while keeping legacy fog settings and the PR1/PR2 settings. Explicit zeros survive. Reset and plain MVR imports restore the project defaults. Appearance selections, working overrides, and Custom snapshot contents keep their existing ownership. MVR and GDTF files are unaffected.

Only the Environment and shared shader state change. The two beam Shader resources retain their existing identities, instance uniforms and bound materials. Crossing the active boundary recompiles the existing sharp and Wash programs. Coefficient adjustments within the active range update the shared uniform and the Environment. The Custom Footprint has a uniform guard and keeps its existing projection, softness, artwork and depth rejection. Unsupported renderers report the requested settings and fallback reason in `PeravizLiveSettings` traces. Compatibility and experimental beam paths continue using their prior fog behavior.

An arbitrary imported shader can opt out with Godot's `fog_disabled` or define custom `FOG`. Additive imported materials outside the Peraviz production beam and footprint paths retain the engine's own blending. Forward+ SSR reflects screen content using the engine's normal reflection pipeline and approximates the reflected path. The current model handles a homogeneous path only. PR4 can replace the path-length or integrated optical-depth evaluation while keeping one atmosphere owner and preserving native fixture semantics.

## Reproducible validation

Use the repository-pinned Godot editor and Forward+ with an active graphical display.

```sh
godot --rendering-method forward_plus --script res://tests/gdscript/test_atmospheric_extinction.gd -- \
  --extinction-graphics --extinction-output=/tmp/peraviz-extinction
```

The measured ratios below compare center pixels after decoding sRGB to linear, with linear tone mapping, fixed exposure and black airlight. Captures use the same framing across each enabled/disabled pair.

| Metres | Expected at 0.02 m⁻¹ | Perspective | Orthographic, center ray |
| ---: | ---: | ---: | ---: |
| 5 | 90.48% | 91.40% | 91.40% |
| 10 | 81.87% | 81.68% | 81.68% |
| 20 | 67.03% | 66.87% | 66.87% |
| 35 | 49.66% | 50.14% | 50.14% |
| 50 | 36.79% | 37.14% | 37.14% |

The Spot and Wash samples measured 90.48% at approximately 5 m even as a black wall moved between 35 and 50 m. The 10 m footprint measured 80.55% with 8-bit readback. The probe also checks near glass against the far black wall, true ambient blackout, exact disabled shaft pixels and retained shaft identities. The exported AppImage probe exercises the shared density volumes, Clay, Wash and footprint pixels with the feature enabled and then restored.

For owner validation, repeat the probe and the benchmark below on the RTX 3070 and a lower-power laptop in Forward+. Disable VSync for timings, record GPU and driver, and keep camera, exposure, emitter count and sampling mode fixed. In a real PVZ, check the four factory profiles with white and saturated beams, rotating gobos, crossed beams and alpha-blended scenery. Orbit in perspective and orthographic views, then test pan/tilt, dimmer, strobe and blackout with the DMX source held constant between comparisons. Save, reopen and toggle the effect while retaining nonzero legacy fog settings.

## Performance

The PR2 review isolated the interval, explicit derivatives, orthographic setup and phase function behind their existing gates. [PR2 software measurements](ATMOSPHERIC_SAMPLING_AND_SCATTERING.md) put 500 emitters in Performance at 127.36 ms for exact PR1 and 145.31 ms for PR2 Single, with larger costs under adaptive sampling and anisotropy. The equivalent PR3 disabled measurement is 145.21 ms. The focused earlier shader experiments did not recover the Single Sample gap, so the prior Single Sample/isotropic implementation remains in service.

These timings use **Mesa llvmpipe software Vulkan** and the fixture regression scene with varied widths, intersecting shafts, projected artwork and receivers. Each active case averages two trials in reverse order, with 18 measured frames per trial after warm-up. The zero-emitter cases use one trial after a held blackout. The zero-emitter scene still draws five objects.

| Resolution | Emitters | Exact PR1 GPU ms | PR3 off GPU ms | PR3 on GPU ms | On vs. off |
| --- | ---: | ---: | ---: | ---: | ---: |
| 640×426 | 0 | 4.86 | 3.76 | 5.43 | +44.4% |
| 640×426 | 20 | 13.09 | 13.48 | 15.64 | +16.0% |
| 640×426 | 100 | 37.91 | 43.56 | 45.22 | +3.8% |
| 640×426 | 250 | 84.54 | 92.10 | 88.61 | −3.8% |
| 640×426 | 500 | 126.19 | 145.21 | 143.82 | −1.0% |
| 1920×1080 | 0 | 26.99 | 31.61 | 38.81 | +22.8% |
| 1920×1080 | 20 | 59.10 | 61.75 | 70.36 | +13.9% |
| 1920×1080 | 100 | 123.98 | 146.16 | 152.27 | +4.2% |

The 5% target was exceeded in the low-emitter and continuously rendered blackout cases. Negative differences at high counts are consistent with variation across the trials. The 100-emitter 1080p case with extinction averaged 0.41 ms CPU render time, 157.42 ms median frame time and 218.29 ms p95. Draw counts and reported texture/buffer bytes match between PR3 on and off in every workload. The architecture adds zero fullscreen passes, zero per-fixture CPU work and zero atmosphere resources per fixture. There are no scheduled refreshes for a static atmosphere. A boundary toggle took up to 12.53 ms on the CPU and the first subsequent draw took up to 319.35 ms to arrive, including the shader and regular render work. Frame statistics, memory and first-draw timings are in the [raw performance CSV](measurements/atmospheric-extinction-llvmpipe.csv). These software measurements leave physical GPU performance open.

To reproduce the timings from the repository root, extract the exact PR1 shader and run the actual rendered fixture harness. Repeat with the counts and resolutions in the table.

```sh
git show 5b6529d^1:scripts/shaders/volumetric_beam.gdshader > /tmp/peraviz-pr1.gdshader
godot --rendering-method forward_plus --script res://tests/gdscript/test_custom_surface_footprints.gd -- \
  --startup-isolation-probe --shared-smoke-probe --atmospheric-benchmark \
  --adaptive-sampling-benchmark --extinction-benchmark \
  --pr1-reference-shader=/tmp/peraviz-pr1.gdshader --footprint-count=100 \
  --footprint-resolution=640x426 --footprint-output=/tmp/peraviz-atmospheric-bench
```

[Enabled and disabled capture pairs](images/atmospheric-extinction-comparison.png)

[Local Atmosphere Volumes](LOCAL_ATMOSPHERE_VOLUMES.md) add optional bounded media through explicit optical depths for additive contributions and a Forward+ froxel grid for materials. Deactivation restores the PR3 homogeneous path.

## Local shape and shaft contrast

Version 2 local regions use the same clipped three-point shape integral for shaft coverage and analytical optical depth. Forward+ fog boxes use the same lateral and upper weights at froxel sites. The bottom of a Ground Fog layer retains its authored density. Local transmission samples moving density at the weighted segment centroid. Native fog samples the same field per froxel. Global shaft noise remains independent. Enabling factory smoke leaves both extinction paths opt-in. See [local volumes](LOCAL_ATMOSPHERE_VOLUMES.md).
