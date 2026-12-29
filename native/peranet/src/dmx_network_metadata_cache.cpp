#include "dmx_network_metadata_cache.h"

namespace peranet {

// Creates an empty compact all-network metadata cache.
DmxNetworkMetadataCache::DmxNetworkMetadataCache() = default;

// Retires active metadata once the socket worker has joined.
void DmxNetworkMetadataCache::clear() {
    std::unique_lock<std::shared_mutex> lock(slots_mutex_);
    for (auto id : active_ids_) slots_[id].reset();
    active_ids_.clear();
    slot_count_ = 0;
}

// Records cheap packet metadata without copying or hashing its DMX payload.
void DmxNetworkMetadataCache::observe(uint16_t universe, uint16_t length, uint8_t sequence, uint64_t now_us, SourceId source) {
    if (universe >= slots_.size()) return;
    Slot *slot = nullptr;
    {
        std::shared_lock<std::shared_mutex> lock(slots_mutex_);
        slot = slots_[universe].get();
    }
    if (!slot) {
        std::unique_lock<std::shared_mutex> lock(slots_mutex_);
        if (!slots_[universe]) {
            slots_[universe] = std::make_unique<Slot>();
            active_ids_.push_back(universe);
            slot_count_.fetch_add(1, std::memory_order_relaxed);
        }
        slot = slots_[universe].get();
    }
    slot->length.store(length, std::memory_order_relaxed);
    slot->sequence.store(sequence, std::memory_order_relaxed);
    slot->last_rx_us.store(now_us, std::memory_order_relaxed);
    slot->source.store(source, std::memory_order_relaxed);
    slot->packets.fetch_add(1, std::memory_order_relaxed);
}

// Reads one universe's cheap status record without accessing a payload cache.
bool DmxNetworkMetadataCache::get(uint16_t universe, DmxUniverseMetadata &metadata) const {
    std::shared_lock<std::shared_mutex> lock(slots_mutex_);
    if (universe >= slots_.size()) return false;
    const Slot *slot = slots_[universe].get();
    if (!slot) return false;
    metadata.universe_id = universe;
    metadata.length = slot->length.load(std::memory_order_relaxed);
    metadata.last_rx_us = slot->last_rx_us.load(std::memory_order_relaxed);
    metadata.counter = slot->packets.load(std::memory_order_relaxed);
    metadata.sequence = slot->sequence.load(std::memory_order_relaxed);
    metadata.content_hash = 0;
    metadata.source = slot->source.load(std::memory_order_relaxed);
    metadata.source_ipv4 = static_cast<uint32_t>(metadata.source >> 16);
    metadata.source_port = static_cast<uint16_t>(metadata.source);
    return true;
}

// Returns recently observed universe IDs from compact metadata only.
std::vector<uint16_t> DmxNetworkMetadataCache::active(uint64_t now_us, uint64_t window_us) const {
    // The slot table and ID list change together under the exclusive lock.
    std::shared_lock<std::shared_mutex> lock(slots_mutex_);
    std::vector<uint16_t> result;
    for (const uint16_t universe : active_ids_) {
        const auto last = slots_[universe]->last_rx_us.load(std::memory_order_relaxed);
        if (last && last <= now_us && now_us - last <= window_us) result.push_back(universe);
    }
    return result;
}

// Returns the number of compact metadata slots allocated.
size_t DmxNetworkMetadataCache::slot_count() const { return slot_count_.load(std::memory_order_relaxed); }

// Returns an approximate allocation size for compact metadata slots.
size_t DmxNetworkMetadataCache::approximate_bytes() const { return slot_count() * sizeof(Slot); }

} // namespace peranet
