# Visual Appearance Profiles

The lightbulb in the viewer toolbar opens built-in appearances, two immediate
adjustments and a link to Advanced Visual Settings. Profiles are immutable.
Modifying the active profile shows a Modified indicator. Reset adjustments
restores the current profile's derived values. Selecting a different profile
clears outgoing edits. Selecting the active profile preserves them.

## Environment and ground

| ID | Diffuse ambient energy | Directional energy and elevation | Fallback floor | Contrast / saturation |
| --- | ---: | --- | --- | --- |
| `standard` | Live day/night value, 0.08 in default Day | Live day/night value, 0.70 at 52° in Day | Matte grey 0.40, roughness 1 | Scene baseline, 1.05 / 1.05 |
| `studio` | 0.32 | 0.85 at 35°, warm ivory | `#E5E4DF`, roughness 0.42, specular 0.45 | 1.02 / 1.02 |
| `technical_neutral` | 0.42 | 0.50 at 55°, neutral | `#A4A7AA`, roughness 0.85, specular 0.15 | 1.00 / 1.00 |
| `programming` | 0.02 | Disabled | Matte `#303030` | Scene baseline |

The existing day/night controller owns sky, ambient and directional light.
Standard uses its current presets, continuous interpolation and optional
automatic advance. Fixed appearances pause the live playhead. The Environment
tab still edits the underlying Standard cycle and also exposes the effective
ambient control. Raising ambient in BlackoutNight is an explicit inspection
override. It leaves the directional and fixture contributions intact.

Studio uses `#A9BDCE` and `#F8EBDD` for the sky, with `#E2E0DA` and
`#D8D7D3` below the horizon. Technical Neutral uses `#81868C` and
`#BFC2C5` for the sky, with `#A2A5A8` and `#96999C` below the horizon.
Godot's procedural sky provides a vertical gradient. Studio explicitly uses sky
radiance for specular reflection. It provides no reflection of scene geometry
or live beams. Technical Neutral suppresses the sky reflection. Programming
uses a `#050609` background with sky reflection disabled.

Only the generated ground changes material. The two retained shaders share the
same fitted plane and horizon parameters. Satin fades its PBR contribution
toward the horizon. Standard and Programming use the original matte shader.
All appearances retain opaque depth, footprint receiving and the existing
shadow settings. The ambient slider writes one environment scalar. It performs
no sky or material update. ACES, exposure, white point, bloom and graphics
quality remain independently configured.
[Godot Environment](https://docs.godotengine.org/en/stable/classes/class_environment.html)
[Godot ProceduralSkyMaterial](https://docs.godotengine.org/en/stable/classes/class_proceduralskymaterial.html)

## Haze

| Optical presentation | 0–100% mapping | Programming default |
| --- | --- | --- |
| Vector Prism shader shafts | 0–2 shaft density units | 0.22 |
| Shared fog in Forward+ diagnostic native modes | 0–0.08 shared fog density | 0.015 |
| Legacy, Shader Proxy or shared fog with independent global density | Quick control unavailable | Uses project settings |

Vector Prism overlays a single shader scalar for existing beams. The default
sentinel retains the per-shaft density. Zero removes the shaft contribution
while the lens and surface renderers keep their existing gains. Shared fog
edits the existing box material and visibility. Zero hides that volume.
Neither path loads resources or turns on another fog system. Decorative
Fake Smoke and any deliberately configured global fog retain their own
controls. On a shared-fog setup with independent global fog, use Advanced
Visual Settings to adjust that artwork.

The advanced control for the active haze medium mirrors the effective value.
When an appearance override owns it, editing that control updates the temporary
override. Otherwise it edits the underlying optical setting. Optical Quick
Presets adjust the underlying values and keep the current appearance and its
adjustments. The saved project base never receives the Programming overlay.
[Godot volumetric fog](https://docs.godotengine.org/en/stable/tutorials/3d/volumetric_fog.html)

## Projects and extension

The existing PVZ `visual_settings.json` stores a versioned appearance record
beside the underlying visual settings. Legacy Day ambient values migrate from
`ambient_multiplier` when no explicit Day setting exists. The legacy fog and
shaft settings remain independent and supported values are retained. Plain
MVR imports start with Standard. When leaving a PVZ for a plain MVR, its saved
environment and haze settings are released. Scene data and standalone MVR
export stay under the canonical document owner.

The UI enumerates stable IDs from the factory registry. A future mutable Custom
store can produce the same validated profile fields and keep an explicit
project snapshot of the effective slot. More temporary controls can use the
same project record and distinct fast paths for gains or environment fields.

## Reproduction

Use the repository's pinned Godot 4.7.1 and a compatible native extension. The
following PowerShell example captures an active fixture scene in Forward+:

```powershell
python tests/integration/generate_mvr_editing_fixture.py audit.mvr
foreach ($id in @('standard', 'studio', 'technical_neutral', 'programming')) {
  & .\Godot_v4.7.1-stable_win64.exe --path . --rendering-method forward_plus --script tests/manual/ambient_render_audit.gd -- --profile=$id --mvr=audit.mvr --dmx=160 --view=close --resolution=800x450 --warmup=20 --frames=18 --gpu-time --out=audit
}
```

Omit DMX or pass `--dmx=0` for fixture blackout. Add `--covered` for a roof,
`--moving` for orbit and zoom, or `--dmx-motion` with `--dmx` for a moving cue.
Use `--sweep=profiles`, `--sweep=ambient` or `--sweep=haze` to record the
main-thread cost of adjustment calls. The JSON reports renderer, frame times
and available GPU timer samples. The test packet is tailored to the synthetic
three-channel fixture. For other synthetic fixtures, `--dmx-pattern`
accepts comma-separated bytes repeated across one Art-Net universe.

## Executed validation

The reference was Peraviz `7934cee`. The images use Godot 4.7.1, Linux X11
and Forward+ through Mesa lavapipe. No hardware GPU was available. The
Standard test frame matched the reference in all **360,000 pixels** at
800×450. The comparison used the same four-fixture truss MVR, camera,
default optical settings and loopback Art-Net cue. The four captures below
use default profile values.

| Profile / revision | Mean frame interval | Godot render timer on lavapipe | Draw calls |
| --- | ---: | ---: | ---: |
| Standard, `7934cee` | 105.57 ms | 101.18 ms | 31 |
| Standard, Phase 1 | 89.14 ms | 83.72 ms | 31 |
| Studio | 111.12 ms | 98.80 ms | 32 |
| Technical Neutral | 89.30 ms | 83.15 ms | 31 |
| Programming | 78.06 ms | 63.53 ms | 15 |

Each row used 18 sampled frames after a 20-frame warmup. The intervals
vary with CPU scheduling and software render work. These single samples
do not establish a hardware GPU gain or isolate the cost of Studio's
specular shading.

A 480×270 run with 10 adjustments per case measured mean synchronous
call costs of **0.27 ms** for ambient, **0.25 ms** for haze and **1.93 ms**
for profile switching. Whole-frame intervals during those three tests
averaged 37.70 ms, 34.23 ms and 221.82 ms respectively. The profile-switch
frame cost includes the renderer work for changing sky radiance and
materials. The automated test verifies unchanged renderer identities,
native routing generation and resource counters for ambient and haze
overlays.

A separate Programming run used four multi-emitter fixtures with 204
physical output records. In a moving-camera and moving-DMX sample at
480×270, the mean frame interval was 47.77 ms. The transport accepted 11
ArtDmx packets and the scene consumed eight states by the snapshot.
Reproduce with `generate_render_group_fixture.py dense.mvr --instances=4
--transforms --apertures` and the audit arguments `--profile=programming
--dmx=160 --dmx-motion --moving --view=close --resolution=480x270
--warmup=8 --frames=10 --gpu-time --mvr=dense.mvr`.

The test commands included:

```bash
ctest --test-dir native/build -j 1 --output-on-failure
"$GODOT" --headless --path . --editor --import
"$GODOT" --headless --audio-driver Dummy --rendering-method forward_plus --path . --script tests/gdscript/test_visual_appearance_profiles.gd
python3 -u .github/scripts/run_gdscript_tests.py --godot "$GODOT" --project . --output /workspace/scratch/appearance/verified-suite
tests/check_runtime_architecture.sh
tests/check_no_large_files.sh
git diff --check
```

All 18 native CTests and 74 GDScript regressions passed. The focused
Forward+ test checks shared volume reuse and zero density, unsupported
media, snapshot restoration and canonical MVR byte equality. The graphical
comparison included an exposed truss with active fixtures and a covered
stage with fixture output at zero. Windows, hardware GPU measurements and
the full indoor, saturated cue and projection matrix remain unverified.
The synthetic gobo probe accepted and applied its Art-Net cue. It did
not produce a sufficiently readable floor projection for visual sign-off.

![Quick popup with Studio selected and ambient overridden](images/application-ui/appearance-popup.png)

![Standard with the fixed audit cue](images/application-ui/appearance-standard.png)

![Studio with the same cue](images/application-ui/appearance-studio.png)

![Technical Neutral with the same cue](images/application-ui/appearance-technical_neutral.png)

![Programming with the same cue](images/application-ui/appearance-programming.png)

![Covered stage with Technical Neutral and fixtures off](images/application-ui/appearance-covered.png)
