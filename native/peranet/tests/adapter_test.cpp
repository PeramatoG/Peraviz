#include "peranet/address.h"
#include "peranet/receiver.h"

namespace {
using namespace peranet;

// Simulates SDK callbacks delivering one scalar, without sockets or packet headers.
class ScalarInput final : public Receiver {
    bool running_ = false;
public:
    // Start a synthetic session.
    bool start(const NetworkConfig &) override { return running_ = true; }
    // Discard all pending samples at the session boundary.
    void stop() override { running_ = false; realtime_mailbox_.reset_session(); }
    // Identify this test implementation.
    Protocol protocol() const override { return Protocol::Custom; }
    // Report session state.
    bool is_running() const override { return running_; }
    // This synchronous source has no transport errors.
    std::string get_last_error() const override { return {}; }
    // Report only the supported lifecycle status.
    ReceiverStats get_stats(uint64_t, uint64_t) const override {
        ReceiverStats result;
        result.running = running_;
        return result;
    }
    // No monitor is installed.
    void set_monitor_capture_enabled(bool) override {}
    // No diagnostic frames are available.
    bool try_get_frame(uint16_t, DmxFrame &) const override { return false; }
    // No diagnostic metadata is available.
    bool try_get_metadata(uint16_t, DmxUniverseMetadata &) const override { return false; }
    // Map one-based logical input to an independent one-based wire domain.
    bool sample(int logical, uint8_t value) {
        const auto key = UniverseRange{1, 63999}.map(logical, 0);
        return running_ && key && realtime_mailbox_.publish(*key, &value, 1, 0, 123, 42);
    }
};
}

// Exercise the public consumer contract across the Art-Net boundary.
int main() {
    ScalarInput adapter;
    Receiver &input = adapter;
    auto &mailbox = input.realtime_mailbox();
    input.set_realtime_subscription(RealtimeSubscription::build({{63999, {0}}, {32768, {0}}}));
    if (!input.start({}) || adapter.sample(0, 1) || adapter.sample(64000, 2)) return 1;
    if (!adapter.sample(63999, 0) || !adapter.sample(32768, 3)) return 2;
    const auto frames = mailbox.consume_dirty_frames();
    if (frames.size() != 2 || frames[0].universe_id != 63999 || frames[0].source != 42 ||
        frames[0].data[0] || frames[1].data[0] != 3 || mailbox.stats().allocated_slots != 2) return 3;
    // A continuous subscriber keeps its dirty token. A removed one must lose it.
    if (!adapter.sample(63999, 4) || !adapter.sample(32768, 5)) return 5;
    const auto boundary = mailbox.set_activation_subscription(
        RealtimeSubscription::build({{63999, {0, 1}}}), {63999, 32768});
    const auto retained = mailbox.consume_dirty_frames();
    if (retained.size() != 1 || retained[0].universe_id != 63999 ||
        retained[0].data[0] != 4 || retained[0].accepted_order > boundary ||
        mailbox.stats().allocated_slots != 1 || adapter.sample(32768, 6)) return 6;

    // Only the first unchanged payload after reactivation proves freshness.
    if (!adapter.sample(63999, 4) || adapter.sample(63999, 4)) return 7;
    const auto fresh = mailbox.consume_dirty_frames();
    if (fresh.size() != 1 || fresh[0].accepted_order <= boundary ||
        fresh[0].accepted_session != retained[0].accepted_session) return 8;
    const uint8_t full[] = {4, 0};
    if (!mailbox.publish(63999, full, 2, 0, 124) || !adapter.sample(63999, 4)) return 9;
    input.stop();
    if (adapter.sample(63999, 5) || !input.start({}) || !mailbox.consume_dirty_frames().empty() ||
        !mailbox.held_states().empty() || !adapter.sample(63999, 0)) return 4;
    const auto restarted = mailbox.consume_dirty_frames();
    if (restarted.size() != 1 || restarted[0].accepted_session == fresh[0].accepted_session ||
        restarted[0].accepted_order <= fresh[0].accepted_order) return 10;
    return 0;
}
