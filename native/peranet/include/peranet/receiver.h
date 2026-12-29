#pragma once
#include "realtime_universe_mailbox.h"
#include <string>

namespace peranet {
enum class Protocol { ArtNet, Sacn, Custom };

struct NetworkConfig {
    std::string bind_ip = "0.0.0.0";
    uint16_t port = 0; // Zero selects the adapter default.
};

struct ReceiverStats {
    uint64_t sources_exceeded = 0, terminated = 0, expired = 0, rejected = 0, groups = 0, failed_groups = 0;
    bool running = false;
    uint32_t accepted_per_second = 0;
    uint64_t packets_received = 0;
    uint64_t valid_packets = 0;
    uint64_t packets_ignored_malformed = 0;
    uint64_t packets_dropped_out_of_order = 0;
    uint64_t accepted_packets = 0;
    uint64_t drain_wake_count = 0;
    uint64_t max_datagrams_drained_per_wake = 0;
    uint64_t source_changes = 0;
    uint64_t relevant_packets = 0;
    uint64_t irrelevant_packets = 0;
    uint64_t relevant_unchanged_packets = 0;
    uint64_t relevant_state_updates = 0;
    uint64_t mailbox_overwrites = 0;
    size_t mailbox_pending_dirty = 0;
    size_t mailbox_pending_high_water = 0;
    size_t mailbox_allocated_slots = 0;
    size_t mailbox_subscribed_universes = 0;
    size_t mailbox_approximate_bytes = 0;
    uint64_t scene_dirty_states_consumed = 0;
    uint64_t monitor_payload_captures = 0;
    uint64_t monitor_payload_skipped_budget = 0;
    size_t active_slot_count = 0;
    size_t approximate_cache_bytes = 0;
    uint64_t last_packet_us = 0;
    std::vector<uint16_t> active_universes;
};

// Serialize control operations on the consuming thread. Stop joins all producers.
class Receiver {
public:
    virtual ~Receiver() = default;
    virtual Protocol protocol() const = 0;
    virtual bool start(const NetworkConfig &config) = 0;
    virtual void stop() = 0;
    virtual bool is_running() const = 0;
    virtual std::string get_last_error() const = 0;
    virtual ReceiverStats get_stats(uint64_t now_us, uint64_t active_window_us) const = 0;

    // One mailbox per session owner. Install immutable interests and drain on the consumer.
    RealtimeUniverseMailbox &realtime_mailbox() { return realtime_mailbox_; }
    // Adapters may also reconcile transport membership when interests change.
    virtual void set_realtime_subscription(std::shared_ptr<const RealtimeSubscription> subscription) {
        realtime_mailbox_.set_subscription(std::move(subscription));
    }
    virtual void set_monitor_capture_enabled(bool enabled) = 0;
    virtual bool try_get_frame(uint16_t universe, DmxFrame &frame) const = 0;
    virtual bool try_get_metadata(uint16_t universe, DmxUniverseMetadata &metadata) const = 0;

protected:
    RealtimeUniverseMailbox realtime_mailbox_;
};

std::unique_ptr<Receiver> make_artnet_receiver();
std::unique_ptr<Receiver> make_sacn_receiver();
} // namespace peranet
