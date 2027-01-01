# GDTF support matrix

This is the single capability source of truth for GDTF semantics in the active production runtime. A parser recognizing a name does not imply a rendered feature.

Optional Fake Smoke is a Peraviz shaft-presentation effect; it does not add GDTF/DMX Fog or Haze channel semantics.

## Status definitions

- **Supported (verified scope):** compiled, evaluated, applied by the active native-to-Godot path, and covered by focused tests.
- **Partial:** a bounded production subset is implemented; the stated exclusions remain unsupported.
- **Parsed only:** data can be retained or classified, but no production renderer behavior is claimed.
- **Unsupported/deferred:** no production semantic/rendering contract exists.

## Runtime semantics

| Domain | Status | Current verified scope and limits |
| --- | --- | --- |
| Static model geometry | Partial | Selected-mode hierarchy and GeometryReference expansion; dotted/Unicode Model.File basenames; 3DS and GLB resources with selectable authored Low/Default/High tiers and deterministic fallback; default-on bounded native LOD is derived presentation for eligible opaque static 3DS/glTF casing, with exact original selectable; declared positive model dimensions fitted to transformed bounds; retained GLB hierarchy and shared raw resources. Named primitive approximations and tagged missing-part placeholders are presentation fallbacks, not exact standard-library meshes. No new animated/deforming-model support is claimed. |
| Selected DMX mode and patch | Partial | Native selected-mode `DMXChannel`/`LogicalChannel`/`ChannelFunction` compilation, ordered 1–4 byte sources, explicit or inferred ranges, and target IDs. Native routing resolves numbered breaks and supported GeometryReference instances; see the bounded addressing contract below. |
| Dimmer | Supported (verified scope) | Physical/normalized native evaluation and dirty target-oriented Intensity rows, including repeated targets. |
| Pan / Tilt | Supported (verified scope) | Physical-degree evaluation and component-oriented Transform rows. |
| Zoom | Supported (verified scope) | Native selected-mode physical full-angle evaluation, target-oriented BeamOptics rows, and cached Lightweight Prism aperture/spread mutation. |
| Nominal Beam source | Partial | [Physical source resolution](uniform-physical-color-pipeline.md) uses EmitterSpectrum measurements, CIE or visible wavelength, then a Planckian ColorTemperature approximation with a 6000 K default. Static sources initialize without color DMX. Custom ColorSpace transforms and spectral interactions remain unsupported. |
| Additive color | Partial | Linked emitters also support WW, CW, C, M, Y, GC, BC, BM and RM. Unlinked W can use explicit Beam temperature. Native target-local ColorAdd_R/G/B/W/RY/GY composition. Physical emitter resources are used where valid; documented renderer fallbacks cover incomplete data. RGB/RGBW Beam targets containing supported R, G and B inputs receive native implicit full-scale intensity only without an exact or ancestor explicit Dimmer. Existing physical color gain determines output, including zero emission at RGB zero. GeometryReference pixels retain independent addresses and lenses; None/Glow remain emission-only. CMY-only, wheel-only, filter-only and unsupported additive families receive no implicit intensity. |
| Subtractive color | Partial | Native ColorSub_C/M/Y acts on the resolved source. Linked filters use cached spectral or CIE shape and a single transmission factor. |
| CIE / CCT / Tint | Partial | Absolute CTO/CTB/CTC values take priority over linked insertion filters. [Placeholder filter banks](uniform-physical-color-pipeline.md) use relative Y. Native CIE xyY and Tint paths for supported physical records and documented approximations; calibrated spectral/CRI rendering and complete gamut handling remain deferred. |
| [Physical color wheels](physical-color-wheels.md) | Partial | Relative Color(n) sets, angular index, signed spin, stop, random, authored timing and ModeMaster including Color(n)Mode. Two spatial layers on vector shafts and custom footprints. Other receivers use aggregate transmission. Limited linked shortcut support. Audio and patterned multicolor slots remain unsupported. ColorEffects is diagnosed, retains source bytes/ranges/activation, and uses first-slot Color when linked to a wheel, otherwise unchanged base Color. Compatible emitters may aggregate these explicitly approximate resolved colors; shaft resolution does not imply effect support. Missing-resource fallback applies to wheel-owning identities or explicit unresolved links, not unrelated ColorMixReset/ColorCalibrationMode controls. Intentionally unlinked ColorEffects remains approximate; an explicit unresolved FX Wheel link remains a blocker. |
| Static seated `Gobo(n)` | Partial | Exact `WheelSlotIndex`, seated ChannelSet windows, native `GoboSelection`, open-slot clearing, cached masks, and bounded static multi-wheel binary composition. Invalid slot links produce diagnostics and still delimit neighboring ChannelSet ranges. See [Gobo control](GDTF_GOBO_CONTROL.md). |
| Gobo motion | Partial | [Wheel motion](gobo-wheel-motion.md) supports relative selection, WheelIndex, WheelSpin, WheelRandom, SelectSpin, SelectShake, WheelShake, PosShake, Pos and PosRotate. WheelMode follows authored ModeMaster links. Vector Prism and Custom share up to two stages. Native shadow/projector paths use a fixed approximation. Carrier geometry and shake are approximate. WheelAudio and SelectEffects are unsupported. |
| Beam geometry profile | Partial | Setup-time BeamType, BeamAngle, FieldAngle, BeamRadius, ThrowRatio, RectangleRatio, LuminousFlux, and ColorTemperature are retained for current renderer use. Each physical Beam retains its [static aperture and angle provenance](BEAM_GEOMETRY_AND_VISUAL_LENGTH.md#static-apertures-and-dmx-zoom) through presentation. Only addressed Zoom controls change the live angle. BeamType None and Glow remain emission-only and never allocate a projected cone. The reference Vector Prism and existing gobo surface path use a [shared approximate radial profile](vector-light-profile.md) anchored by BeamAngle/FieldAngle, with BeamType fallbacks. Open Wash/Fresnel/PC shafts add an approximate finite-source term near the lens. Custom Footprints and projectors use the shared angular profile. The aperture resolver retains raw, default, measured and presentation values separately. The compiled BeamType preserves explicit Spot so its profile and depth policy remain distinct from Wash. Open Spot/Wash/Fresnel/PC retain native unshadowed surface parameters without automatically owning realtime lights; see [bounded surface ownership](surface-light-ownership.md). Scalable visible open footprints, grouped presentation, measured photometry and Focus semantics remain incomplete. |
| [Iris](gdtf-iris-control.md) | Partial | Static, stepped, partial and reversed normalized or explicit Percent diameters. Noncyclic RealFade/RealAcceleration. Shared circular clipping in Vector Prism and Custom footprints. Native Spot fallback. |
| IrisStrobe, IrisPulseClose, IrisPulseOpen | Partial | Authored Hz and applicable Duration, TimeOffset, DutyCycle and MinimumOpening. Local SubChannelSet overrides and Annex F ramps. |
| IrisStrobeRandom, IrisRandomPulseClose, IrisRandomPulseOpen | Approximation | Seeded bounded jitter. MinimumOpening for all three and Duration only for random strobe. |
| IrisMode, IrisMSpeed, IrisReset | Partial | ModeMaster gates functions including across universes. No assumed vendor byte map. MSpeed and Reset remain diagnosed metadata. |
| Focus / Frost | Unsupported/deferred | No authoritative live renderer contract. |
| Prism selection/rotation | Parsed only | Names may be classified or retained; no production prism behavior is claimed. |
| Shutter / strobe | Partial/native | Numbered Shutter(n), Strobe, triangular StrobePulse, PulseOpen/PulseClose and explicitly approximate Random variants; persistent native phase, frequency and variable subphysical/SubChannelSet timing parameters, range transitions and generic ModeMaster. Shared ancestor and independent reference/multibreak outputs retain identity. See the bounded temporal contract below. |
| ModeMaster | Partial/native | Exact selected-mode Node paths resolve to stable DMXChannel or ChannelFunction identities, use resolution-aware inclusive `DMXValue` ranges, reach the production setup contract, and evaluate cycle-safely for instantaneous native scalars. Malformed, ambiguous, unresolved, and cyclic graphs are diagnosed during compilation. |
| Relations | Unsupported/deferred | Declarations are retained only for bounded diagnostics and shutter follower/dependent guards; no Multiply/Override evaluator is claimed. |
| Virtual attributes / DMXProfiles | Unsupported/deferred | No production evaluation contract. |
| Unsupported attributes | Parsed only or unsupported | Preserve/report data when possible; never infer support from legacy Godot helpers or generic enum values. |

## Shutter/strobe temporal playback

Semantics follow [GDTF 1.2 Tables 60–62](https://gdtf-share.com/help/developers/gdtf_1_2/file-format-definition/index.html)
and [Annexes B/F](https://gdtf-share.com/help/developers/gdtf_1_2/annex/index.html).
ChannelFunction PhysicalFrom/PhysicalTo default independently to 0/1. ChannelSet
DMXFrom defaults to 0/1; its end is the next set minus one or the parent boundary.
Label-only sets with both physical attributes omitted retain the parent function's
curve, projected onto the set's effective inclusive endpoints at setup compilation.
Sets with either physical endpoint supplied use a local interval, independently
inheriting the missing opposite parent endpoint. Explicit singletons use PhysicalFrom.
This documented Use Parent Physical compatibility policy resolves the domain ambiguity
without inferring behavior from names; see [the investigation](strobe-fps-investigation.md).
Ranges are intersected with their parent in ordered 8/16/24/32-bit resolution;
descending ranges remain descending.
Malformed/nonfinite supplied values and duplicate sets are diagnosed, not defaulted.
Nonstandard DMXTo is diagnosed and ignored for shutters. Function ends follow the
next declared XML function start minus one; a reset/equal start ends the previous
conditional container at the source maximum. Duplicate unconditional starts remain
invalid. A malformed next start withholds that unbounded function while independently
bounded valid functions survive. Unnamed function prefixes retain their parent physical mapping.

Square flashes use Duration (default 0.025 s for standard Shutter strobe).
Annex F triangle/ramp pulses use DutyCycle (default 100%) and TimeOffset at the
pulse's end (default 100%). Constant and variable SubPhysicalUnits and locally Type-linked SubChannelSet overrides
for Duration, DutyCycle and TimeOffset are evaluated over the parent function domain,
independently of ChannelSet frequency intervals. Descending intervals are retained.
Duplicate, malformed, unresolved and profiled overrides remain guarded. Zero Hz produces no temporal modulation
(unmodulated/open presentation policy); negative/unrepresentable Hz never becomes an
arbitrary flashing rate. Explicit English polarity labels use a normalized, exact
whitelist (status 1). An unnamed ChannelSet uses its parent function's label,
including an optional trailing number such as `Open 2`. A named set uses its
own label. This compatibility rule uses authored names rather than treating
physical values or DMX endpoints as a universal polarity rule. Ambiguous labels
remain diagnosed with the function and affected interval.

Split StrobeFrequency/Duration use the existing ModeMaster graph. A ChannelFunction
master selects its typed mode; channel-wide masters select among the current typed
mode ranges without a generic selector overriding the waveform. StrobeRate means
time between flashes and remains explicitly unsupported; it is never treated as Hz.
A shutter's mode, frequency, duration and nested activation sources may occupy different
explicitly resolved breaks/universes. One authority owner uses the existing held-input
graph; any participating byte change invalidates that authority without another owner
packet. Channel-wide typed mode candidates retain their own additional activation
root, including nested and cross-universe ModeMaster links. Invalid/missing routes
and cycles remain guarded. Auto Span eligibility is unchanged.

**Peraviz random approximation (status 1):** all four numbered Random families and
StrobeModeRandom variants use the declared nominal Hz, with one deterministic event
per nominal cycle. Event positions are uniformly jittered in the middle half of each
cycle; intervals lie in [0.5,1.5]/Hz and the long-run rate converges to the declared Hz.
Counter hashing keys fixture-local compiled control authority, activation revision, function
and event index; physical outputs sharing one ancestor shutter share exactly one sequence.
Hold/identical DMX preserve the sequence; frequency changes retain its event position;
new function/waveform activations restart it. Square flashes retain Duration. Random
pulses reuse triangle/increasing/decreasing shapes, declared shape parameters or
Peraviz defaults of full-period duty/end offset; overlapping windows combine by maximum,
never additive brightness. GDTF does not prescribe this distribution or manufacturer-exact
random pulse timing. Only two candidate events are sampled, without RNG state or catch-up loops.

All envelopes multiply existing shafts, footprints, material/GPU lenses and owned
Native/reference light energy independently of canonical Color/Dimmer. Render/Control
Groups require identical complete temporal authority plus the existing optical/control
proofs. Shared Random controls retain eligible aggregate shafts and GPU lens batching;
independent cells/banks use separate sequences and unsafe groups fall back at setup,
never regrouping per flash. Co-patched fixtures remain independent.
Unknown custom effects, ambiguous activation, unsupported SubChannelSets and unresolved
shutter parameter chains remain open with bounded `PVZ-SHUTTER-*` diagnostics.
Installed unsupported bindings publish status 2; unresolved layers have no playback route.
Explicit ChannelFunction DMXProfiles and Relation followers (including their shutter
activation dependents) are guarded rather than silently claiming linear physical fidelity.
Relations and general DMXProfile evaluation remain deferred. See the
[shutter fidelity audit](gdtf-shutter-fidelity-audit.md) for evidence and bounded follow-ups.

For real-scene diagnosis, set `PERAVIZ_SHUTTER_TRACE=<fixture UUID>` before import
(optional `PERAVIZ_SHUTTER_TRACE_TARGET=<physical target ID>`, otherwise first output),
use serial evaluation, then click **Copy shutter diagnostic** in Debug. The selected
fixture or configured UUID is inspected; manual fixture overrides need not be enabled.
The native `get_shutter_trace(uuid, target)` API returns at most 64 cached rows: identities,
reference path, MVR/native addressing, raw/resolution, function/set/mode ranges, physical
endpoints, effective Hz/waveform/parameters, status, authority ID/member count and native
aggregation eligibility/reason. The Debug report adds actual aggregation/rejection state.
No XML or sources are re-evaluated.
Worker ownership returns an explicit unavailable reason. Its frozen-parameter 20-event
sampling probe compares exact windows with 15/30/60/120 FPS; missed windows diagnose visual
aliasing, not incorrect Hz. No smoothing or brightness compensation changes the reference.

Production ZIP/native and Godot regressions cover defaults, range edges, split modes,
independent random outputs, hold, gobo concurrency, renderer parity/replacement, async
handoff and unchanged archives. Visible flashing remains limited by presentation sampling;
full GDTF compliance, Windows GUI/hardware timing and manufacturer-exact random effects
are not claimed by this synthetic coverage.

## MVR/GDTF import and native addressing

Expectations follow [MVR 1.6 Address, Tables 50–51](https://github.com/mvrdevelopment/spec/blob/main/mvr-spec.md#node-definition-address)
and [GDTF 1.2 Tables 48–49/DMXChannel](https://github.com/mvrdevelopment/spec/blob/main/gdtf-spec.md).
MVR entries retain their unique, zero-based break identity (default 0), original
order, explicit/default flag and parsed absolute or one-based `Universe.Address`.
GDTF numbered break **n** resolves only to MVR break **n−1**, independent of entry
order; no break identifier is added to a universe. GDTF's absent DMXBreak means 1.

| Case | Verified production coverage | Status |
| --- | --- | --- |
| Primary patch and independent targets | Absolute/dotted addresses, universe offset −1/0, nonzero starts, UUID/component/target identities, reflected hierarchy/pivots, independent RGB/Dimmer, gobo media | Existing behavior preserved |
| Multiple and sparse breaks | One fixture reads distinct universes; native sparse MVR break 7 → GDTF break 8, without requiring primary 0 | Supported |
| Optional Peraviz Auto Span | Project `off` / default `auto_safe` / `auto_overlap`; native setup-only occupancy with order-independent conservative admission; shared inputs retain independent ownership; complete direct controls survive strict overflow while incomplete Color/byte/dependency groups are omitted | Partial; Advanced GUI and PVZ policy persistence; wheel/gobo/shutter/unknown/nested reference Auto Span remains guarded; see [Auto Span](dmx-auto-span.md) |
| Ordered source bytes | Native noncontiguous 16/32-bit sources; actual renderer 16-bit Pan and 24-bit Tilt on explicit break 2 | Supported up to four bytes; never truncate an invalid fine byte |
| Repeated GeometryReference | Distinct qualified source paths, numbered-break offsets, final-child Overwrite mapping, independent RGB/Dimmer, same-instance ModeMaster and common-ancestor controls | Supported for one reference level |
| Shared assets and lifecycle | Immutable models/media shared; fixture state independent; archive SHA-256, held universes, per-instance blackout/restore, serial/forced native async playback, renderer replacement and reload | Verified scoped support |
| Co-patching | Six physical outputs retain independent identities with shared cross-fixture input | Allowed; no automatic identity merging |
| Duplicate/malformed/missing patches; ambiguous geometry | Bounded native diagnostics, no legacy-metadata bypass, source geometry retained | Invalid/unresolved; affected fixture bindings withheld |
| Nested reference routing, cross-instance ModeMaster, cross-universe reference offsets | Explicit native guard rather than guessed routing | Follow-up; no support claimed |

Reference children correspond in ascending order to the numbered breaks used by
referenced channels; their DMXBreak must identify that source break. The final
child supplies Overwrite's effective break/offset. Offsets are one-based and added
to every ordered byte; supported reference DMXAddress forms are 1–512 and `1.Address`.
GeometryReference offsets crossing the currently supported first 512-slot break remain guarded (valid broader GDTF DMXAddress forms are unsupported, not intrinsically invalid). Patch-adjusted continuation follows the Peraviz project policy; declined spans retain complete supported direct controls and omit incomplete groups without decoding missing bytes. Explicit breaks never become a continuous stream. Mechanical
hierarchies and source geometries are not rewritten. Existing inherited control
ownership and ChannelFunction/ModeMaster evaluation remain unchanged; this adds
addressing, not new composition/Relation semantics.

`test_import_compatibility_baseline.gd` and `import_compatibility_test.h` extend the
existing production harnesses with deterministic public ZIPs, native compilation,
universe snapshots and actual renderer/lens checks. The forced-worker variant has
no gobo domains. Native parallel presentation tests cover paired gobo commands separately.
This is behavioral coverage, not full specification compliance, schema certification,
a vendor corpus or external hardware validation. Unknown data stays in the untouched
source archive; no editor/export representation is added.

`PVZ-MVR-DMX-PATCH-UNSUPPORTED` validates standard entries; the GDTF equivalent
validates effective instance sources and dependencies. Genuinely invalid/unresolved source patches withhold the affected fixture atomically, preserving independent valid fixtures and graphical geometry. Strict overflow omits controls that extend beyond their authored break, including whole multi-byte values, optical bindings and dependent groups. Complete independent controls remain available in the same universe. Eligible direct-control fixtures can still use Auto Span. Warnings remain bounded; complete structured issues are available in
`compile_diagnostics`, without raw XML dumps. The legacy single-universe metadata API
withholds complex patches; only compiled native routing drives production playback.
Nonstandard scalar MVR addresses remain a compatibility fallback only when standard
Addresses is absent. Parser-only legacy definitions without geometry trees retain
existing identities; this does not establish geometry validity.
An explicit blank GDTF `DMXChannel.Offset` is accepted as the addressless default
(`None`) for compatibility with exporters. These channels consume no physical
slots. Malformed physical offsets still withhold the affected fixture's DMX
bindings and identify the declaration and geometry in the diagnostic.

Perastage's [address reader](https://github.com/PeramatoG/Perastage/blob/78a70c2d467e4147ce3a5f25935638b73ccd237a/mvr/mvr_fixture_addresses.cpp)
and patch tests informed entry retention/duplicate rejection; no editor/rendering
code is transplanted. Existing compatibility-offset media leases retire at the next
native preparation; immediate SceneTree-only retirement remains a separate follow-up.

## Interpretation boundary

Native C++ owns the supported semantic paths and prepares renderer-ready values. Godot applies those values to registered targets and owns visual approximations. Peraviz-specific fallbacks—such as incomplete color-resource fallbacks, visual beam length, and indexed color-wheel aggregate display—are renderer compatibility behavior, not official GDTF semantics. Their focused documents label them explicitly.

## Realtime transport note

The native subscription, mailbox, and direct pump are the active transport path and do not expand GDTF attribute support. Pan/Tilt remains immediate physical-degree evaluation in this pass; `RealFade` and `RealAcceleration` physical response is not yet claimed.

### MVR fixture DMX inversion

`DMXInvertPan` / `DMXInvertTilt` are MVR Fixture children, not GDTF attributes.
Supported 1–4-byte assembled values invert as `maximum - raw` per mechanical
consumer before active function range selection and physical mapping. Shared
source caches and ModeMaster input bytes remain unchanged; qualified Pan/Tilt
targets retain fixture ownership. Malformed/duplicate flags diagnose and exclude
the fixture from live compilation instead of guessing. See
[mvr-document-editing.md](mvr-document-editing.md) for editing/persistence scope.

### Native mode catalog

Mode choices are read in authored order from the resolved GDTF description.
Each entry exposes its exact name, description, root geometry and per-break
footprint when every physical source can be resolved. Footprints reflect the
highest routed byte offset, including GeometryReference offsets, and omit
virtual channels. Duplicate names and unresolved geometry or routing receive
diagnostics. Mode editing retains supported controls when other attributes are unavailable
and reports that partial coverage. It supports live control topology changes
with shared geometry and alternative authored roots when their renderer targets
can be resolved. Modes with unresolved sources or no installable runtime are
unavailable for switching. Existing optical, virtual-channel and GeometryReference
limits continue to apply.


The selector can change a fixture's absent or unresolved MVR mode reference
when the resolved GDTF contains a usable mode and the prior presentation is
recoverable. The same importer/compiler resolves Undo, including deterministic
legacy aliases where supported. The editor preserves the original authored value
and its XML presence in history. A missing Gobo motion Wheel link is a
recoverable visualization warning. That motion remains unavailable and
independent controls can still be installed. Duplicate declarations, unresolved
patch routing, archive bounds and unsafe geometry remain guarded.
