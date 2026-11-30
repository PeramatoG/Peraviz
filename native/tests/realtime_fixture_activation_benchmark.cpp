#include "runtime/realtime_dmx_coordinator.h"
#include <array>
#include <chrono>
#include <iostream>

using namespace peraviz::runtime;
using namespace peraviz::dmx;
// Measures mailbox work and sectioned evaluation separately from graphics.
bool run_fixture_activation_benchmark() {
    using Clock=std::chrono::steady_clock;
    for (int count:{100,500,1000}) {
        CompiledRuntimeScene scene;
        for (int i=1;i<=count;++i) {
            const int universe=(i-1)/170, slot=((i-1)%170)*3;
            scene.fixtures.push_back({i,std::to_string(i),"bench","bench",universe,slot+1,10000,25,1,20});
            scene.source_programs.push_back({3*i,CompiledSemantic::Dimmer,{{universe,slot,0}},0,255,0,1,"Dimmer","Dimmer"});
            scene.source_programs.push_back({3*i+1,CompiledSemantic::Pan,{{universe,slot+1,0}},0,255,-270,270,"Pan","Pan"});
            scene.source_programs.push_back({3*i+2,CompiledSemantic::Tilt,{{universe,slot+2,0}},0,255,-135,135,"Tilt","Tilt"});
            scene.properties.push_back({3*i,i,3*i,3*i,CompiledSemantic::Dimmer,{{3*i,1}}});
            scene.properties.push_back({3*i+1,i,3*i+1,3*i,CompiledSemantic::Pan,{{3*i+1,1}}});
            scene.properties.push_back({3*i+2,i,3*i+2,3*i,CompiledSemantic::Tilt,{{3*i+2,1}}});
        }
        for (int percent:{100,75,50,10,0}) {
            PeravizVisualRuntimeCore runtime;
            runtime.install_compiled_scene(scene);
            runtime.set_performance_trace_enabled(true);
            RealtimeUniverseMailbox mailbox;
            RealtimeDmxCoordinator coordinator;
            std::vector<std::pair<int32_t,bool>> changes;
            for (int i=count*percent/100+1; i<=count; ++i) changes.push_back({i,false});
            const auto begin=Clock::now();
            if (!runtime.set_fixture_activation(changes,0)) return false;
            const auto interests=runtime.realtime_interest_offsets();
            coordinator.install_subscription(runtime,mailbox);
            const auto activation_us=std::chrono::duration_cast<std::chrono::microseconds>(Clock::now()-begin).count();
            size_t slots=0;
            for (const auto &[u,offsets]:interests) slots+=offsets.size();
            SectionedVisualFrame reused;
            std::array<uint8_t,512> data{};
            for (bool moving:{true,false}) {
                VisualFrameStats prior;
                uint64_t bytes=0, rx_updates=0;
                double rx_us=0, eval_us=0;
                for (int frame=-25;frame<240;++frame) {
                    if (frame==0) prior=runtime.stats();
                    data.fill(moving?uint8_t(frame*17):uint8_t(37));
                    const auto start=Clock::now();
                    for (int u=0;u<(count+169)/170;++u) mailbox.publish(uint16_t(u),data.data(),data.size(),0,uint64_t(frame+26));
                    const auto pumped=coordinator.pump(runtime,mailbox);
                    const auto middle=Clock::now();
                    runtime.consume_latest_visual_frame(reused);
                    const auto end=Clock::now();
                    if (frame<0) continue;
                    rx_updates+=pumped.states_submitted;
                    bytes+=4*(reused.descriptors.size()+reused.integers.size()+reused.floats.size());
                    rx_us+=std::chrono::duration<double,std::micro>(middle-start).count();
                    eval_us+=std::chrono::duration<double,std::micro>(end-middle).count();
                }
                const auto &stats=runtime.stats();
                const auto evaluated=stats.evaluation_consumers_scheduled-prior.evaluation_consumers_scheduled;
                const auto expected=moving?240*runtime.stats().active_consumers:0;
                if (evaluated!=expected || ((!moving || !percent) && (bytes || rx_updates))) return false;
                std::cout<<"ACTIVATION "<< count<<" "<<percent<<" "<<moving<<" "<<interests.size()<<" "<<slots<<" "
                    <<runtime.stats().active_consumers<<" "<<double(bytes)/240<<" "<<rx_us/240<<" "<<eval_us/240<<" "<<activation_us<<"\n";
            }
        }
    }
    return true;
}
