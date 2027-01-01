#include "runtime/peraviz_visual_runtime.h"
#include "runtime/compiled_runtime_scene_codec.h"
#include "gdtf_runtime/iris_compilation.h"
#include <iostream>

namespace {
using namespace peraviz::runtime;
using namespace peraviz::gdtf_runtime;
// Report the first failing assertion while retaining the actual value.
bool expect(double actual,double value,const char *label) {
    if (std::abs(actual-value)<.00001) return true;
    std::cerr<<"Iris "<<label<<" got "<<actual<<" expected "<<value<<'\n';
    return false;
}
// Read a native held or live sample, using -1 to distinguish clean frames from blackout.
double opening(const SectionedVisualFrame &f,int target=42) {
    for (size_t i=0;i<f.descriptors.size();i+=5) if (f.descriptors[i]==int(VisualSectionType::Iris))
        for (int j=0;j<f.descriptors[i+1];++j)
            if (f.integers[f.descriptors[i+2]+2*j+1]==target) return f.floats[f.descriptors[i+3]+j];
    return -1;
}
// Build two independent Iris authorities with a nested cross-universe master.
CompiledRuntimeScene build(ShutterWave wave,double low,double high,double fade=0) {
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1,"iris","lab","Test",0,1});
    for (int id=1;id<=4;++id) {
        CompiledDmxSourceProgram p;
        p.program_id=id; p.sources={{id<=2?0:id-2,0,0}};
        if (id!=4) {
            p.activation.target_kind=ModeMasterTargetKind::ChannelFunction;
            p.activation.master_program_id=id==3?4:3;
            p.activation.from=0; p.activation.to=127;
        }
        scene.source_programs.push_back(p);
        if (id>2) continue;
        CompiledIrisBinding b{1,41+id,id,wave};
        b.low=low; b.high=high; b.fade=fade; b.acceleration=.2;
        b.start=b.end={{.125,.5,.75,.25}};
        scene.iris_bindings.push_back(b);
    }
    return scene;
}
}
// Check setup guards, graph invalidation, transition clocks, saturation and typed playback.
bool test_iris_runtime() {
    using W=ShutterWave;
    auto scene=build(W::Open,1,0,1);
    auto packed=encode_compiled_runtime_scene(scene);
    auto decoded=decode_compiled_runtime_scene(packed.integers,packed.floats);
    if (!decoded.valid || decoded.scene.iris_bindings.size()!=2) return false;
    packed.integers.back()=-1;
    if (decode_compiled_runtime_scene(packed.integers,packed.floats).valid) return false;
    packed.integers.pop_back();
    if (decode_compiled_runtime_scene(packed.integers,packed.floats).valid) return false;
    CompiledRuntimeScene old; old.contract_version=15;
    auto legacy=encode_compiled_runtime_scene(old);
    if (!decode_compiled_runtime_scene(legacy.integers,legacy.floats).valid) return false;
    PeravizVisualRuntimeCore core;
    SectionedVisualFrame frame;
    auto tick=[&](double now,int value=-1,int universe=0) {
        core.set_runtime_now_seconds_for_testing(now);
        std::array<uint8_t,512> data{};
        if (value>=0) {
            data[0]=uint8_t(value);
            core.submit_universe_frame(universe,data.data(),512);
        }
        core.consume_latest_visual_frame(frame);
        return opening(core.held_domain_replay());
    };
    core.install_compiled_scene(decoded.scene);
    tick(0,0,2); tick(0,0,1);
    if (!expect(tick(0,0),1,"initial") || !expect(tick(1,255),1,"command") ||
        !expect(tick(1.5),.5,"fade") || !expect(tick(1.5,0),.5,"retarget") ||
        !expect(tick(3),1,"settled") || core.wheels_moving()) return false;
    core.install_compiled_scene(build(W::Open,.25,.25));
    tick(0,0,1); tick(0,0,2);
    if (!expect(tick(0,50),.25,"fixed") || !expect(tick(1,255,2),1,"master only") ||
        !expect(tick(2,0,2),.25,"nested master") || !expect(tick(3,255,1),1,"direct master")) return false;
    for (auto wave:{W::PulseOpen,W::PulseClose,W::Strobe}) {
        core.install_compiled_scene(build(wave,2,2));
        tick(0,0,1); tick(0,0,2);
        if (!expect(tick(0,1),.25,"floor") || !expect(tick(.1875,1),wave==W::PulseOpen?.4375:wave==W::PulseClose?.8125:.25,"ramp") ||
            !expect(tick(.3125),wave==W::PulseOpen?.8125:wave==W::PulseClose?.4375:1,"offset") ||
            !expect(tick(.375),.25,"end")) return false;
        if (!validate_sectioned_visual_frame(core.schema(),frame).valid || frame.floats.empty()) return false;
        frame.floats.back()=1.1;
        if (validate_sectioned_visual_frame(core.schema(),frame).valid) return false;
    }
    for (auto wave:{W::RandomOpen,W::RandomClose,W::RandomStrobe}) {
        std::array<double,64> samples{};
        bool independent=false;
        for (int run=0;run<2;++run) {
            core.install_compiled_scene(build(wave,2,2));
            tick(0,0,1); tick(0,0,2); tick(0,1);
            for (int i=0;i<64;++i) {
                double x=tick(1e8+i*.033);
                if (x<.25 || x>1 || (run && samples[i]!=x)) return false;
                samples[i]=x;
                independent|=x!=opening(core.held_domain_replay(),43);
            }
        }
        if (!independent) return false;
    }
    core.install_compiled_scene(build(W::PulseOpen,0,0));
    tick(0,0,1); tick(0,0,2);
    if (!expect(tick(0,0),1,"zero frequency") || core.wheels_moving()) return false;
    auto routed=build(W::PulseOpen,2,2);
    core.install_compiled_scene(routed);
    tick(0,0,1); tick(0,0,2); tick(0,0);
    if (!expect(tick(.25),.625,"pre-repatch")) return false;
    for (auto &p:routed.source_programs) if (p.program_id<=2) p.sources.front().address=1;
    if (!core.replace_routes(routed) || !expect(tick(.3125),.8125,"repatch phase")) return false;
    if (!core.set_fixture_activation({{1,false}},10) || core.wheels_moving() || opening(core.held_domain_replay())!=-1) return false;
    if (!core.set_fixture_activation({{1,true}},10)) return false;
    std::array<uint8_t,512> fresh{};
    for (int u=0;u<3;++u) {
        core.submit_universe_frame(u,fresh.data(),512,11+u);
        if (!expect(tick(1),u==2?.25:-1,"fresh admission")) return false;
    }
    for (auto params:{std::array<double,4>{.3,0,0,.25},std::array<double,4>{.3,1,1,1}}) {
        auto stopped=build(W::PulseClose,2,2);
        for (auto &b:stopped.iris_bindings) b.start=b.end=params;
        core.install_compiled_scene(stopped);
        tick(0,0,1); tick(0,0,2);
        if (!expect(tick(0,0),params[3],"zero duty / full minimum") || core.wheels_moving()) return false;
    }
    auto wide=build(W::Strobe,10,10);
    core.install_compiled_scene(wide);
    tick(0,0,1); tick(0,0,2);
    if (!expect(tick(0,0),1,"long duration") || core.wheels_moving()) return false;
    auto precise=build(W::Open,0,1);
    for (auto &p:precise.source_programs) if (p.program_id<=2)
        p.sources={{0,0,0},{0,1,1},{0,2,2},{0,3,3}};
    for (auto &b:precise.iris_bindings) {
        b.from=b.parent_from=0xfffffffdU; b.to=b.parent_to=UINT32_MAX;
    }
    for (auto &p:precise.source_programs) if (p.program_id<=2) p.dmx_to=UINT32_MAX;
    core.install_compiled_scene(precise);
    tick(0,0,1); tick(0,0,2);
    fresh.fill(255); fresh[3]=254;
    core.submit_universe_frame(0,fresh.data(),512);
    if (!expect(tick(0),.5,"32-bit fine byte")) return false;
    AttributeIdentity attr;
    SubPhysicalUnitRecord sub; sub.type="MinimumOpening"; sub.physical_unit="Percent"; sub.physical_from=1; sub.physical_to=100;
    attr.subphysical_units.push_back(sub);
    ChannelProgram p;
    CompiledIrisBinding b; b.wave=W::RandomClose;
    if (!iris_timing(b,p,&attr) || b.start[3]!=.01 || b.end[3]!=1) return false;
    p.shutter_subsets={sub,sub};
    if (iris_timing(b,p,&attr)) return false;
    p.shutter_subsets.clear(); attr.subphysical_units.front().type="TimeOffset";
    return !iris_timing(b,p,&attr);
}
