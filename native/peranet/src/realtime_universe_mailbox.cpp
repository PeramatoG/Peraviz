#include "peranet/realtime_universe_mailbox.h"

#include <algorithm>
#include <cstring>

namespace peranet {

// Creates an empty latest-state mailbox with no scene subscription.
RealtimeUniverseMailbox::RealtimeUniverseMailbox() = default;

// Atomically replaces the subscription and retires every queued token from the previous generation.
void RealtimeUniverseMailbox::set_subscription(std::shared_ptr<const RealtimeSubscription> subscription) {
    std::lock_guard<std::mutex> lock(state_mutex_);
    replace_subscription_locked(std::move(subscription),false);
}

// Preserve the complete latest slot for continuously active consumers across a mask expansion.
uint64_t RealtimeUniverseMailbox::set_activation_subscription(std::shared_ptr<const RealtimeSubscription> subscription,const std::vector<uint16_t> &watch) {
    std::lock_guard<std::mutex> lock(state_mutex_);
    replace_subscription_locked(std::move(subscription),true);
    watched_.reset();
    for (uint16_t universe:watch)
        if (auto it = slots_.find(universe); it != slots_.end()) {
            watched_.set(universe);
            it->second.watch_observed = false;
        }
    return accepted_order_;
}

// Serialize freshness boundaries with accepted packet publication.
uint64_t RealtimeUniverseMailbox::accepted_order() const {
    std::lock_guard<std::mutex> lock(state_mutex_);
    return accepted_order_;
}

// Temporarily request complete payloads for universes with reactivation in progress.
void RealtimeUniverseMailbox::watch_fresh(const std::vector<uint16_t> &universes) {
    std::lock_guard<std::mutex> lock(state_mutex_);
    watched_.reset();
    for (uint16_t universe:universes) watched_.set(universe);
}

// Rebuild dirty tokens only for still-valid continuously subscribed states.
void RealtimeUniverseMailbox::replace_subscription_locked(std::shared_ptr<const RealtimeSubscription> subscription,bool preserve) {
    const auto previous = subscription_;
    ++subscription_generation_;
    dirty_head_ = 0;
    dirty_count_ = 0;
    for (auto it = slots_.begin(); it != slots_.end();) {
        if (!subscription || !subscription->contains(it->first)) it = slots_.erase(it);
        else ++it;
    }
    dirty_tokens_.resize(subscription ? subscription->universes().size() : 0);
    if (subscription) {
        for (uint16_t universe : subscription->universes()) {
            auto &slot = slots_[universe];
            slot.mask = &subscription->offsets(universe);
            const bool retained = previous && previous->contains(universe);
            if (!retained || (!preserve && (*slot.mask & ~previous->offsets(universe)).any()))
                slot.initialized = false;
            slot.dirty = preserve && slot.initialized && slot.dirty;
            slot.queued = false;
            slot.generation = subscription_generation_;
            if (slot.dirty) enqueue_dirty_locked(universe, slot);
        }
    }
    subscription_ = std::move(subscription);
}

// Retires pending/held input from a stopped session while preserving compiled interests.
void RealtimeUniverseMailbox::reset_session() {
    std::lock_guard<std::mutex> lock(state_mutex_);
    dirty_head_ = 0;
    dirty_count_ = 0;
    ++subscription_generation_;
    ++receive_session_;
    for (auto &entry : slots_) {
        auto *slot = &entry.second;
        slot->initialized = false;
        slot->dirty = false;
        slot->queued = false;
        slot->generation = subscription_generation_;
    }
}

// Enqueues one bounded generation-tagged dirty token for a clean-to-dirty transition.
void RealtimeUniverseMailbox::enqueue_dirty_locked(uint16_t universe, Slot &slot) {
    if (slot.queued || dirty_count_ >= dirty_tokens_.size()) return;
    const size_t tail = (dirty_head_ + dirty_count_) % dirty_tokens_.size();
    slot.token_id = ++next_token_id_;
    dirty_tokens_[tail] = {universe, slot.generation, slot.token_id};
    ++dirty_count_;
    pending_high_water_ = std::max(pending_high_water_, dirty_count_);
    slot.queued = true;
}

// Publishes only changed relevant slots and queues at most one token per dirty universe.
bool RealtimeUniverseMailbox::publish(uint16_t universe_id, const uint8_t *data, uint16_t length, uint8_t sequence, uint64_t now_us, SourceId source, bool fresh) {
    if (data == nullptr) {
        irrelevant_packets_.fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    std::lock_guard<std::mutex> lock(state_mutex_);
    const auto &subscription = subscription_;
    if (!subscription || !subscription->contains(universe_id)) {
        irrelevant_packets_.fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    relevant_packets_.fetch_add(1, std::memory_order_relaxed);
    Slot *slot = &slots_.at(universe_id);
    if (slot->generation != subscription_generation_) return false;
    const uint16_t safe_length = std::min<uint16_t>(length, kDmxSlotCount);
    const uint64_t order = fresh ? ++accepted_order_ : 0;
    const bool watch = fresh && watched_.test(universe_id);
    bool changed = !slot->initialized ||
        (watch && (!slot->watch_observed || safe_length != slot->held.length));
    if (watched_.test(universe_id)) slot->watch_observed = fresh;
    if (!changed) {
        const auto &mask = *slot->mask;
        for (size_t offset = 0; offset < mask.size(); ++offset) {
            if (!mask.test(offset)) continue;
            const uint8_t incoming = offset < safe_length ? data[offset] : 0;
            const uint8_t previous = offset < slot->held.length ? slot->held.data[offset] : 0;
            if (incoming != previous) { changed = true; break; }
        }
    }
    slot->held.last_rx_us = now_us;
    slot->held.source = source;
    slot->held.sequence = sequence;
    if (!changed) {
        unchanged_relevant_packets_.fetch_add(1, std::memory_order_relaxed);
        return false;
    }
    slot->held.universe_id = universe_id;
    // Only the previously populated tail can need clearing after a shorter packet.
    if (safe_length < slot->held.length)
        std::fill(slot->held.data.begin() + safe_length, slot->held.data.begin() + slot->held.length, 0);
    slot->held.length = safe_length;
    slot->held.accepted_order = order;
    slot->held.accepted_session = receive_session_;
    std::memcpy(slot->held.data.data(), data, safe_length);
    ++slot->held.counter;
    slot->initialized = true;
    if (slot->dirty) {
        coalesced_states_.fetch_add(1, std::memory_order_relaxed);
    } else {
        slot->dirty = true;
        enqueue_dirty_locked(universe_id, *slot);
    }
    state_updates_.fetch_add(1, std::memory_order_relaxed);
    return true;
}

// Consumes one generation-valid token while holding snapshot and dirty ownership atomically.
bool RealtimeUniverseMailbox::consume_token_locked(const DirtyToken &token, DmxFrame &out_frame) {
    Slot *slot = &slots_.at(token.universe);
    if (slot->generation != token.generation || slot->token_id != token.token_id || !slot->dirty || !slot->queued) return false;
    out_frame = slot->held;
    slot->dirty = false;
    slot->queued = false;
    dirty_states_consumed_.fetch_add(1, std::memory_order_relaxed);
    return true;
}

// Drains only queued dirty IDs and snapshots each latest state exactly once.
std::vector<DmxFrame> RealtimeUniverseMailbox::consume_dirty_frames() {
    size_t tokens_to_consume = 0;
    {
        std::lock_guard<std::mutex> lock(state_mutex_);
        tokens_to_consume = dirty_count_;
    }
    std::vector<DmxFrame> frames;
    frames.reserve(tokens_to_consume);
    for (size_t index = 0; index < tokens_to_consume; ++index) {
        std::lock_guard<std::mutex> lock(state_mutex_);
        if (dirty_count_ == 0) break;
        const DirtyToken token = dirty_tokens_[dirty_head_];
        dirty_head_ = (dirty_head_ + 1) % dirty_tokens_.size();
        --dirty_count_;
        DmxFrame frame;
        if (consume_token_locked(token, frame)) frames.push_back(frame);
    }
    return frames;
}


// Copies the latest held state independently of dirty consumption.
bool RealtimeUniverseMailbox::held(uint16_t universe_id, DmxFrame &out_frame) const {
    std::lock_guard<std::mutex> lock(state_mutex_);
    const auto found = slots_.find(universe_id);
    if (found == slots_.end() || !found->second.initialized) return false;
    const auto *slot = &found->second;
    const auto &subscription = subscription_;
    if (!subscription || !subscription->contains(universe_id) || slot->generation != subscription_generation_) return false;
    out_frame = slot->held;
    return true;
}

// Copies all fresh held snapshots covered by the current immutable subscription.
std::vector<DmxFrame> RealtimeUniverseMailbox::held_states() const {
    std::lock_guard<std::mutex> lock(state_mutex_);
    std::vector<DmxFrame> result;
    const auto &subscription = subscription_;
    if (!subscription) return result;
    result.reserve(subscription->universes().size());
    for (const uint16_t universe : subscription->universes()) {
        const Slot *slot = &slots_.at(universe);
        if (slot->initialized && slot->generation == subscription_generation_) result.push_back(slot->held);
    }
    return result;
}

// Returns the number of queued generation-valid dirty IDs in constant time.
size_t RealtimeUniverseMailbox::pending_dirty_count() const {
    std::lock_guard<std::mutex> lock(state_mutex_);
    return dirty_count_;
}

// Returns a stable snapshot of bounded realtime mailbox counters.
RealtimeMailboxStats RealtimeUniverseMailbox::stats() const {
    std::lock_guard<std::mutex> lock(state_mutex_);
    const auto &subscription = subscription_;
    return {relevant_packets_.load(), irrelevant_packets_.load(), unchanged_relevant_packets_.load(), state_updates_.load(), coalesced_states_.load(), dirty_states_consumed_.load(), dirty_count_, pending_high_water_, slots_.size(), subscription ? subscription->universes().size() : 0, sizeof(*this) + dirty_tokens_.capacity() * sizeof(DirtyToken) + slots_.size() * sizeof(Slot)};
}

} // namespace peranet
