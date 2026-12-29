#pragma once
#include "peranet/address.h"

namespace peraviz::dmx {
// Carry the selected input with the offset across asynchronous preparation.
struct InputMapping {
    int offset;
    bool sacn;
    // Existing native callers use Art-Net unless they explicitly select sACN.
    constexpr InputMapping(int value, bool use_sacn = false) : offset(value), sacn(use_sacn) {}
};

// Convert each authored break independently at setup, before publishing interests.
inline std::optional<uint16_t> map_input(int logical, InputMapping mapping, uint32_t continuation = 0) {
    if (logical < 1) return std::nullopt;
    const auto range = mapping.sacn ? peranet::sacn_universes : peranet::artnet_ports;
    const auto base = range.map(logical, mapping.offset);
    if (!base || continuation > uint32_t(range.last - *base)) return std::nullopt;
    return static_cast<uint16_t>(*base + continuation);
}
} // namespace peraviz::dmx
