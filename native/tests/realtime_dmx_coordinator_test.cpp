#include "runtime/realtime_dmx_coordinator.h"

#include <array>
#include <iostream>

namespace {

// Builds one native Dimmer scene whose compiled source owns the requested offsets.
peraviz::runtime::CompiledRuntimeScene make_realtime_scene(bool include_second_offset) {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 10, 1, 10000.0, 25.0, 1.0, 20.0});
    scene.source_programs.push_back({1, CompiledSemantic::Dimmer, {{10, 0, 0}}, 0, 255, 0.0, 1.0, "Dimmer", "Dimmer"});
    scene.properties.push_back({101, 1, 11, 21, CompiledSemantic::Dimmer, {{1, 1.0}}});
    if (include_second_offset) {
        scene.source_programs.push_back({2, CompiledSemantic::Pan, {{10, 1, 0}}, 0, 255, -270.0, 270.0, "Pan", "Pan"});
        scene.properties.push_back({102, 1, 12, 22, CompiledSemantic::Pan, {{2, 1.0}}});
    }
    return scene;
}

} // namespace

// Verifies compiled interests, latest-state pumping, filtering, and native generation rehydration end to end.
bool test_realtime_dmx_coordinator_path() {
    using namespace peranet;
    using namespace peraviz::runtime;
    RealtimeUniverseMailbox mailbox;
    RealtimeDmxCoordinator coordinator;
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(make_realtime_scene(false));
    if (coordinator.install_subscription(runtime, mailbox).states_submitted != 0) return false;

    std::array<uint8_t, 512> frame {};
    if (!mailbox.publish(10, frame.data(), frame.size(), 0, 1)) return false;
    if (coordinator.pump(runtime, mailbox).states_submitted != 1 || runtime.consume_latest_visual_frame().descriptors.empty()) return false;
    const uint64_t submitted_after_zero = runtime.stats().packets_submitted;
    if (mailbox.publish(10, frame.data(), frame.size(), 0, 2) || coordinator.pump(runtime, mailbox).states_submitted != 0 || runtime.stats().packets_submitted != submitted_after_zero) return false;
    frame[7] = 90;
    if (mailbox.publish(10, frame.data(), frame.size(), 0, 3) || coordinator.pump(runtime, mailbox).states_submitted != 0) return false;
    if (mailbox.publish(99, frame.data(), frame.size(), 0, 4) || coordinator.pump(runtime, mailbox).states_submitted != 0) return false;

    frame[0] = 1; mailbox.publish(10, frame.data(), frame.size(), 0, 5);
    frame[0] = 2; mailbox.publish(10, frame.data(), frame.size(), 0, 6);
    frame[0] = 3; mailbox.publish(10, frame.data(), frame.size(), 0, 7);
    frame[0] = 4; mailbox.publish(10, frame.data(), frame.size(), 0, 8);
    if (coordinator.pump(runtime, mailbox).states_submitted != 1) return false;
    const SectionedVisualFrame latest = runtime.consume_latest_visual_frame();
    if (latest.descriptors.empty()) return false;

    PeravizVisualRuntimeCore rebuilt;
    rebuilt.install_compiled_scene(make_realtime_scene(false));
    if (coordinator.install_subscription(rebuilt, mailbox).states_submitted != 1 || rebuilt.consume_latest_visual_frame().descriptors.empty()) return false;

    PeravizVisualRuntimeCore expanded;
    expanded.install_compiled_scene(make_realtime_scene(true));
    if (coordinator.install_subscription(expanded, mailbox).states_submitted != 0) return false;
    frame[1] = 128;
    if (!mailbox.publish(10, frame.data(), frame.size(), 0, 9) || coordinator.pump(expanded, mailbox).states_submitted != 1) return false;
    expanded.consume_latest_visual_frame();

    PeravizVisualRuntimeCore narrowed;
    narrowed.install_compiled_scene(make_realtime_scene(false));
    if (coordinator.install_subscription(narrowed, mailbox).states_submitted != 1 || narrowed.consume_latest_visual_frame().descriptors.empty()) return false;
    return true;
}

// Exercise the same activation boundary on both sides of the Art-Net address limit.
static bool check_fixture_activation(uint16_t second_universe) {
    using namespace peranet;
    using namespace peraviz::runtime;
    RealtimeUniverseMailbox mailbox;
    RealtimeDmxCoordinator coordinator;
    PeravizVisualRuntimeCore runtime;
    auto scene=make_realtime_scene(true);
    scene.source_programs[1].sources={{second_universe,3,0}};
    scene.fixtures.push_back({2,"fixture-2","type","mode",10,1,10000.0,25.0,1.0,20.0});
    scene.properties.push_back({103,2,13,23,CompiledSemantic::Dimmer,{{1,1.0}}});
    runtime.install_compiled_scene(scene);
    runtime.set_performance_trace_enabled(true);
    coordinator.install_subscription(runtime,mailbox);
    std::array<uint8_t,4> frame{150,0,0,80};
    const auto send=[&](uint16_t universe,uint16_t length) {
        mailbox.publish(universe,frame.data(),length,0,1);
        coordinator.pump(runtime,mailbox);
        return runtime.consume_latest_visual_frame();
    };
    send(10,4); send(second_universe,4);
    const auto change=[&](bool enabled) {
        const std::vector<std::pair<int32_t,bool>> values{{1,enabled}};
        if (!runtime.set_fixture_activation(values,mailbox.accepted_order())) return false;
        const auto boundary=mailbox.set_activation_subscription(
            RealtimeSubscription::build(runtime.realtime_interest_offsets()),runtime.awaiting_universes());
        runtime.rebase_freshness(values,boundary);
        return true;
    };
    if (!change(false) || runtime.stats().active_consumers!=1 || mailbox.stats().subscribed_universes!=1)
        return false;
    frame[0]=170;
    const auto scheduled=runtime.stats().evaluation_consumers_scheduled;
    if (send(10,4).descriptors.empty() || runtime.stats().evaluation_consumers_scheduled!=scheduled+1)
        return false;
    if (!change(true) || runtime.fixture_ready(1) || runtime.stats().awaiting_fixtures!=1) return false;
    if (!runtime.consume_latest_visual_frame().descriptors.empty()) return false;
    if (!send(10,4).descriptors.empty() || runtime.fixture_ready(1)) return false; // unchanged, first universe
    if (!send(second_universe,2).descriptors.empty() || runtime.fixture_ready(1)) return false; // missing fourth slot
    mailbox.reset_session();
    if (!send(second_universe,4).descriptors.empty() || runtime.fixture_ready(1)) return false; // previous session does not qualify
    if (send(10,4).descriptors.empty() || !runtime.fixture_ready(1) || runtime.stats().active_consumers!=3)
        return false;
    if (!runtime.set_fixture_activation({{1,false},{2,false}},mailbox.accepted_order()) ||
        !runtime.realtime_interest_offsets().empty() || runtime.stats().active_consumers!=0)
        return false;
    return true;
}

// Verify overlapping patch, multi-universe readiness and receiver restart in both domains.
bool test_realtime_fixture_activation() {
    return check_fixture_activation(11) && check_fixture_activation(63999);
}
