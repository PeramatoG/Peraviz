#pragma once
#include "runtime/wheel_runtime_core.h"
#include <algorithm>
#include <cmath>

namespace peraviz::runtime {
// One mechanical authority, measured in slot pitches and monotonic seconds.
struct WheelMotor {
    double position=0, origin=0, destination=0, start=0, duration=0, ramp=0;
    double spin_from=0, spin_ramp=0;
    double velocity=0, frequency=0, next_pick=0, fade=0, acceleration=0;
    double command=0;
    int program=0, count=0;
    bool shortcut=true;
    WheelMotionState random;

    // Wrap optical lookup without changing the commanded path.
    double wrapped() const {
        const double x=std::fmod(position,double(count));
        return x<0 ? x+count : x;
    }
    // A trapezoid covers the declared range in RealFade, shorter moves can be triangular.
    void move(double goal,double now,double span) {
        origin=position=wrapped();
        double distance=goal-origin;
        if (shortcut) distance=std::remainder(distance,double(count));
        destination=origin+distance;
        start=now;
        if (!(fade>0 && span>0 && std::abs(distance)>1e-10)) {
            position=destination; duration=0; return;
        }
        const double a=std::min(acceleration,fade*0.5);
        const double cruise=std::abs(distance)*(fade-a)/span;
        ramp=std::min(a,std::sqrt(a*cruise));
        duration=std::max(cruise,ramp)+ramp;
    }
    // Evaluate analytically at a timestamp, independent of render cadence.
    void sample(double now) {
        if (velocity!=0) {
            const double t=std::max(0.0,now-start);
            const double ramp_time=std::min(t,spin_ramp);
            const double progress=spin_ramp>0?ramp_time/spin_ramp:1;
            position=origin+velocity*t+(spin_from-velocity)*ramp_time*(1.0-0.5*progress);
            return;
        }
        if (!duration) return;
        const double t=std::max(0.0,now-start);
        if (t>=duration) { position=destination; duration=0; return; }
        double x=t-ramp*0.5;
        if (t<ramp) x=t*t/(2*ramp);
        else if (t>duration-ramp) x=duration-ramp-(duration-t)*(duration-t)/(2*ramp);
        position=origin+(destination-origin)*x/(duration-ramp);
    }
    // Bound catch-up after long pauses. Normal playback visits every scheduled pick.
    void advance(double now) {
        if (frequency>0) {
            if ((now-next_pick)*frequency>1024) next_pick=now;
            for (int i=0;i<1025 && next_pick<=now;++i) {
                sample(next_pick);
                move(advance_wheel_random_slot(random,count)-1,next_pick,count-1);
                next_pick+=1/frequency;
            }
        }
        sample(now);
    }
    // Resample before retargeting. Snap affects the command, never the mechanical clock.
    void set(int id,int size,WheelRuntimeMode mode,double value,double span,double seconds,double accel,
             bool shortest,double now,uint32_t seed) {
        if (program==id && command==value && shortcut==shortest) return;
        const bool first=!program;
        if (!first) advance(now);
        const double progress=spin_ramp>0?std::clamp((now-start)/spin_ramp,0.0,1.0):1;
        spin_from=velocity!=0?spin_from+(velocity-spin_from)*progress:0;
        spin_ramp=0;
        program=id; count=size; command=value; shortcut=shortest;
        origin=position=wrapped(); velocity=frequency=duration=0; start=now;
        fade=seconds; acceleration=accel;
        if (mode==WheelRuntimeMode::Spin) {
            velocity=value*size/360.0;
            if (velocity!=0) spin_ramp=accel;
        }
        else if (mode==WheelRuntimeMode::Random) {
            frequency=std::clamp(value,0.0,1000.0);
            next_pick=now;
            if (!random.random_state) random.random_state=seed;
        } else if (first) position=value;
        else move(value,now,span);
    }
    // Stationary wheels do not request presentation ticks.
    bool moving() const { return velocity!=0 || duration>0 || frequency>0; }
};
}
