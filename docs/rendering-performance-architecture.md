# Rendering and performance architecture decisions

**Status:** Native Control Groups and first AGGREGATED/INDIVIDUAL Render Emitter Groups implemented

**Date:** 2026-10-21

**Scope:** GDTF/MVR semantics, physical emitter ownership, render aggregation, batching, beam rendering, and the short-term performance roadmap.

This document records presentation and performance decisions that complement the active [runtime architecture](architecture.md). The runtime architecture remains authoritative for the implemented data path; proposed grouping and batching work in this document is not current capability unless stated otherwise.


[Scene object activation](scene-activation-and-runtime-suspension.md) keeps compiled resources cached and removes suspended consumers from steady-state work.

## Temporal presentation audit

The [PR #123 baseline/candidate audit](temporal-presentation-performance-audit.md)
confirms pooled temporal sampling, stable aggregate shafts and eligible MultiMesh
lenses. It explains necessary physical footprint/material fan-out, full-buffer
submission bytes, focused corrections and remaining Windows GPU validation.

## Shared Fake Smoke — Vector Prism phase 1 (2026-10-28)

Settings → **Fake Smoke** exposes Enable, Density, Variation, Spatial scale in
metres, Animation rise in m/s, and horizontal Wind direction/speed. Default is
**off**; enabled defaults are density 1, variation 0.35, 12 m repeat tile, 0.03 m/s
rise and 0.12 m/s wind at 35°. Settings save/restore with normal visual project
settings; Reset disables it. They never interpret GDTF/DMX Fog/Haze channels.

This Peraviz-specific approximation modulates the existing Vector Prism density
at its analytic closest-axis ray sample. The same affine ray parameter locates
that sample in world space, using the fragment's view position and camera matrix.
A single shared periodic 3D field drifts through those positions using shader TIME,
independent of fixture UVs, gobo roll and mechanical ancestry. Pan/Tilt moves the
fixture through the field; held DMX does not stop atmospheric animation. It is not
physical scattering, an integrated raymarch, or an independently visible cloud;
it inherits the shaft's single-sample, camera-dependent approximation.

One 32³ L8 seamless field (32 KiB raw) is precomputed with Godot FastNoiseLite
Simplex Smooth, seed 17041, frequency 0.085, no fractal octaves, seamless skirt 0.25.
`tests/integration/generate_fake_smoke_texture.gd` regenerates its Image resource.
First enable uploads one ImageTexture3D; the application-owned controller reuses it
across individual/shared/aggregate shafts, edits and scene reload, then unbinds
and releases it on application exit. No per-fixture texture/material, FogVolume,
light, worker, frame callback or CPU noise/geometry generation is introduced.

Enabled spatial variation adds one filtered repeating 3D texture lookup and world
coordinate/advection arithmetic per surviving fragment. A small precomputed field
avoids repeated analytic 3D hash/corner evaluation or structured sine bands;
32 KiB keeps the working set bounded. No mip chain is used. The uniform disabled
branch skips both coordinates and sampling, without extra varyings or passes;
variation zero also skips the sample. Density remains a presentation multiplier,
with neutral mean modulation at density 1 and noise 0.5. Native Color/Dimmer,
profiles, attenuation, gobo masking/alignment, Wash depth feather, surface footprints
and emitted lenses retain their existing owners. Smoke settings have their own
nonstructural classification and update global uniforms, without renderer revision,
registry scanning, resource recreation or native worker retirement.

The established six-shaft Forward+ scene compares the prior shader (only the smoke
block removed), modest smoke, disabled after use and a zero-variation diagnostic.
It retains all six Custom footprints and the same shaft/receiver coverage. Pixel
checks require exact disabled/reference and footprint-only equivalence, visible
variation, and unchanged draw/primitive counts. A frozen field changes when the
whole camera/fixture/receiver setup translates through world space and returns
when the setup returns. Existing imported grouped/independent live-settings tests
check exact physical/lens state and cold resource identity; gobo selection and
PosRotate lifecycle tests also run with smoke enabled.

Reproduce with the existing probe (GPU-rendered, not headless):

```sh
godot --path . --rendering-method forward_plus --script tests/gdscript/test_custom_surface_footprints.gd -- --render-footprint-probe --shared-smoke-probe --footprint-output=/tmp/peraviz-smoke
```

The report records renderer/device, per-viewport CPU/device times, draws, triangles,
footprints and image differences. The uniform-field case removes spatial lookup
and coordinate work while retaining density modulation, helping isolate added
fragment work from unchanged draw submission. Timings use the existing warm-up
and capture helper, exclude readback, and have no CI FPS gates. Local 960×640 llvmpipe draws were 18 calls / 784 triangles / six footprints in
all cases. Modest smoke changed 51,804 pixels (maximum 11/255); disabling changed
zero pixels. The measured device-time samples (47.3 ms original, 57.4 ms modest,
57.3 ms disabled, 58.9 ms uniform) did not isolate sampling cost above software
renderer/program/workload variance: they do **not** show a physical GPU speedup,
prove disabled hardware overhead, or establish texture-read dominance. The code's
added work is per-fragment sampling/coordinates, not CPU update or draw submission.
Software llvmpipe results cannot establish physical-GPU bottlenecks or Windows FPS. The owner's
**40–50 FPS** with established effects is a Windows comparison baseline only;
compare the same scene/settings/resolution there. Keep smoke opt-in until that
hardware comparison establishes acceptable cost. No footprint/coverage reductions
are used to improve the measurement.

## GDTF source detail and bounded runtime LOD (2026-10-28)

Settings → **Geometry** separates authored GDTF source quality (next import)
from Automatic mesh LOD (**enabled by default**). Missing preferences enable it;
explicit saved false remains Original. Changing authored quality requires reimport.
LOD drawing changes immediately: Automatic uses viewport `mesh_lod_threshold=1.0`
and prepared derived resources; Original uses `0.0` **and restores exact retained
source ArrayMeshes**, avoiding the claim that a re-encoded highest-detail copy is
byte-identical. Reimport prepares eligible resources loaded while disabled.
These local preferences do not modify project packages or optical settings.

The on-demand **Inspect loaded geometry / refresh report** button reports exact
selected archive paths, requested/actual quality, formats/routes, unique resources
and instances, original counts, generated/imported levels, eligible/generated/
excluded counts and reasons, generation time, cache hits, retained derived count
and packed buffers. Viewport rendered primitives include the whole scene (not just
housing); headless counters can be zero. Nothing polls or logs assets per frame.

### Authored source selection

[GDTF 1.2 Model Collect, Table 33](https://github.com/mvrdevelopment/spec/blob/main/gdtf-spec.md)
defines independent optional Low/High files, not alternative index buffers of
Default geometry. Model dimensions and mechanical transforms still apply.

| Request | Deterministic quality fallback |
| --- | --- |
| Default | Default → Low → High |
| Prefer Low | Low → Default → High |
| Prefer High | High → Default → Low |

Each tier searches `models/3ds{,_low,_high}` before
`models/gltf{,_low,_high}` (GLB). This retains existing Default 3DS-first behavior;
requesting Low/High intentionally prioritizes that tier across formats. Explicit
`.3ds`/`.glb` compatibility references retain their format. An explicit archive
path pins that exact identity, irrespective of quality; a missing explicit path
now fails instead of substituting a similar basename. Case/ambiguity checks remain
in force. Import metadata records the **actual archive path and selected quality**.
MVR scenery resolution and package serialization are unchanged.

### Limited generated LOD path

After import/winding corrections and before picking/optical installation, the
scene-owned `runtime_mesh_lod_cache.gd` derives a separate ArrayMesh through native
`ImporterMesh.from_mesh/generate_lods/get_mesh`. The same service handles ordinary
Geometry/Axis **opaque static 3DS and runtime GLB/glTF fixture models**. It preserves
embedded glTF hierarchy/transforms and existing per-instance double-sided overrides.
Sources used by Beam/emitter/lens or special geometry are excluded everywhere.
Animated GLB scenes/Skeletons, skinning/morphs, custom vertex data, special shaders,
transparency/alpha test, emission, billboards, vertex growth and extra passes keep
original resources. Primitive/fallback and MVR scenery policies remain separate:
scenery is **deferred**, with actual excluded resource counts in the report.
Collision/picking geometry is untouched. No global winding/culling changes occur.

Already imported LODs are retained. NodeFactory's ResourceLoader/PackedScene route
can preserve editor-baked levels; runtime GLTFDocument does not generate them by
itself. Primitives use fixed tessellation; optical/projector/procedural meshes never
enter this service. NodeFactory remains the single production installation path;
legacy construction helpers in load_scene are not extended.

Simple meshes below 1,024 triangles skip. Limits are 32 attempts, 32,768 triangles /
65,536 vertices per mesh, 131,072 triangles / 262,144 vertices per scene, four surfaces
per mesh and a **soft cumulative 100 ms setup budget**. This admits the 16k fixture
previously skipped, while the audited 83k/330k resources (about 92/372 ms generation)
remain original. A native call cannot be preempted: these limits bound input/work,
not guarantee a machine-independent frame duration. Setup runs behind the loading
shield, with cancellation checkpoints between models; no camera/DMX-time work.
For larger scanned models the next step is a versioned persistent/offline derived
cache with engine/policy/content keys and import-time preparation, not unbounded
main-thread generation or a new Godot worker subsystem in this PR.

The generation cache includes source resource identity, content-addressed archive
path/revision, quality/format, reflected variant, simplification policy and engine.
Repeated instances reuse successes/rejections; retirement clears mesh references
and weak instance bindings. Originals remain retained for exact comparison and
resource ownership, so source plus derived base buffers cost memory. Conversion
validates unchanged indices/UV/color/material references, position error ≤0.0001
of source AABB diagonal, and normal/tangent error ≤0.001 before installation;
otherwise it retains the original. Missing engine functionality or useful levels
also retains the original. Godot selects existing index levels with its viewport
threshold and existing instance `lod_bias`, without per-frame distance checks.

### Compatibility proof and measured limits

Generated public archives exercise real imports, exact source identity, package
hash preservation, missing tiers, both formats, reflection, dimensions/hierarchy,
three shared fixtures, mixed optics, special geometry, exclusion/budget fallbacks,
DMX hold/lens gain, reload retirement and cancellation.

| Selected authored source | Vertices | Base triangles | Packed base bytes |
| --- | ---: | ---: | ---: |
| Default 3DS | 561 | 960 | 21,468 |
| Low 3DS | 153 | 224 | 5,628 |
| High 3DS | 2,145 | 3,968 | 83,868 |

For High, one shared generation took 4.6–6.7 ms locally and produced index counts
5,952 / 2,976 / 1,488 / 768. Added index storage was 22,368 bytes; source plus
derived packed buffers total 190,104 bytes (not driver allocation or RSS).
Headless High import including LOD took about 92 ms in the measured run; this is
setup cost, not a portable performance claim. The updated policy generated a shared 16,128-triangle source in about 30 ms;
a 48,768-triangle source skipped with `load_budget`.

Forward+ software rendering at 512², threshold 1, displayed 3,968 / 992 / 496 /
496 triangles at 1 / 4 / 16 / 64 m, against 3,968 at each distance for the same
original High source. Near→far→near recovered previous levels without generation.
Mean RGB error was below 0.0001 at these positions, with visible edge differences;
LOD is not pixel-identical. A 128² probe also exercises screen-size selection.
The actual two-surface textured GLB case also shares one derived resource across
three fixtures; highest-detail position re-encoding was about 21 μm on its 0.9 m
source, with exact UV/index buffers. Transparent/animated GLB retain originals.
CPU/GPU driver memory and hardware FPS gains are not established. The isolated
dense prototype remains available; scenery and larger models need separate work.

Editor 4.7.1 LSP reproduced `INTEGER_DIVISION` in runtime_mesh_lod_cache.gd
(original lines 34/105) and runtime_mesh_lod_prototype.gd (21/35), plus
`SHADOWED_VARIABLE_BASE_CLASS` for `reference` in runtime_mesh_lod_graphics.gd (76).
Explicit integer conversion after float division and renaming the parameter fixed
them; no warning suppression was added. Modified LOD scripts report zero LSP
warnings. Graphical initialization/reload is tested on Linux; a Windows GUI run
is not available in this environment.

## Runtime GDTF mesh LOD audit (2026-10-28)

**Historical PR #118 baseline; superseded for the bounded subset above.**
The audit recommended deferring general production enablement. Godot-native runtime LOD works in the
installed official **4.7.1 / a13da4feb** executable. The isolated proof uses its
existing meshoptimizer integration; no dependency, quality UI, application mesh
replacement, culling-default change or footprint optimization is introduced.

### Geometry paths and ownership

| Path | Construction and sharing | Native LOD today |
| --- | --- | --- |
| Embedded GDTF/MVR 3DS | Native `mesh_3ds_loader.cpp` decodes indexed positions, generated normals, UVs, aggregate color/one texture; active `node_factory.gd::_build_3ds_mesh()` creates one ArrayMesh surface. `asset_runtime_cache.gd` shares it by extracted asset path + `#flipped` parity. | None: no LOD dictionary or ImporterMesh step. Native 3DS decoding already flattens material groups; LOD cannot restore lost slots/smoothing groups. |
| GDTF primitives | `_create_gdtf_primitive_mesh()` creates per-instance Sphere/Cylinder/BoxMesh; dimensions are fitted through local visual scale. | Fixed primitive tessellation, no generated LOD. Usually too small to justify preprocessing. |
| Embedded GDTF/MVR GLB/glTF | `_load_3d_asset()` calls GLTFDocument append/generate, caches a PackedScene and instantiates it; embedded transforms/material surfaces and mesh sharing are retained. | Runtime conversion does **not** run editor LOD generation. Tested round trip has zero LODs. |
| Other embedded extensions | Native GDTF/MVR classifiers label OBJ/DAE/FBX/STL as `scene`; that hint currently enters the GLTFDocument branch too. Unsupported decoding falls back with diagnostics. | Recognition is not proof of a working importer or LOD. No new format support in this audit. |
| Godot scene resources | The remaining ResourceLoader/PackedScene branch instantiates cached resources. | Can retain LOD baked by an editor scene import; depends on resource/import policy. Editor-imported scenes normally generate LOD; mesh-only OBJ does not by default. Extracted runtime assets do not inherit that editor process. |
| Missing/invalid model fallbacks | Primitive substitutes or colored Box/Cylinder placeholders; materials have per-instance overrides, dummy materials use cache clones. | No LOD; retain diagnostics and cheap original bounds. |
| Optical meshes/lenses | GoboPrismMeshBuilder caches aperture/vector topology; footprint/proxy volumes use shared procedural ArrayMesh; legacy cone meshes use primitives. Physical lenses remain imported Beam models, with prepared per-surface materials or compatible MultiMesh batches. | Deliberately exclude from generic casing/scenery simplification. Optical coverage, UVs, per-output materials and exact fallback remain authoritative. |

`SceneImportService` uses NodeFactory. `load_scene.gd::_create_scene_node()` delegates
to it, but substantial older `_load_3d_asset`, 3DS/primitive/dummy builders and
material/orientation helpers remain duplicated in load_scene. Do not add a second
LOD authority there; consolidation is separate work.
The direct ArrayMesh paths also omit editor-generated shadow meshes and any explicit
vertex-cache/fetch optimization stage. Runtime glTF conversion only realizes its
ImporterMesh; no import post-processing is requested by Peraviz. Those are audit
findings, not additional optimizations introduced here.

Native geometry expansion retains canonical names, geometry keys/UUIDs, model
provenance, parent IDs and local transforms. NodeFactory installs parents in a
second pass, then repairs reflected 3DS winding. `ModelGeometry` fits GDTF model
dimensions in an outer visual wrapper, retaining embedded glTF transforms and the
raw shared mesh. FixtureBindingService attaches **BoxShape3D picking bounds**, not
LOD triangle colliders. A derived mesh belongs only on the visual MeshInstance;
axes, pivots, emitter origins, node identity and original picking bounds must stay.
Neither prototype nor audit changes parsing, coordinates, DMX or optical resources.

Native `ZipAssetCache::ensure_model_extracted()` searches standard, low and high
model folders in fixed fallback order (3ds/gltf, then low, then high), with exact
format/reference and ambiguity rules. This is asset resolution, not screen-space
LOD or an existing quality preference. No geometry-detail preference was found in
UserPreferences. Extraction leases and Godot asset caches retire with the scene.

### Native API verification

[ImporterMesh](https://docs.godotengine.org/en/4.7/classes/class_importermesh.html)
provides from_mesh, generate_lods and get_mesh; each generated level exposes size
and index data. Do not pass the original as get_mesh's optional base_mesh: it is
mutated. The split-normal angle argument is unused in 4.7.1. The prototype drops
the ImporterMesh after conversion and explicitly copies provenance metadata:
from_mesh copies it into the importer, but get_mesh did not forward it to the
result in the installed engine.

[ArrayMesh](https://docs.godotengine.org/en/4.7/classes/class_arraymesh.html)
accepts float-keyed LOD index dictionaries in add_surface_from_arrays. The test
round-trips this public alternative too. No new lower-detail vertex buffers are
required: levels select subsets of existing vertex indices.

[Native LOD selection](https://docs.godotengine.org/en/4.7/tutorials/3d/mesh_lod.html)
uses projected screen size, viewport resolution and FOV. Each viewport has
mesh_lod_threshold (default 1 pixel); zero disabled LOD in the probe, while 4 was
more aggressive. GeometryInstance3D.lod_bias allows per-object adjustments.
MultiMesh shares one selected LOD across the batch's bounds, another reason to
keep optical batches separate. There is no universal five-metre threshold.

Exact engine sources:
[meshoptimizer registration](https://github.com/godotengine/godot/blob/4.7.1-stable/modules/meshoptimizer/register_types.cpp),
[ImporterMesh](https://github.com/godotengine/godot/blob/4.7.1-stable/scene/resources/3d/importer_mesh.cpp),
[runtime glTF conversion](https://github.com/godotengine/godot/blob/4.7.1-stable/modules/gltf/extensions/gltf_document_extension_convert_importer_mesh.cpp).
Registration is at scene initialization without a tools-only guard; glTF conversion
calls get_mesh without generate_lods. An export template/custom build without
meshoptimizer can silently produce no LODs; count levels and retain the original.
The installed editor executable was tested in game mode, not a separate export template.

### Isolated proof and measured cost

`tests/gdscript/test_runtime_mesh_lod.gd` and its two helpers are test-only; no
production code preloads them. A generated textured two-surface casing/collar is
compared as original ArrayMesh A and native ImporterMesh-derived ArrayMesh B.
Headless checks also exercise the actual 3DS builder, explicit LOD dictionaries,
runtime GLB conversion, material exclusions, source immutability, cache sharing,
policy invalidation, retirement and canonical node/picking identity.

One warm Linux x86-64 run, milliseconds; observations, **not CI timing gates** or
Windows/hardware forecasts. Source creation includes synthetic tessellation and
materials; conversion is additional to existing asset decode/setup.

| Vertices / base triangles | Source build | Copy / generate / finalize | LOD levels per surface | Base packed bytes | Added LOD index bytes |
| --- | ---: | ---: | --- | ---: | ---: |
| 274 / 416 | 0.63 | 0.02 / 0.38 / 0.05 | 5 / 4 | 10,168 | 2,388 |
| 2,992 / 5,504 | 0.40 | 0.08 / 3.91 / 0.12 | 9 / 8 | 116,800 | 32,928 |
| 42,664 / 83,456 | 6.67 | 1.29 / 91.91 / 0.95 | 10 / 11 | 1,695,328 | 500,316 |
| 167,240 / 330,752 | 30.97 | 4.60 / 372.21 / 4.09 | 9 / 13 | 8,246,240 | 3,557,292 |

For the 83,456-triangle sample, casing LOD index counts are
99,072 → 49,536 → 24,768 → 12,384 → 6,192 → 3,096 → 1,548 → 774 → 384 → 210;
collar counts are 26,112 → 13,056 → 6,528 → 3,264 → 1,632 → 816 → 408 → 204 → 102 → 48 → 24.
Original base indices and vertex positions/UVs remain exact and source arrays never
change. Materials, names and texture references remain shared. Normals/tangents
are re-encoded: observed normal vector delta ≤0.000130 and tangent component
delta ≤0.000050; this is not a byte-lossless
normal/tangent round trip. No normals or smoothing are intentionally regenerated.

Packed buffer sizes come from RenderingServer, not RSS/driver allocation guesses.
Keeping source + derived costs two base buffers plus LOD indices (about 3.89 MB
versus 1.70 MB for the medium sample; 20.05 MB versus 8.25 MB dense). Vertices do
not disappear. Headless Godot static allocation deltas after generation were about
5.05/19.93 MB and after importer release 2.21/11.82 MB for medium/dense; these are
snapshots, not transient peaks, and omit driver memory. Real-renderer static deltas
were much smaller because renderer allocations are accounted differently.
The cache retains two mesh resources per source, shared existing materials/textures,
and no ImporterMesh. Twenty requests reuse one result. Persistent keys would also
need source content identity, decode/parity/format policy and engine/algorithm version.

The opt-in `--render-mesh-lod-probe` ran on Godot 4.7.1 Forward+ Vulkan/llvmpipe,
without MSAA or shadows. Viewport primitive counters, not estimated index counts:

| Viewport | Camera distance (m) | A triangles | B triangles, threshold 1 | Frame mean maximum-channel color error |
| --- | ---: | ---: | ---: | ---: |
| 512² | 1 / 4 / 16 / 64 | 83,456 each | 8,528 / 1,168 / 584 / 274 | 0.000578 / 0.000360 / 0.000061 / 0.000016 |
| 128² | 1 / 4 / 16 / 64 | 83,456 each | 2,200 / 584 / 274 / 266 | 0.002944 / 0.000969 / 0.000261 / 0.000007 |

At threshold 0, primitive counts match A and mean image error is below 0.000001;
maximum error reached one 8-bit color step. At threshold 4, the 512² near sample
fell to 2,200 triangles, with mean error 0.002838 and visible edge/texture changes.
Large individual edge errors (up to 0.87) and only 51 foreground pixels at 512²/64 m
make low full-frame means insufficient evidence of visual equivalence.
A near→far→near camera sweep returned the same primitive counts using one mesh:
8,528 → 2,200 → 1,168 → 1,100 → 584 → 550 → 274 → … → 8,528.
Native auto selection can already reduce a very dense near model; choose Original
if exact full-detail drawing is required. Mesh assignment CPU samples were roughly
16–440 µs; preprocessing and first shader/driver upload costs are separate. This
isolated setup measurement is not complete MVR scene-load cost or a playback FPS claim.

### Production boundary and next step

Exclude Beam/lens/emission/laser geometry, projector masks, shafts, footprints,
transparent/alpha-scissored surfaces, unknown shaders/passes, skinning/morphs,
custom attributes/deformation and collision meshes. Reject a mixed optical/housing
resource conservatively until surface ownership is explicit. Never classify an
opaque lens as housing just because emission is not yet enabled. Preserve all
surface slots/overrides and imported UVs, normals, handedness and picking identity.
The prototype's material gate is intentionally insufficient as production ownership policy.

Forced double-sided handling in NodeFactory clones BaseMaterial3D into per-instance
surface/whole overrides (already-double-sided resources are reused); shader
materials are untouched. 3DS builders and primitive materials disable culling too.
This protects thin/open/uncertain imported geometry, but overrides valid glTF
single-sided casing and can waste backface work. Winding repair for reflected 3DS
is separate. Keep defaults until closed/open, mirrored, transparent and emissive
fixtures have visual compatibility coverage; LOD does not justify a global change.

Next integration step: an **opt-in, generation-owned derived asset-cache stage**
for verified static opaque housing/scenery only, after source/parity resolution
and before per-instance dimension/material/lens binding. Preserve raw source and
BoxShape picking; let Godot select precomputed indices. Key by content/source
revision + parity + merge policy + engine/algorithm version, bound memory, cancel
and retire with the scene, and retain source on failure/no useful levels. A cache
hit must never invoke generation, especially on camera movement. A single 0.37 s
mesh already exceeds frame-budgeted setup; larger scans need explicit loading
feedback/budget limits and preferably persistent/offline derived data. Do not add
Godot worker threads or per-frame simplification.

Eventually offer **Original / Automatic native LOD / Aggressive distant detail**
separately for fixture casing and scenery, retaining original optical resources.
Use per-instance lod_bias alongside the viewport screen-space policy, not distance
scripts. First validate a real fixture/scenery corpus, hard edges, thin parts,
UV seams, mirrored winding, material/optical exclusions, exported builds and memory
limits. Small fixtures may save too few triangles to repay preprocessing; very
dense repeated casing can benefit, but scan topology may resist simplification.
The synthetic sample proves capability, not typical-fixture benefit. Keep the
current production defaults and the existing footprint workload unchanged.

Reproduce with the pinned engine (`GODOT_BIN` from the cloud setup):

```sh
"$GODOT_BIN" --headless --audio-driver Dummy --path . --script tests/gdscript/test_runtime_mesh_lod.gd
# Real Forward+ display/driver required; optional image output directory:
"$GODOT_BIN" --audio-driver Dummy --rendering-method forward_plus --path . --script tests/gdscript/test_runtime_mesh_lod.gd -- --render-mesh-lod-probe --lod-output=/tmp/peraviz-lod-images
```

## Scene setup and loading

The [first-import placeholder investigation](mvr-placeholder-material-performance.md)
records the production trace, graphical reproduction and direct construction of
independent built-in materials instead of prototype deep duplication.

The [distinct-resource preparation follow-up](scene-model-preparation-performance.md)
records inherited-winding planning, scene-owned 3DS image reuse, native bulk packed
transfers, operation counters and the intentionally unchanged glTF lifecycle.

The [large MVR import audit](large-mvr-import-performance.md) records archive indexing,
small-transform/group correctness, shared scenery preparation, adaptive first-render
activation, synthetic 10k regressions and the separate persistent-cache follow-up.


PR #105 owner validation retained 1,095 physical outputs, grouped 1,000 compact
Wash emitters into 20 actual shafts and produced 115 renderer rows at about
40 FPS with Color active (previously about 23 FPS). This branch changes setup,
not the live reducer or optical presentation policy.

The stall has multiple concrete causes: per-instance archive hashing/XML geometry
expansion; repeated global source/property/palette/Zoom searches; and Godot target
registration scanning every imported geometry for each semantic target. The latter
made the intermediate 100-fixture run take about 22 seconds despite native indexing.
An ordered reverse ancestry index reduced it to about 6 seconds. A final legacy
lighting prewarm also needed per-fixture frame-budget checkpoints.

Bounded Linux Debug / Godot 4.7.1 headless comparison, generic 20-fixture selected
mode with 50 projected emitters each; milliseconds, cold / same-content reload.
Reference uses synchronous import and reference geometry/classifiers; timings are
observations, not CI thresholds or Windows predictions.

| Phase / observation | Reference | Efficient |
| --- | ---: | ---: |
| Archive/XML | 0.6 / 4.5 | 0.6 / 0.5 |
| Geometry parse/expand/instantiate | 239 / 255 | 13 / 15 |
| Selected-mode compile / patch binding | 27 / 26 | 28 / 29 |
| Native Control Groups | 454 / 443 | 298 / 290 |
| Native Render Groups | 261 / 266 | 91 / 53 |
| Godot node/model resources | 50 / 90 | 57 / 54 |
| Physical fixture registration | 50 / 64 | 60 / 57 |
| Runtime/target/resource registration | 1,754 / 1,787 | 599 / 559 |
| Total headless import | 2,122 / 2,242 | 1,208 / 1,246 |
| Main-thread import chunk (headless) | 2,122 / 2,242 | 46 / 38 |
| Geometry definitions / template hits | 20 / 0 | 1 / 19 |
| Physical nodes / outputs / final rows | 1,140 / 1,000 / 20 | 1,140 / 1,000 / 20 |
| Member shafts / actual aggregate shafts / lens material RIDs | 1,000 / 20 / 20 | 1,000 / 20 / 20 |

Windows follow-up still freezes for over a minute at `2455 / 2455`. That counter
represented activated visual instances before the final rendering wait, not completed
frames. Native setup completed with 1,095 outputs, 20 aggregates and 115 rows; the
ordinary DMX process is gated during loading. Neither headless nor llvmpipe results
prove that this Windows blocker is fixed. The exact Windows engine/driver call is
not yet identified; full shaft lifecycle changes are deferred.

The readiness wait now distinguishes activated instances, queued batches, pre-draw
submissions, post-draw acknowledgments, maximum batch time and final barrier time.
UI activation progress follows acknowledgments and transitions to a separate final
render-wait label. A drawable window without an acknowledgment for 15 seconds
fails; a minimized/hidden window explicitly defers and remains cancellable. The
coordinator now honors failure rather than publishing success and keeps the DMX
gate through publication and resource diagnostics. This is not a timeout pretending
a scene is ready, and cannot recover a truly blocked main thread.

`PERAVIZ_LOAD_TELEMETRY=1` also enables bounded `[peraviz-load-progress]` breadcrumbs
before root visibility, first/midpoint/last activation batches, final wait and
publication. Pre/post-draw markers distinguish a stalled engine draw from a lost
callback or stalled continuation. In pinned Godot 4.7.1, `Main::iteration` calls
`RenderingServer::sync` before draw; `RenderingServerDefault::_draw` emits post-draw
after `end_frame` but before profile/memory bookkeeping. It is not a GPU completion
fence. Up to four whole event-loop gaps are reported during this setup generation;
trace-off has no persistent playback instrumentation. Capture the last breadcrumbs
from the owner Windows run before assigning the remaining blocker to a specific
shader, driver or engine operation.

A focused Forward+ graphical regression covers normal production import (51 outputs,
2 rows, 1 aggregate), lost acknowledgments and unavailable-window cancellation.
The latter remain responsive and cannot publish success. Inspection also confirmed
that five independent Vector Prism materials share one external Shader resource;
deep-copying materials does not imply five shader compilations in Godot 4.7.1.
Member shaft/material allocation remains a separate lifecycle optimization.

The later Windows report showed “Finishing scene setup”, a caption previously
shared by pre-render navigation/defaults and post-render publication. Its supplied
log did not contain telemetry, so that screenshot alone cannot identify the call.
Those phases now have distinct captions and inspector/preferences/resource markers;
`-- --peraviz-load-trace` enables the same bounded trace without environment setup.

Compared with main, renderer binding had gained yields between individual material
creation, Control Group sharing, aggregate binding and final native RID installation.
Those intermediate configurations can reach graphics preparation before replacement.
Binding was initially consolidated into one main-thread transaction to preserve
resource publication order. The one-fixture graphical probe completed that transaction
in about 63–90 ms; this is not a Windows prediction. Larger transactions remain a
responsiveness tradeoff, recorded as `renderer_binding_transaction_ms`; no hard
8 ms cap is claimed. Hidden inspectors allocate zero row Labels (rather than 656
for 82 fixtures); visible tables build eight rows per turn and retire stale rebuilds.
The import now passes its frame budget through the hidden-scene preparation
path. Lighting target setup, gobo vectorization and texture creation yield
between work items. The final renderer installation remains synchronous.
For a 2,875-node MVR on Linux, the longest event-loop gap decreased from 4,683
ms to 279 ms in a headless comparison. Total import time was 7.77 s before
and 8.33 s after. A single asset and the final native install can still take
more than one frame.
The owner subsequently confirmed that direct MVR import succeeds while PVZ opening
of the same scene stalls after the summary (6.60 s import, 0.148 s inspector,
2.675 s resource transaction). PVZ restored saved visual settings after readiness;
a scalar update could rebuild every group for each physical member. Saved settings
and patch offset now precede resource construction inside the import generation;
saved receiver startup and original PVZ preference publication finish before success.
Bulk visual changes defer member rebinding and rebuild groups once. A generic
102-output headless regression reproduces 201 global rebuilds / 1,192 ms on the
old bulk route versus one rebuild / about 69 ms after correction, retaining exact
nonzero held state, two aggregates and four render rows. The actual saved-project
opening/reopening route is covered separately from direct MVR import. These timings
are Linux observations; the corrected Windows PVZ route still needs validation.

Runtime registration previously included synchronous classification. It now follows
CPU preparation; phase times include yielded waits, so nested phase rows must not
be added. Warm means a same-content reload in the same process, not a persistent
semantic cache. Definition work is deliberately rebuilt once per setup generation.
The loader owns one CPU task, joins it on destruction, drains it on cancellation,
and transfers data once. Coordinate-debug loading retains the synchronous path.

Efficient scalability observations (cold / reload total; largest main-thread span):
1 fixture: 0.16 / 0.17 s, about 9 ms; 100 fixtures: 6.0 / 6.2 s, 221 / 184 ms;
250 fixtures: 15.6 / 16.0 s, 627 / 463 ms. Counts remain 50/5,000/12,500 physical
outputs and 1/100/250 actual aggregate shafts. Native classifier allocations for
1/20/100/250 fixtures were 1,056/21,776/114,614/288,632, showing generation-local
work rather than persistent growth. The picking-body capacity is 65,536; the old
10,240 default could not retain 12,500 existing per-mesh selection bodies.

Remaining bounded bottleneck: bulk setup payload and renderer manifest serialization
still execute on the main thread, reaching roughly 0.6 seconds at 12,500 outputs.
A separate paged setup-contract PR should address this; there is no claim of a hard
8 ms cap on individual engine/native operations. Member shafts are still allocated
before actual aggregate acceptance. Lazy shafts should be a separate resource-owner
change: keep physical anchors/lenses, publish accepted membership before shaft
allocation, recreate fallback shafts per renderer generation and replay held state
before readiness. Current shared Control Group binding requires existing shafts;
this PR preserves its tested lifecycle rather than partially replacing it.

Developer comparisons are centralized at setup boundaries:
`PERAVIZ_LOAD_TELEMETRY=1` emits bounded progress breadcrumbs and one final JSON summary;
`PERAVIZ_SETUP_REFERENCE_GEOMETRY=1` disables geometry templates;
`PERAVIZ_SETUP_REFERENCE_INDEXES=1` selects native/reference classification and
Godot descendant scans. They never enter canonical scene data or live frame loops.
Run `python3 tests/integration/benchmark_scene_setup.py --godot "$GODOT_BIN" --output work/setup.json`
for generated 1/20/100/250 cases (add `--reference --instances 20` for a bounded A/B).
Add `--rendered --instances 20` on a graphical machine for actual Forward+ loading,
first focused click and DMX-start observations (including cold/reload frame gaps).
Native and normal-import regressions compare exact ordered identities, transforms,
controls, optics, resources, groups and rejection reasons, including selected modes,
references, multiple wheels, unresolved authority, cancellation and scene revision.

## Current roadmap and evidence

The owner’s newer controlled Windows chase isolates the immediate bottleneck:

| Same chase; Pan/Tilt continuously moving | Owner-observed FPS |
| --- | ---: |
| Pan/Tilt + Color + Dimmer effects | ~24 |
| Pan/Tilt + Dimmer, Color effects stopped | ~46 |
| Pan/Tilt, Color and Wash Dimmer effects stopped | ~75 |

These are owner observations, not CI guarantees. The owner subsequently measured
no appreciable FPS improvement with the shared Control Group branch. This is not
a proven performance win: sharing one ShaderMaterial reduces parameter writes,
but does not batch 50 MeshInstance3D objects, submissions, overlapping transparent
surfaces or fragment workloads. The old fixture-wide wheel/gobo veto could also
suppress otherwise valid groups. It is now exact-output scoped; unresolved
ownership remains conservative. The real-import regression also exposed a second
veto: static per-Beam profile routes were being compared as independent Zoom
controls. Registry setup now separates those routes from actual selected-mode
Zoom authority. A normal MVR import proves the 50-member Control Group forms. Actual production membership is reported in one
startup summary. Pan/Tilt retains main’s normal transform ownership.

## Implemented first Control Group layer

`presentation/control_groups.*` derives setup-generation groups from the compiled
selected DMXMode. Immutable source-program identity proves Color input, DMX-byte,
ChannelFunction/ModeMaster and emitter/filter ownership; Color target IDs and
instantaneous values never establish equivalence. Dimmer/Zoom property ownership,
input order, optical profile, projected/emission scales and fixture scope must
match. Only open projected Wash/Spot outputs are eligible. Unproven wheel effects,
gobo ownership, ambiguous controls, unsupported profiles or missing actual renderer routes fall
back to individual presentation. Explicit realtime spotlights and debug beams
also retain the individual renderer path.

All canonical physical outputs and native values remain exact. Control Groups
still share dynamic shaft materials and source-compatible lens materials, but
are distinct from optical Render Groups. A separated two-cell source can share
one Control Group while retaining two INDIVIDUAL shafts. A compact pixel head can
have many Control Groups and one AGGREGATED shaft.

## First production Render Emitter Groups

Typed native `RenderEmitterGroup` records preserve inverse physical IDs and Control
Group IDs. `INDIVIDUAL` keeps existing presentation, `AGGREGATED` owns one Vector
Prism shaft, and `INSTANCED` is reserved. No aggregation is written into GDTF/MVR,
no physical IDs change and no selected DMXMode changes. Physical lenses remain
separate, including independently controlled pixels; lens glow is a later task.

Setup descriptors derive origins, directions, static local transforms and Axis
lineage from SceneModel. The anchor is the nearest mechanical ancestor, so normal
Pan/Tilt inheritance carries the aggregate. Reliable explicit BeamRadius, rigid
transforms, open Wash/Spot type, matching optical family/angle provenance and Zoom
authority, proven uniform Color-wheel transmission where present, and no relevant
gobo/spatial/temporal shaping dependency are required. Ambiguous
geometry, non-rigid scales, unsupported profiles/backends, explicit realtime
spotlights and debug beams use INDIVIDUAL presentation.

Centralized Peraviz heuristics in `AggregationPolicy` require at least 3 members,
direction spread at most 2 degrees, Beam/Field-angle differences at most 0.25
degrees, source-area/enclosing-aperture-area density at least 0.45, enclosing radius
at most 12 times the largest member radius, and axial depth within one member
radius. The area ratio uses the sum of squared reliable member radii divided by
the squared enclosing radius. Long bars, widely separated two-cell sources,
divergent emitters and different mechanical lineages stay individual. These are
presentation approximation thresholds, not GDTF rules; false negatives are safe.

Nominal projected flux fixes the static centroid and mean direction. The aperture
radius encloses every member origin plus its radius; nominal flux sums, while
BeamAngle/FieldAngle remain the compatible common profile. Origins never move
with animated pixel values. At setup all member shafts are made non-rendering;
only the aggregate shaft follows live visibility. Member anchors retain zero
open-light RID ownership, and the aggregate's anchor light has zero light energy
and cull mask. Surface footprint backends are not changed.

`RenderGroupProjection` retains POD member contributions and contiguous row sums.
Each changed member subtracts its previous contribution and adds its new one;
there is no per-frame membership rescan, allocation or SceneTree access. Physical
beam energy already includes projected flux scaling, Dimmer and physical Color
gain, so it supplies the color weight without applying flux/gain twice. Decode
boundary sRGB to linear light, accumulate `linear_rgb * physical_beam_energy`,
divide by total positive energy, then encode once for the existing shader API.
Sum existing perceptually scaled physical beam intensities and clamp to the
existing 0..50 visual range. Dark pixels add zero energy and cannot erase active
members. This is an explicit realtime optical approximation, not a change to
physical pixel state or photometry semantics.

The Godot boundary publishes exactly one renderer-sized PackedInt32Array of
row-index/mask pairs, one renderer-sized PackedFloat32Array of 12 scalars and one
valid count. Physical/group duplicate packed arrays are removed; borrowed arrays
are released before native writes, with no per-frame slices or per-row
Dictionaries. Prepared rows contain AGGREGATED or INDIVIDUAL render sources only.
For 20 compact 50-member heads, native state retains 1,000 physical outputs while
there are 20 shaft rows and 20 dirty rows for a shared dynamic tick.

Prepared lens material RIDs are separately bound at setup. Native **Godot boundary
code on the main thread** coalesces those cached RIDs and applies their exact
physical Color/emission values, avoiding physical lens rows in the shaft payload.
It never discovers nodes. Source-identical, single-pass lens appearances with
matching emission scale share a RID; different, overridden, multipass or unknown
static materials remain separate. Independent pixel lenses remain independent.
The native core itself remains Godot-free and trivially copyable where practical.

One `[peraviz-render-groups]` startup line separates native optical classification
from Godot binding rejection, with bounded reason counts. It reports canonical and
projected outputs, candidate buckets (at least three compatible members), native
accepted groups, Godot accepted/rejected aggregates, final rows, aggregated members,
allocated/visible shafts, unique lens RIDs, renderer/settings, compact payload bytes,
`presentation_contract_revision=4` and the extension compilation timestamp.
`native_rejected_physical` counts disjoint physical fallback outcomes; Godot rejection
counts measure groups. `compatible_peers` includes singleton/undersized compatibility
buckets; specific lineage/Zoom/profile/direction splits are reported when observed
while classifying siblings. These are outcomes, not counts of every failed pairwise
comparison. Initial visible counts may be zero before DMX; the existing trace samples
current visibility at its report boundary, without a per-frame resource scan.

### Dynamic Color instrumentation

Opt-in tracing separates native Color input evaluation/cooking and final composition
(cumulative native stats), physical presentation, aggregate reduction, lens RID
submission, payload conversion and GDScript application (interval counters). Work
counts include physical Color candidates, affected/unchanged unique lens RIDs, actual
setters and shaft mutations. Existing viewport CPU/GPU measurements remain separate;
API submission timing does not measure asynchronous GPU completion, and overlapping
stage times must not be added together.

Earlier Linux Debug/headless generated tests measured about 2.142 ms/tick for Color
evaluation/cooking, 1.473 ms composition, 0.316 ms physical presentation, 0.246 ms
reduction and 0.430 ms GDScript application. A 60-tick lens-only comparison issued
1,200 versus 60,000 setters for 20 shared versus 1,000 independent RIDs. These are
illustrative synthetic CPU results, not Windows or GPU performance claims. The
trace-gated `PERAVIZ_DIAGNOSTIC_SKIP_LENS_WRITES=1` option remains available for
other workloads; it preserves physical state, is inactive trace-off and replays held
lens values on exit. The production evidence below has zero lens RIDs, so that
isolation is not the next owner test.

### Production wheel eligibility and efficient default

The owner's Windows revision-3 run confirmed 1,095 physical outputs, 1,075 projected
outputs, 1,095 control/render groups and zero native candidates. Native fallback
counts were 1,000 wheel dependencies, 23 projector dependencies, 20 emission-only,
16 axis-lineage and 36 compatible peers; Godot rejected no aggregates. During Color
activity the owner measured ~24–25 FPS, ~1,032 Color rows/applied frame, ~23,000 shaft
setters/s and ~12 ms GDScript application/frame; stopping Color gave ~74–75 FPS.
Native lens RID bindings/writes were zero. The all-wheel veto was an upstream blocker;
these measurements do not establish the entire CPU/GPU split or a new FPS improvement.

The subsequent revision-4 Windows run at `bd902d1` still had zero aggregates,
1,095 rows, and exactly 1,000 `wheel_missing_palette` rejections (~23 FPS with Color
active). Native compilation had incorrectly treated Base-level ColorMixReset and
ColorCalibrationMode as wheel owners through a broad Color-prefix check. The focused
correction uses parsed Color selection/motion identity and explicit Wheel references;
unlinked unsupported ColorEffects remains approximate. Missing references take priority
over approximation regardless of channel order. A generic 37-slot Basic-style regression
includes both Base controls, Spin, and unlinked FX, with a matching broken-link fallback
case. Geometry safeguards and live presentation policy are unchanged.

**Default policy:** compatible compact emitters contribute to one combined volumetric
shaft through their resolved physical Color/energy, even when colors differ. An
unsupported macro does not justify retaining fifty shafts when those shafts cannot
render it faithfully either. Classification is static selected-mode/setup data; entering
Spin/FX ranges never reclassifies groups or rebuilds their resources.

Keep four contracts distinct: canonical GDTF/DMX capabilities and physical identity;
implemented native evaluation; implemented visual presentation; and explicitly labeled
approximation. Canonical physical state, source programs, activation/ModeMaster, resource
ownership and inverse membership remain independent of shaft resolution. No grouping
or presentation approximation is written into GDTF/MVR.

The replacement native proof accepts exact fixture/output ownership, immutable source
and activation, valid uniform palette data and unambiguous function/slot mappings.
Control signatures include wheel source/palette/mode, snap/placement, exact ChannelSets
and retained unsupported FX source identity. Different RGB, pixel, ring or FX authority
splits Control Groups. Render Groups can still combine those independent contributions.
Media, unrecognized Slot payload, missing resources/ownership, gobo/projector dependencies
and genuine optical incompatibilities retain individual fallback. Known uniform Color-
wheel modes use the currently implemented resolved-color contract:

| Capability | Current native/display behavior | Compatible optical aggregation |
| --- | --- | --- |
| Seated Color selection | Exact supported slot transmission composed into physical RGB/gain | Allowed |
| Color-wheel Index | Existing adjacent-slot uniform color approximation; no spatial split display | Allowed as approximation |
| Spin / Random / Audio / other unsupported wheel modes | Existing deterministic first-palette-slot display; no faithful temporal phase | Allowed as approximation |
| ColorEffects without an evaluator | Preserve source bytes/ranges/activation; first-slot Color when linked, otherwise unchanged base Color | Allowed as approximation |
| Supported spatial/gobo/projector presentation | Existing distinct spatial resource/ownership contract | Individual fallback |

Unsupported effects remain unsupported: sharing their resolved approximation neither
implements animation nor claims phase/FX fidelity. NoFeature removes the wheel layer
and restores held base Color. Native diagnostics retain explicit unsupported-effect
messages; the startup summary adds `native_approximate_projected_color_outputs` and
presentation revision 4. Uniform-slot proof is setup-only Peraviz data, defaults absent
after semantic-only decoding, and does not expand GDTF capability coverage.

Normal-import tests verify twenty generated Basic-style sources with selection plus
potentially active Spin/FX ranges: **1,000 physical outputs → 20 render rows and actual
combined shafts**, with member shafts hidden. Independently authored 14/16/20-ring
geometry resolves through native SceneModel transforms to ~0.142 m enclosure, ~0.80
density and ~7.89 radius ratio while retaining 28°/43.75° Beam/Field angles. Tests cover
live supported selection, exact Color/gain and slot metadata, independently addressed
pixels/rings, real existing lens-material bindings, Dimmer/wheel blackout, CTC, Zoom,
Pan/Tilt, mode/renderer replacement and persistent aggregate resources across Spin/FX.
No private assets or fixture-model conditions are included.

Physical lens detail and volumetric shaft resolution remain independent. Existing
compatible lens sharing and independent material state are preserved; a future lens
visualizer may expose each LED while one shaft combines their contributions. A future
spatial fidelity renderer can be more expensive and use a separate capability contract.
This PR adds neither lens visualization nor a quality UI, missing effect evaluation,
threads, MultiMesh or GPU compute.

Owner validation requires one rebuilt normal trace-off GUI run of the reference MVR
and chase: copy `[peraviz-render-groups]` (revision 4), record Color-active and stopped
FPS, and compare native candidates/accepted groups with actual final rows. If all twenty
eligible heads aggregate and other outputs remain individual, ~115 rows is a conditional
expectation, not a guarantee or a policy threshold. Real activation and Windows FPS
still require owner measurement; automated tests qualify this change for GUI validation.

MultiMesh, LOD and C++ threading remain deferred. Future high-count INSTANCED
buffer generation can use contiguous native buffers, optionally prepared in C++,
then one `RenderingServer.multimesh_set_buffer()` submission. No worker thread
may access SceneTree nodes. The broader Render Group proposals below remain
future work beyond this first compact-source implementation.

## Core rule: authoritative semantics and presentation

Peraviz must keep the selected GDTF DMXMode, MVR scene data, and live DMX state authoritative. Rendering optimizations may use a coarser representation than the physical GDTF geometry only when they preserve the observable result for the current control topology. These optimizations are Peraviz presentation logic, not part of GDTF or MVR, and must remain clearly separated and documented.

> Semantic granularity is determined by the selected GDTF DMXMode. Render granularity may be coarser when the result is equivalent and the underlying physical and control identities are preserved.

Peraviz must never delete or reinterpret independently controllable GDTF emitters merely to improve performance.

## Historical evidence before foundation stabilization

The canonical Windows test uses:

- Godot 4.7.1 stable with Forward+;
- an NVIDIA RTX 3070;
- 82 fixtures;
- live Art-Net from grandMA3 on the same computer; and
- Vector Gobo Prism as the visual reference.

Before live DMX, the scene can reach roughly 75 FPS despite containing several million primitives. Under live DMX, the application can fall to roughly 2–5 FPS with process times in the hundreds of milliseconds. The visible sub-second DMX latency therefore appears mainly as main-thread/application throughput collapse rather than intentional buffering.

Important observations are:

- Vector Prism can remain very slow with only about seven real-time `SpotLight3D` nodes.
- Steady-state beam topology rebuilds are frequently zero.
- Removing expensive performance tracing does not remove the visible latency.
- Raw polygon count, native volumetric spotlights, and diagnostic tracing are therefore not sufficient explanations for the current bottleneck.

The investigation has found approximately:

- 95 native Dimmer targets;
- 1,095 physical output records;
- 1,095 unique emitter anchors;
- fan-out with a minimum of 1, median of 1, and maximum of 51; and
- 1,032 `EmitterColor` rows per applied visual frame in the canonical live test.

The investigation at that point aimed to prove whether the approximately 1,032 color updates genuinely result from shared controls fanning out to many physical Beam geometries or from an over-dirty, identity, or indexing defect.

## MAC Quantum Wash: why 51 outputs appear

The MAC Quantum Wash case is a useful architectural reference. The tested GDTF appears to expose 50 projected `Beam` geometries for the wash LEDs and one additional `AuraPlate` geometry. The Aura is emission-only (`BeamType=None`) and is not a master or combined projected wash Beam. This explains why Peraviz can discover 51 physical output records for one fixture.

The number of physical GDTF geometries is not necessarily the number of independent dynamic states that should be calculated or the number of expensive optical presentations that must be rendered. The selected DMXMode remains authoritative:

- In a simple or global mode, many physical LED or Beam geometries may share the same Dimmer, Color, Zoom, and transform authority.
- In a more detailed mode, subsets such as rings or zones may have independent control.
- In a truly pixel-addressable mode, individual emitters may have independent controls.

No fixture-name-specific exception should be required.

## Proposed native architecture

Peraviz should add an explicit grouping layer in native C++:

```text
GDTF physical emitters
        |
        v
Control Groups
        |
        v
Render Groups
        |
        +--> AGGREGATED
        +--> INSTANCED
        +--> INDIVIDUAL
```

### Physical outputs

Physical outputs preserve complete GDTF identity and geometry. They remain available for correct GDTF interpretation, independently addressable modes, lens appearance, diagnostics, picking if required, and reverting an optimized representation to detailed presentation.

Physical outputs are never discarded merely because several currently share the same controls.

### Control Groups

Control Groups should be calculated for the selected DMXMode from control authority, not from instantaneous DMX values. Two physical Beam outputs may share a Control Group only when their relevant dynamic authorities are equivalent. The control signature should eventually include, where implemented:

- Dimmer authority and source;
- Color sources and color wheels;
- Zoom;
- Focus;
- Frost;
- Iris;
- shutter and strobe;
- gobo selection;
- gobo indexed and continuous rotation;
- prism;
- Pan, Tilt, and Axis transform lineage; and
- other beam-shaping controls.

Equal current RGB values are insufficient. Equivalent control topology in the selected DMXMode is the relevant fact.

### Render Groups

A Control Group may still be unsuitable for one aggregate optical source if its members are spatially distributed. Render Groups use one of these presentation classes:

- **AGGREGATED:** Several physical emitters are represented by one optical source. A typical case is a compact multi-LED moving-head wash with near-parallel directions, the same Pan/Tilt ancestry, compatible optics, and the same control signature.
- **INSTANCED:** Several physical emitters share state but must remain spatially separate. A long pixel bar with global control is a typical case and a candidate for MultiMesh or RenderingServer batching.
- **INDIVIDUAL:** Emitters have genuinely independent controls or incompatible presentation.

## Quantum Wash target behavior

For a Quantum Wash-like fixture in a simple or global mode, the desired presentation is approximately:

```text
50 physical wash Beam geometries
        |
        +--> preserve 50 physical lens appearances
        |
        +--> one shared main control state
        |
        +--> one aggregated optical presentation
                - one volumetric shaft
                - one surface-light approximation
                - one aggregate optical aperture
```

The Aura remains independent and emission-only. In a more detailed mode, the same physical fixture may naturally resolve to several groups, such as Outer ring, Middle ring, Center ring, and Aura. The selected GDTF DMXMode control graph, not the fixture model name, must determine the exact grouping. Groups remain individual in a truly individual pixel mode.

## Aggregate optical approximation

The aggregate source is a deterministic Peraviz presentation approximation. For physical emitters `i`, the aggregate origin is the luminous-flux-weighted centroid:

```text
origin = sum(position_i * flux_i) / sum(flux_i)
```

The aggregate direction is:

```text
direction = normalize(sum(direction_i * flux_i))
```

Aggregation requires sufficiently compatible directions. Aggregate luminous flux is:

```text
aggregate_flux = sum(flux_i)
```

Emitter count increases total flux; it does not multiply Beam Angle. The effective aperture is:

```text
effective_aperture_radius =
    max(distance(lens_center_i, aggregate_center) + lens_radius_i)
```

If all members share a compatible profile, the aggregate uses the common Beam and Field angles. It does not multiply either angle by emitter count.

Aggregation is stricter for gobos and shaping. Members may share one aggregate optical presentation only when relevant state is compatible, including gobo selection and asset, index or rotation, Zoom, Focus, direction, aperture, Prism, Frost, Iris, and shaping where implemented. Otherwise, the group must split.

## Grouping before MultiMesh

MultiMesh optimizes how instances are submitted and rendered. It does not determine whether every expensive optical source is necessary. The preferred order is:

```text
GROUPING FIRST
    |
reduce about 1,000 physical projected outputs to perhaps tens of optical presentations
    |
BATCHING SECOND
    |
use MultiMesh or RenderingServer for remaining real instances
```

If twenty Quantum Wash fixtures each expose 50 projected LEDs, grouping could theoretically reduce about 1,000 projected wash shafts to about 20 main aggregate shafts in a simple or global mode.

## Long-term presentation pipeline

The preferred target architecture is:

```text
Art-Net / sACN
      |
native C++ GDTF/DMX semantic runtime
      |
resolved physical state
      |
Control Groups / Render Groups
      |
compact contiguous presentation state
      |
RenderingServer / MultiMesh / batched GPU resources
      |
Godot rendering
```

Avoid this high-volume path where practical:

```text
C++ -> GDScript -> Dictionary -> Node/meta -> shader/light mutation x1000
```

C++ owns high-volume semantic and state computation. Godot owns visual presentation.

## Renderer conclusions

### Vector Gobo Prism

Vector Gobo Prism remains the current visual and reference implementation. It produces the best current gobo shaft, but shaft and footprint mapping remain misaligned. The eventual correction must establish one coordinate contract for the optical centerline, static orientation, X/Y mirror and parity, and physical gobo angle. It must not use fixture-specific offsets.

### Shader Beam Proxy

The current experimental proxy is not yet the intended Unreal-style solution. It uses transverse geometric slices or disks and changes quality by discarding some slices, which is not equivalent to volumetric shader ray integration.

The intended replacement uses:

- one closed low-poly proxy volume;
- camera-ray integration or raymarching through it;
- bounded samples adaptive to Zoom and beam width;
- stable jitter or dither;
- scene-depth clipping;
- gobo sampling in the volume; and
- no gobo-shaped topology generation.

### Open and wash fast path

The CC0 Godot Spatial Light Shaft cone and depth-fade technique is worth evaluating as an inexpensive open-beam or wash renderer, distant LOD, or fallback when volumetric gobo detail is unnecessary.

### Shared Haze

Godot-native haze approaches remain diagnostic and research modes. At the current scale, they are unsuitable as the primary architecture because native fog resolution is insufficient for crisp shafts at large ranges without high cost, and roughly 1,000 real spotlights can exceed the normal Forward+ clustered-light budget. Grouping may later make native haze viable for a much smaller number of aggregate lights.

### Shaft, footprint, and lens separation

Preserve independent responsibilities:

```text
shaft presentation
surface footprint/projector
lens appearance
```

## Lens rendering

Physical lens appearance remains independent from shaft aggregation. A fixture may show all physical lenses while using one aggregate shaft. For a multi-LED wash, the target is:

```text
50 physical LED/lens appearances
1 aggregate volumetric wash shaft
1 aggregate surface-light approximation
```

Future lens presentation should apply the correct texture or mask, color, and Dimmer intensity without requiring one expensive projected light per visible lens.

## Color fan-out investigation

The native runtime already contains relevant-byte dirty tracking, affected-target evaluation, final-state comparison, and dirty-only visual-frame emission. The unexpected result is about 1,032 `EmitterColor` rows per applied visual frame. Before changing semantics, determine whether these are:

1. legitimate shared-control changes fanning out to many physical Beam targets;
2. incorrect dirty dependency or fan-out;
3. duplicate native target registration;
4. unstable color composition or epsilon behavior; or
5. a mixture of these causes.

If the fan-out is legitimate, physical GDTF targets must not be collapsed semantically. The optimization belongs in grouped and batched presentation.

## Performance trace policy

`--peraviz-perf-trace` remains opt-in. Trace-off measures actual product performance, including visible latency, FPS, responsiveness, and cheap process metrics. Trace-on diagnoses causes through section and domain rows, native dirty fan-out, physical-output commits, signature skips, beam, light, and material writes, and presentation ownership.

Tracing must never participate in renderer correctness. Diagnostic counters, SceneTree scans, temporary Dictionaries, and per-row clocks do not belong in the production hot path unless required. See [Live render latency diagnostics](live-render-latency-diagnostics.md) for the current trace contract and reproduction procedure.

## Historical phase labels and deferred proposals

These original phase labels are retained as investigation history, not the current
execution order. The consolidated roadmap above supersedes their numbering:
independent-output aperture batching must be proven before beam batching and
later grouping. The next active workstream is visual correctness.


### Historical Phase 1: live apply and dirty investigation

The earlier `codex/optimize-live-dmx-render-apply-path` investigation used these merge conditions:

- CI is green.
- Godot is warning-clean.
- Trace-off uses the true production fast path.
- Renderer correctness does not depend on diagnostic counters.
- The approximately 1,032 `EmitterColor` rows per frame are explained.
- Whether 95 controls fanning out to 1,095 physical outputs is legitimate is established.
- GDTF and MVR semantics remain intact.

### Historical Phase A2: sustained-playback stability baseline

Before implementing grouping, audit progressive growth, retire stale lifecycle
state, and compare bounded interval latency with CPU/GPU render times on the
canonical machine. The [Phase A2 audit](phase-a2-stability-audit.md) records the
bounded structures, concrete diagnostic/lifecycle fixes and deterministic soak
regressions. The [latency diagnostics](live-render-latency-diagnostics.md) define
the trace and exact production/diagnostic A/B commands. That investigation did not attribute the slowdown to a proven cause. The later
dense foundation eliminates the progressive collapse in the current owner-run
baseline; it does not solve renderer scalability.

### Deferred historical Phase 2 proposal: RenderEmitterGrouping

If the high fan-out is legitimate:

- derive Control Groups from selected GDTF DMXMode authority;
- derive Render Groups from control, spatial, and optical compatibility;
- implement `AGGREGATED`, `INSTANCED`, and `INDIVIDUAL` classes;
- preserve inverse mapping from render-group IDs to physical-output IDs;
- begin with projected wash and open-beam cases;
- do not hard-code fixture names; and
- repeat the canonical Quantum Wash benchmark immediately.

### Deferred historical Phase 3 proposal: batch instances

For `INSTANCED` groups and truly independent outputs:

- publish compact C++ presentation buffers;
- use RenderingServer or MultiMesh;
- avoid per-output GDScript and Node mutation where practical;
- batch open beams aggressively; and
- group gobo beams by a compatible texture and resource strategy.

### Deferred historical Phase 4 proposal: Shader Beam Proxy

Replace the slice or disk proxy with the intended Unreal-style volume integration.

### Deferred historical Phase 5 proposal: LOD and quality

- screen-size and distance LOD;
- a cheap open-beam shell at distance;
- adaptive volumetric samples;
- a useful maximum beam length;
- frustum and visibility culling;
- Focus, Frost, and soft edges; and
- lens texture and mask improvements.

### Separate visual correction

Correct Vector Prism beam and footprint coordinate alignment after the performance work is stable unless it becomes a prerequisite for the new presentation architecture.

## Merge criteria for the performance work

A reasonable merge checkpoint does not require solving every renderer issue. The work is mergeable when:

- GitHub Actions is green;
- startup has no new warnings or errors;
- trace-off remains the production default;
- performance changes do not alter GDTF or DMX semantic behavior;
- native target ownership remains correct;
- held state rehydrates correctly after presentation changes;
- diagnostic counters are separated from correctness;
- observed high fan-out is explained and documented; and
- larger remaining architecture work is explicitly deferred.

## Decisions to preserve

1. Never hard-code Quantum Wash or another fixture model for performance.
2. Use the selected GDTF DMXMode to determine semantic control granularity.
3. Preserve every physical GDTF emitter internally.
4. Allow Peraviz-specific render aggregation only when presentation-equivalent.
5. Prefer Control Group to Render Group over instantaneous-value grouping.
6. Require spatial and optical compatibility before reducing several emitters to one optical source.
7. Keep physical lens appearance independent from expensive shaft count.
8. Prove batching with about 1,000 genuinely independent outputs before using grouping as an additional optimization.
9. Prefer MultiMesh or RenderingServer for remaining high-count instances.
10. Keep high-volume computation in C++ and presentation in Godot.
11. Keep Vector Prism as the reference until a replacement proves better.
12. Use real shader ray integration, not geometric slices, for the future Shader Beam Proxy.
13. Keep Shared Haze diagnostic until aggregate real-light counts become reasonable.
14. Use trace-off to measure product performance and trace-on to diagnose causes.
15. Never silently change official GDTF, MVR, or DMX behavior for performance.

## Quantum Wash acceptance case

Use the tested Quantum Wash scene as the first end-to-end acceptance case for `RenderEmitterGrouping`. The test must prove that:

- all 50 physical wash Beam geometries remain known internally;
- the Aura remains a separate emission-only output;
- a simple or global mode resolves to the minimum safe optical Render Groups;
- detailed modes split according to the selected GDTF DMXMode control graph;
- no fixture-name exception is used;
- lens appearance can remain physically detailed;
- aggregate flux, aperture, and direction are deterministic;
- changing to an independently controlled mode does not lose physical capability; and
- live DMX latency and FPS improve measurably.

Then generalize with fixtures whose emitters are spatially distributed and must remain `INSTANCED` rather than `AGGREGATED`.

### Aperture continuity

Emitter discovery samples Beam-owned mesh geometry on light creation. The
native optical manifest resolves the source/default/measurement choice once
per light. Installation uses the same cached aperture for individual and
shared Vector Prism paths. Native groups that disagree with a member's
resolved radius use the existing individual fallback before publishing the
render rows. Dimmer/Color do not invoke measurement, regroup render rows, or
create a new normalized mesh. Zoom still changes only parametric support.

Open Wash, PC and Fresnel at nonzero intersection width use one opaque depth
sample. A vertex varying projects the reconstructed depth difference onto
the optical axis. The near-aperture branch limits its fragment work to a
short region. Optional aperture inspection is scoped to an explicit fixture
UUID and can leave native admission enabled.
