#include "runtime/peraviz_visual_runtime_godot.h"
#include "peranet/realtime_subscription.h"
#include <algorithm>

namespace godot {
// Swap a validated independent plan while the main thread exclusively owns the installed core.
bool PeravizVisualRuntime::replace_mode_plan(std::shared_ptr<peraviz::runtime::PeravizVisualRuntimeCore> next,
        const peraviz::runtime::CompiledRuntimeScene &scene, int32_t fixture_id, bool same_geometry,bool suspended,
        const Dictionary &payload, const std::function<bool()> &publish) {
    if (!next || !async_available()) return false;
    next->set_performance_trace_enabled(performance_trace_enabled_);
    auto activation=core_->activation_overrides();
    activation.erase(std::remove_if(activation.begin(),activation.end(),
        [&](const auto &entry) { return !next->knows_fixture(entry.first); }),activation.end());
    if (suspended && next->knows_fixture(fixture_id)) {
        activation.erase(std::remove_if(activation.begin(),activation.end(),[&](const auto &entry) {
            return entry.first==fixture_id;
        }),activation.end());
        activation.emplace_back(fixture_id,false);
    }
    if (!activation.empty())
        next->set_fixture_activation(activation,activation_receiver_.is_valid()?activation_receiver_->activation_mailbox().accepted_order():0);
    next->inherit_mode_input(*core_, fixture_id, scene, same_geometry);
    // Retain the previous core until the validated canonical command accepts publication.
    core_.swap(next);
    if (!publish()) {
        core_.swap(next);
        return false;
    }
    shutter_metadata_ = payload.get("shutter_trace_metadata", Array());
    schema_cache_ = core_->schema();
    interests_cache_ = core_->realtime_interest_offsets();
    stats_cache_ = core_->stats();
    sizes_cache_ = core_->state_sizes();
    if (activation_receiver_.is_valid()) core_->rebase_freshness(core_->activation_overrides(),publish_activation_interests());
    return true;
}
// Refresh transport interests after an exclusive same-topology routing transaction.
bool PeravizVisualRuntime::replace_routes(const peraviz::runtime::CompiledRuntimeScene &scene) {
    if (!async_available() || !core_->replace_routes(scene,activation_receiver_.is_valid()?activation_receiver_->activation_mailbox().accepted_order():0)) return false;
    interests_cache_ = core_->realtime_interest_offsets();
    stats_cache_ = core_->stats(); sizes_cache_ = core_->state_sizes();
    if (activation_receiver_.is_valid()) core_->rebase_freshness(core_->activation_overrides(),publish_activation_interests());
    return true;
}
// Retires native jobs before this Godot wrapper can release borrowed scene definitions.
PeravizVisualRuntime::~PeravizVisualRuntime() { retire_async(); }
// Shares native lifetime only; the coordinator never owns or calls a Godot wrapper.
std::shared_ptr<peraviz::runtime::PeravizVisualRuntimeCore> PeravizVisualRuntime::native_core_handle() const { return core_; }
// Reads immutable setup metadata without touching running evaluation state.
int32_t PeravizVisualRuntime::schema_generation() const { return schema_cache_.schema_generation; }
// Binds input submission to the active native scene session at an exclusive control boundary.
void PeravizVisualRuntime::attach_async(const std::shared_ptr<peraviz::presentation::AsyncPresentationPipeline> &session) {
    async_session_=session;
}
// Copies diagnostic counters only from the completed generation just accepted by the presentation thread.
void PeravizVisualRuntime::accept_completed(const peraviz::presentation::CompletedPresentationSnapshot &snapshot) {
    stats_cache_=snapshot.runtime_stats; sizes_cache_=snapshot.runtime_sizes;
}
// Stops publication first, then safely retires borrowed definitions at scene/setup/shutdown boundaries.
bool PeravizVisualRuntime::retire_async(const peraviz::presentation::AsyncPresentationPipeline *expected) {
    if (const auto session=async_session_.lock()) {
        if (expected && expected!=session.get()) return false;
        session->stop();
    }
    async_session_.reset(); stats_cache_=core_->stats(); sizes_cache_=core_->state_sizes(); return true;
}
// Keeps producer-owned raw input separate from coordinator-owned semantic state.
void PeravizVisualRuntime::submit_native_frame(int universe,const uint8_t *data,int length,uint64_t received_us,uint64_t accepted_order,uint64_t accepted_session) {
    if (const auto session=async_session_.lock()) { session->submit(universe,data,length,received_us,accepted_order,accepted_session); return; }
    core_->submit_universe_frame(universe,data,length,accepted_order,accepted_session);
}
// Installs active interests without replaying pre-boundary payloads to resumed fixtures.
bool PeravizVisualRuntime::set_fixture_activation(const std::vector<std::pair<int32_t,bool>> &changes,
        const Ref<PeravizDmxReceiver> &receiver) {
    if (!async_available() || receiver.is_null() ||
        !core_->set_fixture_activation(changes,receiver->activation_mailbox().accepted_order())) return false;
    activation_receiver_=receiver;
    core_->rebase_freshness(changes,publish_activation_interests());
    return true;
}

// Publishes the cold-boundary transport mask and temporary unchanged-value interests.
uint64_t PeravizVisualRuntime::publish_activation_interests() {
    interests_cache_=core_->realtime_interest_offsets();
    stats_cache_=core_->stats();
    auto &mailbox=activation_receiver_->activation_mailbox();
    const auto watch=core_->awaiting_universes();
    watching_fresh_=!watch.empty();
    return mailbox.set_activation_subscription(peranet::RealtimeSubscription::build(interests_cache_),watch);
}

// Drains the existing receiver mailbox without routing input through GDScript or running worker waits.
peraviz::runtime::RealtimePumpResult PeravizVisualRuntime::pump_mailbox(peranet::Receiver &receiver,bool install) {
    using namespace peraviz;
    auto &mailbox = receiver.realtime_mailbox();
    if (watching_fresh_ && (async_available()?core_->stats():stats_cache_).awaiting_fixtures==0) { mailbox.watch_fresh({}); watching_fresh_=false; }
    // A cold activation boundary has installed this subscription already. Keep any
    // post-boundary packet queued for the ordinary drain, where it retains its identity.
    const bool activation_installed=watching_fresh_ && activation_receiver_.is_valid() &&
        &mailbox==&activation_receiver_->activation_mailbox();
    if (install && !activation_installed)
        receiver.set_realtime_subscription(peranet::RealtimeSubscription::build(interests_cache_));
    const auto frames=install?mailbox.held_states():mailbox.consume_dirty_frames();
    runtime::RealtimePumpResult result;
    result.states_submitted=int(frames.size());
    for (const auto &frame:frames) {
        submit_native_frame(frame.universe_id,frame.data.data(),frame.length,frame.last_rx_us,install?0:frame.accepted_order,frame.accepted_session);
        if (frame.last_rx_us && (!result.oldest_receive_us || frame.last_rx_us<result.oldest_receive_us)) result.oldest_receive_us=frame.last_rx_us;
    }
    return result;
}
} // namespace godot
