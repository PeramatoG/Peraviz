#pragma once

#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <shared_mutex>
#include <vector>

namespace peraviz::dmx {

struct DmxFrame {
    uint16_t universe_id = 0;
    uint16_t length = 0;
    std::array<uint8_t, 512> data {};
    uint64_t last_rx_us = 0;
    uint32_t counter = 0;
    uint8_t sequence = 0;
    uint32_t content_hash = 0;
    uint32_t source_ipv4 = 0;
    uint16_t source_port = 0;
    uint64_t accepted_order = 0, accepted_session = 0; // Realtime mailbox payload identity.
};

struct DmxUniverseMetadata {
    uint16_t universe_id = 0;
    uint16_t length = 0;
    uint64_t last_rx_us = 0;
    uint32_t counter = 0;
    uint8_t sequence = 0;
    uint32_t content_hash = 0;
    uint32_t source_ipv4 = 0;
    uint16_t source_port = 0;
};

class DmxUniverseCache {
public:
    DmxUniverseCache();

    void write_frame(uint16_t universe_id,
                     const uint8_t *data,
                     uint16_t length,
                     uint8_t sequence,
                     uint64_t now_us,
                     uint64_t capture_generation = 0);
    uint64_t begin_capture_session();

    bool try_get_frame(uint16_t universe_id, DmxFrame &out_frame) const;
    bool try_get_metadata(uint16_t universe_id, DmxUniverseMetadata &out_metadata) const;
    std::vector<uint16_t> get_dirty_universes() const;
    bool consume_frame(uint16_t universe_id, DmxFrame &out_frame);
    std::vector<uint16_t> get_active_universes(uint64_t now_us, uint64_t active_window_us) const;
    size_t get_active_slot_count() const;
    size_t get_approximate_cache_bytes() const;

private:
    struct UniverseSlot {
        std::array<std::array<uint8_t, 512>, 2> buffers {};
        std::atomic<uint8_t> front_index {0};
        std::atomic<uint16_t> length {0};
        std::atomic<uint64_t> last_rx_us {0};
        std::atomic<uint32_t> counter {0};
        std::atomic<uint8_t> sequence {0};
        std::atomic<uint32_t> content_hash {0};
        std::atomic<bool> dirty {false};
        std::atomic<uint64_t> capture_generation {0};
        mutable std::shared_mutex frame_mutex;
    };

    UniverseSlot *get_or_create_slot(uint16_t universe_id);
    const UniverseSlot *get_slot(uint16_t universe_id) const;

    std::vector<std::unique_ptr<UniverseSlot>> slots_;
    mutable std::shared_mutex slots_mutex_;
    mutable std::mutex active_universe_mutex_;
    std::vector<uint16_t> active_universe_ids_;
    std::atomic<size_t> active_slot_count_ {0};
    std::atomic<uint64_t> active_capture_generation_ {0};
};

} // namespace peraviz::dmx
