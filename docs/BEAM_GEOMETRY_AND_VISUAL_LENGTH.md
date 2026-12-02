# Beam geometry and visual length

Peraviz follows the GDTF optical geometry fields as physical inputs and keeps its own visible-beam length as a separate visualization choice.

## Official GDTF values

For GDTF 1.2 Beam geometry, `BeamRadius` is the radius at the beam origin in meters. It is not a diameter and is not stored in millimeters. `BeamAngle` and `FieldAngle` are full physical angles in degrees. Peraviz keeps these full angles canonical and converts to a half-angle only for tangent equations or APIs that explicitly require an angular radius.

The GDTF Beam geometry origin is the rendered beam origin, normally the lens/output aperture, and its source-local optical direction is `-Z`. The coordinate remap sends that vector to mapped emitter-local `-Y`. Peraviz then attaches a rotated light child whose renderer-local `-Z` follows the same physical direction. Aperture and beam calculations are invariant across those representations; code must not treat mapped emitter-local `-Y` and renderer-child-local `-Z` as the same coordinate space. See [Coordinate system and transform validation](COORDINATE_SYSTEM.md) for the authoritative mapping.

[Official GDTF 1.2 Beam attributes](https://gdtf-share.com/help/developers/gdtf_1_2/file-format-definition/index.html#geometry-type-beam)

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
