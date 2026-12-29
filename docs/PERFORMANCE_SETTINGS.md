# Performance settings and presets

Open **Visual Settings → Performance** to select a local profile. Custom / Follow Project inherits the show, the current viewport configuration and the existing View FPS preference. Low Power, Performance, Balanced and High Quality provide editable factory starting points. **Inherit** on a named profile returns just that parameter to its underlying value. The arrow beside the selector resets only the current preset. The project Reset button resets project visual settings. Auto configuration is reserved for a later milestone.

The tab shows the resolved value and its source beside each request. When project and effective values differ, Visual Settings displays a restriction summary with value details. Project controls continue to show and edit authored values. Performance profiles can change the displayed presentation on this computer.

## Ownership and inventory

Audit base is `e6fab12cd58f7b6f15ade258ddd9af955831107d` with Godot 4.7.1. The main Window viewport renders the 3D scene and Canvas UI. The viewport's 3D scaling property changes only the internal 3D buffers. There is no additional viewport or upscaler change.

| Local key | Values | Authority and live consumer | Capability and future adjustment |
| --- | --- | --- | --- |
| `scale` | 50–100%, five-point steps | Existing viewport scale → live `Viewport.scaling_3d_scale` | Forward+, Mobile and Compatibility. Compatibility uses the engine’s supported bilinear/nearest modes. Future Auto eligible. Lower resolution can soften detail. |
| `fps` | 30, 60, 120, Unlimited (0) | View preference / preset → `FrameRateLimit.apply_cap` | Engine-wide. The native CLI detector retains precedence for `--max-fps` and `--fixed-fps`. Independent of future Auto target. |
| `aa` | Off, FXAA, SMAA | Existing viewport AA → live `Viewport.screen_space_aa` | FXAA on Forward+/Mobile, SMAA offered with Forward+. Mobile resolves a SMAA request to FXAA. Compatibility runs without screen-space AA. Future Auto eligible. |
| `shadow` | Soft Low, Medium, High | Project engine baseline → `RenderingServer.directional_soft_shadow_filter_set_quality` | Live directional-light filtering. Shadow ownership and light settings stay with the scene. Future Auto eligible. |
| `bloom` | Allow or suppress | Project `bloom_multiplier` → `visual_settings_update` and Environment | Forward+, Mobile and Compatibility. Permission preserves authored zero and gain. Future Auto eligible. |
| `smoke` | Allow or suppress | Project `fake_smoke_enabled` → shared density field | Shaft modulator only. Basic shaft visibility stays with Vector Prism. Future Auto eligible. |
| `field`, `samples` | Legacy/Performance/Enhanced and Single/Balanced/High ceilings | Project smoke field and sampling quality → `SharedFakeSmoke` uniforms | Uses existing gates and textures for Vector Prism. Lower tiers can lose detail or change local shaft variation. Future Auto eligible. |
| `scattering` | Allow or suppress | Project scattering enable → shared phase shader | Preserves the authored anisotropy amount and the smoke gate. Future Auto eligible. |
| `extinction` | Allow or suppress | Project homogeneous extinction enable → `AtmosphericExtinction` | Forward+ Vector Prism. An ownership transition can compile shared beam programs. Future Auto eligibility requires explicit handling of that cost. |

All rows support inheritance. Directional shadow filtering uses the existing live API. Omni shadow quality, SSR, SSAO, native beam/fog backends, local atmosphere volumes, lens/shaft/footprint gains, and geometry detail remain in their current owners. In particular Studio and Technical Neutral own their surface and reflection treatments. GDTF model detail is a local import preference with a scene reload boundary. Diagnostic render isolation is startup-only and uses separate native paths. Manual performance presets keep fixture topology, optical programs, resource identities, DMX processing, and VSync under their current authorities.

| Preset | Scale | Cap | AA | Directional filter | Smoke / field / samples | Scattering | Global extinction | Bloom |
| --- | ---: | ---: | --- | --- | --- | --- | --- | --- |
| Custom / Follow Project | Inherit | Existing preference | Inherit | Inherit | Inherit | Inherit | Inherit | Inherit |
| Low Power | 60% | 30 | Off | Low | Suppress / Performance / Single | Suppress | Suppress | Suppress |
| Performance | 80% | 60 | FXAA | Low | Allow / Performance / Single | Suppress | Suppress | Suppress |
| Balanced | 100% | 60 | SMAA | Medium | Allow / Performance / Single | Allow | Allow | Allow |
| High Quality | 100% | 60 | SMAA | High | Allow / Enhanced / High | Allow | Allow | Allow |

Values are starting points. A permission allows the existing project setting and never activates an authored-off effect. Quality ceilings can only lower the field or sampling tier. The named profiles intentionally leave reflections, local atmosphere and geometry detail in their existing systems. Cost depends on renderer and workload. The earlier atmospheric measurements document pipeline-dependent cost and software Vulkan results. [Atmospheric sampling and scattering](ATMOSPHERIC_SAMPLING_AND_SCATTERING.md)

## Data flow and API

`_project_visual_settings → Appearance.compose → PerformanceSettings.compose → VisualSettingsUpdate` is the project presentation path. Independent viewport/engine settings use the same local transaction. Identical effective project values exit before fixture refresh. The service writes engine properties only on changes. Existing Appearance, beam presets, PVZ and canonical MVR/GDTF save their own data.

`UserPreferences` saves version 1 under `[performance]` / `presets`. Per-profile changes overlay immutable factory choices. Null is inheritance and is distinct from explicit zero and false. The saved legacy FPS preference supplies the Custom baseline. The View menu edits the active named profile if one is selected. In Custom, the View menu edits the inherited legacy baseline and clears any explicit Custom FPS override. CLI takes precedence in both UIs.

- `descriptors()` and `snapshot()` return copies. `Viewer.performance_snapshot()` includes the shared smoke and extinction diagnostics on demand. Requested values, provenance, readback scale and cap, supported capability and lock state have stable keys.
- `resolve(visual, overrides)` previews a validated batch using a copy. `apply_temporary(owner, values)` opens or replaces the owning lease. Exclusive owners conflict. `release_temporary(owner)` recomposes current preferences and current appearance. Precedence is project/Appearance, preset, temporary lease, capability and CLI.
- `set_auto_configuration` persists a target (15–240), allowed steps and locks independent of the FPS cap. The reserved `adaptive` owner respects allowed steps and locks. Manual edits remain available. There is no adaptation scheduler. A future target may exceed the cap, and consumers should flag that before enabling adaptation.

For a new control, add its stable key, type/steps, label, owner, factory values and capability to the registry. Read or apply it through the real owner, specify its lifecycle and validate both effective changes and inherited behavior. PR2 can pair an exclusive lease with the existing trace snapshot and diagnostic isolation for warm-up and a fresh baseline per test. It should restore camera, lighting and runtime state separately, and release the lease in cleanup. Native DMX semantics are outside the lease. PR3 can inspect explicit allowed steps and current locks before computing reversible changes.

## Verification

Run the headless regression `tests/gdscript/test_performance_presets.gd` with the pinned Godot. Add `-- --performance-graphics` with a graphical Forward+ display to compare internal scale, native-resolution overlay pixels and camera rays. The archive test opens a generated canonical show, changes a restrictive profile, saves a PVZ and verifies authored state on reopening.

For the Windows RTX 3070 and a lower-power laptop, use the same show, camera, window resolution, exposure and FPS cap. Cycle presets with strobe, moving gobos, lit footprints and blackout cues. Check perspective and orthographic picking and UI clarity, including while resizing. Reopen the PVZ on Custom and compare its appearance. Record renderer and driver with any timings. Physical GPU performance remains open.

The pinned [viewport implementation](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/servers/rendering/renderer_viewport.cpp) admits bilinear and nearest scaling in Compatibility and disables its screen-space AA. Its [Compatibility scene backend](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/drivers/gles3/rasterizer_scene_gles3.cpp) consumes environment glow and directional shadow quality.

See [Performance diagnostics](PERFORMANCE_DIAGNOSTICS.md) for the monitor, comparison session and measurement API.
