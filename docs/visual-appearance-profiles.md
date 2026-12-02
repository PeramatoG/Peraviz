# Visual Appearance Profiles

The viewer lightbulb opens the four read-only factory profiles, four user
slots and five live controls. Use **Save appearance as…** to save the working
look. Choosing an empty slot opens the naming dialog. The **More** menu
supports saving to a slot, recalling its global snapshot, renaming it and
clearing it. Replacing or clearing a populated slot asks for confirmation.
Names accept up to 48 characters.

Temporary changes show **Modified**. **Reset adjustments** restores the
selected baseline. Selecting another profile drops working adjustments.
Selecting the active profile again preserves them. Clearing the active slot
keeps the working appearance selected as **(Detached)**. A project snapshot
that differs from the current global slot shows **(Project)**. Use **Recall
saved global profile** for an explicit switch or save the working copy to any
slot.

## Environment and ground

| ID | Diffuse ambient energy | Directional energy and elevation | Fallback floor | Contrast / saturation |
| --- | ---: | --- | --- | --- |
| `standard` | Live day/night value, 0.08 in default Day | Live day/night value, 0.70 at 52° in Day | Matte grey 0.40, roughness 1 | Scene baseline, 1.05 / 1.05 |
| `studio` | 0.18 | 0.60 at 35°, warm ivory | `#CECFD0`, roughness 0.14, specular 0.68 | 1.08 / 1.10 |
| `technical_neutral` | 0.35 | 0.75 at 45°, neutral | Matte `#DDDDDD`, roughness 1 | 1.08 / 1.10 |
| `programming` | 0.02 | Disabled | Matte `#303030` | Scene baseline |

The existing day/night controller owns sky, ambient and directional light.
Standard uses its current presets, continuous interpolation and optional
automatic advance. Fixed appearances pause the live playhead. The Environment
tab still edits the underlying Standard cycle and also exposes the effective
ambient control. Raising ambient in BlackoutNight is an explicit inspection
override. It leaves the directional and fixture contributions intact.

Studio samples a static world-space gradient between `#74A5D1` and
`#F5D6B8`, with `#7899C3` above and a `#C7D2E2` horizon anchor. Its energy
is 0.65. The warm axis is the normalized world XZ direction (0.707, −0.707).
A cached sky provides visible background and reflection radiance. Its
direction-only shader has no camera position, clock or animated texture.
Beyond the fitted stage and its safety margin, the polished ground fades
over 20–150 m to a neutral slate tone with a subtle sky tint. This keeps
the floor distinguishable at the horizon.
The shader uses the view direction for orthographic views. In Forward+,
screen-space reflections add on-screen opaque geometry to the sky highlights.
They fade where the reflected geometry leaves the screen and do not capture
transparent fixture shafts. Other renderers use the sky highlights. Studio also
polishes eligible opaque imported materials with shared presentation copies
that retain their textures.

Technical Neutral uses a neutral paper background with energy 2.4 to leave
room for shaft highlights through ACES. Eligible opaque meshes share a matte
gray material shaded by the rasterized mesh faces. The light response lifts
directional shadows and compresses the brightest contribution from each
fixture while retaining its hue. Forward+ adds restrained contact occlusion
and a subtle outline from adjacent depth and normal samples. Relative depth and
normal angles select structural edges and foreground silhouettes. A same-plane
test limits false edges at grazing angles. The outline fades from 160 to 220 m
and the matte ground fades into white over 8–65 m beyond the protected stage.
Mobile and Compatibility retain the clay material without screen-space
occlusion or outlines. Transparent and custom materials and optical nodes
keep their own rendering. Profile changes restore the original surface
materials, and mode-switched fixture geometry receives the active finish.

Programming uses a `#050609` background with sky reflection disabled.
Standard and Programming use the original matte shader and horizon values.
Both leave the outline mesh hidden. All profiles retain opaque ground depth
and the existing shadow quality. The ambient slider
updates only diffuse environmental energy.
[Godot sky shaders](https://docs.godotengine.org/en/stable/tutorials/shaders/shader_reference/sky_shader.html)
[Godot depth and normal textures](https://docs.godotengine.org/en/stable/tutorials/shaders/screen-reading_shaders.html)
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

Studio and Technical Neutral inherit the project haze and share the same
Vector Prism shaft density gain and scene tone adjustments. Colored shafts
shed part of their neutral component. Forward+ and Mobile also reduce the
background contribution within colored shafts. Compatibility uses additive
compositing with the same color treatment. Neutral cues retain additive blending. Lens emission, gobo
patterns and DMX intensity retain their separate controls. Technical Neutral
compresses intense custom surface projections while retaining their color.
Legacy and diagnostic optical paths retain their existing response.

## Optical gain ownership

Lens, beam and footprint sliders use the Advanced Visual Settings units.
Lens is 0–10, beam 0–100, and surface gain 0–3. The controls work on
presentation levels after DMX and GDTF evaluation. Vector Prism owns
`footprint_multiplier` for Custom Footprints and compatible native
projections. Native shared-fog and shadow diagnostics use `spot_multiplier`.
Native fog uses the realtime lights and has no independent shaft slider.
Unsupported controls display a dash with a tooltip. The active renderer
and the stored backend-specific values are retained.

Advanced displays effective values. When an override owns the setting, an
Advanced edit updates the working override. Otherwise Advanced edits the
project base. Optical Quick Presets apply to the base, and their matching
uses the base. The selected appearance and its adjustments stay active.
Gain changes reuse native presentation replay and the existing renderer
resources. The scripted lens path reuses its last ungained emission value
for immediate changes, including recovery from zero.

## User presets and projects

The dedicated `[appearance_profiles]` section of `user://user_preferences.cfg`
stores one versioned JSON string per populated slot. Saving, renaming and
clearing publish the preferences through a staged file. Failed writes leave
the prior slot in place. UI and session preferences share the same file.
Temporary changes and opening a PVZ leave global slot values intact.

A version 2 appearance record in `visual_settings.json` keeps the stable
profile ID and the selected Custom snapshot. It also keeps working ambient,
haze and gain overrides. An embedded snapshot remains usable after the
global slot changes or on a machine with empty slots. Version 1 appearance
records migrate on read. Plain MVR starts on Standard and releases the
previous project's appearance-owned settings. The canonical MVR archive
remains independent.

Snapshots keep a name, factory origin, the allowlisted fixed environment
fields and the scene presentation settings. Fixed copies include their sky
or background, ground response, directional lighting, reflection flags,
surface style, occlusion and outline options, contrast and saturation. The
presentation beam pair, all four optical gain keys and both supported haze
densities are captured. Colors use four normalized numeric components and a
sky direction uses two. Validation checks finite values, bounds, known keys
and complete required groups before applying renderer settings.

A Standard-derived snapshot keeps the procedural day/night behavior. It
captures preset, cycle mode, playhead, auto-advance, cycle speed, ambient and
directional settings, horizon parameters and fallback background. An
explicit ambient adjustment overrides cycle-derived ambient while the
saved cycle continues. The project saves the running Custom playhead
separately, and Reset retains that playhead. The project Standard cycle is
retained underneath a Custom cycle.

Custom haze keeps separate physical shaft and shared-fog densities. Recall
applies a compatible saved density for the active backend. Unsupported
media keep the base settings. Factory entries retain the version 1 behavior
for a normalized temporary haze adjustment, including when switching to a
different supported medium.

Future appearance controls can extend the versioned allowlist in
`appearance_snapshot.gd` and apply through the existing composition and
environment owners. The schema contains primitive presentation values and
leaves quality settings, arbitrary resources and renderer identities out.
[Godot ConfigFile](https://docs.godotengine.org/en/stable/classes/class_configfile.html)
[Godot JSON](https://docs.godotengine.org/en/stable/classes/class_json.html)
[Godot saving files](https://docs.godotengine.org/en/stable/tutorials/io/saving_games.html)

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

## Phase 1 reference audit (before Studio and Technical refinement)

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

## Studio and Technical Neutral refinement audit

Generate the stage and run the pinned Godot 4.7.1 Windows build with the
native extension in place. The audit adds a stage platform, a roof, steel
posts and equipment cases to an MVR with two trusses and eight RGB/gobo
fixtures. All captures use the same camera, geometry and cue.

```powershell
python tests/integration/generate_appearance_stage.py appearance-stage.mvr
$godot = '.\Godot_v4.7.1-stable_win64.exe'
$cue = '190,255,12,65,125,155,40,170,170,40,110,255,130,200,65,0,220,10,250,100,128,100,75,170,160,120,28,255,134,170,32,0'
$common = @('--mvr=appearance-stage.mvr', '--stage', '--dmx=1', "--dmx-pattern=$cue", '--resolution=800x450', '--warmup=8', '--frames=12', '--gpu-time', '--out=audit')
foreach ($profile in @('standard', 'studio', 'technical_neutral', 'programming')) {
  & $godot --path . --rendering-method forward_plus --script tests/manual/ambient_render_audit.gd -- "--profile=$profile" @common
}
& $godot --path . --rendering-method forward_plus --script tests/manual/ambient_render_audit.gd -- --profile=technical_neutral @common --no-edges
& $godot --path . --rendering-method forward_plus --script tests/manual/ambient_render_audit.gd -- --profile=technical_neutral @common --orthographic --dmx=0
& $godot --path . --rendering-method forward_plus --script tests/manual/ambient_render_audit.gd -- --profile=studio @common --view=flat --heading=140
```

For the previous appearance, run the same audit script and MVR in a
worktree of `af93eaa` with that revision's native extension. The audit
arguments affect this process only. `--view=distant --heading=320` samples the
other side of Studio. `--no-edges` isolates the Technical overlay cost.

### Graphical results

Godot 4.7.1 ran in Forward+ on Linux via Mesa lavapipe. The eight-fixture
cue produced colored beams and square and round projections on the stage.
Studio has a cooler side, a warm side and a soft floor transition, with the
original optical gains. The Technical white background and matte transition
remove the first candidate's dark horizon band. The outline comparison
changed 4,951 of 360,000 pixels, confined to the stage and its structures
in this shot. Orthographic blackout and shallow and distant Studio views
were also rendered.

| Capture | Reference | Refined |
| --- | --- | --- |
| Studio | [Previous](images/application-ui/refinement-before-studio.png) | [Refined](images/application-ui/refinement-after-studio.png) |
| Technical Neutral | [Previous](images/application-ui/refinement-before-technical_neutral.png) | [No edges](images/application-ui/refinement-technical-no-edges.png) · [With edges](images/application-ui/refinement-after-technical_neutral.png) |
| Standard | [Before](images/application-ui/refinement-before-standard.png) | [After](images/application-ui/refinement-after-standard.png) |
| Programming | [Before](images/application-ui/refinement-before-programming.png) | [After](images/application-ui/refinement-after-programming.png) |

Standard and Programming each matched their reference in all 360,000
RGB pixels. Additional views show [shallow Studio](images/application-ui/refinement-studio-shallow.png),
[distant Studio](images/application-ui/refinement-studio-distant.png)
and [orthographic Technical blackout](images/application-ui/refinement-technical-ortho.png).

| Stationary 800×450 sample | Frame interval | Software render timer | Draw calls |
| --- | ---: | ---: | ---: |
| Previous Studio | 81.93 ms | 98.10 ms | 81 |
| Refined Studio | 98.16 ms | 88.69 ms | 81 |
| Previous Technical | 87.37 ms | 94.80 ms | 80 |
| Refined Technical without edges | 62.29 ms | 59.81 ms | 80 |
| Refined Technical with edges | 71.00 ms | 65.24 ms | 81 |

The edge effect added one draw call. Short software-rendered samples vary
with scheduling and do not establish hardware GPU cost. Windows and GPU
hardware validation remain open. The Technical effect cannot outline joints
absent from the source mesh. Global fog and Fake Smoke remain project
settings.

Ran `ctest --test-dir native/build -j 1 --output-on-failure` (18/18),
the repository's `run_gdscript_tests.py` runner (74/74), and
`godot --headless --path . --rendering-method forward_plus --script
tests/gdscript/test_visual_appearance_profiles.gd` with a separate
`gl_compatibility` run. Pinned editor import, runtime architecture,
large-file guardrails and `git diff --check` passed.

## Polished Studio and Technical Neutral clay audit

Use the same stage generator and Art-Net cue above. Add `--view=close
--open-stage` to both presentation profiles to see the shafts without the
test canopy. Repeat Technical Neutral with `--dmx=0` for an all-zero
Art-Net universe and a direct comparison of geometry with the shafts off.
Keep the roofed overview for the Standard and Programming reference checks.

| Profile | Captures |
| --- | --- |
| Studio | [Polished floor and colored shafts](images/application-ui/appearance-polished-studio.png) |
| Technical Neutral | [Same Art-Net cue](images/application-ui/appearance-sketch-technical.png) · [Blackout](images/application-ui/appearance-sketch-blackout.png) |

Standard and Programming each matched the previous roofed overview in all
360,000 RGB pixels. Both presentation profiles consumed the same Art-Net cue.
The Technical blackout and lit frames keep the clay geometry readable while
the active cue adds the colored shafts and fixture emission.

The graphical runs used Godot 4.7.1, Forward+, Linux X11 and Mesa lavapipe.
The following 800×450 software-rendered samples used 12 frames after eight
warmup frames. Windows and GPU hardware were outside this test environment.

| Open stage | Mean frame interval | Godot render timer on lavapipe | Draw calls |
| --- | ---: | ---: | ---: |
| Studio | 97.30 ms | 93.84 ms | 71 |
| Technical Neutral | 83.73 ms | 79.04 ms | 71 |
| Technical Neutral blackout | 84.80 ms | 80.82 ms | 55 |

All 74 GDScript tests and 18 native CTests passed. The focused appearance
regression also passed in headless Forward+ and Compatibility. The pinned
editor import, architecture check, size guardrails and whitespace check passed.

## Chromatic shafts and faceted Technical Neutral audit

The open-stage comparison uses the same camera and Art-Net cue as the
previous audit. The Technical capture shows tinted projections over the gray
finish. Add `--facet-sample --dmx=0` to inspect a sphere with smooth imported
normals and verify that the clay shader uses the actual triangle faces.
For the Studio horizon, use the roofed stage with `--view=flat --heading=140`.

| Capture | View |
| --- | --- |
| Studio | [Open stage](images/application-ui/appearance-studio-chromatic.png) · [Shallow view across the horizon](images/application-ui/appearance-studio-horizon.png) |
| Technical Neutral | [Colored shafts and surface projections](images/application-ui/appearance-technical-chromatic.png) · [Faceted sphere in blackout](images/application-ui/appearance-technical-facets.png) |

Standard and Programming each matched their previous roofed overview in all
360,000 RGB pixels. Graphical validation used Godot 4.7.1 on Linux and a
software renderer. Hardware GPU and Windows performance remain unmeasured.

The 74 GDScript regressions, 18 native CTests and the pinned editor import
passed. The Compatibility render used its additive fallback. Its two texture
reports at renderer shutdown also reproduced in the previous revision.

## Custom recall and performance audit

Generate the eight-fixture stage and use the fixed Art-Net cue from the
Studio refinement audit. Add `--custom-round-trip --view=close --open-stage`
to each of the four factory profile runs. The audit saves a working image,
the newly saved Custom, its recall image and the image after reopening the
PVZ with the global slot cleared. It uses a dedicated preferences file in
the output directory. The audit reports changed RGB pixels and fails on a
difference. [Custom popup](images/application-ui/appearance-custom-popup.png)

Godot 4.7.1 on Linux X11, Forward+ and Mesa lavapipe rendered 800×450
comparisons. Each of the four factory frames matched its reference from
`main` in all 360,000 pixels. All four Custom runs also reported zero changed
pixels at save, recall and PVZ reopen. A separate 900×520 window at 150%
scale verified the popup scrolls and can open the slot dialogs.

The dense live-settings probe used 20 fixtures, 1,000 physical outputs and
held DMX. The table shows the mean main-thread time for 24 calls per slider
with existing diagnostics enabled. It measures CPU time in this environment.

| Control | Mean time |
| --- | ---: |
| Ambient | 39.9 µs |
| Haze | 32.9 µs |
| Lens | 209.1 µs |
| Beam | 701.6 µs |
| Footprint | 581.5 µs |

Across the sweep, cumulative aggregate creates and retires stayed at 60 and
40. Footprint creates, retires and binding installs stayed at 2,000, 1,000
and 3. Registry calls and scans stayed at 5 and 1. The shaft compatibility
revision stayed at 0. Script shader writes increased by 261. The regular
render-group regression also applied quick gain changes with a native
snapshot in flight, then verified held RGB, physical energy and visibility
against the renderer's lens, beam and footprint values.

```sh
godot --headless --path . --rendering-method forward_plus --script tests/gdscript/test_render_emitter_groups.gd -- --live-settings-probe
python3 .github/scripts/run_gdscript_tests.py --godot /path/to/godot --project . --output /tmp/peraviz-regressions
ctest --test-dir native/build -j 1 --output-on-failure
tests/check_runtime_architecture.sh
tests/check_no_large_files.sh
git diff --check
```

All 75 GDScript tests and 18 native CTests passed. The focused appearance
tests passed in Compatibility and Forward+. Windows rendering and hardware
GPU performance remain unmeasured.

The real graphics lens probe applied a quick gain of 1.43 to 1,000 apertures.
The existing batched and individual render paths matched exactly across
60,270 lit pixels. The render server reported 100 draw calls for the batched
path and 1,000 for the individual reference.

```sh
godot --path . --rendering-method forward_plus --script tests/gdscript/test_render_emitter_groups.gd -- --render-lens-probe
```
