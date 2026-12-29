#pragma once
#include "peranet/address.h"

namespace peraviz::dmx {
// Art-Net is the sole configured input. MVR universes are always one-based.
inline constexpr auto input_range = peranet::artnet_ports;

// Convert each authored break independently at setup, before publishing interests.
inline std::optional<uint16_t> map_input(int logical, int offset, uint32_t continuation = 0) {
    if (logical < 1) return std::nullopt;
    const auto base = input_range.map(logical, offset);
    if (!base || continuation > uint32_t(input_range.last - *base)) return std::nullopt;
    return static_cast<uint16_t>(*base + continuation);
}
} // namespace peraviz::dmx
