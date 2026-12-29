#include "peranet/address.h"
#include "dmx_universe_cache.h"

#include <algorithm>
#include <cstring>
#include <mutex>
#include <shared_mutex>

namespace peranet {
namespace {

// Computes a small stable hash for a DMX payload.
uint32_t compute_dmx_content_hash(const uint8_t *data, uint16_t length) {
    uint32_t hash = 2166136261U;
    for (uint16_t index = 0; index < length; ++index) {
        hash ^= data[index];
        hash *= 16777619U;
    }
    hash ^= length;
    hash *= 16777619U;
    return hash;
}

} // namespace

// Creates a cache for the latest DMX frame per universe.
DmxUniverseCache::DmxUniverseCache() {
    slots_.resize(artnet_ports.last + 1);
}

// Writes the latest DMX frame for one universe into the double-buffered slot.
void DmxUniverseCache::write_frame(uint16_t universe_id,
                                   const uint8_t *data,
                                   uint16_t length,
                                   uint8_t sequence,
                                   uint64_t now_us,
                                   uint64_t capture_generation, SourceId source) {
    if (universe_id >= slots_.size() || data == nullptr) {
        return;
    }

    UniverseSlot *slot = get_or_create_slot(universe_id);
    if (slot == nullptr) {
        return;
    }

    const uint16_t safe_length = std::min<uint16_t>(length, 512);
    std::unique_lock<std::shared_mutex> frame_lock(slot->frame_mutex);
    const uint8_t current_front = slot->front_index.load(std::memory_order_relaxed);
    const uint8_t next_front = static_cast<uint8_t>(1 - current_front);

    const bool same_generation = slot->capture_generation.load(std::memory_order_relaxed) == capture_generation;
    const uint16_t current_length = same_generation ? slot->length.load(std::memory_order_relaxed) : 0;
    const uint16_t effective_length = std::max(current_length, safe_length);
    const bool payload_changed = !same_generation || (safe_length > 0 &&
        std::memcmp(slot->buffers[current_front].data(), data, safe_length) != 0);

    if (current_length > 0) {
        std::memcpy(slot->buffers[next_front].data(), slot->buffers[current_front].data(), current_length);
    }
    if (safe_length > 0) {
        std::memcpy(slot->buffers[next_front].data(), data, safe_length);
    }

    slot->source = source;
    slot->length.store(effective_length, std::memory_order_relaxed);
    slot->last_rx_us.store(now_us, std::memory_order_relaxed);
    slot->sequence.store(sequence, std::memory_order_relaxed);
    slot->capture_generation.store(capture_generation, std::memory_order_relaxed);
    slot->content_hash.store(compute_dmx_content_hash(slot->buffers[next_front].data(), effective_length),
                             std::memory_order_relaxed);
    if (payload_changed) {
        slot->counter.fetch_add(1, std::memory_order_relaxed);
        slot->dirty.store(true, std::memory_order_release);
    }
    slot->front_index.store(next_front, std::memory_order_release);
}

// Starts a fresh monitor capture generation without deleting concurrently readable slots.
uint64_t DmxUniverseCache::begin_capture_session() {
    return active_capture_generation_.fetch_add(1, std::memory_order_acq_rel) + 1;
}

// Tries to fetch the latest DMX frame for a universe.
bool DmxUniverseCache::try_get_frame(uint16_t universe_id, DmxFrame &out_frame) const {
    const UniverseSlot *slot = get_slot(universe_id);
    if (slot == nullptr) {
        return false;
    }

    std::shared_lock<std::shared_mutex> frame_lock(slot->frame_mutex);
    const uint8_t front_index = slot->front_index.load(std::memory_order_acquire);
    if (slot->capture_generation.load(std::memory_order_relaxed) != active_capture_generation_.load(std::memory_order_acquire)) return false;
    const uint16_t length = slot->length.load(std::memory_order_relaxed);

    out_frame.source = slot->source;
    out_frame.universe_id = universe_id;
    out_frame.length = length;
    if (length > 0) {
        std::memcpy(out_frame.data.data(), slot->buffers[front_index].data(), length);
    }
    out_frame.last_rx_us = slot->last_rx_us.load(std::memory_order_relaxed);
    out_frame.counter = slot->counter.load(std::memory_order_relaxed);
    out_frame.sequence = slot->sequence.load(std::memory_order_relaxed);
    out_frame.content_hash = slot->content_hash.load(std::memory_order_relaxed);
    return true;
}

// Tries to fetch metadata without copying the universe DMX payload.
bool DmxUniverseCache::try_get_metadata(uint16_t universe_id, DmxUniverseMetadata &out_metadata) const {
    const UniverseSlot *slot = get_slot(universe_id);
    if (slot == nullptr) {
        return false;
    }
    std::shared_lock<std::shared_mutex> frame_lock(slot->frame_mutex);
    out_metadata.universe_id = universe_id;
    out_metadata.length = slot->length.load(std::memory_order_relaxed);
    out_metadata.last_rx_us = slot->last_rx_us.load(std::memory_order_relaxed);
    out_metadata.counter = slot->counter.load(std::memory_order_relaxed);
    out_metadata.sequence = slot->sequence.load(std::memory_order_relaxed);
    out_metadata.content_hash = slot->content_hash.load(std::memory_order_relaxed);
    return true;
}


// Returns universe IDs with new frame data that has not yet been consumed.
std::vector<uint16_t> DmxUniverseCache::get_dirty_universes() const {
    std::vector<uint16_t> known_universes;
    {
        std::lock_guard<std::mutex> lock(active_universe_mutex_);
        known_universes = active_universe_ids_;
    }

    std::vector<uint16_t> dirty_universes;
    dirty_universes.reserve(known_universes.size());
    for (const uint16_t universe_id : known_universes) {
        const UniverseSlot *slot = get_slot(universe_id);
        if (slot != nullptr && slot->capture_generation.load(std::memory_order_relaxed) == active_capture_generation_.load(std::memory_order_acquire) && slot->dirty.load(std::memory_order_acquire)) {
            dirty_universes.push_back(universe_id);
        }
    }
    return dirty_universes;
}

// Copies and clears the latest dirty frame for one universe.
bool DmxUniverseCache::consume_frame(uint16_t universe_id, DmxFrame &out_frame) {
    if (universe_id >= slots_.size()) {
        return false;
    }

    UniverseSlot *slot = nullptr;
    {
        std::shared_lock<std::shared_mutex> slots_lock(slots_mutex_);
        slot = slots_[universe_id].get();
    }
    if (slot == nullptr || slot->capture_generation.load(std::memory_order_relaxed) != active_capture_generation_.load(std::memory_order_acquire) || !slot->dirty.exchange(false, std::memory_order_acq_rel)) {
        return false;
    }

    std::shared_lock<std::shared_mutex> frame_lock(slot->frame_mutex);
    const uint8_t front_index = slot->front_index.load(std::memory_order_acquire);
    const uint16_t length = slot->length.load(std::memory_order_relaxed);

    out_frame.source = slot->source;
    out_frame.universe_id = universe_id;
    out_frame.length = length;
    if (length > 0) {
        std::memcpy(out_frame.data.data(), slot->buffers[front_index].data(), length);
    }
    out_frame.last_rx_us = slot->last_rx_us.load(std::memory_order_relaxed);
    out_frame.counter = slot->counter.load(std::memory_order_relaxed);
    out_frame.sequence = slot->sequence.load(std::memory_order_relaxed);
    out_frame.content_hash = slot->content_hash.load(std::memory_order_relaxed);
    return true;
}

// Returns active universes by scanning only allocated universe slots.
std::vector<uint16_t> DmxUniverseCache::get_active_universes(uint64_t now_us, uint64_t active_window_us) const {
    std::vector<uint16_t> known_universes;
    {
        std::lock_guard<std::mutex> lock(active_universe_mutex_);
        known_universes = active_universe_ids_;
    }

    std::vector<uint16_t> active;
    active.reserve(known_universes.size());
    for (const uint16_t universe_id : known_universes) {
        const UniverseSlot *slot = get_slot(universe_id);
        if (slot == nullptr) {
            continue;
        }
        const uint64_t last_rx_us = slot->last_rx_us.load(std::memory_order_relaxed);
        if (last_rx_us == 0 || now_us < last_rx_us) {
            continue;
        }
        if (now_us - last_rx_us <= active_window_us) {
            active.push_back(universe_id);
        }
    }
    return active;
}

// Returns the number of universe slots allocated by the cache.
size_t DmxUniverseCache::get_active_slot_count() const {
    return active_slot_count_.load(std::memory_order_relaxed);
}

// Returns an approximate byte size for allocated universe cache slots.
size_t DmxUniverseCache::get_approximate_cache_bytes() const {
    return get_active_slot_count() * sizeof(UniverseSlot);
}

// Returns an existing universe slot or creates a new one under exclusive ownership protection.
DmxUniverseCache::UniverseSlot *DmxUniverseCache::get_or_create_slot(uint16_t universe_id) {
    {
        std::shared_lock<std::shared_mutex> read_lock(slots_mutex_);
        const std::unique_ptr<UniverseSlot> &slot = slots_[universe_id];
        if (slot) {
            return slot.get();
        }
    }

    std::unique_lock<std::shared_mutex> write_lock(slots_mutex_);
    std::unique_ptr<UniverseSlot> &slot = slots_[universe_id];
    if (!slot) {
        slot = std::make_unique<UniverseSlot>();
        {
            std::lock_guard<std::mutex> active_lock(active_universe_mutex_);
            active_universe_ids_.push_back(universe_id);
        }
        active_slot_count_.fetch_add(1, std::memory_order_relaxed);
    }
    return slot.get();
}

// Returns an existing universe slot while protecting the slot vector from concurrent creation.
const DmxUniverseCache::UniverseSlot *DmxUniverseCache::get_slot(uint16_t universe_id) const {
    if (universe_id >= slots_.size()) {
        return nullptr;
    }
    std::shared_lock<std::shared_mutex> lock(slots_mutex_);
    return slots_[universe_id].get();
}

} // namespace peranet
