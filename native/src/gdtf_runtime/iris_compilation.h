#pragma once
#include "gdtf_runtime/compiled_gdtf_fixture.h"
#include "runtime/visual_runtime_types.h"
#include <unordered_set>

namespace peraviz::gdtf_runtime {
// Only exact Annex A names can introduce an aperture or a metadata control.
inline ShutterAttribute iris_attribute(const std::string &name) {
    using W=ShutterWave;
    if (name=="Iris") return {W::Open,1,true};
    if (name=="IrisStrobe") return {W::Strobe,1,true};
    if (name=="IrisStrobeRandom") return {W::RandomStrobe,1,true};
    if (name=="IrisPulseOpen") return {W::PulseOpen,1,true};
    if (name=="IrisPulseClose") return {W::PulseClose,1,true};
    if (name=="IrisRandomPulseOpen") return {W::RandomOpen,1,true};
    if (name=="IrisRandomPulseClose") return {W::RandomClose,1,true};
    if (name=="IrisMode" || name=="IrisReset" || name=="IrisMSpeed") return {W::Mode,1,true};
    return {};
}
// Bind local SubChannelSets against the effect attribute and normalize XML percentages exactly once.
inline bool iris_timing(runtime::CompiledIrisBinding &b,const ChannelProgram &p,const AttributeIdentity *attr) {
    if (p.shutter_subsets_invalid) return false;
    const bool random=shutter_random(b.wave);
    const bool square=shutter_shape(b.wave)==ShutterWave::Strobe;
    std::unordered_set<std::string> seen;
    size_t resolved=0;
    if (attr) for (auto sub:attr->subphysical_units) {
        const auto &type=sub.type;
        const int index=type=="MinimumOpening"?3:type=="Duration" && square?0:
            type=="TimeOffset" && !random?2:type=="DutyCycle" && !random && !square?1:-1;
        if (!shutter_periodic(b.wave) || index<0 || !seen.insert(type).second ||
            !std::isfinite(sub.physical_from) || !std::isfinite(sub.physical_to) ||
            (!sub.physical_unit.empty() && sub.physical_unit!="None" && sub.physical_unit!=(index?"Percent":"Time"))) return false;
        bool overridden=false;
        for (const auto &local:p.shutter_subsets) if (local.type==type || local.type==attr->name+"."+type) {
            if (overridden) return false;
            overridden=true; ++resolved;
            sub.physical_from=local.physical_from; sub.physical_to=local.physical_to;
        }
        const double scale=index?.01:1;
        b.start[index]=scale*sub.physical_from; b.end[index]=scale*sub.physical_to;
        for (double value:{b.start[index],b.end[index]})
            if (!std::isfinite(float(value)) || value<0 || (index && value>1)) return false;
    }
    return resolved==p.shutter_subsets.size();
}
// Preserve set-local interpolation and parent timing domains independently.
inline void append_iris(runtime::CompiledRuntimeScene &scene,const ChannelProgram &p,const AttributeIdentity *attr,
        const std::string &path,int fixture,int source,ShutterWave wave) {
    runtime::CompiledIrisBinding base;
    base.fixture_id=fixture; base.source_program_id=source; base.wave=wave;
    base.parent_from=p.dmx_from; base.parent_to=p.dmx_to;
    const bool effect=shutter_periodic(wave);
    const std::string unit=attr?attr->physical_unit:"";
    const double scale=!effect && unit=="Percent"?.01:1;
    const bool valid=p.shutter_sets_valid && p.shutter_physical_valid && p.shutter_mapping_supported &&
        (unit.empty() || unit=="None" || unit==(effect?"Frequency":"Percent")) &&
        (!attr || attr->main_attribute.empty() || attr->main_attribute=="Iris") && iris_timing(base,p,attr);
    base.span=std::min(1.,std::abs(p.physical_to-p.physical_from)*scale);
    base.fade=p.wheel_fade; base.acceleration=p.wheel_acceleration;
    auto sets=p.shutter_channel_sets;
    if (sets.empty()) {
        ParsedWheelChannelSet s;
        s.declared_dmx_from=p.dmx_from; s.effective_dmx_to=p.dmx_to;
        s.physical_from=p.physical_from; s.physical_to=p.physical_to;
        sets.push_back(s);
    }
    bool reported=false;
    for (const auto &s:sets) {
        auto b=base;
        b.from=s.declared_dmx_from; b.to=s.effective_dmx_to;
        b.low=scale*s.physical_from; b.high=scale*s.physical_to;
        const double limit=effect?1000:1;
        if (!valid || !(b.low>=0 && b.low<=limit && b.high>=0 && b.high<=limit) ||
            !std::isfinite(float(b.fade)) || !std::isfinite(float(b.acceleration))) {
            if (!reported) scene.diagnostics.push_back({"PVZ-IRIS-UNSUPPORTED","warning",
                "Invalid iris units, mapping, timing, diameter or frequency outside 0..1000 Hz. Range stays open.",p.attribute_name+" "+p.function_name});
            reported=true;
            b.wave=ShutterWave::Unsupported; b.low=b.high=b.fade=b.acceleration=0;
            b.start=b.end={{.3,1,1,0}};
        }
        for (const auto &beam:scene.beam_profiles) if (beam.fixture_id==fixture &&
            (beam.geometry_path==path || beam.geometry_path.rfind(path+"/",0)==0)) {
            b.beam_target_id=beam.render_target_id;
            scene.iris_bindings.push_back(b);
        }
    }
}
}
