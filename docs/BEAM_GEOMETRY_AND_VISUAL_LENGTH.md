# Beam geometry and visual length

Peraviz follows the GDTF optical geometry fields as physical inputs and keeps its own visible-beam length as a separate visualization choice.

## Official GDTF values

For GDTF 1.2 Beam geometry, `BeamRadius` is the radius at the beam origin in meters. It is not a diameter and is not stored in millimeters. `BeamAngle` and `FieldAngle` are full physical angles in degrees. Peraviz keeps these full angles canonical and converts to a half-angle only for tangent equations or APIs that explicitly require an angular radius.

The GDTF Beam geometry origin is the rendered beam origin, normally the lens/output aperture, and its source-local optical direction is `-Z`. The coordinate remap sends that vector to mapped emitter-local `-Y`. Peraviz then attaches a rotated light child whose renderer-local `-Z` follows the same physical direction. Aperture and beam calculations are invariant across those representations; code must not treat mapped emitter-local `-Y` and renderer-child-local `-Z` as the same coordinate space. See [Coordinate system and transform validation](COORDINATE_SYSTEM.md) for the authoritative mapping.

[Official GDTF 1.2 Beam attributes](https://gdtf-share.com/help/developers/gdtf_1_2/file-format-definition/index.html#geometry-type-beam)

## Static apertures and DMX Zoom

[Table 41 of the official GDTF 1.2 source](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md#user-content-table-41) gives independent defaults of 25° for both angles, 0.05 m for the radius and Wash for the type. The selected mode keeps one profile per physical Beam. Missing angles use `gdtf-default`. Valid authored angles use `explicit`. Peraviz flags malformed, non-finite or non-positive angles and labels the replacement 25° value `invalid-fallback`. The rendering limits, [radial fit](vector-light-profile.md), finite-source correction and measured lens fallback are Peraviz approximations. The outer support cone can extend beyond both photometric angles.

Run `tests/gdscript/test_static_photometry.gd` headlessly with the native extension built. The test generates an MVR, loads the application scene and sends ArtDMX on loopback. On main at `ab138ee`, the setup manifest and initial projection were correct. Every dense output already held 12.5° half / 25° full. On first publication, topology replay passed that full angle to the renderer. The radial model then scaled the field from the wrong beam width. Static outputs receive no Zoom row to correct this.

| Synthetic Beam | Setup beam / field (°) | First DMX before (°) | First DMX after (°) |
| --- | ---: | ---: | ---: |
| Wash CP60 | 12 / 20 | 25 / 40.803 | 12 / 20 |
| Wash CP61 | 14 / 23 | 25 / 40.341 | 14 / 23 |
| Wash CP62 | 25 / 39 | 25 / 39 | 25 / 39 |
| Spot D | 9 / 15 | 25 / 40.695 | 9 / 15 |
| Spot E | 32 / 45 | 25 / 35.515 | 32 / 45 |

The Wash radii stayed at 0.0887 m. The two Spots share a dimmer. Another fixture combines a fixed 14° / 23° beam with a 16-bit Zoom on a separate 18° / 30° beam. At DMX 0x8000 the latter resolves to 30.00046° / 48.77°.

Installation now seeds both dense angles from the physical output profile before snapshot preparation. Only addressed Zoom changes override them. Unchanged outputs can replay held values while a replaced mode starts from its own profile. The script compatibility path stores Zoom per light. Shared controls retain physical output bindings, and render representatives require matching beam and field angles, type, aperture and Zoom authority. Vector Gobo Prism, Custom Footprints and native projectors continue to derive geometry from the shared optical projection. No extra DMX rows or per-frame profile evaluation are required.

## Peraviz visual length

`beam_visual_length_m` is a Peraviz-specific renderer setting, not a GDTF property. It defaults to 75 m and is clamped to the supported 1-150 m range. `BeamRadius` controls only the near aperture. Zoom changes the full angle and far spread only; Dimmer changes intensity and visibility only.

Optional realtime `SpotLight3D.spot_range` may use the configured visual length for lighting reach, but it is not the hidden authority for custom visible beam mesh length.

## Circular beam equation

For circular projected beams:

```text
near_radius_m = selected render aperture radius
near_diameter_m = near_radius_m * 2
half_angle_rad = deg_to_rad(full_beam_angle_deg * 0.5)
far_radius_m = near_radius_m + tan(half_angle_rad) * beam_visual_length_m
```

A 25 degree full beam angle at 75 m with a 0.05 m near radius has a far radius of about 16.6771 m. At 100 m it has a far radius of about 22.2195 m. These are valid optical results and are not clipped to 10 m.

## Aperture source priority

The native optical manifest preserves the raw attribute token and distinguishes
explicit values, an invalid token and the standard 0.05 m default. A single
cached presentation decision per emitter retains official radius, measured
radius, confidence and the resulting aperture. It uses this priority:

1. Finite, positive explicit values and the standard default remain authoritative.
2. A named, centred, Beam-owned output slice can repair an invalid radius
   or a gross explicit mismatch in the 900–1100× unit-scale band.
3. Invalid source data without reliable model evidence uses 0.03 m. It has
   no measured radius unless the importer actually found and sampled a mesh.

A 2× model/source ratio is reportable independently of any fallback. For
example, an explicit 0.05 m radius and a 0.15 m model radius keep 0.05 m.
An explicit 50 m value with a reliable 0.05 m model slice retains the authored
token and uses 0.05 m only in presentation. Peraviz never rewrites the GDTF
or silently treats authored values as millimetres. Renderer support limits
clamp the resolved radius to 0.001–250 m and record the clamp.

Measurement uses the output-facing `-Y` slice in mapped Beam-local coordinates.
It uses the slice's XZ centre and radius, while retaining the offset for
diagnostics. Unnamed, displaced and off-axis slices carry lower confidence.
A parent or sibling model is outside the measurement authority.

Native aggregate radius is the maximum transverse distance from the
flux-weighted centre plus each member's radius. Axial displacement still
governs the existing depth admission check. A member whose resolved aperture
differs from the native candidate makes that group fall back to individual
shafts during binding. The aggregate record identifies its envelope separately
from the individual official values.

## Shaft origin and artwork

The new default is zero presentation offset. Previously stored
`lens_offset_m` and `near_offset` settings are retained. The renderer-child
plane starts at the Beam origin by default. Gobo scale affects artwork spread
with a selected image and leaves the finite source radius unchanged. Open
beams ignore artwork scale. Gobo surface projection is still a point-source
approximation, and the shaft's finite source radius is an additive geometric
term in the far support.

## Aperture inspection

Run the viewer with `--peraviz-aperture-overlay=<fixture UUID>` after the
Godot user-argument separator `--`. Select one fixture UUID. It shows
official blue, trusted measurement yellow, resolved green, aggregate purple,
and a short white axis. Coincident rims can overlap. The setup log reports
the aperture decision, mismatch, authored angles, offsets and feather width.
This independent selector retains the production aggregation policy.

## Shapes

`Spot` renders as a hard-edged conical projected beam. `Wash`, `PC`, and `Fresnel` render as soft-edged conical projected beams. `Rectangle` preserves rectangular aperture ratio and separate half-extents. `None` and `Glow` do not draw a projected visible beam, while lens/self-emission may still follow Dimmer.

## Safety limits

Renderer safety handling rejects non-finite values, clamps visual length to 1-150 m, and guards only mathematically invalid or extreme resource cases. The guard is not a visual tuning factor and valid 75 m or 100 m beams are not narrowed to hide their physical spread.

## Reproduction and before/after checks

Use the pinned Godot build with the repository's native extension. The import
fixture covers native aperture provenance, including explicit, omitted, zero,
negative, nonfinite and malformed sources. The renderer audit builds a small
deterministic scene through the production Vector Prism renderer.

```sh
python3 tests/integration/generate_beam_aperture_fixture.py aperture.mvr
godot --headless --path . --rendering-method forward_plus --script tests/gdscript/test_beam_aperture_import.gd
godot --path . --rendering-method forward_plus --script tests/manual/beam_aperture_audit.gd -- --out=aperture-after
godot --path . --rendering-method forward_plus --script tests/manual/beam_aperture_audit.gd -- --without-aperture-guard --out=aperture-guard-off
```

For the baseline, run the same audit script by absolute path in a checkout
of `7e03a94`. The audit includes Spot, Wash, Fresnel, PC, Rectangle, a
selected gobo, and the same seven-cell geometry with either individual shafts
or its computed aggregate envelope. The array captures demonstrate geometry
in the renderer. The native tests separately verify actual group admission
and transverse enclosure.

| Scenario | Before | After |
| --- | ---: | ---: |
| 0.10 m radius with artwork scale 0.8 | 0.08 m shaft start | 0.10 m shaft start |
| Default visual origin offset | 15 mm | 0 mm |
| Explicit 0.05 m against a reliable 0.15 m model | 0.05 m | 0.05 m with a 3× mismatch diagnostic |

[Forward+ comparison](images/rendering/beam-aperture-continuity.png)

All four intersection widths (0, 0.05, 0.10 and 0.50 m) were captured at
640×360. Turning off only the aperture guard at width 0.50 m changed 1,341
RGB pixels in the side view and 574 in the oblique view, near the emitter.
In the oblique obstacle view the 571 changed pixels remained in the same
source region. The sampled inside-shaft view was identical with the guard
on and off. These comparisons used Vulkan Forward+ on Linux via Mesa
lavapipe. Windows and physical GPU behavior remain unverified.

The finite shell and point-based optical profile remain approximations.
The protection heuristic has no object identities and can also reduce the
feather on geometry placed within the narrow source slab. Opaque depth
occlusion remains active, including at the source. Wholly axial views from
beyond a cap-free shaft can still have limited coverage.

### Performance and regression results

A stationary 640×360 oblique Wash at width 0.50 m used three draw calls on
both revisions. Each timing run reported the Godot render timer mean for 60
frames after 24 warmup frames. The median of three isolated llvmpipe runs
was 16.76 ms on the baseline and 16.91 ms after the correction. The 0.15 ms
difference is smaller than the baseline run-to-run spread.

The dense render-group regression retained the 1,000 physical outputs in
20 aggregate rows for the grouped case. The independently controlled case
retained 1,000 individual rows and 960 instanced lenses. The existing live
settings and renderer identity checks passed.

```sh
godot --path . --rendering-method forward_plus --script tests/manual/beam_aperture_audit.gd -- --timing-only
godot --headless --path . --editor --import
python3 .github/scripts/run_gdscript_tests.py --godot /path/to/godot --project . --output /tmp/peraviz-regressions
ctest --test-dir native/build -j 1 --output-on-failure
tests/check_runtime_architecture.sh
tests/check_no_large_files.sh
git diff --check
```

All 76 GDScript tests and 18 CTests passed. The focused aperture import and
projection tests also passed headlessly in Compatibility. The pinned editor
import, architecture check, size guardrails and whitespace check passed.

## Finite aperture regression

The synthetic source uses four circles of 4, 10, 16 and 20 Wash emitters
at radii 25, 58, 91 and 124 mm. Each projects from an 18 mm radius with
28° BeamAngle, 43.75° FieldAngle and 320 lm in the authored base state.
The 145 mm emission-only Aura lies 1 mm behind the emitting plane. The
import and production renderer trace checks the compiled Beam profiles,
resolved member apertures, native enclosure, Godot admission, projection
state and the actual shaft instance uniform.

In the 20-head shared-control case, native returned 20 candidates and
accepted 20. Godot admitted all 20 with an empty rejection map. It drew
20 aggregate shafts and zero member shafts for 1,000 physical projected
emitters. The resolved member radius was 18 mm. The aggregate aperture
was 142 mm at the native anchor, on the same plane and axis as its members.
The axis in the neutral Godot fixture was `(0,-1,0)`. The 142 mm shader
uniform held through live shared Zoom, renderer refresh and held DMX
replay. A PVZ round trip using the supplied settings resolved to Vector
Gobo Prism, the Forward+ 0.50 m intersection default, no realtime spots
and a 15 mm forward shift along the same axis. The near radius remained
142 mm after input resumed.

The single-head mode with the Aura had one native and one admitted Godot
aggregate. Native marked the Aura `emission_only`. The Extended-style
inner-zone-only and outer-ring-only cues left 14 and 20 physical projected
outputs active, respectively. The other physical outputs were dark. Both
cues still used the same 142 mm aggregate envelope. The group represents
the combined light and loses the active region's spatial distribution.
A production policy that requires spatially distinct output must select
the individual-shaft path. The correction leaves group admission unchanged.

The old angular term had a half-density diameter of 118 mm at the source,
or 41% of the geometric diameter, before column and rim attenuation. The
[finite-source model](vector-light-profile.md#finite-aperture-for-open-soft-shafts)
raises the unfeathered diameter there to 256 mm. This number is a model
parameter, independent of image luminance. The opaque depth test, source-plane
protection, view-column model and cap-free shell remain in force.

### Running the comparison

Use the pinned Godot editor with a graphics display and the Forward+ rendering method.

```sh
godot --path . --rendering-method forward_plus --script res://tests/manual/beam_aperture_audit.gd -- \
  --finite-aperture --full-matrix --out=/tmp/peraviz-finite
```

For the angular reference, copy the same audit script into a checkout of
`d43e5db` and repeat with a separate output directory. In that checkout,
`--constant-radial` bypasses only radial attenuation and terminal radial
feathering, retaining the column factor. `--without-column` isolates the
column factor with the original radial curve still in place. The normal
audit captures both zero and 0.50 m intersection feather widths. All
substitutions are confined to the audit process.

Each capture has a paired blackout and projected cross-section probes.
The Python tool (Pillow required) subtracts the background in linear
RGB and estimates the width at 50%, 20% and 10% of the local center
luminance, as a fraction of projected support diameter. Image widths also
depend on the camera ray, opaque geometry and view-column approximation.

```sh
python3 tests/manual/measure_beam_aperture.py /tmp/peraviz-finite \
  array-side-0.50 array-oblique-0.50 array-far-0.00 --compare /tmp/peraviz-angular
godot --path . --rendering-method forward_plus \
  --script res://tests/gdscript/test_color_wheel_render_groups.gd -- --ring-render-timing
```

The timing probe imports the production 20-head grid and alternates the
angular reference and finite profile on the same live scene, using the
renderer timing counters. Both paths use the same optics, depth policy,
held DMX, native bindings and draw calls.

### Measured visual results

![Side and oblique Forward+ captures before and after the finite-aperture correction](images/rendering/finite-aperture-comparison.png)

Godot 4.7.1, Linux Vulkan Forward+ on Mesa llvmpipe, 640 × 360. The
table expresses image contours as percentages of the projected support
diameter. The default 0.50 m intersection feather was active except in
the far rows. The side view's center luminance was equal before and after
to the precision of the capture.

| View and distance from emitting plane | Angular-only 50% / 20% / 10% | Finite aperture 50% / 20% / 10% |
| --- | ---: | ---: |
| Side, 15 mm | 42.3 / 57.2 / 65.9 | 71.6 / 87.3 / 94.6 |
| Side, 45 mm | 40.8 / 54.7 / 65.7 | 66.5 / 86.9 / 92.2 |
| Side, 85 mm | 40.2 / 56.7 / 65.7 | 62.7 / 84.0 / 90.0 |
| Side, 142 mm | 40.1 / 56.8 / 65.8 | 58.3 / 80.3 / 87.2 |
| Side, 284 mm | 40.2 / 57.0 / 66.2 | 51.5 / 72.9 / 81.6 |
| Oblique, 15 mm | 42.7 / 59.9 / 68.7 | 74.9 / 92.5 / 94.5 |
| Working distance, 15 mm | 45.6 / 65.3 / 76.5 | 79.4 / 92.4 / 94.3 |
| Far side, 2.8 m | 39.5 / 55.7 / 64.4 | 39.9 / 56.2 / 65.0 |
| Far side, 5 m | 39.5 / 55.8 / 64.3 | 39.9 / 55.8 / 64.6 |

At 15 mm in the angular reference, removing the column factor raised
the 50% contour to 44.3%. Replacing radial attenuation and its feather
with one raised it to 85.7%. Disabling intersection feathering alone
left the reference 50% contour at 42.3%. With the finite profile, toggling
intersection feathering affected the outer shoulder at some pixels while
the same 50% contour stayed at 71.6%. The finite curve accounts for the
width gain without globally raising intensity or removing opaque depth.

With the saved 15 mm offset, the side view's 50% contour at 15 mm from
the shifted plane grew from 41.1% to 67.2%. At 284 mm the corrected 50%
contour covered 62.7% of the support with 8° Zoom and 46.8% with 50° Zoom,
consistent with angular expansion dominating sooner at wider Zoom. The individual
shaft comparison retains 50 independent physical origins. The single-lens
Wash, Fresnel and PC share the corrected open profile. Spot, Rectangle and
both Spot and Wash with selected gobo produced pixel-identical comparison
frames. The foreground opaque test reduced the shaft contribution at its
probe from 0.431 to zero in linear screen luminance. Front and inside
views retained lit pixels and the existing cap-free axial silhouettes.
At grazing incidence, apparent overlap with the source and near-end
coverage still depend on the ray and opaque depth.

The reference check requires at least a 12-point increase at the three
close side/oblique sections and less than 5% center-luminance drift. It
keeps the 10% contour inside the sampled support and allows up to 3.5
points of screen contour drift in the far samples for rasterization and
view effects. These image criteria complement the separate exact 50%/10%
angular calibration tests.

### Production rendering cost

The 20-head grid retained 20 visible aggregate shafts and zero visible
member shafts for all four timing phases. Godot reported 1,041 visible
draw calls for the scene in each phase, including fixture geometry and
the interface. These lens resources used individual draws in this
benchmark. The separate renderer regression retained 960 instanced
lenses for its eligible independent-emitter case.

| Timing at 640 × 360 | Angular reference | Finite aperture |
| --- | ---: | ---: |
| Viewport CPU time | 1.92 ms | 1.99 ms |
| Vulkan render timer, Mesa llvmpipe | 193.40 ms | 220.01 ms |

Each value is the median of two 40-frame phase medians after a 20-frame
warm-up. The software render timer increased by approximately 14% in
this scene. Physical GPU cost and Windows rendering still require
measurement. The finite profile adds arithmetic inside the existing
shading path and keeps the existing pass and resource counts.

76 GDScript regressions, 18 native CTests, the Forward+ image comparison,
headless import, the architecture and size checks, and `git diff --check`
completed successfully.
