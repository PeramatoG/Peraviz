#pragma once
#include "dmx/input_mapping.h"
#include "scene_model.h"
#include "gdtf_runtime/compiled_gdtf_fixture.h"
#include <cstdint>
#include <set>

namespace peraviz::gdtf_runtime {
// Resolves one-based GDTF break n to MVR's zero-based break identity n-1, never an offset.
inline SceneModel::FixturePatchAddress source_patch(const SceneModel::FixturePatch &patch, int gdtf_break) {
    for (const auto &entry : patch.addresses) if (entry.mvr_break==gdtf_break-1) return entry;
    if (patch.addresses.empty() && gdtf_break==1) return {0,patch.mvr_universe,patch.mvr_address,0,false};
    return {};
}

// Validates authored patches/full spans; bounded strict callers subsequently prune whole unavailable controls.
inline std::string validate_resolved_addresses(const SceneModel::FixturePatch &patch,
                                               const CompiledGdtfFixtureType &fixture, peraviz::dmx::InputMapping universe_offset, bool auto_span = false, bool strict_partial = false) {
    if (auto_span) {
        std::set<int> breaks;
        for (const auto &program : fixture.channel_programs) breaks.insert(program.dmx_break);
        if (breaks.size()!=1) return "Auto Span requires exactly one effective GDTF break; disable Auto Span for explicit multibreak fixtures.";

    }
    const int base=patch.mvr_universe>0 ? patch.mvr_universe : patch.addresses.front().universe;
    if (!dmx::map_input(base, universe_offset)) return (universe_offset.sacn ? "Resolved fixture universe is outside the sACN universe range." : "Resolved fixture universe is outside the Art-Net Port-Address range.");
    for (const auto &program : fixture.channel_programs) {
        const auto entry=source_patch(patch,program.dmx_break);
        if (entry.universe<1 || entry.address<1 || entry.address>512)
            return "Missing MVR patch for GDTF break "+std::to_string(program.dmx_break)+" (MVR break "+std::to_string(program.dmx_break-1)+").";
        if (!dmx::map_input(entry.universe, universe_offset)) return (universe_offset.sacn ? "Resolved universe is outside the sACN universe range." : "Resolved universe is outside the Art-Net Port-Address range.");
        for (const int offset : program.dmx_offsets_1_based) {
            const int64_t absolute=static_cast<int64_t>(entry.address)+offset-2;
            if (offset<1 || (!auto_span && !strict_partial && absolute>=512)) return "Patch-adjusted ordered byte source exceeds its 512-slot break; enable per-fixture Auto Span for supported single-break fixtures.";
            if (!strict_partial && !dmx::map_input(entry.universe, universe_offset, absolute/512)) return (universe_offset.sacn ? "Auto Span exceeds the sACN universe limit; move the fixture patch to a lower universe." : "Auto Span exceeds the Art-Net Port-Address limit; move the fixture patch to a lower universe.");
        }
    }
    return {};
}
}
