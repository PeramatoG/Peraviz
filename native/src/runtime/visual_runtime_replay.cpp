#include "runtime/peraviz_visual_runtime.h"
#include <algorithm>
#include <tuple>
#include <map>

namespace peraviz::runtime {
// Divide out the exact aggregate transmission before applying each local filter.
// This leaves the pre-wheel source, gain and every other layer untouched.
void PeravizVisualRuntimeCore::append_spatial_filter(SectionedVisualFrame &frame,int32_t target,int32_t wheel) const {
    const auto &layers=ordered_wheel_layers_.at(target);
    size_t index=0;
    while (index<layers.size() && layers[index]->wheel_renderer_id!=wheel) ++index;
    auto &out=frame.floats;
    out.push_back(float(index));
    if (index>=layers.size() || index>=2 || layers[index]->split_fraction<=0) {
        out.insert(out.end(),6,1.0f);
        return;
    }
    const auto &state=*layers[index];
    const auto &slots=wheel_palettes_by_id_.at(wheel).slots;
    for (int id:{state.slot_a,state.slot_b}) {
        const auto slot=std::find_if(slots.begin(),slots.end(),[id](const auto &s){return s.slot_index==id;});
        if (slot==slots.end()) { out.insert(out.end(),3,1.0f); continue; }
        const auto ratio=[&](double value,double aggregate) {
            const double total=aggregate*state.gain;
            return total>1e-10?float(std::clamp(value,0.0,1.0)*slot->gain/total):0.0f;
        };
        out.insert(out.end(),{ratio(slot->linear_red,state.linear_red),ratio(slot->linear_green,state.linear_green),ratio(slot->linear_blue,state.linear_blue)});
    }
}

// Captures complete held raw inputs at an exclusive control boundary for bounded native handoff.
std::vector<PeravizVisualRuntimeCore::HeldUniverse> PeravizVisualRuntimeCore::held_universes() const {
    std::vector<HeldUniverse> frames;
    for (const auto &[id,state]:universes_) frames.push_back({id,state.latest_frame});
    std::sort(frames.begin(),frames.end(),[](const auto &a,const auto &b) { return a.id<b.id; });
    return frames;
}
// Retain clocks and still-owned temporal state, then nominate actual held frames for evaluation.
void PeravizVisualRuntimeCore::inherit_mode_input(const PeravizVisualRuntimeCore &old, int edited_fixture,
                                                   const CompiledRuntimeScene &scene, bool same_geometry) {
    runtime_epoch_ = old.runtime_epoch_;
    test_runtime_now_seconds_ = old.test_runtime_now_seconds_;
    std::unordered_set<int32_t> beam_ids;
    for (const auto &beam : scene.beam_profiles)
        if (beam.fixture_id != edited_fixture) beam_ids.insert(beam.render_target_id);
    for (const auto &[id,universe]:universes_) {
        for (const auto &[key,indices]:universe.wheel_binding_indices_by_physical_key) {
            if (!beam_ids.count(int32_t(uint64_t(key)>>32))) continue;
            const auto prior=old.universes_.find(id);
            if (prior==old.universes_.end()) continue;
            const auto group=prior->second.wheel_binding_indices_by_physical_key.find(key);
            if (group==prior->second.wheel_binding_indices_by_physical_key.end()) continue;
            const auto &before=prior->second.wheel_bindings[group->second.front()].binding;
            const auto &after=universe.wheel_bindings[indices.front()].binding;
            const auto found=old.motors_.find(wheel_physical_key(before.source_program_id,before.wheel_renderer_id));
            if (found!=old.motors_.end()) motors_[wheel_physical_key(after.source_program_id,after.wheel_renderer_id)]=found->second;
        }
    }
    for (auto &[key,transport]:transports_) {
        auto prior=old.transports_.find(key);
        if (prior!=old.transports_.end() && beam_ids.count(prior->second.beam)) {
            transport=prior->second;
            transport.published=false;
        }
    }
    for (const auto &[key, value] : old.gobo_selection_state_by_layer_)
        if (beam_ids.count(int32_t(uint64_t(key) >> 32))) gobo_selection_state_by_layer_.emplace(key, value);
    for (const auto &[key, value] : old.gobo_rotation_state_by_layer_)
        if (beam_ids.count(int32_t(uint64_t(key) >> 32))) gobo_rotation_state_by_layer_.emplace(key, value);
    using ByteRoute = std::vector<std::tuple<int32_t, int32_t, int32_t>>;
    const auto route = [](const auto &core, int32_t id) {
        ByteRoute bytes;
        const auto source = core.source_programs_by_id_.find(id);
        if (source != core.source_programs_by_id_.end())
            for (const auto &byte : source->second.program.sources)
                bytes.emplace_back(byte.universe_id, byte.address, byte.byte_order);
        return bytes;
    };
    // A layer key identifies a physical emitter and wheel instance. Only compare it across
    // modes when the emitter geometry survived, then validate each contributing function.
    if (same_geometry) {
        const auto unit = [](const CompiledSubPhysicalUnit &value) {
            return std::tie(value.present, value.physical_unit, value.physical_from, value.physical_to);
        };
        const auto set = [](const CompiledWheelChannelSet &value) {
            return std::tie(value.dmx_from, value.dmx_to, value.wheel_slot_index, value.physical_from, value.physical_to);
        };
        const auto motion = [](const CompiledGoboMotionBinding &value) {
            return std::tie(value.wheel_id, value.semantic_kind, value.controlled_scope,
                            value.physical_from, value.physical_to, value.physical_unit);
        };
        const auto source_shape = [](const CompiledDmxSourceProgram &value) {
            const auto &activation = value.activation;
            return std::tie(value.dmx_from, value.dmx_to, value.physical_from, value.physical_to,
                value.attribute_name, value.geometry_name, activation.target_kind, activation.from,
                activation.to, activation.master_byte_count, activation.valid);
        };
        const auto compatible = [&](const GoboMotionRuntime &a, const GoboMotionRuntime &b) {
            const auto &lhs = a.binding;
            const auto &rhs = b.binding;
            if (motion(lhs) != motion(rhs) || unit(lhs.placement_offset) != unit(rhs.placement_offset) ||
                unit(lhs.amplitude) != unit(rhs.amplitude) ||
                !std::equal(lhs.channel_sets.begin(), lhs.channel_sets.end(), rhs.channel_sets.begin(),
                    rhs.channel_sets.end(), [&](const auto &x, const auto &y) { return set(x) == set(y); })) return false;
            return std::equal(a.dependency_program_ids.begin(), a.dependency_program_ids.end(),
                b.dependency_program_ids.begin(), b.dependency_program_ids.end(), [&](int32_t x, int32_t y) {
                    return route(*this, x) == route(old, y) &&
                        source_shape(source_programs_by_id_.at(x).program) == source_shape(old.source_programs_by_id_.at(y).program);
                });
        };
        for (const auto &[universe_id, current] : universes_) {
            const auto previous = old.universes_.find(universe_id);
            if (previous == old.universes_.end()) continue;
            const auto &prior_universe = previous->second;
            for (const auto &[key, indices] : current.gobo_motion_indices_by_layer) {
                if (current.gobo_motion_bindings[indices.front()].binding.fixture_id != edited_fixture) continue;
                const auto prior = old.gobo_rotation_state_by_layer_.find(key);
                const auto prior_indices = prior_universe.gobo_motion_indices_by_layer.find(key);
                if (prior == old.gobo_rotation_state_by_layer_.end() || !prior->second.initialized ||
                    prior_indices == prior_universe.gobo_motion_indices_by_layer.end() ||
                    indices.size() != prior_indices->second.size()) continue;
                auto state = prior->second;
                const bool matched = std::equal(indices.begin(), indices.end(), prior_indices->second.begin(),
                    [&](int a, int b) { return compatible(current.gobo_motion_bindings[a], prior_universe.gobo_motion_bindings[b]); });
                if (!matched) continue;
                for (size_t i = 0; i < indices.size(); ++i) {
                    const auto &binding = current.gobo_motion_bindings[indices[i]].binding;
                    const int32_t old_id = prior_universe.gobo_motion_bindings[prior_indices->second[i]].binding.binding_id;
                    if (prior->second.pos_binding_id == old_id) state.pos_binding_id = binding.binding_id;
                    if (prior->second.pos_rotate_binding_id == old_id) state.pos_rotate_binding_id = binding.binding_id;
                }
                gobo_rotation_state_by_layer_.emplace(key, state);
                mode_gobo_motion_replay_.insert(key);
            }
        }
    }
    // Shutter program numbers are setup-local. Preserve phase by matching the source function,
    // split-mode range and waveform within the same stable physical authority.
    using ShutterSignature = std::tuple<ByteRoute, ByteRoute, uint32_t, uint32_t, uint32_t, uint32_t, int32_t,
        double, double, double, double, double, double, double, double, int32_t, uint32_t, uint32_t>;
    const auto shutter_functions = [&](const PeravizVisualRuntimeCore &core) {
        std::unordered_map<int32_t, std::map<ShutterSignature, int32_t>> result;
        for (const auto &[universe_id, universe] : core.universes_)
            for (const auto &[authority, indices] : universe.shutter_layers)
                for (const auto index : indices) {
                    const auto &binding = universe.shutters[index].binding;
                    auto &functions = result[int32_t(authority)];
                    const ShutterSignature signature = {route(core, binding.source_program_id),
                        route(core, binding.mode_source_program_id), binding.dmx_from, binding.dmx_to,
                        binding.mode_from, binding.mode_to, int32_t(binding.wave), binding.physical_from,
                        binding.physical_to, binding.duration, binding.duration_to, binding.duty, binding.duty_to,
                        binding.offset, binding.offset_to, binding.timing_variable_mask,
                        binding.timing_dmx_from, binding.timing_dmx_to};
                    const auto inserted = functions.emplace(signature, binding.activation_function_id ?
                        binding.activation_function_id : binding.source_program_id);
                    if (!inserted.second) inserted.first->second = 0;
                }
        return result;
    };
    const auto old_functions = shutter_functions(old);
    const auto new_functions = shutter_functions(*this);
    std::unordered_set<int32_t> restored;
    for (const auto &[key, state] : shutter_states_) {
        if ((state.fixture_id == edited_fixture && !same_geometry) || !restored.insert(state.authority).second) continue;
        const auto prior = old.shutter_states_.find(key);
        if (prior == old.shutter_states_.end() || prior->second.fixture_id != state.fixture_id) continue;
        auto &authority = shutter_authorities_.at(state.authority);
        const auto &previous = old.shutter_authorities_.at(prior->second.authority);
        if (authority.targets != previous.targets) continue;
        const auto old_map = old_functions.find(prior->second.authority);
        const auto new_map = new_functions.find(state.authority);
        if (old_map == old_functions.end() || new_map == new_functions.end() ||
            old_map->second.size() != new_map->second.size() ||
            !std::equal(old_map->second.begin(), old_map->second.end(), new_map->second.begin(),
                [](const auto &a, const auto &b) { return a.first == b.first; })) continue;
        auto parameters = previous.parameters;
        if (parameters.function_id) {
            const auto signature = std::find_if(old_map->second.begin(), old_map->second.end(),
                [&](const auto &entry) { return entry.second == parameters.function_id; });
            if (signature == old_map->second.end()) continue;
            const auto match = new_map->second.find(signature->first);
            if (match == new_map->second.end() || !match->second) continue;
            parameters.function_id = match->second;
        }
        authority.seed = previous.seed;
        authority.parameters = parameters;
        authority.diagnosed = previous.diagnosed;
    }
    // An edited mode can renumber programs in subsequent, unchanged fixtures.
    for (const auto &[id,universe]:universes_) for (const auto &[target,indices]:universe.iris_layers) {
        auto &state=iris_states_.at(target);
        const auto previous=old.iris_states_.find(target);
        if (state.fixture==edited_fixture || previous==old.iris_states_.end() || previous->second.fixture!=state.fixture) continue;
        const auto prior=old.universes_.find(id);
        if (prior==old.universes_.end()) continue;
        const auto layer=prior->second.iris_layers.find(target);
        if (layer==prior->second.iris_layers.end() || layer->second.size()!=indices.size()) continue;
        state=previous->second;
        state.published=-1;
        for (size_t j=0;j<indices.size();++j) {
            const auto before=prior->second.irises[layer->second[j]].binding.source_program_id;
            const auto after=universe.irises[indices[j]].binding.source_program_id;
            if (previous->second.motor.program==before) state.motor.program=after;
            if (previous->second.effect.function_id==before) state.effect.function_id=after;
        }
    }
    for (const auto &frame : old.held_universes())
        if (!frame.values.empty()) submit_universe_frame(frame.id, frame.values.data(), int(frame.values.size()));
}

// Rehydrates held mechanical domains after a renderer-only retirement, without resetting physical semantics.
SectionedVisualFrame PeravizVisualRuntimeCore::held_domain_replay() const {
    SectionedVisualFrame frame; frame.schema_generation=schema_.schema_generation;
    std::vector<int> fixtures;
    for (const auto &[id,state]:transform_state_by_fixture_) if (state.initialized) fixtures.push_back(id);
    std::sort(fixtures.begin(),fixtures.end());
    for (int id:fixtures) {
        const auto &state=transform_state_by_fixture_.at(id);
        const auto pan=pan_component_id_by_fixture_.find(id),tilt=tilt_component_id_by_fixture_.find(id);
        frame.integers.insert(frame.integers.end(),{id,pan==pan_component_id_by_fixture_.end()?0:pan->second,
            tilt==tilt_component_id_by_fixture_.end()?0:tilt->second,int32_t(VisualChangeTransform)});
        frame.floats.insert(frame.floats.end(),{state.pan,state.tilt});
    }
    size_t extra=0;
    for(const auto &[universe_id,universe]:universes_)for(const auto &property:universe.properties) {
        if(!multi_transform_fixtures_.count(property.property.fixture_id) || (property.parameter!=SemanticParameter::Pan && property.parameter!=SemanticParameter::Tilt))continue;
        const auto state=property_state_by_property_.find(property.property.property_id);if(state==property_state_by_property_.end() || !state->second.initialized)continue;
        frame.integers.insert(frame.integers.end(),{property.property.fixture_id,property.parameter==SemanticParameter::Pan?property.property.component_id:0,property.parameter==SemanticParameter::Tilt?property.property.component_id:0,int32_t(VisualChangeTransform)});
        frame.floats.insert(frame.floats.end(),{state->second.pan,state->second.tilt});++extra;
    }
    if (!fixtures.empty() || extra) frame.descriptors={int32_t(VisualSectionType::GeometryTransform),int32_t(fixtures.size()+extra),0,0,0};
    const int32_t int_offset=int32_t(frame.integers.size()),float_offset=int32_t(frame.floats.size());
    int32_t wheel_count=0;
    std::vector<int64_t> wheels;
    for (const auto &[key,state]:wheel_state_by_physical_key_) if (state.initialized) wheels.push_back(key);
    std::sort(wheels.begin(),wheels.end());
    for (int64_t key:wheels) {
        const auto &state=wheel_state_by_physical_key_.at(key);
        int fixture=0;
        for (const auto &[universe_id,universe]:universes_) {
            const auto owner=universe.color_fixture_by_target.find(state.beam_target_id);
            if (owner!=universe.color_fixture_by_target.end()) { fixture=owner->second; break; }
        }
        frame.integers.insert(frame.integers.end(),{fixture,state.beam_target_id,state.wheel_renderer_id,int32_t(state.mode),
            state.slot_a,state.slot_b,int32_t(VisualChangeColor),state.revision});
        frame.floats.insert(frame.floats.end(),{state.normalized_phase,state.split_fraction,state.boundary_angle_degrees,
            state.srgb_red,state.srgb_green,state.srgb_blue,state.gain,0.02f});
        append_spatial_filter(frame,state.beam_target_id,state.wheel_renderer_id);
        ++wheel_count;
    }
    if (wheel_count) frame.descriptors.insert(frame.descriptors.end(),{int32_t(VisualSectionType::WheelSelection),wheel_count,int_offset,float_offset,0});
    // A renderer change can retire an unread asynchronous bank. Replay each
    // held layer once in target/instance order with its original time origin.
    if (has_gobo_domains_) {
        std::map<int64_t,const CompiledGoboSelectionBinding *> selections;
        std::map<int64_t,const CompiledGoboMotionBinding *> motions;
        for (const auto &[id,universe] : universes_) {
            for (const auto &[key,indices] : universe.gobo_binding_indices_by_layer) {
                auto it = gobo_selection_state_by_layer_.find(key);
                if (it == gobo_selection_state_by_layer_.end() || !it->second.initialized) continue;
                for (int i : indices) {
                    const auto &binding = universe.gobo_bindings[i].binding;
                    if (binding.binding_id == it->second.contributing_binding_id) selections[key] = &binding;
                }
            }
            for (const auto &[key,indices] : universe.gobo_motion_indices_by_layer) {
                auto it = gobo_rotation_state_by_layer_.find(key);
                if (it == gobo_rotation_state_by_layer_.end() || !it->second.initialized) continue;
                const auto &state = it->second;
                const int active = state.pos_rotate_active ? state.pos_rotate_binding_id : state.pos_binding_id;
                for (int i : indices) {
                    const auto &binding = universe.gobo_motion_bindings[i].binding;
                    if (!active || binding.binding_id == active) { motions[key] = &binding; break; }
                }
            }
        }
        if (!selections.empty()) frame.descriptors.insert(frame.descriptors.end(),{int32_t(VisualSectionType::GoboSelection),
            int32_t(selections.size()),int32_t(frame.integers.size()),int32_t(frame.floats.size()),0});
        for (const auto &[key,b] : selections) {
            const auto &state = gobo_selection_state_by_layer_.at(key);
            frame.integers.insert(frame.integers.end(),{b->fixture_id,b->beam_render_target_id,b->wheel_id,b->wheel_instance_index,
                state.slot_index,state.asset_id,int32_t(b->mode),int32_t(VisualChangeGobo | VisualChangeBeamTopology),state.revision});
            frame.floats.push_back(0);
        }
        if (!motions.empty()) frame.descriptors.insert(frame.descriptors.end(),{int32_t(VisualSectionType::GoboRotation),
            int32_t(motions.size()),int32_t(frame.integers.size()),int32_t(frame.floats.size()),0});
        for (const auto &[key,b] : motions) {
            const auto &state = gobo_rotation_state_by_layer_.at(key);
            frame.integers.insert(frame.integers.end(),{b->fixture_id,b->beam_render_target_id,b->wheel_id,b->wheel_instance_index,
                int32_t(state.mode),int32_t(VisualChangeGoboRotation),state.revision});
            frame.floats.insert(frame.floats.end(),{float(state.phase_degrees),float(state.angular_velocity_dps),float(state.reference_seconds)});
        }
    }
    const int io=int(frame.integers.size()),fo=int(frame.floats.size());
    int passages=0;
    for (const auto &[key,transport]:transports_) if (transport.published) {
        transport.append(frame);
        ++passages;
    }
    if (passages) frame.descriptors.insert(frame.descriptors.end(),{int32_t(VisualSectionType::GoboPassage),passages,io,fo,0});
    const int iris_i=int(frame.integers.size()),iris_f=int(frame.floats.size());
    for (const auto &[target,state]:iris_states_) if (state.published>=0 && fixture_ready(state.fixture)) {
        frame.integers.insert(frame.integers.end(),{state.fixture,target});
        frame.floats.push_back(state.published);
    }
    const int iris_count=int(frame.floats.size())-iris_f;
    if (iris_count) frame.descriptors.insert(frame.descriptors.end(),{int32_t(VisualSectionType::Iris),iris_count,iris_i,iris_f,0});
    replay_shutters(frame);
    return frame;
}
} // namespace peraviz::runtime
