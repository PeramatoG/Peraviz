#pragma once
#include <array>
#include <cstdint>

namespace peranet {
// Opaque per-adapter identifier. A receiver owns the source and sequence policy.
using SourceId = uint64_t;

struct DmxFrame {
    // Identifies the publication independently of adapter sequence wrap and receive time.
    uint64_t accepted_order = 0;
    uint64_t accepted_session = 0;
    uint16_t universe_id = 0;
    uint16_t length = 0;
    std::array<uint8_t, 512> data {};
    uint64_t last_rx_us = 0;
    uint32_t counter = 0;
    uint8_t sequence = 0;
    uint32_t content_hash = 0;
    SourceId source = 0;
};

struct DmxUniverseMetadata {
    uint16_t universe_id = 0;
    uint16_t length = 0;
    uint64_t last_rx_us = 0;
    uint32_t counter = 0;
    uint8_t sequence = 0;
    uint32_t content_hash = 0;
    SourceId source = 0;
    uint32_t source_ipv4 = 0;
    uint16_t source_port = 0;
    std::array<uint8_t,16> cid{};
    std::array<char,65> name{};
    uint8_t priority = 0;
    uint16_t source_count = 0;
};

} // namespace peranet
