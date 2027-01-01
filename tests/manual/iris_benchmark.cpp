// Standalone native microbenchmark. Use the same source with both runtime revisions.
#include "runtime/peraviz_visual_runtime.h"
#include <chrono>
#include <iostream>

using namespace peraviz::runtime;

// Measure changed-input-free playback after scene installation and initial DMX.
int main() {
    for (int scenario=0;scenario<5;++scenario) {
        const int outputs=scenario==0?1000:(scenario<4?100:50);
        CompiledRuntimeScene scene;
        for (int i=1;i<=outputs;++i) {
            scene.fixtures.push_back({i,"lab","lab","mode",0,1});
            scene.source_programs.push_back({i,CompiledSemantic::Dimmer,{{0,i%500,0}}});
            scene.properties.push_back({i,i,i,i,CompiledSemantic::Dimmer,{{i,1.0}}});
            if (!scenario) continue;
#if __has_include("gdtf_runtime/iris_compilation.h")
            scene.source_programs.push_back({5000+i,CompiledSemantic::Unknown,{{0,400+i,0}}});
            CompiledIrisBinding iris;
            iris.fixture_id=iris.beam_target_id=i;
            iris.source_program_id=5000+i;
            iris.low=iris.high=scenario==1?1:.5;
            if (scenario>=3) {
                iris.wave=peraviz::gdtf_runtime::ShutterWave::PulseOpen;
                iris.low=iris.high=2;
            }
            scene.iris_bindings.push_back(iris);
#endif
            if (scenario!=4) continue;
            for (int layer=1;layer<=2;++layer) {
                int id=2000+i*2+layer;
                scene.source_programs.push_back({id,CompiledSemantic::Unknown,{{0,id%500,0}}});
                for (int slot=1;slot<=5;++slot) scene.gobo_assets.push_back({id+slot,id,slot,"a","a","",64,64,false,true});
                using Kind=peraviz::gdtf_runtime::GoboSemanticKind;
                CompiledGoboMotionBinding m;
                m.fixture_id=m.beam_render_target_id=i;
                m.source_program_id=m.binding_id=m.wheel_id=id;
                m.wheel_instance_index=layer;
                m.semantic_kind=Kind::WheelSpin;
                m.physical_from=m.physical_to=layer==1?90:-60;
                m.scalar_evaluable=true;
                scene.gobo_motion_bindings.push_back(m);
                m.semantic_kind=Kind::PosShake;
                m.physical_from=m.physical_to=2;
                scene.gobo_motion_bindings.push_back(m);
            }
        }
        PeravizVisualRuntimeCore runtime;
        runtime.install_compiled_scene(scene);
        std::array<uint8_t,512> data{};
        runtime.set_runtime_now_seconds_for_testing(0);
        runtime.submit_universe_frame(0,data.data(),512);
        SectionedVisualFrame frame;
        runtime.consume_latest_visual_frame(frame);
        size_t rows=0;
        const auto start=std::chrono::steady_clock::now();
        for (int tick=1;tick<=2400;++tick) {
            runtime.set_runtime_now_seconds_for_testing(tick/60.);
            runtime.consume_latest_visual_frame(frame);
            for (size_t j=0;j<frame.descriptors.size();j+=5) rows+=frame.descriptors[j+1];
        }
        const auto dt=std::chrono::duration<double,std::micro>(std::chrono::steady_clock::now()-start);
        std::cout << scenario << " us/tick " << dt.count()/2400 << " rows " << rows << '\n';
    }
}
