#pragma once

#include "runtime/color_science.h"
#include "runtime/visual_runtime_types.h"
#include "scene_model.h"
#include <algorithm>

namespace peraviz::gdtf_runtime {

// Resolve the GDTF table 41 white source once, separately from output flux and additive channels.
inline void resolve_beam_source(runtime::CompiledBeamOpticalProfile &beam, const SceneNode &node,
        const std::vector<runtime::CompiledEmitterResource> &emitters, std::vector<runtime::CompiledRuntimeDiagnostic> &diagnostics) {
    beam.temperature_source = node.invalid_temperature ? "invalid-fallback" :
        node.has_color_temperature ? "explicit" : "gdtf-default";
    if (node.has_color_temperature) beam.color_temperature = node.color_temperature;
    if (node.invalid_temperature || beam.color_temperature < 1667 || beam.color_temperature > 25000)
        diagnostics.push_back({"PVZ-GDTF-CCT-RANGE", "warning",
            "Missing usable Kelvin value or outside the Planckian fit. Invalid values use 6000 K and the fit is bounded to 1667..25000 K.", beam.geometry_key});
    beam.emitter_spectrum = node.emitter_spectrum;
    if (!beam.emitter_spectrum.empty()) {
        const auto it = std::find_if(emitters.begin(),emitters.end(),[&](const auto &e){return e.name == beam.emitter_spectrum;});
        if (it != emitters.end() && it->valid) {
            double peak;
            const auto rgb = runtime::normalize_color_gain({it->fallback_linear_r,it->fallback_linear_g,it->fallback_linear_b},peak);
            beam.source_rgb = {rgb.r,rgb.g,rgb.b};
            const bool measured = std::any_of(it->measurements.begin(),it->measurements.end(),[](const auto &m){return m.has_spectrum_xyz;});
            beam.source_method = measured ? "spectrum" : it->color.valid ? "cie" : "dominant-wavelength";
            return;
        }
        diagnostics.push_back({it == emitters.end() ? "PVZ-GDTF-BEAM-EMITTER-MISSING" : "PVZ-GDTF-BEAM-EMITTER-INVALID",
            "warning", "Unusable EmitterSpectrum. Using the Beam blackbody source.",beam.geometry_key+" emitter="+beam.emitter_spectrum});
        beam.source_method = "planckian-fallback";
    }
    const auto rgb = runtime::cct_to_linear_srgb(beam.color_temperature);
    beam.source_rgb = {rgb.r,rgb.g,rgb.b};
}

} // namespace peraviz::gdtf_runtime
