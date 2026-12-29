#pragma once
#include <cstdint>
#include <optional>

namespace peranet {
// Inclusive adapter bounds for a linear logical-to-wire mapping.
struct UniverseRange {
    uint16_t first;
    uint16_t last;

    // Check in wide arithmetic before narrowing to the mailbox key.
    constexpr std::optional<uint16_t> map(int32_t logical, int32_t offset) const {
        const int64_t wire = int64_t(logical) + offset;
        if (wire < first || wire > last) return std::nullopt;
        return static_cast<uint16_t>(wire);
    }
};

inline constexpr UniverseRange artnet_ports{0, 0x7fff};
inline constexpr UniverseRange sacn_universes{1, 63999};
} // namespace peranet
