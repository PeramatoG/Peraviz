// Standalone comparison harness. Link against the same runtime objects on each branch.
#include "runtime/peraviz_visual_runtime.h"
#include <chrono>
#include <iostream>

using namespace peraviz::runtime;

// Time held presentation ticks separately from initial publication and resource setup.
int main() {
    for (int scenario=0;scenario<6;++scenario) {
        CompiledRuntimeScene scene;
        for (int i=0;i<1000;++i) {
            const int id=i+1;
            const int owner=scenario==3?i/50+1:id;
            if (scenario!=3 || i%50==0) {
                scene.fixtures.push_back({owner,"bench","type","mode",1,1});
                scene.source_programs.push_back({owner,CompiledSemantic::Unknown,{{1,(owner-1)%512,0}},0,255,90,90});
                CompiledWheelPalette palette;
                palette.fixture_id=owner; palette.wheel_renderer_id=owner;
                palette.slots={{1,1,0,0,1,0,0},{2,0,0,1,0,0,1}};
                if (scenario!=5) scene.wheel_palettes.push_back(palette);
            }
            if (scenario==5) {
                CompiledColorTargetProgram t;
                t.fixture_id=id; t.beam_render_target_id=id; t.color_target_id=id;
                for (int n=0;n<3;++n) {
                    const int source=id+1000*(n+1);
                    scene.source_programs.push_back({source,CompiledSemantic::Unknown,{{1,(i+n)%512,0}},0,255,0,1});
                    t.inputs.push_back({source,n==0?CompiledSemantic::ColorAddRed:n==1?CompiledSemantic::ColorAddGreen:CompiledSemantic::ColorAddBlue});
                }
                scene.color_targets.push_back(t);
                continue;
            }
            const bool spin=(scenario==1 && i<100) || scenario==2 || scenario==3;
            const double half=scenario==4?0.5:0.0;
            scene.wheel_bindings.push_back({id,owner,id,owner,owner,spin?CompiledWheelMode::Spin:CompiledWheelMode::Select,false,0,{{0,255,1,"",half,half}}});
            if (spin) scene.wheel_bindings.back().channel_sets.clear();
        }
        PeravizVisualRuntimeCore core;
        core.install_compiled_scene(scene);
        core.set_performance_trace_enabled(true);
        uint8_t bytes[512]={};
        core.set_runtime_now_seconds_for_testing(0);
        core.submit_universe_frame(1,bytes,512);
        auto frame=core.consume_latest_visual_frame();
        const auto initial=core.stats();
        auto start=std::chrono::steady_clock::now();
        for (int i=1;i<=120;++i) {
            core.set_runtime_now_seconds_for_testing(i/60.0);
            core.consume_latest_visual_frame(frame);
        }
        const auto elapsed=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-start).count();
        std::cout<<scenario<<" us/tick="<<elapsed/120<<" reads="<<core.stats().source_programs_evaluated-initial.source_programs_evaluated
                 <<" wheel rows="<<core.stats().wheel_selection_rows-initial.wheel_selection_rows<<" initial="<<initial.wheel_selection_rows<<" color="<<initial.color_rows<<"\n";
    }
}
