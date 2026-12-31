#pragma once

// Drive the production sectioned runtime with a ModeMaster on a second universe.
// Both functions use the same two bytes and overlap completely in the low range.
bool test_physical_wheel_playback() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1,"wheel","test","mode",10,1});
    scene.source_programs.push_back({1,CompiledSemantic::Unknown,{{11,0,0}},0,255,0,1,"Color1Mode"});
    for (int id=2;id<=5;++id) {
        CompiledDmxSourceProgram p;
        p.program_id=id;
        p.sources={{10,0,0},{10,1,1}};
        p.dmx_from=id==4?32768:id==5?49152:0;
        p.dmx_to=id==4?49151:id==5?65535:32767;
        p.physical_from=p.physical_to=id==3?60:id==5?2:0;
        if (id<=3) {
            p.activation.target_kind=peraviz::gdtf_runtime::ModeMasterTargetKind::DmxChannel;
            p.activation.master_program_id=1;
            p.activation.from=id==2?0:128;
            p.activation.to=id==2?127:255;
        }
        scene.source_programs.push_back(p);
    }
    CompiledWheelPalette wheel;
    wheel.fixture_id=1;
    wheel.wheel_renderer_id=101;
    for (int i=1;i<=6;++i) {
        CompiledWheelPaletteSlot slot;
        slot.slot_index=i;
        slot.linear_red=i!=3 && i!=4;
        slot.linear_green=i==1 || i==3 || i==5;
        slot.linear_blue=i==1 || i==4 || i==6;
        slot.identity=i==1;
        wheel.slots.push_back(slot);
    }
    scene.wheel_palettes.push_back(wheel);
    for (int target:{77,78}) {
        scene.wheel_bindings.push_back({target*10+2,1,target,101,2,CompiledWheelMode::Select,true,90,
            {{0,255,2,"Red",0,0},{256,511,4,"Blue",0,0},{512,767,4,"Half",-0.5,-0.5},
             {768,32767,1,"Reverse",0.5,-0.5}},5,0});
        for (int id=3;id<=5;++id)
            scene.wheel_bindings.push_back({target*10+id,1,target,101,id,id==5?CompiledWheelMode::Random:CompiledWheelMode::Spin,false,90});
    }
    auto wire=encode_compiled_runtime_scene(scene);
    auto decoded=decode_compiled_runtime_scene(wire.integers,wire.floats);
    if (decoded.scene.wheel_bindings.empty() || decoded.scene.wheel_bindings[0].fade!=5 ||
        decoded.scene.wheel_bindings[0].channel_sets.back().physical_to!=-0.5) return fail("Wheel codec lost timing or descending endpoints")==0;
    PeravizVisualRuntimeCore core;
    core.install_compiled_scene(scene);
    core.set_performance_trace_enabled(true);
    // Negative arguments hold the previously observed physical input.
    auto sample=[&](double now,int value,int master,int slot,float fraction) {
        core.set_runtime_now_seconds_for_testing(now);
        uint8_t bytes[]={uint8_t(value>>8),uint8_t(value)}, mode=uint8_t(master);
        if (value>=0) core.submit_universe_frame(10,bytes,2);
        if (master>=0) core.submit_universe_frame(11,&mode,1);
        auto frame=core.consume_latest_visual_frame();
        if (!validate_sectioned_visual_frame(core.schema(),frame).valid) return false;
        int i=0,f=0;
        if (!slot) return frame.descriptors.empty();
        if (!first_wheel_selection_row(frame,i,f)) return false;
        return frame.integers[i+4]==slot && frame.integers[i+12]==slot &&
            std::abs(frame.floats[f+1]-fraction)<1e-4 && frame.floats[f+2]==90 &&
            frame.floats[f+1]==frame.floats[f+16];
    };
    if (!sample(0,0,0,2,0) || !sample(1,256,-1,0,0) || !sample(2,-1,-1,3,0) ||
        !sample(3,256,-1,4,0) || !sample(4,512,-1,0,0) || !sample(4.5,-1,-1,3,.5))
        return fail("Expected Red through Green to Blue and fixed negative half slot")==0;
    if (!sample(5,-1,128,3,.5)) return fail("Master-only edge must select Spin")==0;
    const auto reads=core.stats().source_programs_evaluated;
    if (!sample(6,-1,-1,4,.5) || core.stats().source_programs_evaluated!=reads ||
        !sample(6,32768,-1,4,.5) || !sample(8,-1,-1,0,0) || core.wheels_moving())
        return fail("Held spin, shared clock or zero-speed stop failed")==0;
    sample(9,49152,-1,1,0);
    if (!core.wheels_moving()) return fail("Random selection not active")==0;
    WheelMotor slow,fast;
    for (auto *m:{&slow,&fast}) {
        m->set(3,6,WheelRuntimeMode::Random,4,5,m==&slow?3:0,0,true,0,42);
        m->advance(0);
        m->advance(.25);
        m->advance(.5);
    }
    if (slow.random.random_state!=fast.random.random_state || !slow.duration || fast.duration)
        return fail("Random pick clock must be independent of motor speed")==0;
    WheelMotor motor;
    motor.set(1,6,WheelRuntimeMode::Select,5,5,5,1,false,0,1);
    motor.set(1,6,WheelRuntimeMode::Select,0,5,5,1,false,0,1);
    motor.advance(2.5);
    if (std::abs(motor.position-2.5)>1e-6) return fail("Non-shortcut acceleration midpoint")==0;
    motor.set(1,6,WheelRuntimeMode::Select,5,5,5,1,false,2.5,1);
    motor.advance(3);
    if (motor.position<=2.5 || motor.position>=3) return fail("Retarget must accelerate from actual position")==0;
    motor.advance(10);
    motor.set(1,6,WheelRuntimeMode::Select,0,5,5,0,true,10,1);
    motor.advance(10.5);
    if (std::abs(motor.wrapped()-5.5)>1e-6) return fail("Shortest wrap")==0;
    motor.set(2,6,WheelRuntimeMode::Spin,-60,0,0,0,true,10.5,1);
    motor.advance(11);
    if (std::abs(motor.wrapped()-5)>1e-6) return fail("Reverse spin")==0;
    return true;
}
