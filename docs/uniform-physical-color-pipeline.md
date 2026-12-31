# Uniform physical GDTF color pipeline

## Specification and production audit

The [GDTF 1.2 source](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf-spec.md) defines Emitter, Filter and Measurement in tables 16–19, Beam in table 41 and ChannelFunction in table 60. The [official attribute descriptions](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/gdtf_attributes_with_description.json#L1247-L1284) specify **resulting** temperature in Kelvin for CTO, CTB and CTC. The conversion, gamut limits and rendering choices below are Peraviz approximations.

At main `d926ad2`, the application imported the Beam temperature but initialized static dense RGB to (1,1,1). A loopback ArtDMX capture of the synthetic MVR gave that same result for every dimmer-only source from 2700 to 8000 K. Only DMX color programs could change it. Beam.EmitterSpectrum retained a legacy wavelength lookup. The compiler cached measured XYZ but the evaluator used fallback colors. Packed setup retained resource IDs without the corresponding Emitter and Filter records. A linked half-transmission filter produced generic cyan at full gain. Direct filters could also apply CIE Y twice. The 0.04 temperature strength in load_scene.gd belongs to the legacy path without render-ready values. It cannot correct native rows.

## Source and setup

* Each expanded Beam retains its selected-mode identity, emitter link, Kelvin value, temperature provenance and source method. Missing temperature uses the GDTF default 6000 K. Malformed, non-finite or non-positive values use 6000 K with an invalid-fallback warning. Positive values are retained even outside the fit range.
* An exact Beam.EmitterSpectrum link defines the white source for subtractive mixing. Peraviz prefers the highest usable measured spectrum, then explicit CIE xy, then an approximate visible dominant wavelength. Missing or unusable named links have separate diagnostics and fall back to the blackbody. No link selects the standard blackbody directly. Neither lamp names nor manufacturers influence this selection.
* The blackbody approximation uses the Kang et al. (2002) piecewise Planckian locus fit in CIE 1931 xy, bounded to 1667–25000 K. xyY maps to XYZ via X=xY/y and Z=(1−x−y)Y/y. The existing D65 linear sRGB matrix converts XYZ. Negative out-of-gamut channels are clipped. 6500 K blackbody and D65 differ slightly.
* The setup manifest carries the initial renderer sRGB and gain. Dense state seeds each physical member, including emission-only None and Glow. Additive outputs start dark. Fixture reactivation resets to the binding source. Replaced modes install fresh sources while unchanged members replay held values. Static-only sources have no color consumer, synthetic channel or periodic color work.
* Packed setup v14 includes compact numeric emitter/filter coefficients and the source for dynamic color or wheel targets. Older layouts retain their legacy defaults. Wheel-only targets start with their nominal linear base. Serial and parallel prefetch share the same color kernel. The live EmitterColor row remains sRGB plus linear gain. Godot binds the result to shafts, lens materials or MultiMesh data, Custom Footprints and enabled native lights. Control and render grouping compare resolved source values in addition to existing controls, aperture and energy checks.

## Composition and energy

1. Valid linked additive emitters supply linear contributions. Full-output spectral shape takes priority over CIE xy and dominant wavelength. Full-scale relative Y scales each characterized contribution before addition. Physical resource Y above one uses the existing percentage convention. Valid zero Y can contribute zero. A missing relative Y uses unit luminance for the characterized shape. The evaluator preserves measured candela metadata without inferring a lumen conversion or calibrating independent measurement curves.
2. Uncharacterized R/G/B use linear primaries. RY and GY retain the existing amber and lime approximations. W uses explicit Beam temperature only without an EmitterSpectrum link, otherwise neutral RGB. WW, CW, C, M, Y, GC, BC, BM and RM require linked emitters. RGB receives no blanket Beam tint. A complete direct CIE_X/Y/Brightness overrides the mix. The RGB-without-Dimmer intensity rule is unchanged.
3. An absolute CTO/CTB/CTC value replaces nominal white and uncharacterized W once. For arbitrary additive or direct colors the bounded approximation modulates the linear components relative to neutral RGB. Multiple active controls use the last compiled result. Absolute temperature takes precedence over a linked filter because kelvin cannot be used as an insertion fraction. CMY attenuation and measured filter shape/transmission act on the resulting source. Full insertion uses measured Transmission when available, otherwise relative Y or unity. Shape is peak-normalized separately. Partial insertion interpolates shape and scalar from identity. Unlinked Tint uses the existing bounded green/magenta shift. Ordered seated wheel layers multiply the target-local base once. Wheel metadata never adds a second uniform color.
4. Nominal source chromaticity has unit peak so temperature alone does not change nominal color gain or authored Beam lumens. This preserves existing renderer scale and does not guarantee constant perceived brightness. Additive contributions are summed in linear light. The renderer decomposition stores the maximum component as gain and encodes the remaining normalized RGB to sRGB. Wheel composition reconstructs linear color including gain before applying its layers. Exact black remains zero. Flux scales, Dimmer, shutter modulation, the existing perceptual shaft gain and user lens/surface/shaft multipliers retain separate ownership.

Spectra must have finite, increasing wavelengths, non-negative energy and a usable visible result. Compilation integrates samples with trapezoidal spacing against the existing analytic CIE observer approximation. A single full-output shape and bounded RGB transmission cannot reproduce arbitrary spectral interactions. ChannelFunction ColorSpace names are parsed but custom primary transforms and gamut mapping remain unsupported. Spatial splits, temporal wheel effects, filament behavior and CRI simulation remain outside this model.

## Reproduction and hardware check

Run `test_physical_sources.gd` under headless Godot 4.8 with Forward+ and a built extension. It generates an original MVR, sends ArtDMX, converts renderer sRGB back to xy and checks physical rows, shaft uniforms, material and footprint values. Use `PERAVIZ_NATIVE_EVALUATION=serial` and `parallel` for both evaluation paths. Existing wheel, shutter, activation and group tests exercise the shared consumers.

On the Windows RTX 3070 machine, run `python tests/integration/generate_physical_sources.py sources.mvr` and import the result. Select Forward+ and Vector Gobo Prism. Fix the camera, exposure, atmosphere, receiver material, throw and all gains. Send Art-Net universe 0 with slots 1, 9, 17, 25, 33 and 41 equal. Capture the six sources at 64, 128 and 255, then 0 and 255 again. Check a smooth warm-to-cool progression, matching lens/shaft/footprint hues and complete blackout. Switch from Custom Footprints to native lights, reload the project and compare at the same settings. Record GPU frame times separately with the GPU profiler.

## Regression and CPU measurements

Local Linux debug validation passed all 21 native CTests. The physical source application test passed with serial and forced parallel evaluation. It checks 29 physical emitters including two GeometryReference instances, 2700/3090/3200/5600/6500/8000 K, invalid and missing data, linked spectra and CIE, warm/cool emitters, additive zero, filters, Tint and absolute corrections. The source xy tolerance is 0.004. At full insertion the synthetic filter now preserves the 3200 K source within that tolerance with gain 0.5. Blackout and recovery via Dimmer alone produced no additional color evaluations.

The same Godot 4.8 headless Forward+ `test_render_emitter_groups.gd` ran on main and the changed build, pinned to logical CPU 2. The grouped workload changes one RGB channel on 20 heads of 50 members over 60 ticks. The second workload uses independently addressed RGB pixels. Times are accumulated CPU-side intervals from the existing diagnostics. The first changed run captured both intervals but later exceeded the five-second asynchronous poll deadline under concurrent load. A repeat with the same CPU affinity and deadline passed. Both runs had identical work counts. The times below show the range of both runs on a shared host. They do not establish a speedup or a stable frame-time bound.

| Counter or interval | d926ad2 | Physical sources |
| --- | ---: | ---: |
| Native inputs / targets cooked / color rows | 60000 / 60000 / 60000 | 60000 / 60000 / 60000 |
| Renderer rows / lens material writes | 1200 / 60000 | 1200 / 60000 |
| Color evaluation / composition (ms) | 114.44 / 122.88 | 88.04–111.36 / 114.53–117.92 |
| Physical presentation / reduction / materials (ms) | 87.87 / 26.75 / 64.69 | 77.81–274.36 / 22.63–25.22 / 58.21–66.99 |
| Aggregate shafts created / individual shafts / custom projectors | 20 / 0 / 1000 | 20 / 0 / 1000 |
| Independent shafts / instanced lenses / MultiMesh nodes | 1000 / 960 / 60 | 1000 / 960 / 60 |
| Independent dynamic shaft writes / topology rebuilds | 6000 / 0 | 6000 / 0 |
| Independent lens packing (ms) | 3.65 | 3.02–3.68 |

Allocation counts describe renderer resources, excluding general heap traffic. The native dense-state test separately checks warmed allocations. No GPU timings or hardware images were available.

## Placeholder filter banks

For linked channels Peraviz falls back to Filter ColorCIE shape and normalized Y once when at least three filters exist and **every** filter has positive valid Y and exactly one non-spectral measurement at 100% with explicit zero transmission. This compatibility heuristic emits `PVZ-GDTF-FILTER-BANK-ZERO` at compilation. Raw measurements are retained. Mixed banks, isolated zeros and measured curves keep their existing behavior. Wheel slots retain their separate corroboration rule. ColorCIE percentage values up to 100.0001 are clamped to 100 at the upper boundary to accommodate export roundoff.

## Spatial wheel transmission

[Physical color wheels](physical-color-wheels.md) publish a per-layer correction alongside the existing uniform result. The native aggregate remains the source for seated wheels, lens emission and other uniform receivers. A spatial shader replaces each supported layer's mean transmission by its local transmission in linear RGB. Source gain, temperature and dimmer stay under the same upstream authority.
