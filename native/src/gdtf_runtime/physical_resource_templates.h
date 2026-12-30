#pragma once
#include "gdtf_runtime/compiled_gdtf_fixture.h"
#include "runtime/visual_runtime_types.h"
#include "runtime/color_science.h"
#include <algorithm>

namespace peraviz::gdtf_runtime {
using PhysicalResourceTemplates = std::pair<std::vector<runtime::CompiledEmitterResource>, std::vector<runtime::CompiledFilterResource>>;
// Recognize exporters that write a placeholder zero across an entire visible
// filter bank. A single blackout, a curve or spectral data must remain authoritative.
inline bool has_placeholder_filter_bank(const CompiledGdtfFixtureType &type) {
    return type.filters.size() >= 3 && std::all_of(type.filters.begin(), type.filters.end(), [](const PhysicalFilterResource &filter) {
        if (!filter.color.valid || filter.color.Y <= 0.0 || filter.measurements.size() != 1) return false;
        const auto &m = filter.measurements.front();
        return m.physical_state == ParsedNumericState::Valid && m.physical_percent == 100.0 &&
               m.transmission_state == ParsedNumericState::Valid && m.transmission == 0.0 && m.spectral_points.empty();
    });
}

// Integrates immutable spectra and fallback colors once per selected definition;
// resource IDs remain definition-local until the scene compiler binds each fixture UUID.
inline PhysicalResourceTemplates compile_physical_resource_templates(const CompiledGdtfFixtureType &fixture_type) {
    PhysicalResourceTemplates resources;
    for (const PhysicalEmitterResource &emitter : fixture_type.emitters) {
        runtime::CompiledEmitterResource compiled;
        compiled.resource_id = emitter.id;
        compiled.name = emitter.name;
        compiled.color = {emitter.color.x, emitter.color.y, emitter.color.Y, emitter.color.valid};
        compiled.dominant_wavelength_nm = emitter.dominant_wavelength_nm;
        compiled.has_dominant_wavelength = emitter.has_dominant_wavelength;
        for (const PhysicalColorMeasurement &measurement : emitter.measurements) {
            runtime::CompiledColorMeasurement cm;
            cm.physical_percent = measurement.physical_percent;
            cm.luminous_intensity = measurement.luminous_intensity;
            cm.transmission = measurement.transmission;
            cm.interpolation_to = measurement.interpolation_to;
            for (const PhysicalSpectralPoint &point : measurement.spectral_points) cm.spectral_points.push_back({point.wavelength_nm, point.energy});
            std::vector<runtime::SpectralSample> samples;
            for (const runtime::CompiledSpectralPoint &point : cm.spectral_points) samples.push_back({point.wavelength_nm, point.energy});
            const runtime::CieXyz xyz = runtime::spectrum_to_xyz(samples);
            cm.has_spectrum_xyz = xyz.valid;
            cm.xyz_x = xyz.x; cm.xyz_y = xyz.y; cm.xyz_z = xyz.z;
            compiled.measurements.push_back(cm);
        }
        // Highest usable measured shape wins. Relative Y belongs to the channel, never to the Beam twice.
        runtime::CieXyz xyz;
        for (auto it=compiled.measurements.rbegin(); it!=compiled.measurements.rend(); ++it) {
            if (it->has_spectrum_xyz) {
                xyz = {it->xyz_x/it->xyz_y, 1, it->xyz_z/it->xyz_y, true};
                break;
            }
        }
        if (!xyz.valid && compiled.color.valid)
            xyz = runtime::cie_xyy_to_xyz({compiled.color.x, compiled.color.y, 1, true});
        if (!xyz.valid && compiled.has_dominant_wavelength) {
            const auto sample = runtime::dominant_wavelength_to_xyz(compiled.dominant_wavelength_nm);
            if (sample.valid && sample.y > 0) xyz = {sample.x/sample.y,1,sample.z/sample.y,true};
        }
        const auto rgb = runtime::xyz_to_linear_srgb(xyz);
        const double relative = compiled.color.valid ? compiled.color.Y : 1.0;
        compiled.fallback_linear_r = std::max(rgb.r,0.0)*relative;
        compiled.fallback_linear_g = std::max(rgb.g,0.0)*relative;
        compiled.fallback_linear_b = std::max(rgb.b,0.0)*relative;
        compiled.valid = xyz.valid;
        resources.first.push_back(std::move(compiled));
    }
    const bool placeholder_bank = has_placeholder_filter_bank(fixture_type);
    for (const PhysicalFilterResource &filter : fixture_type.filters) {
        runtime::CompiledFilterResource compiled;
        compiled.resource_id = filter.id;
        compiled.name = filter.name;
        compiled.color = {filter.color.x, filter.color.y, filter.color.Y, filter.color.valid};
        for (const PhysicalColorMeasurement &measurement : filter.measurements) {
            runtime::CompiledColorMeasurement cm;
            cm.physical_percent = measurement.physical_percent;
            cm.luminous_intensity = measurement.luminous_intensity;
            cm.transmission = measurement.transmission;
            cm.interpolation_to = measurement.interpolation_to;
            for (const PhysicalSpectralPoint &point : measurement.spectral_points) cm.spectral_points.push_back({point.wavelength_nm, point.energy});
            std::vector<runtime::SpectralSample> samples;
            for (const runtime::CompiledSpectralPoint &point : cm.spectral_points) samples.push_back({point.wavelength_nm, point.energy});
            const runtime::CieXyz xyz = runtime::spectrum_to_xyz(samples);
            cm.has_spectrum_xyz = xyz.valid;
            cm.xyz_x = xyz.x; cm.xyz_y = xyz.y; cm.xyz_z = xyz.z;
            compiled.measurements.push_back(cm);
        }
        // A passive filter has a relative shape and a single independent transmission scalar.
        auto xyz = runtime::cie_xyy_to_xyz({compiled.color.x, compiled.color.y, 1, compiled.color.valid});
        bool transmission = false;
        compiled.fallback_transmission = compiled.color.valid ? compiled.color.Y : 1.0;
        for (size_t n=compiled.measurements.size(); n>0; --n) {
            const auto &cm = compiled.measurements[n-1];
            if (!placeholder_bank && filter.measurements[n-1].transmission_state == ParsedNumericState::Valid) {
                compiled.fallback_transmission = cm.transmission;
                transmission = true;
            }
            if (cm.has_spectrum_xyz) xyz = {cm.xyz_x/cm.xyz_y,1,cm.xyz_z/cm.xyz_y,true};
            if (cm.has_spectrum_xyz || transmission) break;
        }
        if (xyz.valid) {
            double peak;
            const auto rgb = runtime::normalize_color_gain(runtime::xyz_to_linear_srgb(xyz),peak);
            compiled.fallback_linear_r = std::max(rgb.r,0.0);
            compiled.fallback_linear_g = std::max(rgb.g,0.0);
            compiled.fallback_linear_b = std::max(rgb.b,0.0);
        }
        compiled.valid = xyz.valid || transmission;
        resources.second.push_back(std::move(compiled));
    }
    return resources;
}
}
