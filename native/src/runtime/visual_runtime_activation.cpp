#include "runtime/peraviz_visual_runtime.h"
#include <algorithm>
#include <set>

namespace peraviz::runtime {

// Retain exact physical dependencies and the evaluation owners for each installed fixture.
void PeravizVisualRuntimeCore::index_fixture_dependencies() {
    fixture_plans_.clear();
    fixture_input_lengths_.clear();
    fixture_consumers_.clear();
    for (auto &[universe, state]:universes_) {
        std::set<int32_t> owners;
        state.plan.for_each_dependency([&](const CompiledDmxSourceProgram &source,int32_t fixture) {
            if (fixture<=0) return;
            owners.insert(fixture);
            for (const auto &byte:source.sources) {
                if (byte.universe_id<0 || byte.universe_id>UINT16_MAX || byte.address<0 || byte.address>=512) continue;
                auto &length=fixture_input_lengths_[fixture][byte.universe_id];
                length=std::max(length,byte.address+1);
            }
        });
        for (int32_t id:owners) fixture_plans_[id].push_back(&state);
        for (uint32_t index=0;index<state.plan.consumer_count();++index)
            fixture_consumers_[state.plan.consumer(index).fixture].push_back({&state,index});
    }
    refresh_active_plans();
}

// Change adjacency only at control boundaries; packet processing sees compact active edges.
void PeravizVisualRuntimeCore::refresh_active_plans() {
    stats_.disabled_fixtures=disabled_fixtures_.size();
    stats_.awaiting_fixtures=awaiting_fixtures_.size();
    stats_.active_consumers=0;
    for (auto &[universe,state]:universes_) {
        state.plan.configure_active([&](int32_t id) { return fixture_ready(id); });
        stats_.active_consumers+=state.plan.active_consumers();
        state.active_inputs.clear();
        if (state.plan.filtered()) for (uint32_t i=0;i<state.input_interests.size();++i)
            if (state.plan.active_offset(state.input_interests[i].key)) state.active_inputs.push_back(i);
    }
}

// Retire cached individual semantic values so the first valid input republishes every domain.
void PeravizVisualRuntimeCore::reset_fixture_values(int32_t id) {
    transform_state_by_fixture_.erase(id);
    const auto owners=fixture_consumers_.find(id);
    if (owners==fixture_consumers_.end()) return;
    for (const auto &[state,index]:owners->second) {
        const auto &consumer=state->plan.consumer(index);
        switch (consumer.domain) {
            case EvaluationDomain::Property:
                property_state_by_property_.erase(state->properties[consumer.index].property.property_id);
                break;
            case EvaluationDomain::Color: {
                auto &color=state->color_targets[consumer.index];
                base_color_state_by_target_.erase(color.target.beam_render_target_id);
                color_state_by_target_.erase(color.target.beam_render_target_id);
                color.intensity_published=false;
                for (auto &input:color.inputs) {
                    input.initialized=false;
                    input.value=float(input.binding.default_value);
                }
                break;
            }
            case EvaluationDomain::Wheel: {
                const auto &wheel=state->wheel_bindings[consumer.index].binding;
                const auto key=wheel_physical_key(wheel.beam_render_target_id,wheel.wheel_renderer_id);
                const size_t before=state->moving_wheels.size();
                state->moving_wheels.erase(std::remove(state->moving_wheels.begin(),state->moving_wheels.end(),key),state->moving_wheels.end());
                moving_wheel_count_-=before-state->moving_wheels.size();
                if (auto found=wheel_state_by_physical_key_.find(key); found!=wheel_state_by_physical_key_.end()) {
                    const int32_t revision=found->second.revision;
                    found->second={};
                    found->second.revision=revision;
                    found->second.beam_target_id=wheel.beam_render_target_id;
                    found->second.wheel_renderer_id=wheel.wheel_renderer_id;
                }
                break;
            }
            case EvaluationDomain::GoboSelection: gobo_selection_state_by_layer_.erase(consumer.target); break;
            case EvaluationDomain::GoboMotion: {
                gobo_rotation_state_by_layer_.erase(consumer.target);
                auto &list=state->moving_gobos;
                size_t before=list.size();
                list.erase(std::remove(list.begin(),list.end(),consumer.target),list.end());
                moving_wheel_count_-=before-list.size();
                if (auto t=transports_.find(consumer.target);t!=transports_.end()) t->second.published=false;
                break;
            }
            case EvaluationDomain::Iris: {
                auto &list=state->moving_iris;
                const auto before=list.size();
                list.erase(std::remove(list.begin(),list.end(),consumer.target),list.end());
                moving_wheel_count_-=before-list.size();
                iris_states_.at(consumer.target)=IrisState{id,int32_t(consumer.target)};
                break;
            }
            case EvaluationDomain::Shutter: shutter_authorities_.at(int32_t(consumer.target)).parameters={}; break;
        }
    }
}

// Stage the fixture mask and monotonically ordered input boundary under exclusive ownership.
bool PeravizVisualRuntimeCore::set_fixture_activation(const std::vector<std::pair<int32_t,bool>> &changes,uint64_t boundary) {
    for (const auto &[id,enabled]:changes)
        if (id<=0 || !render_params_by_fixture_.count(id)) return false;
    for (const auto &[id,enabled]:changes) {
        for (const auto &[universe,length]:fixture_input_lengths_[id])
            if (auto found=awaiting_by_universe_.find(universe); found!=awaiting_by_universe_.end()) {
                found->second.erase(id);
                if (found->second.empty()) awaiting_by_universe_.erase(found);
            }
        fresh_fixtures_.erase(id);
        awaiting_fixtures_.erase(id);
        if (enabled) {
            disabled_fixtures_.erase(id);
            if (!fixture_input_lengths_[id].empty()) {
                awaiting_fixtures_.emplace(id,PendingActivation{boundary,{}});
                for (const auto &[universe,length]:fixture_input_lengths_[id]) awaiting_by_universe_[universe].insert(id);
            }
        } else disabled_fixtures_.insert(id);
        reset_fixture_values(id);
    }
    refresh_active_plans();
    return true;
}

// Admit only real post-boundary mailbox payloads with all required bytes present.
void PeravizVisualRuntimeCore::observe_fresh_input(int universe,int length,uint64_t order,uint64_t session) {
    if (session && input_session_!=session) {
        input_session_=session;
        for (auto &[id,pending]:awaiting_fixtures_) pending.fresh.clear();
        fresh_fixtures_.clear();
    }
    const auto owners=awaiting_by_universe_.find(universe);
    if (owners==awaiting_by_universe_.end()) return;
    for (int32_t id:owners->second) {
        auto &pending=awaiting_fixtures_.at(id);
        if (order<=pending.boundary) continue;
        const auto &required=fixture_input_lengths_.at(id);
        if (length>=required.at(universe)) pending.fresh.insert(universe);
        else pending.fresh.erase(universe);
        if (pending.fresh.size()==required.size()) fresh_fixtures_.insert(id);
        else fresh_fixtures_.erase(id);
    }
}

// Publish complete fixture admission once per input batch before parallel source nomination.
void PeravizVisualRuntimeCore::complete_fresh_activations() {
    if (fresh_fixtures_.empty()) return;
    for (int32_t id:fresh_fixtures_) {
        awaiting_fixtures_.erase(id);
        for (const auto &[universe,length]:fixture_input_lengths_.at(id)) {
            auto found=awaiting_by_universe_.find(universe);
            if (found==awaiting_by_universe_.end()) continue;
            found->second.erase(id);
            if (found->second.empty()) awaiting_by_universe_.erase(found);
        }
        for (auto *owner:fixture_plans_.at(id)) {
            owner->has_last_relevant_values=false;
            owner->has_pending_frame=true;
        }
    }
    fresh_fixtures_.clear();
    refresh_active_plans();
}

// Return the cold-boundary fixture overrides without borrowing presentation resources.
std::vector<std::pair<int32_t,bool>> PeravizVisualRuntimeCore::activation_overrides() const {
    std::vector<std::pair<int32_t,bool>> values;
    for (int32_t id:disabled_fixtures_) values.emplace_back(id,false);
    for (const auto &[id,pending]:awaiting_fixtures_) values.emplace_back(id,true);
    return values;
}

// Align newly pending fixtures with the same lock boundary that changes mailbox interests.
void PeravizVisualRuntimeCore::rebase_freshness(const std::vector<std::pair<int32_t,bool>> &changed,uint64_t boundary) {
    for (const auto &[id,enabled]:changed)
        if (auto found=awaiting_fixtures_.find(id); found!=awaiting_fixtures_.end()) {
            found->second.boundary=boundary;
            found->second.fresh.clear();
            fresh_fixtures_.erase(id);
        }
}

// Watch only affected universes for accepted unchanged-value packets.
std::vector<uint16_t> PeravizVisualRuntimeCore::awaiting_universes() const {
    std::vector<uint16_t> result;
    for (const auto &[id,fixtures]:awaiting_by_universe_) result.push_back(uint16_t(id));
    return result;
}

} // namespace peraviz::runtime
