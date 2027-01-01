# GDTF gobo control

This document defines the authoritative production gobo contract: static seated selection, bounded static multi-wheel composition, indexed selected-gobo position and continuous selected-gobo rotation within the boundary below.

## Supported static contract

For selected-mode `Gobo(n)` ChannelFunctions, native C++ compiles indexed wheel identity, wheel instance order, exact one-based `WheelSlotIndex`, seated ChannelSet DMX windows, stable asset IDs, and exact Beam render-target IDs. The native runtime evaluates the active window and emits a dirty `GoboSelection` row containing fixture, Beam target, wheel, wheel instance, slot, asset, selection mode, change mask, and revision. The section's reserved float is structural and has no gobo meaning.

During structural setup, `NativeGoboResourceRegistry` loads and retains original PNG/mask resources and prepares reusable normalized vector-prism topology. Live rows select these registered resources by stable numeric ID; they do not carry paths, images, or semantic dictionaries. An open or missing-media slot clears deterministically.

Vector topology uses the source artwork convention: image X points right and image Y points down when viewed along the emitted beam toward its projected footprint. Opaque and bounded transparent raster regions produce explicit contour rings; nesting determines fill parity (outer, hole, island). Setup-time simplification removes low-area vertices from large continuous contours, rejects removals that reverse either neighboring turn, and protects small disconnected rings such as star-field points. A shared hard budget remains the fallback for unusually complex artwork. The mesh intentionally remains linear rather than using runtime curves: curves would still require tessellation before extrusion and could overshoot narrow holes. Renderer alignment applies no implicit mirror or half-turn, and positive indexed gobo angles rotate that source-oriented shape positively around the emitted optical axis. Optical compatibility transforms never alter or invalidate cached topology.

## Static multi-wheel composition

When more than one seated gobo wheel targets the same Beam and all selected layers are static, Godot forms a canonical ordered key, multiplies the binary masks, caches the composed mask, and vectorizes that combination once. Topology excludes fixture UUID and live presentation values so repeated fixtures can reuse it. Original masks remain independently retained.

This fast path covers selections without position commands. With two seated gobos and at least one position or rotation command, the [moving pair path](dynamic-gobo-composition.md) samples both original images independently.

## Selected-gobo rotation

Exact `Gobo(n)Pos` and `Gobo(n)PosRotate` bindings cross the version 7 packed setup contract with their physical Angle or AngularSpeed range and generic ModeMaster activation chain. Native C++ evaluates changed source or activation-master bytes and emits dirty-only protocol 2.3 `GoboRotation` phase/velocity commands. Godot advances continuous presentation locally between commands and applies the physical angle parametrically to the reusable selected-gobo layer; it does not add `PlacementOffset`, rotate Pan/Tilt geometry, or rebuild gobo topology.

Selection and rotation dirty state are owned by Beam render target plus one-based wheel instance, never by hashed binding IDs. When `Gobo(n)Pos` and `Gobo(n)PosRotate` are simultaneously active independent controls, Peraviz treats Pos as a base-phase contribution that rebases only when Pos changes and PosRotate as the signed velocity contribution. This combination is a documented Peraviz interpretation because GDTF does not define an arbitration rule for simultaneous independent controls. Multiple active contributors of the same semantic use parser declaration order with a bounded ambiguity diagnostic.

Each Beam and wheel instance retains its phase across selection and open-slot changes. One visible layer uses the original parametric path. Two visible layers share one sampled pose between the shaft and Custom footprint. A stopped pair keeps its indexed transforms.

Volumetric shader-mask presentation combines renderer alignment with Pos in its per-instance transverse-UV rotation. Reusable vector-prism presentation spins around the topology's raw mesh-local Y longitudinal axis, which the renderer maps onto the light-local optical axis. Vector Prism and the surface projector consume one [Optical Projection State](optical-projection-state.md). The projector derives an absolute local roll from the immutable base optical basis; the prism converts its resolved artwork basis into that parent frame without incremental compensation. Optics refresh retains native phase and topology identity. Pan/Tilt geometry remains untouched. The compatibility shader path retains its UV rotation conversion.

## Wheel passage and effects

[Wheel motion](gobo-wheel-motion.md) extends the seated contract with continuous relative sets, absolute WheelIndex, signed WheelSpin, SelectSpin, SelectShake, WheelShake, PosShake and seeded WheelRandom. WheelMode operates only through authored activation links. A stage may include the current and next images with opaque carrier between them. The original pointed and stationary paths remain available.

The peak amplitude is a percentage of image diameter. PlacementOffset orients the carrier motion. Independent artwork rotation is local to the aperture. The renderer approximates spacing, motion curves and rotational shake. SelectEffects, WheelAudio, independent transforms above two stages and full moving native projectors remain unsupported.

Legacy GDScript resolvers, metadata, projector logic, and attribute grouping may remain for compatibility, inspection, debugging, or transition. They are not the authoritative live GDTF semantic path and their presence does not make a feature supported.

The parser-owned native contract now preserves the exact, wheel-indexed identities `Gobo(n)`, `Gobo(n)SelectSpin`, `Gobo(n)SelectShake`, `Gobo(n)SelectEffects`, `Gobo(n)WheelIndex`, `Gobo(n)WheelSpin`, `Gobo(n)WheelShake`, `Gobo(n)WheelRandom`, `Gobo(n)WheelAudio`, `Gobo(n)Pos`, `Gobo(n)PosRotate`, and `Gobo(n)PosShake`. Setup compilation carries exact motion scope, Beam target, wheel, source, ChannelSet physical ranges, and generic ChannelFunction `ModeMaster`, `ModeFrom`, and `ModeTo` activation into `CompiledRuntimeScene`. Activation-only sources preserve dependencies on non-gobo channels, and native evaluation can select an instantaneous active semantic and physical scalar without XML or name lookup.

## Related contracts

- [Runtime architecture](architecture.md)
- [GDTF support matrix](gdtf-support-matrix.md)
- [Runtime storage policy](runtime-storage-policy.md)
- [Beam rendering modes](BEAM_RENDERING_MODES.md)

The [gobo hot-path audit](gobo-hotpath-and-render-isolation.md) records deterministic
rotation/Random regressions and startup renderer isolation. Angular presentation
retains resource bindings; selection and actual resource changes still rebind.
