#pragma once

#include <unordered_map>
#include <bitset>
#include <cstdint>
#include <memory>
#include <utility>
#include <vector>

namespace peranet {

constexpr size_t kUniverseCount = 1u << 16;
constexpr size_t kDmxSlotCount = 512;

class RealtimeSubscription {
public:
    using OffsetMask = std::bitset<kDmxSlotCount>;

    static std::shared_ptr<const RealtimeSubscription> build(
        const std::vector<std::pair<uint16_t, std::vector<uint16_t>>> &offsets_by_universe);
    bool contains(uint16_t universe_id) const;
    const OffsetMask &offsets(uint16_t universe_id) const;
    const std::vector<uint16_t> &universes() const;

private:
    std::bitset<kUniverseCount> used_;
    std::unordered_map<uint16_t, OffsetMask> offsets_ {};
    std::vector<uint16_t> universes_;
};

} // namespace peranet
