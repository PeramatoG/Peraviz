#include "runtime/peraviz_visual_runtime.h"

namespace peraviz::runtime {
using namespace gdtf_runtime;

// Sample a shared native command without re-resolving DMX on temporal-only ticks.
void PeravizVisualRuntimeCore::evaluate_iris(UniverseState &u) {
    const double now=runtime_now_seconds();
    auto &dirty=u.dirty_iris;
    for (int target:dirty) {
        auto &state=iris_states_.at(target);
        const CompiledIrisBinding *active=nullptr;
        uint32_t raw=0;
        for (int i:u.iris_layers.at(target)) {
            auto &ctx=u.irises[i];
            const auto &b=ctx.binding;
            const auto value=evaluate_cached_source(u,ctx.sources.front());
            if (!value.valid || value.raw_value<b.from || value.raw_value>b.to || !evaluate_cached_activation(u,ctx)) continue;
            if (active) {
                if (!state.diagnosed) diagnostics_.push_back({"PVZ-IRIS-OVERLAP","warning","Multiple iris functions active. Aperture stays open.",std::to_string(target)});
                state.diagnosed=true;
                active=nullptr;
                break;
            }
            active=&b; raw=value.raw_value;
        }
        ShutterParameters next;
        double goal=1,fade=0,accel=0,span=1;
        state.minimum=0;
        if (active && active->wave!=ShutterWave::Unsupported) {
            const auto &b=*active;
            const double x=b.to>b.from?double(raw-b.from)/(b.to-b.from):0;
            const double value=b.low+x*(b.high-b.low);
            next.function_id=b.source_program_id;
            next.wave=b.wave;
            if (shutter_periodic(b.wave)) {
                const double t=b.parent_to>b.parent_from?double(raw-b.parent_from)/(b.parent_to-b.parent_from):0;
                const auto sub=[&](int i){return b.start[i]+t*(b.end[i]-b.start[i]);};
                next.frequency=value;
                next.duration=sub(0); next.duty=sub(1); next.offset=sub(2);
                state.minimum=sub(3);
                next.seed=uint32_t(shutter_mix((uint64_t(state.fixture)<<32)|uint32_t(b.source_program_id)));
            } else {
                goal=value; fade=b.fade; accel=b.acceleration; span=b.span;
            }
        }
        auto &motor=state.motor;
        if (shutter_periodic(state.effect.wave) && !shutter_periodic(next.wave)) {
            motor.position=state.published>=0?state.published:1;
            motor.duration=0; motor.program=-1;
        }
        update_shutter(state.effect,next,now);
        if (!shutter_periodic(next.wave))
            motor.set(next.function_id?next.function_id:-2,2,WheelRuntimeMode::Select,goal,span,fade,accel,false,now,0);
    }
    auto &moving=u.moving_iris;
    moving_wheel_count_-=moving.size();
    if (!dirty.empty()) {
        dirty.insert(dirty.end(),moving.begin(),moving.end());
        std::sort(dirty.begin(),dirty.end());
        dirty.erase(std::unique(dirty.begin(),dirty.end()),dirty.end());
    } else dirty.swap(moving);
    moving.clear();
    for (int target:dirty) {
        auto &state=iris_states_.at(target);
        const auto &p=state.effect;
        double opening;
        bool tick;
        if (shutter_periodic(p.wave)) {
            opening=state.minimum+(1-state.minimum)*shutter_envelope(p,now);
            const bool square=shutter_shape(p.wave)==ShutterWave::Strobe;
            const double width=square?p.duration*p.frequency:p.duty;
            tick=state.minimum<1 && p.frequency>0 && width>0 && (!square || width<(shutter_random(p.wave)?1.75:1));
        } else {
            state.motor.sample(now);
            opening=state.motor.position;
            tick=state.motor.moving();
        }
        if (tick) moving.push_back(target);
        const float sample=float(std::clamp(opening,0.,1.));
        if (sample==state.published) continue;
        state.published=sample;
        iris_rows_.push_back(&state);
    }
    moving_wheel_count_+=moving.size();
}
}
