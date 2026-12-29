#include <algorithm>
#include "runtime/peraviz_visual_runtime_godot.h"
#include "runtime/compiled_runtime_scene_codec.h"
#include <chrono>

namespace godot {

// Registers the visual runtime methods for GDScript callers.
void PeravizVisualRuntime::_bind_methods() {
    ClassDB::bind_method(D_METHOD("set_runtime_now_seconds_for_testing","seconds"),&PeravizVisualRuntime::set_runtime_now_seconds_for_testing);
    ClassDB::bind_method(D_METHOD("clear","preserve_activation"), &PeravizVisualRuntime::clear, DEFVAL(false));
    ClassDB::bind_method(D_METHOD("install_compiled_scene", "packed_scene"), &PeravizVisualRuntime::install_compiled_scene);
    ClassDB::bind_method(D_METHOD("submit_universe_frame", "universe_id", "data"), &PeravizVisualRuntime::submit_universe_frame);
    ClassDB::bind_method(D_METHOD("consume_latest_visual_frame"), &PeravizVisualRuntime::consume_latest_visual_frame);
    ClassDB::bind_method(D_METHOD("get_visual_frame_schema"), &PeravizVisualRuntime::get_visual_frame_schema);
    ClassDB::bind_method(D_METHOD("get_shutter_trace","fixture_uuid","target"),&PeravizVisualRuntime::get_shutter_trace,DEFVAL(0));
    ClassDB::bind_method(D_METHOD("get_stats"), &PeravizVisualRuntime::get_stats);
    ClassDB::bind_method(D_METHOD("get_state_sizes"), &PeravizVisualRuntime::get_state_sizes);
    ClassDB::bind_method(D_METHOD("set_performance_trace_enabled", "enabled"), &PeravizVisualRuntime::set_performance_trace_enabled);
}

// Clears all native fixture bindings, render parameters, pending frames, and stats.
void PeravizVisualRuntime::clear(bool preserve_activation) {
    retire_async();
    if (activation_receiver_.is_valid()) activation_receiver_->activation_mailbox().watch_fresh({});
    activation_resume_.clear();
    if (preserve_activation) activation_resume_=core_->activation_overrides();
    else activation_receiver_.unref();
    watching_fresh_=false;
    shutter_metadata_.clear(); core_->clear(); schema_cache_=core_->schema(); stats_cache_=core_->stats(); sizes_cache_=core_->state_sizes(); interests_cache_.clear();
}

// Bulk-copies the parser-owned setup payload before validated native installation.
void PeravizVisualRuntime::install_compiled_scene(const Dictionary &packed_scene) {
    retire_async();
    shutter_metadata_=Array(packed_scene.get("shutter_trace_metadata",Array())).duplicate(true);
    const PackedInt32Array packed_integers = packed_scene.get("integers", PackedInt32Array());
    const PackedFloat32Array packed_floats = packed_scene.get("floats", PackedFloat32Array());
    std::vector<int32_t> integers(static_cast<size_t>(packed_integers.size()));
    std::vector<float> floats(static_cast<size_t>(packed_floats.size()));
    if (!integers.empty()) std::copy_n(packed_integers.ptr(), integers.size(), integers.begin());
    if (!floats.empty()) std::copy_n(packed_floats.ptr(), floats.size(), floats.begin());
    peraviz::runtime::CompiledRuntimeSceneDecodeResult decoded = peraviz::runtime::decode_compiled_runtime_scene(integers, floats);
    if (!decoded.valid) {
        peraviz::runtime::CompiledRuntimeScene rejected;
        rejected.diagnostics.push_back({"PVZ-PACKED-SCENE-DECODE", "error", decoded.diagnostic, "CompiledRuntimeScene"});
        core_->install_compiled_scene(rejected);
        schema_cache_=core_->schema(); interests_cache_=core_->realtime_interest_offsets();
        return;
    }
    decoded.scene.strict_overflow_retained=packed_scene.get("strict_overflow_retained",false);
    const PackedInt32Array replay=packed_scene.get("dmx_replay_interests",PackedInt32Array());
    const PackedInt32Array owners=packed_scene.get("dmx_replay_owners",PackedInt32Array());
    for (int64_t i=0;i+1<replay.size();i+=2) if (replay[i]>=0 && replay[i]<=UINT16_MAX && replay[i+1]>=0 && replay[i+1]<512) {
        decoded.scene.routing_replay_sources.push_back({replay[i],replay[i+1],0});
        decoded.scene.routing_replay_owners.push_back(i/2<owners.size()?owners[i/2]:0);
    }
    core_->install_compiled_scene(decoded.scene);
    if (activation_receiver_.is_valid() && !activation_resume_.empty()) {
        activation_resume_.erase(std::remove_if(activation_resume_.begin(),activation_resume_.end(),
            [&](const auto &entry) { return !core_->knows_fixture(entry.first); }),activation_resume_.end());
        if (core_->set_fixture_activation(activation_resume_,activation_receiver_->activation_mailbox().accepted_order()))
            core_->rebase_freshness(activation_resume_,publish_activation_interests());
    }
    activation_resume_.clear();
    schema_cache_=core_->schema(); interests_cache_=core_->realtime_interest_offsets(); stats_cache_=core_->stats(); sizes_cache_=core_->state_sizes();
}

// Submits the latest snapshot for a DMX universe.
void PeravizVisualRuntime::submit_universe_frame(int universe_id, const PackedByteArray &data) {
    submit_native_frame(universe_id, data.ptr(), int(data.size()));
}

// Consumes the latest cooked dirty visual frame as one coherent typed snapshot.
Dictionary PeravizVisualRuntime::consume_latest_visual_frame() {
    if (!async_session_.expired()) { Dictionary pending; pending["schema_generation"]=schema_cache_.schema_generation; pending["pending"]=true; return pending; }
    const peraviz::runtime::SectionedVisualFrame frame = core_->consume_latest_visual_frame();
    const auto conversion_start = performance_trace_enabled_ ? std::chrono::steady_clock::now() : std::chrono::steady_clock::time_point{};
    PackedInt32Array descriptors;
    descriptors.resize(static_cast<int64_t>(frame.descriptors.size()));
    for (int64_t index = 0; index < descriptors.size(); ++index) {
        descriptors.set(index, frame.descriptors[static_cast<size_t>(index)]);
    }
    PackedInt32Array integers;
    integers.resize(static_cast<int64_t>(frame.integers.size()));
    for (int64_t index = 0; index < integers.size(); ++index) {
        integers.set(index, frame.integers[static_cast<size_t>(index)]);
    }
    PackedFloat32Array floats;
    floats.resize(static_cast<int64_t>(frame.floats.size()));
    for (int64_t index = 0; index < floats.size(); ++index) {
        floats.set(index, frame.floats[static_cast<size_t>(index)]);
    }
    Dictionary out;
    out["protocol_major"] = frame.protocol_major;
    out["protocol_minor"] = frame.protocol_minor;
    out["schema_generation"] = frame.schema_generation;
    out["runtime_now_seconds"] = core_->runtime_now_seconds();
    out["descriptors"] = descriptors;
    out["integers"] = integers;
    out["floats"] = floats;
    if (performance_trace_enabled_) {
        out["semantic_payload_conversion_us"] = std::chrono::duration_cast<std::chrono::microseconds>(std::chrono::steady_clock::now() - conversion_start).count();
    }
    return out;
}

// Returns the installed section schema for structural registration and validation in Godot.
Dictionary PeravizVisualRuntime::get_visual_frame_schema() const {
    const peraviz::runtime::VisualFrameSchema &schema = schema_cache_;
    Array sections;
    for (const peraviz::runtime::VisualSectionSchema &section : schema.sections) {
        Dictionary row;
        row["section_type"] = section.section_type;
        row["row_stride_ints"] = section.row_stride_ints;
        row["row_stride_floats"] = section.row_stride_floats;
        row["flags"] = section.flags;
        sections.push_back(row);
    }
    Dictionary out;
    out["protocol_major"] = schema.protocol_major;
    out["protocol_minor"] = schema.protocol_minor;
    out["schema_generation"] = schema.schema_generation;
    out["sections"] = sections;
    return out;
}

// Returns cumulative native runtime counters for diagnostics.
Dictionary PeravizVisualRuntime::get_stats() const {
    return stats_to_dictionary(async_session_.expired()?core_->stats():stats_cache_);
}

// Exposes bounded native state sizes only when explicitly requested by diagnostics.
Dictionary PeravizVisualRuntime::get_state_sizes() const {
    Dictionary result;
    for (const auto &[key, size] : (async_session_.expired()?core_->state_sizes():sizes_cache_)) result[key] = static_cast<int64_t>(size);
    return result;
}

// Toggles trace-only native dirty-state aggregation.
void PeravizVisualRuntime::set_performance_trace_enabled(bool enabled) {
    performance_trace_enabled_ = enabled;
    if (const auto session=async_session_.lock()) session->set_trace(enabled);
    else core_->set_performance_trace_enabled(enabled);
}

// Provides native coordinators direct access without marshaling raw universe payloads through Godot.
peraviz::runtime::PeravizVisualRuntimeCore &PeravizVisualRuntime::native_core() {
    return *core_;
}

// Converts native visual frame stats into a Godot dictionary.
Dictionary PeravizVisualRuntime::stats_to_dictionary(const peraviz::runtime::VisualFrameStats &stats) {
    Dictionary out;
    out["source_programs_evaluated"]=int64_t(stats.source_programs_evaluated);
    out["source_cache_hits"]=int64_t(stats.source_cache_hits);
    out["activation_programs_evaluated"]=int64_t(stats.activation_programs_evaluated);
    out["activation_cache_hits"]=int64_t(stats.activation_cache_hits);
    out["disabled_fixtures"]=int64_t(stats.disabled_fixtures);
    out["awaiting_fixtures"]=int64_t(stats.awaiting_fixtures);
    out["active_consumers"]=int64_t(stats.active_consumers);
    out["evaluation_consumers_scheduled"]=int64_t(stats.evaluation_consumers_scheduled);
    out["evaluation_consumers_avoided"]=int64_t(stats.evaluation_consumers_avoided);
    out["packets_submitted"] = static_cast<int64_t>(stats.packets_submitted);
    out["packets_coalesced"] = static_cast<int64_t>(stats.packets_coalesced);
    out["universes_ignored"] = static_cast<int64_t>(stats.universes_ignored);
    out["universes_considered"] = static_cast<int64_t>(stats.universes_considered);
    out["fixtures_dirty"] = static_cast<int64_t>(stats.fixtures_dirty);
    out["fixtures_skipped"] = static_cast<int64_t>(stats.fixtures_skipped);
    out["changed_transform"] = static_cast<int64_t>(stats.changed_transform);
    out["changed_dimmer"] = static_cast<int64_t>(stats.changed_dimmer);
    out["changed_color"] = static_cast<int64_t>(stats.changed_color);
    out["changed_zoom"] = static_cast<int64_t>(stats.changed_zoom);
    out["color_rows"] = static_cast<int64_t>(stats.color_rows);
    out["color_targets_dirty"] = static_cast<int64_t>(stats.color_targets_dirty);
    out["color_inputs_evaluated"] = static_cast<int64_t>(stats.color_inputs_evaluated);
    out["color_targets_cooked"] = static_cast<int64_t>(stats.color_targets_cooked);
    out["color_changed_offsets"] = static_cast<int64_t>(stats.color_changed_offsets);
    out["changed_relevant_offsets"] = static_cast<int64_t>(stats.changed_relevant_offsets);
    out["color_changed_offset_candidates"] = static_cast<int64_t>(stats.color_changed_offset_candidates);
    out["color_offset_fanout_1"] = static_cast<int64_t>(stats.color_offset_fanout_1);
    out["color_offset_fanout_2_4"] = static_cast<int64_t>(stats.color_offset_fanout_2_4);
    out["color_offset_fanout_5_16"] = static_cast<int64_t>(stats.color_offset_fanout_5_16);
    out["color_offset_fanout_17_64"] = static_cast<int64_t>(stats.color_offset_fanout_17_64);
    out["color_offset_fanout_65_plus"] = static_cast<int64_t>(stats.color_offset_fanout_65_plus);
    out["color_offset_fanout_max"] = static_cast<int64_t>(stats.color_offset_fanout_max);
    out["color_evaluation_us"]=int64_t(stats.color_evaluation_us); out["color_composition_us"]=int64_t(stats.color_composition_us);
    out["color_dirty_candidates"] = static_cast<int64_t>(stats.color_dirty_candidates);
    out["color_composed_unchanged"] = static_cast<int64_t>(stats.color_composed_unchanged);
    out["color_delta_sum_microunits"] = static_cast<int64_t>(stats.color_delta_sum_microunits);
    out["color_delta_max_microunits"] = static_cast<int64_t>(stats.color_delta_max_microunits);
    out["color_delta_tiny"] = static_cast<int64_t>(stats.color_delta_tiny);
    out["color_delta_small"] = static_cast<int64_t>(stats.color_delta_small);
    out["color_delta_visible"] = static_cast<int64_t>(stats.color_delta_visible);
    out["changed_gobo"] = static_cast<int64_t>(stats.changed_gobo);
    out["changed_gobo_rotation"] = static_cast<int64_t>(stats.changed_gobo_rotation);
    out["gobo_topology_updates"] = static_cast<int64_t>(stats.gobo_topology_updates);
    out["gobo_parametric_updates"] = static_cast<int64_t>(stats.gobo_parametric_updates);
    out["wheel_inputs_evaluated"] = static_cast<int64_t>(stats.wheel_inputs_evaluated);
    out["wheel_targets_dirty"] = static_cast<int64_t>(stats.wheel_targets_dirty);
    out["wheel_selection_rows"] = static_cast<int64_t>(stats.wheel_selection_rows);
    out["gobo_selection_rows"] = static_cast<int64_t>(stats.gobo_selection_rows);
    out["gobo_selection_layers_deduplicated"] = static_cast<int64_t>(stats.gobo_selection_layers_deduplicated);
    out["simultaneous_gobo_pos_posrotate_layers"] = static_cast<int64_t>(stats.simultaneous_gobo_pos_posrotate_layers);
    out["ambiguous_gobo_pos_layers"] = static_cast<int64_t>(stats.ambiguous_gobo_pos_layers);
    out["ambiguous_gobo_posrotate_layers"] = static_cast<int64_t>(stats.ambiguous_gobo_posrotate_layers);
    out["missing_media_warnings"] = static_cast<int64_t>(stats.missing_media_warnings);
    out["deferred_multi_wheel_warnings"] = static_cast<int64_t>(stats.deferred_multi_wheel_warnings);
    return out;
}

} // namespace godot
