#pragma once
#include "runtime/wheel_motor.h"
#include "runtime/visual_frame_schema.h"
#include "runtime/gobo_motion_evaluator.h"
#include <array>
#include <unordered_map>

namespace peraviz::runtime {
// Oscillation retains phase through changes of speed and amplitude.
struct GoboOscillator {
    double phase=0, time=0, hz=0, amplitude=0;
    // Advance against monotonic time only when retargeted.
    void set(double now,double rate,double percent) {
        phase=std::remainder(phase+hz*std::max(0.,now-time),1.);
        time=now;
        hz=std::clamp(rate,0.,1000.);
        amplitude=std::clamp(percent,0.,100.)*.01;
    }
    // Return signed peak excursion in image diameters.
    double displacement(double now) const {
        return moving()?amplitude*std::sin(6.283185307179586*(phase+hz*std::max(0.,now-time))):0.;
    }
    // Zero frequency or amplitude returns to the centre.
    bool moving() const { return hz>0 && amplitude>0; }
};

struct GoboTransport {
    using Kind=gdtf_runtime::GoboSemanticKind;
    WheelMotor motor;
    GoboOscillator wheel, local;
    int fixture=0, beam=0, id=0, instance=0;
    double placement=270;
    bool published=false;
    std::array<int32_t,9> row{};
    std::array<float,3> pose{};

    // Interpolate subunits over the function, independently of slot-local rates.
    static double sub(const CompiledSubPhysicalUnit &unit,double u,double fallback) {
        return unit.present?unit.physical_from+(unit.physical_to-unit.physical_from)*u:fallback;
    }
    // A selector chooses a seat. Its combined rate never drives the wheel motor.
    void command(const CompiledGoboMotionBinding &b,const EvaluatedGoboScalar &v,int count,double now,double u) {
        if (count<=0) return;
        if (id!=b.wheel_id) { motor={}; id=b.wheel_id; }
        fixture=b.fixture_id; beam=b.beam_render_target_id; instance=b.wheel_instance_index;
        placement=sub(b.placement_offset,u,270);
        auto mode=WheelRuntimeMode::Select;
        double value=v.wheel_slot_index-1;
        double span=std::max(1,count-1);
        switch (b.semantic_kind) {
            case Kind::Selection:
                if (std::abs(v.physical_value)<=.5) value+=v.physical_value;
                break;
            case Kind::WheelIndex:
                mode=WheelRuntimeMode::Index;
                value=v.physical_value*count/360.;
                span=std::abs(b.physical_to-b.physical_from)*count/360.;
                break;
            case Kind::WheelSpin: mode=WheelRuntimeMode::Spin; value=v.physical_value; break;
            case Kind::WheelRandom: mode=WheelRuntimeMode::Random; value=v.physical_value; break;
            case Kind::WheelShake: mode=WheelRuntimeMode::Spin; value=0; break;
            default: break;
        }
        motor.set(b.binding_id,count,mode,value,span,b.fade,b.acceleration,true,now,
                  seed_wheel_random(fixture,id,beam));
    }
    // Only active motors and oscillators require temporal polling.
    bool moving() const { return motor.moving() || wheel.moving() || local.moving(); }
    // Resolve the cyclic adjacent apertures. Zero is open and negative means missing.
    bool sample(double now,const std::unordered_map<int64_t,int32_t> &assets) {
        if (!motor.count) return false;
        motor.advance(now);
        const int n=motor.count;
        // Invert the carrier chord so peak travel equals the requested
        // fraction of an image diameter even on a three-slot wheel.
        double shift=0;
        if (wheel.moving()) {
            const double half_pitch=3.141592653589793/std::max(n,2);
            shift=std::asin(wheel.displacement(now)*std::sin(half_pitch)/1.08)/half_pitch;
        }
        double x=std::fmod(motor.wrapped()+shift+n,n);
        if (std::abs(x-std::round(x))<1e-7) x=std::fmod(std::round(x),n);
        const int index=int(x);
        const auto asset=[&](int slot) {
            auto found=assets.find((int64_t(id)<<32)|uint32_t(slot));
            return found==assets.end()?-1:found->second;
        };
        // A rim arc of one image diameter spans two radians.
        const bool dynamic=moving() || x!=index;
        std::array<int32_t,9> next{fixture,beam,id,instance,index+1,asset(index+1),asset((index+1)%n+1),int(dynamic),n};
        std::array<float,3> angles{float(x-index),float(placement),float(2*local.displacement(now))};
        if (published && row==next && angles==pose) return false;
        published=true; row=next; pose=angles;
        return true;
    }
    // Copy an immutable sampled pose to the shared visual bank.
    void append(SectionedVisualFrame &frame) const {
        frame.integers.insert(frame.integers.end(),row.begin(),row.end());
        frame.floats.insert(frame.floats.end(),pose.begin(),pose.end());
    }
};
}
