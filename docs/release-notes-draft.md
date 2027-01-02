# Peraviz v0.x.x

- Zoom fades reuse stable beam and shutter bindings. Live DMX diagnostics skip snapshot copies while tracing is off.
- Automatic daylight updates the sky and sun together up to 30 times per second. Manual time changes remain immediate.
- Reduced the optional volumetric cone to 192 triangles while preserving its silhouette. Vector Prism remains the default.

- Scene loading shares repeated primitive geometry, reuses lens measurements and prepares legacy gobo outlines on demand. The loading bar shows progress while preparing lights and lenses.
- Vector Prism shafts now follow gobo changes and return to open even when the dimmer and Zoom stay fixed.
- Split color beams now show both filters when viewed through the dividing plane. Vector Prism and Custom footprints share the filter geometry.
- Fixed gobos remaining visible when a DMX range or mode change deactivated the last selector on a wheel.

- [GDTF iris controls](gdtf-iris-control.md) now clip the beam and its Custom footprint together. The iris can move, pulse or strobe while preserving gobo size and Zoom. Random timing is approximate.
- Fixed a disappearing Vector Prism shaft when both moving gobo wheels returned to open slots.

- Gobo wheels now travel through adjacent apertures, spin, shake and pick random slots. Two moving stages can share the same shaft and surface projection. [Motion Lab and renderer limits](gobo-wheel-motion.md).
- Two selected gobos can now index, stop and rotate independently in Vector Prism and Custom footprints, including through split color filters. [Testing and renderer limits](dynamic-gobo-composition.md).
- Color wheels follow GDTF half positions, indexed angles, rotation, stops and random changes. Vector beams and custom footprints can show two simultaneous split filters. [Supported modes and test scene](physical-color-wheels.md).
- Restored MAC Axiom Hybrid output for GDTFs with contradictory filter measurements and absolute temperature controls. The fallback floor stays at stage zero. Forward+ soft shafts with intersection enabled stop sampling behind opaque receivers.
- Fixed white sources now follow each GDTF Beam’s EmitterSpectrum or ColorTemperature, including dimmer-only fixtures. Linked emitters and filters retain their physical color through native playback. Temperature controls set the resulting white point.
- Fixed beams without DMX Zoom widening or narrowing to 25° on the first DMX update. Each emitter keeps its GDTF aperture, including fixtures with a shared dimmer and multiple beam widths.
- Choose Art-Net or sACN in DMX connection. Select the local IPv4 interface, keep independent project offsets and inspect sACN sources and multicast groups in Technical Monitor. [Setup and limitations](sacn.md).
- Moved Art-Net reception into PeraNet. Existing project offsets and source selection are preserved. Restarting or changing the receiver endpoint clears stale monitor and scene input. Invalid Port-Addresses are rejected before cache access.
- Ground Fog uses less repetitive noise and a soft 3 m side margin for new and existing lightweight banks. Set Side margin to zero to confine it to the editing box.
- Lightweight Ground Fog now forms rounded banks with uneven moving tops. Adjust Bank density and Light pickup independently. Existing lightweight layers use the new defaults.
- Adding Ground Fog enables local atmosphere and a depth-based ground layer. Native volumetric fog remains optional and takes precedence when enabled. Both modes use the moving density field. Native mode also scatters light from native fixtures. Existing projects keep their switches and authored values.
- Edit regions live with grouped Undo/Redo, rendered drag previews and feedback on inactive or unsupported regions.
- Fixed Godot 4.8 warnings in atmosphere editing, Visual Settings and performance diagnostics.
- Move, resize and rotate local atmosphere regions directly in the viewport. Numeric editing accepts decimal commas and preserves typed precision.
- Stage Haze, Dense Smoke and Ground Fog now have editable motion and contrast. Ground Fog stays dense at its base and fades smoothly toward the top.
- Fixed a Godot 4.8 thumbnail resize error and avoided drawing Custom Footprints beyond the receiver range.

- Updated the reference editor, native bindings and package exports to Godot 4.8 stable.

- Added a Performance Monitor and cancellable diagnostics for the loaded show, with local ZIP bundles containing JSON, CSV and a readable log.
- Performance Diagnostics can now compare rendering settings while an animated show receives Art-Net. Optional approved holds isolate input or motion, and the report distinguishes changing lighting from a failed restoration.

- Added Balanced and High sampling for atmospheric smoke and optional directional scattering. Existing projects retain the original Single Sample appearance.
- Fixed exported Viewer startup when loading shader dependencies and added graphical shader validation for the Linux AppImage.

- Added Performance and Enhanced atmospheric smoke fields. Both share a multiscale 3D density volume. Enhanced adds differential motion and adjustable turbulence. Older PVZs restore Legacy and new projects start with Enhanced and Single Sample enabled.

- Improved lens-to-shaft continuity. A cached aperture preserves authored GDTF radii, gobo scale leaves the physical aperture intact, and open Wash/Fresnel/PC shafts retain depth-tested soft contact beyond the emitting lens. Open Wash, Fresnel and PC shafts now retain a broader visible cross-section near the lens, with a smooth transition to the authored far-field profile. Added optional per-fixture aperture overlays.

- Added four named Custom appearance slots with per-slot save and rename icons. Saving updates the slot in place and keeps its name. The rename dialog also offers clearing the slot. PVZ projects preserve their own copies. The lightbulb adds lens, footprint and beam intensity controls alongside ambient and haze.

- Updated the README and project documentation to reflect the implemented editing, rendering, project activation and build workflows, with explicit standards and support boundaries.

- Studio pairs a distinct pastel sky with a reflective floor and polished scenery. Technical Neutral shows matte gray mesh faces with restrained shadows, colored fixture projections and Forward+ outlines. Both profiles give colored shafts more separation from bright backgrounds.
- Added editable local performance presets with render scale, shared FPS control, graphics options and atmospheric quality limits.
- Added experimental PVZ atmosphere regions for oriented stage haze and Ground Fog in Forward+ Vector Prism. The workspace includes a local shaft background control, edit-only bounds, integrated Undo/Redo, and opt-in bounded scene extinction.
- Added optional scene-depth extinction for Forward+ Vector Prism, with Beer–Lambert transmission for scenery, shafts and projections. PVZ retains the project settings and older files keep their existing fog.
- Added the Visual appearance lightbulb with Peraviz Standard, Studio, Technical Neutral and Programming. Ambient and haze adjustments update live and can be saved with the PVZ.
- Scene Explorer now offers By Type and authored Hierarchy views, natural Name and Fixture ID sorting, contextual search, and Layer and category activation. UUID references in vendor metadata no longer disqualify valid scene objects. The toolbar keeps workspace toggles together and wraps at narrower widths.
- Added project-local fixture and scenery activation in the Explorer and Inspector, with PVZ persistence, shared Undo/Redo, and fresh Art-Net after reactivation.
- Added interactive Move and Rotate gizmos with world or object-local axes, selection pivots and configurable snapping. Preview preserves live DMX and release creates one canonical Undo step.
- Added flat rotation bands with clickable surfaces, softened Move arrow borders, and corrected selection tint flicker on fixture surfaces.
- Added Alt+Enter for nonexclusive fullscreen and restored ordinary window stacking during startup and viewing.
- Kept scene-loading feedback responsive between lighting targets, gobo images, and texture preparation batches.

- Clicking outside a Transform field discards its draft, including clicks on controls that do not take keyboard focus.

- Fixture placement stays editable when Perastage layer appearance metadata references a scene Layer UUID. Actual duplicate layers and unsafe parent matrices still block edits with a specific diagnostic.

- Added an Inspector for numerical position and rotation of canonical scene objects in world or parent-local MVR coordinates. Selection batches share the existing history and preserve imported dimensions, live DMX and canonical PVZ/MVR persistence. Inspector numeric fields include draft steppers suited to their units.

- Prepared optional NDI reception licensing and packaging documentation, including a linking exception available for explicit rights-holder adoption, a non-operative EULA template and release prerequisites. Restored the full MIT notice for original UI icons. Windows core packages now stage the repository license notices and reject known NDI payloads. No NDI runtime, functionality or blanket license change is included.

- Added a compact Perastage-style Peraviz startup screen, with the golden framed artwork at 180 px, rounded frameless presentation, app name and canonical version, and a static loading label. The boot splash no longer takes over a maximized window; the existing Viewer scene loads separately and restores a normal maximized decorated window. Scene import progress integration and graphical Windows validation remain future work.

- Added an experimental Windows x64 GitHub Actions package pipeline: pinned Godot 4.7.1 Windows export, C++ Release GDExtension build and dependency checks, headless startup smoke test, portable ZIP, and per-user Inno Setup installer. Windows GUI/GPU and installer operation still require manual validation; packages are unsigned.

- Centered notifications in the bottom status bar and shortened DMX patch warnings.
- Mode changes keep the footer on one line and group repeated warnings. Open the notification to read the full report. Unchanged setup diagnostics from other fixtures stay in the runtime report without repeating in the console on each edit. Invalid GDTF wheel slot links are diagnosed and no longer extend the previous slot's DMX range.
- GDTFs with blank offsets on virtual channels retain working DMX bindings for their physical channels. Invalid physical offsets identify the declaration and geometry in the import warning. The resulting Auto Span skip is recorded as information.
- Shutter functions such as `Open 2` now provide polarity to their unnamed ChannelSets. Unsupported shutter diagnostics identify the affected function and DMX interval.

- Added an Inspector GDTF Mode selector for canonical MVR fixtures. Apply rebinds the live DMX runtime, reuses compatible geometry and supports alternative roots. Exact mode names, routed footprints and patch diagnostics come from the referenced GDTF. Mode changes join shared Undo/Redo and persist through PVZ Save and MVR Export.
- DMX patch and mode edits accept any start channel from 1 to 512. The Inspector warns before applying edits that cross the universe boundary and continues to show a warning in Patch when controls are omitted. Complete controls remain active, and Undo restores the previous routing.
- Added inline break assignments for mode changes, with one Apply and one Undo/Redo for the completed patch and mode. The Inspector can select a valid replacement for an absent or unresolved MVR mode and restore the prior unbound state on Undo. A failed renderer rollback attempts a controlled recovery and reports a persistent error if playback must stop.
- Centralized footer notice severity and timing, retained contextual editing errors, and tracked missing Godot icon import metadata. Normalized the project defaults using pinned Godot serialization while preserving the effective settings and existing user preference storage.

- Added canonical MVR Patch editing for installed fixture plans with explicit removal of unused breaks: compact Universe/Address rows for existing assignments, Enter-only confirmation and discarded unconfirmed drafts, overlap warnings, mixed-selection read-only state and shared inversion/Patch Undo/Redo. Native cached-mode validation and exclusive same-topology rerouting preserve held DMX, renderer resources and temporal state. PVZ and MVR export retain one canonical archive writer. The Inspector can add missing required breaks through the mode transaction; changes that require a renderer-domain transition use that transaction. Auto Span remains a separate runtime policy.

- Fixed button text clipping when hovered, pressed or disabled by keeping shared button content margins consistent across all states, including Art-Net and Inspector controls. Pan/Tilt inversion now uses one OFF/ON toggle per property, with an explicit Mixed → ON action for mixed selections.

- Added canonical MVR document editing for per-fixture DMX Pan/Tilt inversion, with atomic multi-selection commands, Undo/Redo, dirty-state protection, explicit MVR export and edited-MVR PVZ persistence. Source-preserving XML splices and validated archive copying retain unrelated scene data/resources; no-op exports retain original bytes. Native full-width, consumer-local inversion preserves shared DMX sources, held input and qualified mechanical targets without a geometry reload. Save PVZ and Export MVR share one byte-identical canonical serialization per revision.

- Added a user-only View > FPS limit preference (30, default 60, 120 or Unlimited), applied live while preserving explicit Godot FPS options and existing V-Sync. Settled cameras now skip unchanged transform writes, stopped DMX resets and status notifications occur only when needed, and an empty continuous-gobo set skips the clock read. Held gobo/shutter playback remains independent of DMX reception; no rendering-quality or performance-gain claim is made.

- Left-drag orbit and Shift+left-drag pan work with Select enabled or disabled. With Select enabled, a click still selects scene objects, and Ctrl+click adds or removes them. Home and Pan icons remain neutral until hovered or pressed.

- Added a compact drag-to-pan icon opposite Home on the navigation cube. Panning follows the screen plane in perspective, parallel, top/bottom and rolled views; releasing outside the widget, hiding tools or losing focus ends the drag.

- Widened navigation cube bevels for easier corner selection. Moved optional FPS to the bottom-right status bar, replaced viewport action labels with matching icons, and made fullscreen hide all application controls and auxiliary windows except a small exit button. Leaving fullscreen restores the previous layout and window state.

- Avoid costly deep duplication of built-in placeholder materials during first MVR import while preserving independent material state and exact presentation. Add bounded construction and frame-wait telemetry plus graphical and 10k-object regressions.

- Reduced repeated scene-model preparation: inherited winding is planned before 3DS construction, exact-path albedo textures share one scene-owned decode/upload, and native packed mesh buffers use bulk writes. Added operation-level telemetry and distinct-resource regressions/benchmarks. Existing glTF/PackedScene, fixture-control and resource ownership behavior remains. See `docs/scene-model-preparation-performance.md`; production-file timing is not established.

- Fixed large MVR archive resolution with reusable path, collision and companion indexes; preserved small/reflected transforms, GroupObject hierarchy and layer elevation. Static scenery now reuses safe material preparation and mesh facts, first visibility uses bounded adaptive acknowledged batches, and camera framing handles tiny/large scenes without including queued placeholders. Added bounded import metrics, public 10k stress regressions and a separate persistent-cache proposal. See `docs/large-mvr-import-performance.md`; Windows/RTX 3070 and proprietary-show validation remain pending.

- Added an opaque ground-only distant color transition toward the lower sky to reduce the remaining floor/horizon band. Imported stage bounds are protected, preserving the accepted lit grey receiver and shadow bias; sky and global haze settings remain unchanged. The existing audit can disable the transition for comparison. Graphical continuity, projector appearance and GPU cost remain pending Windows validation.

- Restored wide fallback-ground coverage and replaced the fixed dark lower-sky horizon strip with neutral day/night ground tones, retaining the accepted grey matte receiver and bias settings. Windows feedback confirms the diagonal flat-surface patterns are gone; remaining shadow silhouette quality is deferred. Horizon continuity still needs graphical confirmation.

- Restored a readable matte grey fallback ground while preserving the day/night sky. Restored Godot directional bias/normal bias defaults (.1/2) as an anti-acne candidate for reported diagonal surface patterns; GPU confirmation and contact-shadow checks remain pending. Added cylindrical casters and old/bias-only/normal-only comparisons without changing import units or geometry.

- Refined the ambient theatre baseline with a 20000 m minimum opaque matte grey ground while preserving the original day/night sky, adaptive off-origin coverage and optical receiving. Removed the temporary studio-background default and selector; saved temporary studio flags cannot disable the sky. Removed ineffective legacy rendering keys without changing effective fixture atlas/fog defaults. Extended the same audit with shadow/geometry/material/LOD isolation, targeted camera views and optional GPU timing. Shadow aliasing and flat-surface noise remain pending controlled Windows graphical comparisons.

- Added a conservative ambient rendering baseline: SMAA at native resolution, Soft Medium directional shadows without default PCSS, and SSAO disabled across environment quality presets. The fallback ground no longer casts shadows and uses imported bounds for horizontal coverage. Import transforms, shadow range and optical settings are preserved. Added reversible rendering comparisons and headless regression coverage; graphical quality and target GPU costs remain unverified. See `docs/rendering-quality-baseline.md`.

- Added Advanced DMX Auto Span project policies: Off (strict), default Automatic — only if free, and Allow overlaps. Native setup analyzes authored footprints and all proposed continuations before admission; overlaps never suppress another fixture or alter incoming DMX. Strict fallback retains complete direct controls while omitting incomplete byte/Color/dependency groups. The policy persists in PVZ, restores before preparation and rebuilds consistently with held-state replay. MVR/GDTF sources, explicit break identities and unsupported semantic guards remain intact.


- Custom Footprints now defer projection and receiver-bounds commits during stable blackout, closed shutters, zero surface gain or diagnostic consumer suppression. Indexed synchronous admission restores current optics and mechanical ancestry before rendering, including held-state recovery. Continuous Shutter/Strobe keeps projection ready across flashes. Resources, optical fidelity and shutter mapping are preserved. Added opt-in CPU scopes and generated baseline/candidate workloads; Windows GPU validation remains owner-side.
- Fix dark RGB/RGBW lenses on fixtures without a Dimmer, including independently addressed Glow pixels. Explicit and inherited Dimmer controls retain authority; valid color-only modes no longer report a false zero-DPT error.

- Continuous gobo rotation now preserves native beam/shutter bindings and shutter-modulated projector energy while retaining optical updates and real resource-change rebinding. Added startup-only shaft/Custom Footprint isolation, corrected aggregate-member footprint recovery on Full replay, and lowered native beam admission to 32 measured compatible candidates. No Windows GPU FPS improvement is claimed.

- Avoided equivalent Custom Footprint origin submissions during fixed-origin rotation and duplicate receiver-bounds work during optical synchronization. Opt-in tracing and the existing footprint probe now separate real transform changes, uniform writes, physical material writes and rendering, including imported-scene resource graphs. Optical projection and shaft aggregation are preserved; Windows GPU impact remains to be measured.

- Added deterministic temporal performance guardrails and separate renderer-write/MultiMesh byte counters. Temporal profiling is now opt-in, and held projector replay avoids equivalent float energy setters. Opt-in diagnostics explain GPU lens admission failures and distinguish individual flash duration from sampling-probe totals. Shared shutter, aggregate shaft and independent physical lens/footprint behavior are preserved.

- Corrected shared Random Strobe ownership: a common GDTF shutter now synchronizes all cells and retains eligible aggregate Wash shafts and GPU-instanced lenses. Independent cells/banks and co-patched fixtures remain independent. Native waveform sampling is pooled per control; selected-output diagnostics expose authority membership and aggregation reasons.
- Improved native shutter fidelity with declared-order ChannelFunction boundaries, parent-domain variable Duration/DutyCycle/TimeOffset and SubChannelSet overrides. Typed split modes now retain additional nested activation conditions across explicitly routed universes. Setup contract 11 preserves older payload decoding; unresolved profiles/Relations and ambiguous manufacturer effects remain explicitly guarded.
- Fixed label-only shutter ChannelSets resetting frequency at Slow/Medium/Fast presets. Native setup compilation now retains the parent physical progression when both set endpoints are omitted, preserving explicit local overrides and authored descending intervals. Quantum Wash Basic Fast=200 resolves to 20 Hz immediately; one-shot ArtDmx, codec and 8–32-bit regressions cover the correction. Presentation sampling and original GDTF archives are unchanged.
- Added native persistent Shutter/Strobe playback for numbered shutters: periodic flashes, triangular pulses and opening/closing ramps continue during DMX hold. Independent cells and supported ModeMaster/reference/multibreak routing modulate existing shafts, footprints and lenses without changing physical Color/Dimmer or rebuilding resources. Corrected valid physical/ChannelSet defaults and local 8–32-bit range interpolation. Random square/triangle/ramp modes now use bounded deterministic timing as an explicit Peraviz approximation; split channel-wide ModeMaster selection, normalized polarity labels and an opt-in selected-output diagnostic/sampling report improve fidelity. Custom effects, profiled SubChannelSets, StrobeRate and unresolved parameter chains remain diagnosed.

- Added native multi-break DMX routing and one-level GeometryReference addressing, including independent Overwrite/numbered offsets and instance-qualified ModeMaster links. Ordered bytes resolve against exact MVR break entries across universes; hold, blackout, lens output and reload remain independent. Invalid/unresolved mappings retain explicit diagnostics and source geometry. Public production-path regressions cover serial and native worker playback; nested references and cross-universe reference offsets remain guarded.

- Added deterministic public MVR/GDTF import compatibility coverage for source identities, reflected hierarchy, shared assets and cleanup. Fixed diagnostic mesh retention during fallback cleanup without changing rendering/material policy.

- Added optional shared world-space Fake Smoke for Vector Prism, with modest density/variation, scale, animation and wind controls in Settings. One shared precomputed 3D texture modulates shafts without new lights, per-fixture fog, optical/DMX changes or live resource rebuilding. Disabled presentation preserves the prior shader appearance; footprints and lenses remain independent.

- Added next-import GDTF Default/Low/High model selection with deterministic fallback and exact archive identity. Added independent, default-on Godot LOD for compatible bounded opaque static 3DS/glTF fixture casing, shared per scene and safely retired. Settings → Geometry provides immediate exact-original comparison and on-demand resource/LOD diagnostics; explicit saved preferences remain respected. Original geometry, optics, picking and DMX remain unchanged; oversized or unsupported meshes keep full detail.

- Audited GDTF/MVR mesh construction and Godot 4.7.1 native LOD. Added an isolated synthetic proof with source/material/cache contracts and an opt-in graphical near/far comparison. Runtime ImporterMesh generation works, but added memory, loading cost and fidelity/ownership limits keep production enablement deferred; geometry, optics, culling and quality defaults remain unchanged.

- Standardized new sessions, MVR imports and Reset on Vector Gobo Prism + Custom footprints with 0.5 m open Wash/Fresnel/PC intersections. Production selectors hide experimental modes and label Native as a gobo-only reference; saved numeric IDs and explicit zero/settings remain compatible. Missing saved values use production defaults, including Custom footprints.
- Added independent Lens Emission Intensity (default 1.0) over canonical native Color/Dimmer emission, with immediate held-state gain replay for shared/individual materials and GPU lenses. Verified Beam-model ownership finds generically named lens meshes without lighting housing or replacing original shared materials. No dynamic lights, mandatory glow, physical-value changes or scalar resource rebuilds.

- Fixed stale physical footprint Zoom for accepted Render Groups while preserving lazy member shafts. Tightened custom projector raster depth to conservative receiver bounds without changing optical range or coverage. Added an opt-in generated rendering-isolation diagnostic and synthetic angle/diameter audit. Added an experimental, default-off depth feather for open soft-type shaft contacts; Spot/gobo shafts retain the reference shader.

- Preserved authored 50%/10% angular anchors through artistic controls and Zoom. Soft BeamTypes have a bounded outer tail beyond FieldAngle; fallback causes and optical provenance remain explicit. Custom footprints reject zero-contribution range pixels before normal/artwork reads and reuse squared distance without changing fixture coverage or native physical state.

- Fixed live shaft/footprint intensity sliders rebuilding renderer associations. Gains now replay displayed native presentation values immediately during DMX hold or pending work, preserving physical state, gobo phase, aggregate shafts and GPU lenses. Profile uniforms and footprint range update their existing resources; no-op settings do no renderer work. Stabilized compatibility revisions, indexed real shaft resource replacements, and made optical preset matching include softness/range/profiles. Opt-in traces record CPU settings costs and resource deltas.

- Clarified footprint presets: unmatched values are “Modified settings”, with an always-visible active-backend/coverage status; preset application emits one settings transaction. New session/preset visual gain is 0.6 with softer, distinct Spot/Wash edges; saved values and physical GDTF/DMX remain unchanged. Tightened conservative raster coverage and moved repeated projector math to vertices with equal-coverage graphical validation. Fixed held gobo→open shaft readiness, stale renderer handles and diagnostic lens rebinding during clean startup.
- Added independent Custom/Native footprint selection with Vector Prism retained for both presets. New sessions use bounded Forward+ perspective projection of cached gobo artwork and open Spot/Wash profiles without native projector/shadow costs. Legacy PVZ archives retain native rendering; explicit backend choices and held DMX survive switching. Opaque camera-depth receivers are supported; fixture-space occlusion and transparent transmission remain deferred. Retained native physical state, aggregate shafts and GPU-instanced lenses.
- Fixed uninitialized lazy lens-material and deferred projection local-name warnings without changing their behavior.

- Added real Forward+ GPU instancing for compatible independent opaque apertures, with bounded mechanical/spatial MultiMesh batches, native dirty buffer submission and exact individual fallback/replay. Canonical emitters, Vector Prism shafts, native apply batching and lazy aggregate shafts are preserved. Corrected the native lens energy shader parameter; no hardware FPS gain is claimed.

- Accepted standard Vector Prism aggregate members now retain physical anchors, lenses and exact native state without allocating hidden individual shaft nodes/materials. Unsupported policies rehydrate individuals from held state on the main thread; re-aggregation releases unnecessary shafts. Added actual resource counters and retained independent-emitter native batching.

- Added a production native main-thread dynamic apply batch for large independent open Vector Prism emitters. It preserves individual physical identities, meshes, shaders, culling and exact optical fallbacks while bypassing the per-output GDScript loop; no GPU instancing or draw-call reduction is claimed.
- Corrected the scene-state method parameter that shadowed the public last-loaded file type, preserving the serialized key and project-loading behavior.

- Added adaptive native source/Color calculation batches and a bounded asynchronous completed-snapshot pipeline for large independent non-gobo scenes. Small/shared and temporal gobo workloads keep the exact serial path. Godot polls completed generation-valid data without waiting for workers; scene/renderer retirement preserves held values and safely retires native jobs.
- Corrected two isolated GDScript ownership warnings in scene asset diagnostics and the externally accessed last-loaded file type.

- Added a production compiled serial evaluation plan with dependency-driven target scheduling, shared immutable scalar mappings and instance-local source/ModeMaster caches. Removed repeated source decoding, live ordered-tree nominations and unrelated wheel scans while preserving selected-mode semantics, independent outputs, temporal gobo behavior and the direct native presentation boundary. No new GDTF effects, workers or renderer backend are introduced.

- Connected native DMX evaluation directly to physical composition and Render Group reduction. Live Intensity/Color/BeamOptics no longer make an intermediate Godot round trip; independent Pan/Tilt, wheel and gobo updates retain their sectioned contracts. Reused semantic buffers and dense dirty nominations reduce avoidable allocation while preserving exact physical identities, held replay and renderer generations. Deterministic coverage includes compact and independently controlled 1,000-output workloads; no FPS gain is claimed.

- Corrected dotted GDTF model basenames and standard model-directory lookup, and fitted fixture meshes to declared dimensions without losing embedded GLB transforms or changing MVR object/truss scaling. Preserved partial-fixture representation and added staged, source/model-aware diagnostics with affected-instance counts and visibility/bounds checks after scene activation. Regression coverage now checks actual 3DS/GLB meshes and full application geometry setup.

- Fixed Unicode MVR/GDTF paths and metadata at the native/Godot boundary and native Windows model/XML file access. Extraction caches use ASCII content identities while preserving Unicode resources, shared leases and deterministic cleanup. Model lookup now preserves ZIP entry identity and explicit extensions, rejects ambiguous matches, and reports distinct mesh failures once per asset with scene geometry counts. Synthetic integration coverage now requires actual embedded 3DS/GLB surfaces through scene replacement and unload.

- Fixed PVZ project opening performing saved visual restoration after reporting scene readiness. Saved visual settings and universe offset now precede resource construction; saved receiver startup and original PVZ preference publication remain inside the loading generation. Bulk visual changes rebuild dense groups once instead of once per physical member, preventing repeated global resource recreation for aggregated fixtures.

- Restored coherent renderer-resource installation in one main-thread turn: individual, shared and aggregate bindings finish before rendering can consume an intermediate configuration. Native preparation remains asynchronous; model construction and initial light defaults remain budgeted.
- Hidden fixture inspectors now defer row Controls, and visible tables build eight fixture rows per frame with revision-safe replacement. Finalization phases have distinct labels. Fixed unused-signal/integer-division warnings and added `--peraviz-load-trace` as an alternative to the telemetry environment variable.

- Corrected render-readiness failure propagation and misleading activation completion. Loading now distinguishes activation from final render acknowledgment, defers explicitly for an unavailable window, and fails missing acknowledgments while drawable without publishing an incomplete scene. Opt-in bounded breadcrumbs locate engine-draw versus callback/continuation stalls; the owner Windows first-render blocker remains unconfirmed.

- Split initial graphics activation into batches of at most 16 visual instances, with visible progress, to avoid submitting the full hidden scene at once. Original visibility, transforms, shared resources and DMX generation gating are preserved, including cancellation.
- Fixed premature loading completion: an opaque loading shield now remains over the completed scene during initial graphics submission. Load telemetry distinguishes import chunks from full event-loop/render gaps. Shader/driver stalls during loading remain measurable; headless timing is not a Windows responsiveness guarantee.
- Scene loading now shows animated feedback before preparation, performs CPU parsing/classification in one owned native task, and batches main-thread node/target construction. Phase labels identify the current operation. Partial scenes remain hidden and DMX application waits for registration and actual initial rendered frames; cancellation/reload retires the setup generation.

- Repeated fixtures reuse immutable selected-mode geometry templates and spectral preparation. Native classification and Godot descendant binding use setup indexes; opt-in phase summaries and reference switches support deterministic comparisons. Physical outputs, mechanical transforms and PR #105 aggregation remain unchanged.

- Raised the generic Jolt body capacity to 65,536 so large scenes can retain existing per-mesh fixture-picking shapes (the 250 × 50-emitter generated case exceeded the previous 10,240 limit).

- Fixed false missing-palette rejection from unrelated GDTF ColorMixReset/ColorCalibrationMode controls. Wheel requirements now follow parsed Color selection/motion identity or explicit links; unlinked unsupported ColorEffects retains approximation status, while genuinely unresolved references keep conservative fallback.

- Color-wheel presentation now permits combined shafts for compatible compact emitters, including explicitly approximate Spin/FX behavior, while preserving canonical physical state and control authority. Gobo/projector and incompatible optical dependencies retain individual fallback; unsupported effect fidelity remains explicitly diagnosed. Startup presentation revision is 4.

- Render Group startup diagnostics now distinguish native optical fallback from Godot resource rejection and identify the compact-row extension build. Dynamic Color tracing separates physical composition, reduction and lens RID submission, with a trace-only lens isolation option. Color row ownership uses a setup index, Zoom skips unaffected lens materials, and two GDScript warnings are resolved.

Changes since the previous Peraviz release.

## Highlights


- Added native compact-source Render Emitter Groups: compatible multi-emitter heads retain physical lenses and exact DMX state while rendering one Vector Prism shaft. Aggregates mix independent pixel colors in linear light, keep static origins, use incremental native accumulation and publish renderer-sized payloads. Exact wheel/gobo ownership and one startup summary expose conservative fallbacks; separated cells, bars, divergent emitters and different mechanical lineages remain individual. Shared Control Groups are retained. The owner confirmed approximately 40 FPS with active Color after PR #105 (previously approximately 23 FPS); setup changes do not claim an additional Windows playback gain.

- Added selected-DMXMode presentation Control Groups for compatible open Wash/Spot outputs. Shared Color/Dimmer shaft and source-compatible lens materials avoid redundant renderer mutations while retaining every physical Beam, canonical identity, Color gain, held state and normal Pan/Tilt transform. Wheel/gobo, ambiguous controls, differing scales and explicit realtime/debug light paths remain individual.

- Added a native, target-oriented GDTF runtime for Dimmer, Pan, Tilt, Zoom, physical color, seated color-wheel selection, and bounded static seated gobos.
- Added a reproducible Linux Debug CI workflow covering native, architecture, and headless Godot tests.
- Added native GDTF `Gobo(n)Pos` indexed rotation for a selected gobo, including physical Angle ranges and ModeMaster activation.

## New features

- Added a discreet viewer FPS overlay, enabled by default and sampled four times per second, with a persistent View → Show FPS preference.

- Added continuous selected-gobo rotation for exact GDTF `Gobo(n)PosRotate` controls, preserving signed physical speed, indexed-angle handoff, and smooth renderer-local motion without rebuilding gobo resources.
- Added live comparison of Vector Prism, one auto-sized Shared Haze volume, and Shared Haze with physical gobo shadows without changing resolved GDTF or DMX behavior.
- Added an experimental shader beam proxy with shared low-poly topology, texture-driven gobos, bounded adaptive slice tiers, and screen-depth clipping.

## Improvements

- Corrected Vector Prism profile provenance, bounded FieldAngle support and Zoom diagnostics. Strengthened coherent axial decay, removed accidental double-face/overdrive gain, and normalized gobo contour energy with cached coverage analysis.
- Added generic open Spot/Wash/Fresnel/PC surface-profile data and cached configurable gobo footprint softness. Realtime open lights are an opt-in developer diagnostic; production retains bounded projector/realtime ownership, measured surface-light inventory and independent shaft/surface gains. Scalable open footprints remain deferred.

- Smoothed Vector Gobo Prism shafts with shared BeamAngle/FieldAngle light profiles, optical-distance decay and a zero-energy tail. Removed both artificial end caps, normal-driven intensity bands, opacity floors and the unused depth-texture dependency.
- Added independent shaft and surface intensity controls with project-settings migration, and corrected surface distance attenuation. Gobo footprints share the shaft profile; open circular profile data include fitted native angular attenuation for explicit diagnostic use. Grouped/batched surface-light scalability remains future work.

- Corrected the Vector Gobo Prism artwork X conversion to match the surface projector without mirroring the gobo, while retaining shared optical state and synchronized Zoom/rotation.

- Unified Vector Gobo Prism and surface-projector optical geometry in a shared presentation state. Repeated Zoom and gobo motion now derive absolute bases without cumulative compensation drift; hidden Zoom changes remain synchronized through blackout and held-state restoration.

- Consolidated the stable performance foundation and its current 24–25 FPS reference, while keeping batching, instancing, grouping and further scalability work explicitly deferred. Recorded Vector Gobo Prism visual follow-ups without implementing them.

- Moved physical-output lighting composition and dirty coalescing into bounded native dense state with generation-safe indices and pre-bound renderer handles. Added independent-output allocation/capacity regressions and opt-in compose/adapter/mutation telemetry; the current visual backends remain in use.

- Added bounded interval and explicit lifetime DMX latency statistics, plus opt-in CPU/GPU renderer timing, memory/message-buffer, mailbox and presentation-state size diagnostics for sustained-playback investigations.
- Fixed repeated short-payload warning accumulation and stale scene/presentation caches, proxy identities and native helper Object ownership; added deterministic sustained-DMX and fan-out stability regressions.

- Reduced live DMX renderer-apply overhead with changed-domain commits, final committed-state guards, opt-in accounting, and one physical-output commit per snapshot. Performance tracing is no longer enabled automatically for editor runs.
- Removed trace-only counter and result-allocation work from the production Transform, Intensity, and Color row path, and expanded opt-in color dirty-state diagnostics to distinguish real DMX changes from fan-out and composition no-ops.
- Added one-time physical-output fan-out reporting and a concise warning when diagnostic Shared Haze exceeds the effective Forward+ clustered-element budget.
- Clarified physical-output fan-out with a compact histogram and color-output count, and made presentation diagnostics report the renderer mode that currently owns resources.
- Added opt-in live DMX performance tracing with direct CPU receive-to-renderer-apply latency, truthful interval renderer counters, per-domain timing, and full, transforms-only, and no-beams A/B modes.
- Reduced redundant light, material, beam parameter, and visibility writes while preserving held state for disabled realtime spotlights and later reactivation.
- Coalesced simultaneous intensity and color updates into one renderer commit per physical emitter output, reducing live playback CPU work without merging independently controlled lenses.
- Packed each volumetric beam's live color and intensity into one renderer update, deriving constant brightness response outside per-pixel shader work while retaining dark-beam suppression and physical-output commit diagnostics.
- Correctly treats GDTF BeamType None and Glow as emission-only outputs without projected beam instances.
- Correctly classifies resolved Dimmer updates that already match cached renderer state as unchanged instead of failed.

- Static seated gobos now use reusable normalized vector-prism resources, deterministic open-slot clearing, and cached static multi-wheel mask composition.
- Physical GDTF color evaluation now supports linked emitter/filter resources, CIE, CCT, Tint, additive color, CMY color, and seated color-wheel composition within the documented support scope.
- Beam presentation now uses target-local luminous flux, aperture, angle, Zoom, color, and intensity state without changing imported model scale.
- Added a one-metre reference cube for direct scene-scale checks and reliable Windows x64 Ninja build workflows.
- Indexed gobo angle changes now update reusable presentation resources parametrically without image composition, vectorization, mesh generation, or topology rebuilds.

## Fixes

- Made Peraviz arguments after Godot's `--` authoritative, added explicit startup diagnostic configuration and real resource tests for distinct full/no-beams/transforms-only behavior. Corrected current dense visibility reporting and isolated legacy compatibility telemetry.
- Fixed a dense handle/Callable shutdown cycle reproducing 2,193 leaked ObjectDB instances for 1,095 outputs. Added load/unload/reload and loaded-scene shutdown checks, and removed proven unreachable fixed-row presentation helpers.

- Fixed fresh-checkout script loading by replacing the dense beam cache's global class dependency with explicit preloads. Preserved live light visibility during resource discovery, added explicit dense-install failure handling and real-application beam/footprint lifecycle checks from a clean Godot cache. Windows runs with compilation errors are invalid for performance acceptance; full visual review comes first.

- Corrected conflicting SpotLight Node/RID visibility and missing bound-prism unchanged guards in the native dense presentation bridge. Diagnostic no-beams now suppresses light/beam/gobo renderer work after one cleanup while preserving held state and emissive apertures. Added actual mutation counters and a 1,095-output regression; canonical Windows performance validation remains pending.

- Kept Shader Beam Proxy resources under their active renderer's ownership so ordinary DMX updates no longer hide and immediately reshow them, and made Quick Preset retain its selected value with a clear Custom state after manual edits.
- Enabled directional shadow split blending for smoother cascaded directional-shadow transitions. This isolated option has a moderate cost and does not change spotlight projectors, volumetric fog, or beam rendering.
- Restored crisp surface gobo projection on Godot 4.7 by managing the projector's required shadow state, and prevented Visual Settings refreshes from replacing held beam intensity with zero when optional metadata is absent.
- Corrected fog shader compilation and kept projector and native-shadow spotlight instances active during DMX playback.
- Restored Vector Gobo Prism as the startup reference, rebound native renderer targets after gobo topology replacement, and changed Fog Volume to an analytic local-beam frustum without forcing global haze.
- Replaced the user-facing per-emitter fog experiment with one auto-sized shared haze volume, synchronized native gobo texture and rotation across surface projectors and shadow masks, and removed stale presentation resources during live mode switching.
- Prevented missing optional gobo metadata from flooding the Godot debugger and limited native haze lights to authoritative active physical outputs.
- Kept rotating gobo footprints on the imported optical centerline by composing roll through the emitter basis instead of Euler angles, and made Visual Settings presets scalable through a dropdown.
- Fixture-generated lights now start fail-closed at zero energy before authoritative output arrives, while normal environment daylight and shadows remain independent.

- Corrected vector gobo silhouettes for complex concave artwork, preserved raster cut-outs and nested islands in prism caps and walls, and aligned asymmetric artwork and indexed rotation with the documented source-image convention. Adaptive cached-beam simplification now reduces large curves more aggressively, removes redundant faces and reverse-turn artifacts, and retains small star-field details.

- Prevented beam-optics debug axes from appearing as red shafts during normal playback, stopped Dimmer changes from requesting expensive beam-topology work, and restored beams that first receive a zero Dimmer value before becoming visible.

- Preserved selected gobos and continuous rotation across renderer refreshes, asset updates, and DMX runtime binding rebuilds, so held lighting state no longer requires a new Art-Net value change to reappear.
- Fixed inconsistent continuous gobo rotation and clear/reselect recovery across repeated fixtures by making selection and motion state belong to the physical Beam/wheel layer instead of fixture-derived binding IDs.

- Corrected indexed gobo presentation so asymmetric gobos rotate around the beam axis without tilting, stretching, or changing beam size at intermediate angles.
- Restored live Dimmer, Pan, Tilt, and Zoom installation after the version 7 packed runtime migration, with validated setup decoding and retained version 6 compatibility.
- Restored live native Dimmer, Pan, Tilt, and Zoom updates after the compiled runtime setup contract was extended for future gobo motion.
- Retained extracted GDTF models and gobo media for the active scene so imported fixture assets remain available and repeated fixtures reuse cached content.
- Corrected contradictory zero-transmission color-filter handling while preserving coherent black filters and diagnostics for malformed data.
- Fixed Art-Net startup on Windows when another compatible lighting application already uses UDP port 6454.
- Corrected seated color-wheel selection boundaries, diagnostics, and renderer updates.
- Reduced noisy DMX diagnostics and prevented monitor text from stretching viewer panels.
- Corrected beam aperture, visual length, and multi-emitter brightness behavior.

## Documentation

- Consolidated runtime architecture, GDTF capability, static gobo, build, environment, and coordinate guidance into focused current sources of truth, including unambiguous source, mapped-scene, and renderer-child optical axes.
- Documented the mode-aware physical-output, control-group, and render-group architecture that will guide emitter aggregation, batching, and future beam-renderer performance work without weakening GDTF semantics.

## Internal changes

- Kept native target-application regression coverage aligned with canonical physical-output commit and signature-skip behavior.
- Aligned the native extension with the pinned Godot 4.7 compatibility contract and strengthened test inventory, native-class registration, and headless test validation.
- Added session-owned RAII storage for extracted runtime assets and removed generated Godot editor metadata from version control.
- Added a production-integrated native GDTF gobo scalar contract with exact semantic identities, generic structured mode dependencies, ChannelSet physical ranges, and standards-based node defaults as groundwork for later visible gobo motion.
- Moved live scene playback to native DMX subscriptions, generation-safe dirty-ID handoff, bounded latest-state coalescing, direct native runtime submission, and held-state rehydration without routing raw universe payloads through scripts.
- Corrected ordered ArtDmx sequence validation and receiver-session lifecycle, reduced endpoint work on the receive thread, drained sockets until would-block, and made Technical Monitor payload capture fresh-session, budgeted, and subordinate to scene playback.

### Professional application shell

- Added resizable Scene Explorer and contextual read-only Inspector, shared UUID
  selection, search, viewport framing and a compact application toolbar.
- Added independent panel toggles, restoreable distraction-free mode, F11
  nonexclusive fullscreen and migrated layout/UI-scale preferences.
- Moved connection and diagnostic tools into optional windows; FPS defaults off
  for new preferences. Added a shared dark theme and bundled vector icons.
- Removed the unused startup ping script and obsolete section/DMX UI bridges.
  MVR/PVZ ownership and the native rendering/DMX pipeline are preserved.
- MVR document mutations and standard MVR Pan/Tilt inversion evaluation remain
  deferred. See `application-ui.md` for controls, tradeoffs and editing handoff.

- Selection now shades the actual selected geometry in bright amber with a
  silhouette outline, preserving native materials and lens batching eligibility.
- Added a compact, real 3D navigation cube with 26 face/edge/corner surfaces,
  interactive compass, saved Home, drag orbit, 90-degree roll, adjacent-face
  arrows and the three CAD projection modes. Shift+middle orbits;
  middle pans, and double middle-click fits the scene.
- Increased UI contrast with pure-black panels and amber/yellow/orange accents;
  Art-Net reception is pure green, listening amber, and errors pure red.
