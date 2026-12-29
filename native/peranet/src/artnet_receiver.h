#pragma once
#include "peranet/receiver.h"

#include "artnet_dmx_parser.h"
#include "artnet_sequence_tracker.h"
#include "dmx_platform.h"
#include "dmx_universe_cache.h"
#include "dmx_network_metadata_cache.h"
#include "monitor_capture_budget.h"
#include "peranet/realtime_universe_mailbox.h"
#include "udp_socket.h"

#include <atomic>
#include <cstdint>
#include <mutex>
#include <unordered_map>
#include <string>
#include <thread>
#include <vector>

namespace peranet {

class ArtNetReceiver final : public Receiver {
public:
    ArtNetReceiver();
    // Identifies this adapter independently of the UDP implementation.
    Protocol protocol() const override { return Protocol::ArtNet; }
    bool start(const NetworkConfig &config) override;
    ~ArtNetReceiver() override;

    bool start(const std::string &bind_ip = "0.0.0.0", uint16_t port = 6454);
    void stop() override;
    bool is_running() const override;

    bool try_get_frame(uint16_t universe_id, DmxFrame &out_frame) const override;
    bool try_get_metadata(uint16_t universe_id, DmxUniverseMetadata &out_metadata) const override;
    void set_monitor_capture_enabled(bool enabled) override;
    ReceiverStats get_stats(uint64_t now_us, uint64_t active_window_us) const override;
    std::string get_last_error() const override;

private:
    void run();
    bool should_accept_frame(const ArtNetDmxFrameView &frame_view, ArtNetEndpoint endpoint);
    void record_packet_time(uint64_t packet_time_us);

    SocketSystemInitializer socket_initializer_;
    UdpSocket socket_;
    NetworkConfig bound_;
    ArtNetDmxParser parser_;
    DmxUniverseCache cache_;
    DmxNetworkMetadataCache metadata_cache_;
    MonitorCaptureBudget monitor_capture_budget_;
    std::thread worker_;

    std::atomic<bool> running_ {false};
    std::atomic<uint64_t> packets_received_ {0};
    std::atomic<uint64_t> valid_packets_ {0};
    std::atomic<uint64_t> packets_ignored_malformed_ {0};
    std::atomic<uint64_t> packets_dropped_out_of_order_ {0};
    std::atomic<uint64_t> accepted_packets_ {0};
    std::atomic<uint64_t> source_changes_ {0};
    std::atomic<uint64_t> monitor_payload_captures_ {0};
    std::atomic<uint64_t> monitor_payload_skipped_budget_ {0};
    std::atomic<uint64_t> monitor_capture_session_ {0};
    std::atomic<uint64_t> drain_wake_count_ {0};
    std::atomic<uint64_t> max_datagrams_drained_per_wake_ {0};
    std::atomic<uint64_t> last_packet_us_ {0};
    std::atomic<uint64_t> second_window_us_ {0};
    std::atomic<uint32_t> packets_in_window_ {0};
    std::atomic<uint32_t> accepted_per_second_ {0};

    mutable std::mutex error_mutex_;
    std::string last_error_;

    ArtNetSequenceTracker sequence_tracker_;
};

} // namespace peranet
