#pragma once

#include "frame.h"
#include "peranet/realtime_subscription.h"

#include <array>
#include <atomic>
#include <cstdint>
#include <memory>
#include <mutex>
#include <vector>

namespace peranet {

struct RealtimeMailboxStats {
    uint64_t relevant_packets = 0;
    uint64_t irrelevant_packets = 0;
    uint64_t unchanged_relevant_packets = 0;
    uint64_t state_updates = 0;
    uint64_t coalesced_states = 0;
    uint64_t dirty_states_consumed = 0;
    size_t pending_dirty = 0;
    size_t pending_high_water = 0;
    size_t allocated_slots = 0;
    size_t subscribed_universes = 0;
    size_t approximate_bytes = 0;
};

class RealtimeUniverseMailbox {
public:
    RealtimeUniverseMailbox();
    void set_subscription(std::shared_ptr<const RealtimeSubscription> subscription);
    uint64_t accepted_order() const;
    void watch_fresh(const std::vector<uint16_t> &universes);
    uint64_t set_activation_subscription(std::shared_ptr<const RealtimeSubscription> subscription, const std::vector<uint16_t> &watch = {});
    void reset_session();
    bool publish(uint16_t universe_id, const uint8_t *data, uint16_t length, uint8_t sequence, uint64_t now_us, SourceId source = 0, bool fresh = true);
    // Observe both ordinary and activation-specific membership changes.
    std::shared_ptr<const RealtimeSubscription> subscription() const {
        std::lock_guard<std::mutex> lock(state_mutex_);
        return subscription_;
    }
    std::vector<DmxFrame> consume_dirty_frames();
    bool held(uint16_t universe_id, DmxFrame &out_frame) const;
    std::vector<DmxFrame> held_states() const;
    size_t pending_dirty_count() const;
    RealtimeMailboxStats stats() const;

private:
    struct Slot {
        DmxFrame held;
        // Borrowed from subscription_ and replaced under the same mutex as publication.
        const RealtimeSubscription::OffsetMask *mask = nullptr;
        uint64_t generation = 0;
        bool initialized = false;
        bool dirty = false;
        bool queued = false;
        bool watch_observed = false;
        uint64_t token_id = 0;
    };
    struct DirtyToken {
        uint16_t universe = 0;
        uint64_t generation = 0;
        uint64_t token_id = 0;
    };

    void replace_subscription_locked(std::shared_ptr<const RealtimeSubscription> subscription, bool preserve);
    void enqueue_dirty_locked(uint16_t universe, Slot &slot);
    bool consume_token_locked(const DirtyToken &token, DmxFrame &out_frame);

    std::shared_ptr<const RealtimeSubscription> subscription_;
    std::unordered_map<uint16_t, Slot> slots_ {};
    mutable std::mutex state_mutex_;
    std::vector<DirtyToken> dirty_tokens_ {};
    size_t dirty_head_ = 0;
    size_t dirty_count_ = 0;
    size_t pending_high_water_ = 0;
    uint64_t subscription_generation_ = 0;
    uint64_t next_token_id_ = 0;
    uint64_t accepted_order_ = 0, receive_session_ = 1;
    std::bitset<kUniverseCount> watched_;
    std::atomic<uint64_t> relevant_packets_ {0};
    std::atomic<uint64_t> irrelevant_packets_ {0};
    std::atomic<uint64_t> unchanged_relevant_packets_ {0};
    std::atomic<uint64_t> state_updates_ {0};
    std::atomic<uint64_t> coalesced_states_ {0};
    std::atomic<uint64_t> dirty_states_consumed_ {0};
};

} // namespace peranet
