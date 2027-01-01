# Peraviz runtime architecture

This document is the source of truth for the active runtime. The [GDTF support matrix](gdtf-support-matrix.md) defines semantic coverage; focused renderer documents define presentation details.

## Ownership

Native C++ owns MVR/GDTF parsing, selected-mode semantic compilation, fixture patch and DMX source programs, physical-value evaluation, target-oriented state, dirty detection, and render-ready frame assembly. The compiled setup model is `CompiledRuntimeScene`.

Godot owns scene construction, interaction, UI, setup-time renderer resources, and mutation of cached renderer targets. `NativeRendererTargetRegistry` maps stable native component and render-target IDs to Godot objects. Native workers never modify scene nodes; main-thread GDExtension presentation may mutate cached renderer nodes. C++ is the simulation and calculation
core; Godot is the presentation engine. Native dependency evaluation,
physical composition and Render Group reduction connect directly to compact
presentation snapshots. Godot must not shuttle physical-state buffers between
native calculation stages. Parallel evaluation and race resolution
belong in C++; no Godot worker threads are introduced.

Scene import uses one owned native preparation task for archive/XML work, immutable
geometry expansion, selected-mode compilation and Control/Render Group classification.
Generation-scoped geometry templates retain model leases and rebind UUIDs/keys per
instance; scene replacement retires them. Setup indexes follow actual fixture/resource
ownership. Godot transfers the completed data, builds nodes/targets in frame-budgeted
batches. Setup derives inherited 3DS winding from validated native shells before
model creation, then retains the existing attachment/repair order. Exact-path 3DS
albedo images share one immutable, scene-owned texture cache; retirement clears it.
Runtime glTF retains PackedScene prototypes and independent instances. Built-in
placeholder materials are constructed directly in their final independent state;
no per-owner prototype deep copy or temporary culling variant is needed. The
[placeholder investigation](mvr-placeholder-material-performance.md) records its
separate timing, graphical equivalence and setup ownership boundary.
Renderer target/material/group installation is a single main-thread
transaction, matching main’s publication order: no rendering turn consumes
individual resources before their final sharing/aggregate bindings. CPU preparation
is already complete. This transaction is not subject to the 8 ms construction
budget; its wall time is recorded separately. Initial light defaults yield, and
the contextual inspector reuses one selected-object view without allocating
per-fixture property rows; scene publication builds lightweight explorer TreeItems.
The completed scene activates adaptive batches of 64–256 visual instances (with
a soft 4 ms submission slice that may stop earlier) per rendered batch
behind an opaque modal shield before its removal. This avoids exposing the whole
hidden scene to the graphics backend in one frame and restores exact local
visibility, transforms and resource identity; cancellation hides the retired
generation before restoring its local flags. Final readiness waits for three
render-server `frame_post_draw` acknowledgments, with a process-frame fallback
only in headless mode. These signals are not GPU fences. Activation counts alone
do not establish readiness. While hidden/minimized, readiness explicitly defers;
a drawable window missing acknowledgments for 15 seconds fails and retires the
generation. The coordinator propagates failure and keeps DMX gated through resource
diagnostics/publication; failed imports remain gated until a later successful load.
This watchdog cannot interrupt a blocked engine/driver call. Phase text reports
native preparation through an atomic token and Godot setup on the main thread.
PVZ opening restores saved visual settings and the universe offset after retiring the
old scene and before constructing the new resources. Receiver startup and original
PVZ preference publication finish inside the same loading generation; no visual
restoration runs after its summary. Bulk visual scalar changes defer per-member
dense rebinding and commit one global group rebuild with held-state replay.
The loading indicator gates edits and DMX application against partial targets. Cancellation drains the task and clears
partial resources; native code never mutates the SceneTree from that task.

Legacy fixture bindings and Godot-side semantic helpers remain in limited compatibility, inspection, or transitional areas. They are not authoritative for native-supported live attributes.

GDTF source model detail is selected during native preparation; exact selected
archive identity and quality accompany setup metadata. An independent default-on
Godot LOD path derives and caches bounded opaque static 3DS/glTF fixture-casing resources at
setup, after reflection repair. Optical/shared-special resources, animated scenes, scenery and
picking stay original; retirement clears the generation cache. Settings → Geometry
offers immediate exact-source/automatic comparison and an on-demand coverage report. See
[source detail and runtime LOD](rendering-performance-architecture.md#gdtf-source-detail-and-bounded-runtime-lod-2026-10-28)
for eligibility, fallback policy, budgets and measured limits.

The [native addressing contract](gdtf-support-matrix.md#mvrgdtf-import-and-native-addressing)
retains all typed MVR patch entries in `SceneModel::FixturePatch`; scalar universe/address
fields project primary break 0 for compatibility only. Selected-mode GDTF templates
expand source programs/components per qualified reference path once at setup, resolving
same-instance/common-ancestor ModeMaster links. Effective GDTF break/ordered byte offsets
resolve against MVR entries before the existing packed runtime contract is installed.
Unresolved fixtures publish bounded diagnostics and retain graphical geometry. No new
playback cache, worker ownership, Godot DMX semantics or packed/PVZ format is introduced.
Fixture-type templates and immutable assets remain shared; derived routing lists belong
to their existing scene generation and retire with it.

## Setup and playback contracts

Structural setup occurs before live playback. The loader and compiler install fixture instances, patch records, ordered DMX byte sources, property contributors, stable component/render-target IDs, renderer manifests, Beam profiles, wheel resources, and gobo resources. Godot builds and caches the corresponding target records and reusable materials, meshes, textures, and nodes.

The versioned compiled setup payload is encoded and decoded by the shared native `CompiledRuntimeScene` codec. The codec owns field order, version-specific strides, complete cursor validation, and deterministic rejection of truncated or trailing payloads; Godot wrappers only convert packed array containers.

Setup contract 12 uses the existing reserved fixture integer as a Pan/Tilt
inversion mask (bits 0/1). Versions 1–11 decode with no inversion; optional XML
presence stays in the canonical document, outside the live numeric contract.
Consumer-local mechanical mapping never mutates shared source results.

Setup contract 11 adds parent-domain variable shutter timing intervals and an explicit
additional typed-mode activation source. The decoder retains older constant-timing
payloads and rejects truncated/invalid new timing records. Authority signatures include
the complete timing definition and both activation roots; either root invalidates the
existing source graph without new transport state or per-flash source work.
Setup contract 10 adds compiler-classified per-Beam implicit RGB intensity authority
in color-target flags; numeric setup does not carry the geometry paths needed to
recompute it. See [additive intensity lifecycle](native-dense-presentation-state.md#additive-emitters-without-dimmer).
Contract 9 retains typed shutter bindings and adds dynamic mode-range guards and distinct mode activation identities (older versions remain decodable).
Setup v14 introduced wheel travel timing and shortcut policy. Visual protocol 2.7
extends WheelSelection to eight integers and fifteen floats. The appended
fields hold a zero-based layer and two linear RGB correction vectors.
Native playback schedules moving wheels on the existing presentation clock.
Source activation follows range and master changes, including master-only
publications. Held replay restores both aggregate and spatial values.
See [physical color wheels](physical-color-wheels.md) for grouping and limits.

Visual protocol 2.6 extends `ShutterState` section 16: ten integer identity/mode/revision/activation/authority/seed
fields and seven float timing/publication fields. Legacy `TemporalOutput` and normalized
strobe fields remain diagnostic-only; they are not an alternative semantic authority.

Live playback submits relevant universe snapshots to the native runtime. It does not rebuild setup dictionaries or discover semantic ownership per frame. Native processing coalesces input, filters unchanged relevant slots, evaluates active `ChannelFunction` ranges, updates target-oriented state, and publishes only dirty renderer data.

### Persistent shutter presentation

The [temporal performance audit](temporal-presentation-performance-audit.md) records
measured baseline/candidate fan-out, exact consumer/submission counters and
regression/Windows validation contracts. Temporal CPU profiling follows the
existing opt-in performance trace flag.

At setup compilation, shutter ChannelSets without physical overrides project the
parent function's mapping onto their inclusive DMX bounds. Explicit physical intervals
remain local. Existing bindings and setup serialization carry the resulting endpoints;
no extra live mapping state or evaluator is introduced.

The existing native source/activation graph evaluates shutter parameters only when
relevant DMX bytes change. Shutter authorities can bind explicitly routed mode, frequency
and duration dependencies across held universes through the same compiled input graph;
no additional DMX state or presentation evaluator is introduced. No flash creates a native snapshot or re-evaluates a source.
The main-thread native presentation owner maps the publication clock once to a steady
clock, retains phase independently of renderer resources, and samples only active or
invalidated temporal authorities, broadcasting cached envelopes through indexed physical routes. An injectable clock supports numerical tests without sleeps.
Identical states do not reset phase; renderer rebind/suppression replays current envelopes,
and scene-generation retirement clears temporal state and weak resource routes.

An indexed CPU path was selected over shader-time evaluation: StandardMaterial lens
energy, MultiMesh lens alpha, Custom footprint energy and reference light energy all
need the same envelope. A shader-only shaft path would leave these consumers inconsistent
or require a second evaluator. Cached handles, reused arrays, coalesced material RIDs
and dirty MultiMesh batches avoid per-flash resources and per-output GDScript dictionaries.
Steady states do not repeatedly write renderer state; scenes without shutter have an
early-return presentation call. Canonical physical values and visual gain controls remain
independent. A cold exact-signature interner identifies fixture-local controls using compiled
instance-qualified source programs, numbered layer, function ranges, ModeMaster/activation
context and declared waveform/timing. Physical target IDs only route members; neither
current values nor hashed equality establish shared control. Random seeds include that
control signature and effective byte/activation routes, plus activation revision/event
index during sampling. Frequency edits preserve event position. Shared ancestors sample
once; independently controlled cells/banks and intentionally co-patched fixtures remain
independent. Scene retirement clears the authority pool and physical routes together.

Render/Control Group proofs use the same signature, retaining all optical, mechanical,
Color/Dimmer, Zoom and projector restrictions. A shared Random control can aggregate;
independent controls fall back at setup, never per flash. The aggregate shaft and separate
lens/footprint consumers use the same envelope. Group membership alone no longer excludes
simple lenses from MultiMesh; existing optical/material/ownership and spatial-batch admission
remain authoritative. Opt-in shutter diagnostics add authority ID/member count, native
aggregation eligibility/reason and actual renderer grouping/rejections.

The generated production-import probe samples 240 explicit 120 Hz timestamps. Reference
is `18f4589`; after values include shared-authority pooling and eligible grouped lens batching:

| Layout | Authorities before → after | Aggregate / individual shafts before → after | GPU lenses before → after | Waveforms before → after | Native total µs before → after |
| --- | ---: | --- | ---: | ---: | ---: |
| 32 common | 32 → 1 | 0/32 → 1/0 | 26 → 26 | 7,680 → 240 | 2,385 → 648 |
| 32 independent | 32 → 32 | 0/32 → 0/32 | 26 → 26 | 7,680 → 7,680 | 2,448 → 2,702 |
| 128 common | 128 → 1 | 0/128 → 1/0 | 128 → 128 | 30,720 → 240 | 9,068 → 1,981 |
| 128 / four banks | 128 → 4 | 0/128 → 4/0 | 104 → 104 | 30,720 → 960 | 9,128 → 1,966 |

These are illustrative Linux headless CPU measurements, not GPU/FPS results or timing
thresholds. Physical lens/footprint writes still scale with changed members; waveform
sampling and aggregate shaft writes scale with controls. All cases retain zero hold-time
source evaluations, renderer rebuilds and shaft-material growth. Spatial minimum-batch
rules can retain material fallback (e.g. the compact 32/four-bank layout); grouping does
not override these checks. Named counters do not count every RenderingServer call.
The optional Forward+/Vulkan pixel probe is skipped without a rendering device.

## Active data flow

```text
MVR patch + selected GDTF DMX mode
  -> native parser-owned fixture model
  -> CompiledRuntimeScene with stable IDs and source programs
  -> submitted DMX universe snapshots
  -> native range/physical evaluation and target state
  -> dirty SectionedVisualFrame
  -> Godot section applier
  -> cached renderer targets and resources
```

`SectionedVisualFrame` contains descriptors plus separate integer and float payloads. IDs, masks, modes, revisions, and indices remain integers; physical and renderer scalars remain floats. Sections are enabled by installed capabilities rather than forced into a universal fixture row. Godot consumes the newest completed frame and dispatches each section to its domain applier.

Dimmer state is render-target-oriented, Pan/Tilt state is component-oriented, and color, BeamOptics, wheel, and gobo output is associated with exact Beam targets. Repeated targets therefore do not collapse into one fixture-wide value.

## Compiled evaluation and native scheduling

Scene installation derives compact source/activation/consumer adjacency from the
existing selected-mode programs. Changed DMX offsets nominate only reachable domain
programs and optical layers. Instance-local workspaces cache decoded scalar values
until their own bytes change and share a complete ModeMaster activation result
within each relevant update. Declaration order, weighted/range interpretation and
temporal gobo state retain their existing owners. Selected-mode/content keys intern
immutable scalar mappings; patch addresses, source IDs, canonical targets and caches
remain independent. Scheduling does not add a second setup representation.
See the [current performance roadmap](performance-foundation.md#compiled-evaluation-graph-phase-1)
for ownership limits, counters and a bounded reference comparison.

Large independent scenes use `AsyncPresentationPipeline`: the main thread
submits stable latest-state input banks and polls completed immutable snapshots.
One native coordinator owns the same moved physical state and compiled workspace.
`ParallelEvaluationPrefetch` runs disjoint source decoding and Color input/cooking
ranges through a bounded persistent C++ pool. Worker slots contain numeric scratch,
not authoritative state. The coordinator commits source warnings, properties,
activation, ordered Color/wheel maps and physical/reduction deltas in canonical
order. Cross-universe target writes remain ordered. Workers never call Godot.

Three input banks coalesce complete latest universe values; two output banks retain
ordered completed deltas, including one result waiting natively if Godot has not
consumed the preceding result. No unread delta is overwritten. Main-thread acquire
and release use atomic handoff without a worker wait. Input submission and polling
are separate, including frames with no new packets or a stopped stream. Godot packs
only accepted final render rows and independent domains and applies cached lens
RIDs. Its displayed physical-value cache is derived presentation data, not a second
simulation owner. Scene/schema/binding identities gate publication. Explicit setup,
renderer/diagnostic transitions and shutdown invalidate publication before joining
and retiring borrowed definitions; ordinary presentation never joins.

Small or heavily shared workloads retain the serial transaction. Eligible gobo scenes
publish typed selection and rotation rows from the coordinator. Completed-bank age
is included when presenting motion. Held replay restores both domains. See the
[adaptive evaluation comparison](performance-foundation.md#adaptive-native-parallel-evaluation)
for policy, measurements and remaining domains.

Project-level three-mode [Auto Span routing](dmx-auto-span.md) uses transient native
setup occupancy and an exact policy/offset preparation cache key. It retains one Color target
owner while setup-bound ordered byte views read every contributing physical held
universe. Sparse physical byte dependencies schedule one composition per target
per native cycle; receiver subscriptions retain exact physical universe/slot identity.

## Native dense presentation state

The [performance foundation](performance-foundation.md) remains the baseline;
renderer scalability is still open. Owner observations on Windows 4.7.1 Forward+
after PR #109 are approximately 75 FPS with active DMX; V-Sync may limit this observation.
Those observations do not attribute the remaining cost or predict this change's FPS.

Production calls `PeravizPresentationState.consume_runtime()` once per logical
update. `DirectPresentationPipeline` connects native selected-mode evaluation,
`DensePresentationState` composition and `RenderGroupProjection` reduction using
borrowed, reusable C++ section buffers. Intensity, Color and BeamOptics scalars
never cross into Godot for further calculation. The sole authoritative physical
presentation state remains in `DensePresentationState`; worker jobs own only
scratch. Godot receives final renderer deltas and independent sectioned Pan/Tilt,
wheel, gobo and temporal updates. Schema and binding generations are checked
before consuming pending DMX. Independent domains finish before script fallback shafts; native dynamic shaft writes are transform-independent and consume the same accepted generation.
The explicit packed `compose()` API remains for reference tests and cold held-state
replay; live playback uses the direct transaction.

Godot keeps physical lenses and fallback objects. Compatible controls retain
shared shaft/lens material ownership in Control Groups. Canonical outputs, selected-mode
ownership, physical native state and normal Pan/Tilt transforms remain exact;
compact-source native Render Emitter Groups now accumulate physical members into
AGGREGATED or INDIVIDUAL shaft rows. Exactly one renderer-sized integer/float
payload pair crosses to Godot. Main-thread native Godot glue updates cached lens
RIDs from exact physical values, separately from optical shaft mixing. Compatible
independent opaque lenses now use the bounded MultiMesh path described below;
volumetric shafts retain their reference rendering. Large independent Vector Prism scenes now use the exact native main-thread batch described below. See [dense presentation state](native-dense-presentation-state.md)
for ownership, remaining allocations, stage telemetry and the exact Windows A/B.

Vector Prism optionally samples one shared world-space Fake Smoke density field.
An application-owned presentation controller updates shader globals only on settings
changes; native simulation, Render Groups, optics, footprints and lenses are unchanged.
See [Fake Smoke phase 1](rendering-performance-architecture.md#shared-fake-smoke--vector-prism-phase-1-2026-10-28)
for approximation, lifetime and graphical comparison.

## Independent emitter presentation, phase 1

`NativeBeamBindings` applies final native render rows directly to weak, indexed
MeshInstance3D handles on Godot's main thread. It uses the same Vector Prism mesh,
material, instance uniforms, Node visibility and ancestor transforms. Native
serial and completed-async publication share this consumer. The cache holds only
last-applied renderer signatures, never physical lighting authority. Packed final
rows remain available for inspection; a reusable fallback-row index prefix means
GDScript iterates only unsupported rows, without per-row objects or dictionaries
for handled outputs. No physical values are sent back into C++ by scripts.

Cold admission requires at least 128 compatible individual rows, open Vector Prism
resources, no shared Control Group material, gobo/projector, debug or realtime
surface-light policy. The 115-row reference scene retains its existing renderer
loop. Zoom/topology always use the exact reference fallback and invalidate mutation
signatures before reuse. Scene/renderer/resource changes revoke weak bindings;
freed object IDs fail safely to fallback. Publication still requires current
schema/binding generations and never waits on workers during ordinary frames.
See the [bounded comparison](performance-foundation.md#independent-emitter-render-application-phase-1)
for the GPU-instancing decision, resource limits and measurement boundaries.

## GPU-instanced independent apertures, phase 1

`InstancedLensBatches` admits only Forward+ opaque, double-sided, single-surface
triangle lenses whose stored StandardMaterial options match the default PBR
reference (white albedo, metallic 0, roughness 1, specular 0.5, additive emission).
Textures, custom shaders/passes, transparency, skinned/morphed geometry, nondefault
render policy, physical light units, Control Groups and projector/gobo resources
retain individual lenses. A small shader implements that material slice; it does
not implement optical simulation or any Vector Prism shaft formula.

Setup partitions shared mesh/material-compatible outputs by nearest mechanical
Axis and 4 m local cells, with 8–64 instances per batch. Reflected, non-conformal or oversized geometry
falls back. Canonical nodes, collision/picking children, source meshes/materials
and target IDs remain intact. Only their draw layers are suppressed; a shared
batch material renders exact independent Color/emission through INSTANCE_CUSTOM.
Batch transforms inherit the same mechanical ancestor. Static geometry/resource
configuration changes use the existing cold rebind/refresh transaction.

`NativeLensBatches` borrows generation-checked MultiMesh RIDs and indexed physical
routes. Both serial and completed async publication update reusable 16-float
transform/custom buffers directly from native physical values, then submit each
changed batch once through `multimesh_set_buffer()` on the main thread. No
GDScript physical-value round trip, worker Godot calls or ordinary presentation
wait is introduced. Source visibility signals coalesce a native buffer flush,
including held/no-packet frames. Cold renderer/policy changes revoke routes before
freeing batch nodes, restore original draw layers and replay authoritative held
state. Diagnostic modes and unsupported backends use individual lenses. Original
lens resources are retained for exact fallback; this stage reduces submissions,
not their allocation. MultiMesh culling is per bounded batch, not per instance.
See the [measured comparison](performance-foundation.md#gpu-instanced-independent-apertures-phase-1).

## Aggregate member shaft lifetime

Native classification nominates provisional members before registry shaft creation.
The standard Vector Prism renderer exposes an immutable generation/resource
identity description without constructing member meshes or materials. Unknown
materials, gobo/projector resources and unsupported policies retain eager resources
and exact fallback. Final render layout acceptance checks physical membership,
anchors, optical/resource compatibility and selected-mode Zoom authority before
`AggregateShaftResources` confirms deferral. Canonical outputs, SpotLight anchors,
mechanical geometry, optical metadata and physical lenses remain installed.

The cold binding transaction now resolves render layout, reconciles actual shaft
allocation, installs Control Groups/lens sharing, and finally binds lens RIDs.
Deferred Control Groups retain their native control and lens ownership without a
phantom shared shaft material. Accepted aggregates own normal renderer shafts;
member shafts are absent. Resource lists are rebound in one indexed transaction.
Policy or resource changes rehydrate missing individuals hidden on the main thread,
then force native held-state replay before presentation. No new DMX packet is
needed. Re-acceptance retires unnecessary nodes immediately after revoking native
beam handles. Renderer replacement refreshes resource descriptions, never borrowed
old-generation handles. Dimmer/Color playback never changes resource ownership.
See the [allocation comparison](performance-foundation.md#lazy-aggregate-member-shafts).

## Renderer ownership

GDTF/native semantic state determines physical optical values. Peraviz resolves
shared presentation geometry into one [Optical Projection State](optical-projection-state.md)
per emitter. Every projected output may resolve surface-profile data without owning
a realtime renderer light. The default custom footprint backend consumes original
raster artwork and radial
profiles through bounded Forward+ perspective volumes; its native physical material
RID application is independent of shaft reduction. It suppresses native projectors
and their shadow dependency. The selectable native reference grants realtime
ownership only to genuine projectors and explicit realtime/experimental modes.
Open-light A/B is an opt-in
developer argument; see [surface ownership](surface-light-ownership.md). Physical
outputs retain individual surface identity behind Control/Render Group
shaft reduction. Surface batching and projector-space occlusion remain deferred.
Vector shaft and surface footprint consume its aperture,
base optical transform, native gobo roll, visual alignment and parity. They may not
maintain competing authoritative optical transforms. Color/intensity remain in the
native dense photometric state; camera movement cannot dirty projection geometry. Native material energy/consumer admission can defer
Custom Footprint renderer commits while dark. Generation-owned weak projector
handles synchronize the exact current projection before instance admission;
receiver rejection and camera culling never suspend energized optics. Canonical
optics, Pan/Tilt and ShutterPlayback continue unchanged. See the
[inactive projection audit](inactive-footprint-projection-audit.md).

Dense playback assigns SpotLight RID visibility to the adapter, including gobo
callbacks. Its structural Node stays visible during full playback and changes
only at binding/diagnostic boundaries; suppressed modes hide it once to stop
hidden transform forwarding. Node visibility/tree notifications repair Godot's
own RID write. Beam/debug Nodes and aperture values have effective-value guards.
No-beams retains native lighting and gobo control state while suppressing beam,
light and local gobo renderer work after one cleanup; full resumes held state.
Typed bound prism signatures are renderer caches, not composition authorities.
The internal cache helper is explicitly preloaded and has no global class-cache
requirement; the base API accepts RefCounted. Required dense installation failures
reject playback instead of silently using legacy state. Stability trace reports
whether dense presentation is active. Existing-light discovery preserves its
live state. See [runtime recovery](native-dense-runtime-recovery.md) for cold-cache
startup validation and beam/footprint lifecycle coverage.

Godot creates and retains renderer-facing resources during setup. Live section application mutates those cached resources without rebuilding the scene tree. Lightweight Prism owns parametric beam aperture/spread updates, including setup-time Beam profiles and native target-oriented Zoom rows. Optional realtime spotlights and volumetric/lightweight beam resources remain presentation choices; they do not interpret GDTF DMX semantics.

Setup 16 adds counted [iris bindings](gdtf-iris-control.md) before the shutter records. Visual protocol 2.9 adds optional section 18 with two integers (fixture and Beam) and one float (actual normalized diameter). The native source graph owns all master routes. Each Beam has one owner and a temporal list entry only while changing. The coordinator samples the shared mechanical and pulse primitives and emits changed diameters through the direct or asynchronous domain payload. Held replay publishes the last sample without advancing a second clock. Iris targets are individual projector owners. The renderer writes one shared optical state and keeps independent mesh and footprint resource lifetimes.

Setup 15 and visual 2.8 add [gobo passage](gobo-wheel-motion.md). Moving selectors share a dependency owner with their local rotation functions per Beam and wheel instance. The coordinator advances only scheduled motors and oscillators through the same serial and asynchronous clocks as color wheels. A sorted per-universe list compacts active stages and one section 17 collects all emitted samples. The renderer binds at most two neighboring textures per stage. Changes to cyclic slot position leave geometry intact.

Static seated gobos use native `GoboSelection` rows and setup-time `NativeGoboResourceRegistry` resources. Indexed selected-gobo angles and continuous selected-gobo AngularSpeed use `GoboRotation` motion-state rows (introduced in protocol 2.3/setup contract 7, retained in 2.6/9). C++ owns authoritative phase, signed velocity, ModeMaster arbitration, and dirty transitions; Godot advances active layers locally and mutates presentation parameters without topology regeneration. Gobo selection and rotation ownership is keyed by Beam render target plus one-based wheel instance; binding IDs remain diagnostic identities and never arbitrate Pos against PosRotate. Logical gobo control and temporal state outlive renderer target generations; target rebuilds explicitly rehydrate current resources and phase, while true runtime rebuilds seed the new native generation once from the latest held snapshots for used universes. Godot caches unpositioned static combinations and binds [two moving masks](dynamic-gobo-composition.md) per Beam without sharing mutable poses across targets. See [Gobo control](GDTF_GOBO_CONTROL.md).

Live visual settings compare actual old/new values before dispatch. Gains replay
main-thread displayed renderer rows and cached unscaled surface/lens energy,
including GPU aperture buffers; they never
retire/poll native workers, re-evaluate physical state or rebuild bindings. A pending
completed snapshot subsequently uses the latest presentation policy. Script fallback
and aggregate shafts consume the same replay, with one gain application. Profile-only
edits update existing uniforms; actual support-cone changes may refresh optical
geometry without reclassifying groups or replacing lenses. Only structural edits use
the controlled replacement lifecycle. Renderer compatibility revisions exclude scalar
uniforms. Shaft resource replacement is identity-guarded and uses generation-scoped
reverse record slots, avoiding per-emitter global target scans. Opt-in runtime tracing
emits `[PeravizLiveSettings]` timings and constant-time ownership deltas; no-op
settings transactions perform no renderer work.

[Canonical placement commands](scene-editing-architecture.md) update indexed roots and their native SceneModel projection. The presentation graph retains its fixture-local control, renderer and transport ownership.

## Invariants and limitations

- Structural setup and live updates remain separate.
- Stable IDs identify fixture instances, components, targets, wheels, slots, and resources.
- The sectioned descriptor/integer/float frame remains the only active visual-frame contract; the removed fixed-row path must not return.
- Native-supported domains do not fall back to legacy Godot semantic dictionaries.
- Unsupported or incomplete GDTF semantics produce diagnostics instead of guessed production behavior.
- ChannelFunction ModeMaster Node links are resolved and cycle-validated during setup, then carried as compact DMXChannel or ChannelFunction activation conditions in `CompiledRuntimeScene` for native scalar evaluation. Relations, virtual attributes, and DMXProfiles remain unsupported.
- Gobo, iris and shutter motion have bounded production support as stated in the matrix. Prisms, Focus, Frost and other deferred entries remain unsupported.

## Related documents

- [GDTF support matrix](gdtf-support-matrix.md)
- [Gobo control](GDTF_GOBO_CONTROL.md)
- [GDTF parser ownership ADR](adr-gdtf-parser-ownership.md)
- [Uniform physical color pipeline](uniform-physical-color-pipeline.md)
- [Beam rendering modes](BEAM_RENDERING_MODES.md)
- [Rendering and performance architecture decisions](rendering-performance-architecture.md)
- [Runtime storage policy](runtime-storage-policy.md)
- [Godot performance guidelines](godot_performance_guidelines.md)

## Realtime DMX scene path

The [sACN receiver](sacn.md) resolves CID priority and HTP before the shared
native mailbox. The same subscription drives multicast membership, activation
and Auto Span. A protocol change rebuilds routing and retires the previous
presentation pipeline. Only one receiver owns live input at a time.

The [PeraNet](../native/peranet/README.md) Art-Net receiver records cheap metadata for accepted traffic, but only universes and offsets derived from the installed `CompiledRuntimeScene` enter the native latest-state mailbox. Clean-to-dirty transitions append one generation-tagged ID to a ring sized to the subscription; the native coordinator drains only those IDs, so idle cost does not scan patched universes. Godot invokes one native pump per render frame, and only the resulting sectioned renderer frame crosses into GDScript. Technical Monitor sessions use a fresh generation and a strict four-captures-per-drain and one-per-millisecond budget, so diagnostic fidelity degrades before scene processing. See [Realtime DMX runtime](realtime-dmx-runtime.md).

## Live latency measurement boundary

Production playback is scheduled by `load_scene.gd::_process`, which calls `DmxController.process_dmx`, the native receiver/coordinator pump, completed-snapshot polling through `PeravizPresentationState.consume_runtime`, and `SectionedVisualFrameApplier.apply_snapshot` in the same render-process opportunity. The serial fallback completes its native transaction there; asynchronous native work can complete between opportunities. The 125 ms status refresh only updates monitor UI and does not gate playback. Apply completion is recorded after cached Godot renderer targets have been mutated. This is a CPU-side boundary; render submission, GPU execution, display queueing, and presentation are intentionally not represented as CPU RX-to-apply latency.

Renderer diagnostic modes are presentation-only policy over the section applier. They do not change native semantic evaluation, the sectioned protocol, saved visual settings, or renderer resource ownership. Emission-only GDTF Beam outputs remain physical geometry but are excluded from projected beam allocation and work.

## Application interaction ownership

`AppShell` owns layout and user preferences; `SceneSelection` owns transient
stable-ID selection against the published node index. Explorer and Inspector
consume that state, as do optional manual fixture diagnostics. The Inspector
creates only the selected object's presentation, replacing the former full
fixture property table. Root viewport/native resource ownership is retained.
See [application UI](application-ui.md) for framing, picking and migration.

Standard per-fixture Pan/Tilt inversion is MVR-owned (`DMXInvertPan`,
`DMXInvertTilt`), not GDTF definition editing or a Godot visualization flag.
Current importer interfaces do not expose it. Its future native evaluation must
invert resolved, bit-depth-aware DMX before physical conversion. UI layout and
transient selection never become canonical MVR/PVZ fixture data.

[Performance settings](PERFORMANCE_SETTINGS.md) apply local presentation constraints after Appearance composition and before the existing visual settings consumers. Device preferences and temporary leases stay outside the project.

The [Performance Monitor and Diagnostics](PERFORMANCE_DIAGNOSTICS.md) share viewport timing with the CLI trace. Benchmark-owned renderer leases are scoped to a single scene generation and stay outside project and fixture state.

### Atmospheric presentation ownership

The project settings migration fills historical smoke omissions before performance composition. SharedFakeSmoke owns the application textures. The first Vector Prism binding or a variable local scene volume requests the composed field. LocalAtmosphereRendering publishes a maximum of four inverse boxes and optical and flow parameters on changes. LocalAtmospherePanel sends valid field changes through document validation. Native history groups consecutive edits and the handles preview transforms directly through the extinction owner without changing authored settings. Its handles use the placement gizmo projection and drag constraints. On release the document service commits a single versioned project snapshot, then the existing settings path updates shader slots and reuses either lightweight Ground Fog box meshes or optional native FogVolumes by UUID. Lightweight banks expand a runtime copy of the horizontal bounds for consistent mesh, shaft and transmission clipping. They reuse the shared field at three fixed local samples. The spare flow component selects bank shading and encodes light pickup. The standard scene archive and native lighting plans are unchanged. See [local atmosphere](LOCAL_ATMOSPHERE_VOLUMES.md).

Custom Footprints retain the shared circumscribed mesh, one material per optical output, native energy and visibility admission and the existing receiver broad phase. When known receiver bounds intersect the raster AABB, the closest point on those bounds must also reach the projector's world-space fade sphere. This additional check runs on bounds changes, with a conservative margin. Unknown bounds retain full range.
