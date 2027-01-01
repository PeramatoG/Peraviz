#include "archive/zip_archive.h"
#include "mvr_scene_loader.h"
#include <fstream>
#include "gdtf_runtime/runtime_scene_compiler.h"
#include "runtime/peraviz_visual_runtime.h"
#include "runtime/compiled_runtime_scene_codec.h"
#include "presentation/shutter_playback.h"
#include "gdtf_runtime/shutter_sampling.h"
#include <array>
#include <chrono>
#include <filesystem>
#include <iostream>
#include <tinyxml2.h>
#include <cstring>
#include "artnet_dmx_parser.h"
#include "artnet_sequence_tracker.h"
#include "runtime/realtime_dmx_coordinator.h"

namespace {
using namespace peraviz;
using namespace gdtf_runtime;
using namespace runtime;
// Reports numerical/parser regressions with their causal assertion.
bool verify(bool value,const char *message) { if (!value) std::cerr<<"Shutter fidelity: "<<message<<'\n'; return value; }
// Keeps numerical assertions independent of CPU/GPU speed.
bool near(double a,double b) { return std::abs(a-b)<0.00001; }
// Drives the production archive compiler and real ordered-byte graph, rather than synthesizing semantic rows.
struct Probe {
    std::filesystem::path root=std::filesystem::temp_directory_path()/("public-shutter-fidelity-"+std::to_string(std::chrono::steady_clock::now().time_since_epoch().count()));
    CompiledRuntimeScene scene;
    PeravizVisualRuntimeCore core;
    int serial=0,bytes=1;
    // Retires all public synthetic archives even after a failed assertion.
    ~Probe() { std::filesystem::remove_all(root); }
    // Creates a fresh resource identity per fixture so production immutable template caching remains valid.
    void compile(const std::string &functions,int resolution=1,const std::string &additional_logical="",const std::string &attribute="Shutter1",const std::string &metadata="",const std::string &extra_channels="",const std::string &relations="") {
        bytes=resolution; std::filesystem::create_directories(root);
        const auto path=root/("source-"+std::to_string(++serial)+".gdtf");
        std::string offsets="1"; for (int b=2;b<=bytes;++b) offsets+=","+std::to_string(b);
        const std::string attributes=metadata.empty()?"<Attribute Name=\"Shutter1Strobe\" PhysicalUnit=\"Frequency\"/><Attribute Name=\"Shutter1StrobePulse\" PhysicalUnit=\"Frequency\"/>":metadata;
        const std::string xml="<GDTF DataVersion=\"1.2\"><FixtureType Name=\"Public\"><AttributeDefinitions><Attributes>"
            +attributes+"</Attributes></AttributeDefinitions><Geometries><Geometry Name=\"Root\"><Beam Name=\"Beam\" BeamType=\"Wash\" BeamAngle=\"25\" LuminousFlux=\"1000\"/></Geometry></Geometries>"
            "<DMXModes><DMXMode Name=\"Mode\" Geometry=\"Root\"><DMXChannels><DMXChannel Offset=\"512\" Geometry=\"Root\"><LogicalChannel Attribute=\"Dimmer\"><ChannelFunction Attribute=\"Dimmer\" PhysicalFrom=\"0\" PhysicalTo=\"1\"/></LogicalChannel></DMXChannel>"
            "<DMXChannel Offset=\""+offsets+"\" Geometry=\"Root\"><LogicalChannel Attribute=\""+attribute+"\">"+functions+"</LogicalChannel>"+additional_logical+"</DMXChannel>"+extra_channels+"</DMXChannels>"+relations+"</DMXMode></DMXModes></FixtureType></GDTF>";
        { archive::ZipArchive zip; zip.open_create_or_modify(path); zip.write_file("description.xml",xml); zip.close(); }
        const auto mvr=root/("source-"+std::to_string(serial)+".mvr");
        const std::string source="<GeneralSceneDescription verMajor=\"1\" verMinor=\"6\"><Scene><Layers><Layer uuid=\"public-layer\"><ChildList><Fixture uuid=\"public-fixture\"><GDTFSpec>"+path.filename().string()+"</GDTFSpec><GDTFMode>Mode</GDTFMode><Addresses><Address>1.1</Address></Addresses></Fixture></ChildList></Layer></Layers></Scene></GeneralSceneDescription>";
        std::ifstream file(path,std::ios::binary); const std::string resource((std::istreambuf_iterator<char>(file)),std::istreambuf_iterator<char>());
        { archive::ZipArchive zip; zip.open_create_or_modify(mvr); zip.write_file("GeneralSceneDescription.xml",source); zip.write_file(path.filename().string(),resource); zip.close(); }
        auto model=load_mvr(mvr.string(),false,false);
        scene=compile_runtime_scene(model,-1); core.install_compiled_scene(scene); core.set_runtime_now_seconds_for_testing(0);
    }
    // Converts raw 8/16/24/32-bit inputs in declared coarse/fine order, preserving function-local ranges.
    ShutterParameters raw(uint32_t value,uint32_t master=0,int master_bytes=1,uint8_t gate=0) {
        std::array<uint8_t,512> frame{}; frame[511]=255;
        for (int b=0;b<bytes;++b) frame[b]=uint8_t(value>>(8*(bytes-b-1)));
        for (int b=0;b<master_bytes;++b) frame[7-b]=uint8_t(master>>(8*(master_bytes-b-1)));
        frame[11]=gate;
        core.submit_universe_frame(0,frame.data(),512); core.consume_latest_visual_frame();
        const auto held=core.held_domain_replay();
        for (size_t b=0;b<held.descriptors.size();b+=5) if (held.descriptors[b]==int(VisualSectionType::ShutterState)) {
            const auto *i=held.integers.data()+held.descriptors[b+2]; const auto *f=held.floats.data()+held.descriptors[b+3];
            ShutterParameters p{ShutterWave(i[3]),i[6],i[4],i[5],f[0],f[1],f[2],f[3],f[4],f[5]}; p.activation=i[7]; p.seed=uint32_t(i[9]); return p;
        }
        return {};
    }
};
}
// Retain active shutter identity, oscillator phase and timing across a held-input routing transaction.
static bool test_shutter_repatch() {
    Probe probe;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"2\"/>",1);
    std::array<uint8_t,512> frame{};frame[0]=frame[100]=128;frame[511]=255;
    probe.core.submit_universe_frame(0,frame.data(),512);probe.core.consume_latest_visual_frame();
    probe.core.set_runtime_now_seconds_for_testing(0.125);
    const auto before=probe.core.held_domain_replay();
    auto changed=probe.scene;
    for(auto &program:changed.source_programs)for(auto &source:program.sources)if(source.address==0)source.address=100;
    if(!probe.core.replace_routes(changed))return false;
    probe.core.consume_latest_visual_frame();
    const auto after=probe.core.held_domain_replay();
    return verify(before.descriptors==after.descriptors && before.integers==after.integers && before.floats==after.floats,
        "Active shutter phase, waveform and authority survive repatching without a packet");
}
// Exercises variable timing, native setup transport, and candidate-specific activation through real archive compilation.
static bool test_dynamic_shutter_parameters() {
    Probe probe;
    const std::string metadata="<Attribute Name=\"Shutter1Strobe\" PhysicalUnit=\"Frequency\"><SubPhysicalUnit Type=\"Duration\" PhysicalUnit=\"Time\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.05\"/><SubPhysicalUnit Type=\"DutyCycle\" PhysicalUnit=\"Percent\" PhysicalFrom=\"20\" PhysicalTo=\"80\"/><SubPhysicalUnit Type=\"TimeOffset\" PhysicalUnit=\"Percent\" PhysicalFrom=\"100\" PhysicalTo=\"25\"/></Attribute>";
    for (int bytes=1;bytes<=4;++bytes) {
        const uint32_t maximum=bytes==4?UINT32_MAX:uint32_t((uint64_t(1)<<(bytes*8))-1),from=maximum/4,to=maximum/2;
        const std::string resolution="/"+std::to_string(bytes);
        probe.compile("<ChannelFunction Name=\"Open\" Attribute=\"Shutter1\"/><ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\""+std::to_string(from)+resolution+"\" PhysicalFrom=\"2\" PhysicalTo=\"2\"><ChannelSet DMXFrom=\""+std::to_string(from)+resolution+"\"/><ChannelSet DMXFrom=\""+std::to_string((from+to)/2)+resolution+"\"/></ChannelFunction><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\""+std::to_string(to+1)+resolution+"\"/>",bytes,"","Shutter1",metadata);
        const auto packed=encode_compiled_runtime_scene(probe.scene);
        const auto decoded=decode_compiled_runtime_scene(packed.integers,packed.floats);
        if (!verify(decoded.valid && decoded.scene.contract_version==kCompiledRuntimeSceneContractVersion,"Variable parameter mappings survive the current native setup contract")) return false;
        probe.core.install_compiled_scene(decoded.scene); probe.core.set_runtime_now_seconds_for_testing(0);
        for (uint32_t raw:{from,(from+to)/2,to}) {
            const auto p=probe.raw(raw); const double local=double(raw-from)/double(to-from);
            if (!verify(p.status==0 && near(p.frequency,2) && near(p.duration,0.01+0.04*local) && near(p.duty,0.2+0.6*local) && near(p.offset,1-0.75*local),"Variable physical intervals use the parent function domain across ChannelSet boundaries at every source resolution")) return false;
        }
        probe.core.set_runtime_now_seconds_for_testing(0.125);
        const auto changed=probe.raw(from);
        if (!verify(near(changed.phase,0.25) && near(changed.duration,0.01),"A timing-only parameter edit preserves the held oscillator phase")) return false;
    }
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"2\"><SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"0.06\" PhysicalTo=\"0.02\"/></ChannelFunction>",1,"","Shutter1",metadata);
    if (!verify(near(probe.raw(0).duration,0.06) && near(probe.raw(255).duration,0.02),"Explicit descending SubChannelSet endpoints override variable attribute defaults")) return false;
    auto scene=probe.scene; const auto packed=encode_compiled_runtime_scene(scene);
    auto malformed=packed.integers; malformed.pop_back();
    if (!verify(!decode_compiled_runtime_scene(malformed,packed.floats).valid,"Truncated variable timing records are rejected atomically")) return false;
    malformed=packed.integers; malformed[malformed.size()-7]=8;
    if (!verify(!decode_compiled_runtime_scene(malformed,packed.floats).valid,"Unknown parameter mask bits are rejected")) return false;
    malformed=packed.integers; malformed[malformed.size()-4]=int32_t(packed.floats.size());
    if (!verify(!decode_compiled_runtime_scene(malformed,packed.floats).valid,"Invalid parameter float references cannot default silently")) return false;
    scene.contract_version=10; const auto legacy=encode_compiled_runtime_scene(scene);
    const auto old=decode_compiled_runtime_scene(legacy.integers,legacy.floats);
    if (!verify(old.valid && old.scene.shutter_bindings.front().timing_variable_mask==0 && old.scene.shutter_bindings.front().mode_source_program_id==0,"Version 10 setup remains decodable with its original constant timing semantics")) return false;
    const std::string mode="<DMXChannel Offset=\"8\" Geometry=\"Root\"><LogicalChannel Attribute=\"StrobeModeShutter\"><ChannelFunction Name=\"Open\" Attribute=\"StrobeModeShutter\"/><ChannelFunction Name=\"Strobe\" Attribute=\"StrobeModeStrobe\" DMXFrom=\"20/1\" ModeMaster=\"Root_Gate\" ModeFrom=\"128/1\" ModeTo=\"255/1\"/></LogicalChannel></DMXChannel><DMXChannel Offset=\"12\" Geometry=\"Root\"><LogicalChannel Attribute=\"Gate\"><ChannelFunction Attribute=\"Gate\"/></LogicalChannel></DMXChannel>";
    probe.compile("<ChannelFunction Attribute=\"StrobeFrequency\" ModeMaster=\"Root_StrobeModeShutter\" ModeFrom=\"20/1\" ModeTo=\"255/1\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>",1,"","StrobeFrequency","",mode);
    const auto candidate_payload=encode_compiled_runtime_scene(probe.scene);
    const auto candidate_decoded=decode_compiled_runtime_scene(candidate_payload.integers,candidate_payload.floats);
    if (!verify(candidate_decoded.valid,"Candidate-specific activation survives setup transport")) return false;
    probe.core.install_compiled_scene(candidate_decoded.scene); probe.core.set_runtime_now_seconds_for_testing(0);
    if (!verify(probe.raw(255,20,1,0).wave==ShutterWave::Open,"An inactive additional condition withholds the selected typed mode")) return false;
    if (!verify(probe.raw(255,20,1,128).wave==ShutterWave::Strobe && near(probe.raw(255,20,1,128).frequency,10),"Only the extra controlling input activates held mode and frequency")) return false;
    if (!verify(probe.raw(255,20,1,0).wave==ShutterWave::Open,"Only the extra controlling input deactivates the candidate without a selector edit")) return false;
    for (bool cycle:{false,true}) {
        auto guarded=candidate_decoded.scene;
        int32_t candidate_id=0;
        for (const auto &binding:guarded.shutter_bindings) if (binding.mode_source_program_id) candidate_id=binding.mode_source_program_id;
        for (auto &source:guarded.source_programs) if (source.program_id==candidate_id) {
            source.activation.target_kind=ModeMasterTargetKind::ChannelFunction;
            source.activation.master_program_id=cycle?candidate_id:999999;
        }
        probe.core.install_compiled_scene(guarded);
        if (!verify(probe.raw(255,20,1,128).revision==0,"Missing/cyclic candidate-specific activation chains remain unbound")) return false;
    }
    return true;
}
// Exercises one-shot preset jumps through ArtDmx parsing, sequence acceptance, mailbox filtering and native publication.
static bool test_shutter_preset_ingress(const CompiledRuntimeScene &scene,bool continuous) {
    PeravizVisualRuntimeCore core; core.install_compiled_scene(scene); core.set_runtime_now_seconds_for_testing(0);
    peranet::RealtimeUniverseMailbox mailbox; RealtimeDmxCoordinator coordinator;
    coordinator.install_subscription(core,mailbox);
    peranet::ArtNetDmxParser parser; peranet::ArtNetSequenceTracker tracker;
    std::array<uint8_t,530> packet{};
    std::memcpy(packet.data(),"Art-Net",8); packet[9]=0x50; packet[11]=14; packet[16]=2; packet.back()=255;
    uint8_t sequence=0;
    const auto queue=[&](int raw) {
        packet[12]=++sequence; packet[18]=uint8_t(raw); peranet::ArtNetDmxFrameView view;
        return parser.parse(packet.data(),packet.size(),view) && tracker.accept(view.universe_id,view.sequence,{0x7f000001,6454}).accepted &&
            mailbox.publish(view.universe_id,view.data,view.length,view.sequence,sequence);
    };
    const auto frequency=[&](int raw) { return continuous?1+19.0*(raw-50)/150:(raw==50 || raw==200)?1.0:1+19.0*(raw-51)/148; };
    double previous=-1;
    for (int raw:{50,125,200,198,199,50,200,199,200}) {
        if (!verify(queue(raw) && coordinator.pump(core,mailbox).states_submitted==1,"A single preset packet reaches the native evaluator regardless of jump magnitude")) return false;
        const auto frame=core.consume_latest_visual_frame();
        bool published=false,selected=false;
        for (size_t index=0;index<frame.descriptors.size();index+=5) published|=frame.descriptors[index]==int(VisualSectionType::ShutterState);
        for (const auto &trace:core.shutter_trace(scene.fixtures.front().fixture_id,scene.shutter_bindings.front().beam_target_id)) if (trace.active) {
            selected=trace.raw==uint32_t(raw) && near(trace.parameters.frequency,frequency(raw));
        }
        if (!verify(selected && published!=(previous==frequency(raw)),"Cached raw DMX advances on every preset; equal effective Hz legitimately needs no new shutter row")) return false;
        peranet::DmxFrame held;
        if (!verify(mailbox.held(0,held) && held.data[0]==raw,"Mailbox holds the actual preset byte without waiting for an encoder packet")) return false;
        previous=frequency(raw);
    }
    if (!verify(queue(51) && queue(198) && queue(199) && coordinator.pump(core,mailbox).states_submitted==1,"A preset burst coalesces to its final value")) return false;
    core.consume_latest_visual_frame(); bool latest=false;
    for (const auto &trace:core.shutter_trace(scene.fixtures.front().fixture_id,scene.shutter_bindings.front().beam_target_id)) if (trace.active)
        latest=trace.raw==199 && near(trace.parameters.frequency,frequency(199));
    return verify(latest && mailbox.stats().coalesced_states==2,"Coalescing retains the last preset endpoint and does not require an unrelated packet");
}
// Preserves parent-domain mapping across label boundaries, clipping, source resolutions and setup serialization.
static bool test_shutter_parent_physical() {
    Probe probe;
    for (int bytes=1;bytes<=4;++bytes) {
        const uint32_t maximum=bytes==4?UINT32_MAX:uint32_t((uint64_t(1)<<(bytes*8))-1);
        const uint32_t first=maximum/4,last=maximum/2,middle=first+(last-first)/2;
        const auto value=[&](uint32_t raw) { return std::to_string(raw)+"/"+std::to_string(bytes); };
        const std::string begin="<ChannelFunction Name=\"Open\" Attribute=\"Shutter1\"/><ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\""+value(first)+"\" PhysicalFrom=\"20\" PhysicalTo=\"2\">";
        const std::string end="</ChannelFunction><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\""+value(last+1)+"\"/>";
        // Omitted set DMXFrom clips to the parent start; unnamed prefixes obey the same mapping.
        for (bool prefix:{false,true}) {
            probe.compile(begin+(prefix?"":"<ChannelSet/>")+std::string("<ChannelSet DMXFrom=\"")+value(middle)+"\"/><ChannelSet Name=\"Endpoint\" DMXFrom=\""+value(last)+"\"/>"+end,bytes);
            const auto packed=encode_compiled_runtime_scene(probe.scene);
            const auto decoded=decode_compiled_runtime_scene(packed.integers,packed.floats);
            if (!verify(decoded.valid,"Projected inherited mappings survive the existing setup codec")) return false;
            probe.core.install_compiled_scene(decoded.scene);
            for (uint32_t raw:{first,middle-1,middle,middle+1,last-1,last}) {
                const double expected=20-18.0*double(raw-first)/double(last-first);
                if (!verify(near(probe.raw(raw).frequency,expected),"Label sets retain descending parent mapping at 8/16/24/32-bit boundaries")) return false;
            }
        }
    }
    // One-sided explicit overrides keep the previous independent parent-endpoint defaults and local domain.
    for (bool override_from:{false,true}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"><ChannelSet/><ChannelSet DMXFrom=\"100/1\" "+
            std::string(override_from?"PhysicalFrom=\"7\"":"PhysicalTo=\"6\"")+"/><ChannelSet DMXFrom=\"200/1\"/></ChannelFunction>");
        if (!verify(near(probe.raw(100).frequency,override_from?7:2) && near(probe.raw(199).frequency,override_from?10:6) &&
                near(probe.raw(200).frequency,2+8.0*200/255),"Explicit one-sided intervals remain local while adjacent inherited sets use their parent")) return false;
    }
    return true;
}
// Separates physical mapping corrections from presentation aliasing using the existing parser and playback.
static bool test_shutter_cadence_and_label_sets() {
    Probe probe;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"20\" PhysicalTo=\"20\"/>");
    probe.core.set_performance_trace_enabled(true);
    const auto reference=probe.raw(255);
    const auto held=probe.core.held_domain_replay();
    const auto evaluations=probe.core.stats().source_programs_evaluated;
    if (!verify(reference.frequency==20 && evaluations>0,"Cadence regression starts from an actually evaluated native 20 Hz source")) return false;
    for (const auto &[fps,expected]:std::array<std::pair<int,int>,5>{{{15,5},{20,0},{30,10},{45,20},{120,20}}}) {
        presentation::ShutterPlayback playback;
        playback.install({{probe.scene.shutter_bindings.front().beam_target_id,1.0f}});
        if (!verify(playback.ingest(held.descriptors.data(),held.descriptors.size(),held.integers.data(),held.integers.size(),held.floats.data(),held.floats.size()),"Cadence test ingests the real native publication")) return false;
        int flashes=0; double previous=0;
        for (int frame=0;frame<fps*30;++frame) {
            playback.tick(0.001+double(frame)/fps); const double value=playback.envelopes()[0];
            flashes+=value>0 && previous==0; previous=value;
        }
        if (!verify(flashes==expected*30,"Identical physical 20 Hz can alias to 5/10 Hz or freeze, while stable 45/120 FPS resolve every flash")) return false;
    }
    if (!verify(probe.core.stats().source_programs_evaluated==evaluations,"All cadence comparisons retain the same held source evaluation")) return false;
    const std::string start="<ChannelFunction Name=\"Open\" Attribute=\"Shutter1\"/><ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\"50/1\" PhysicalFrom=\"1\" PhysicalTo=\"20\">";
    const std::string end="</ChannelFunction><ChannelFunction Name=\"Open after strobe\" Attribute=\"Shutter1\" DMXFrom=\"201/1\"/>";
    probe.compile(start+"<ChannelSet Name=\"Slow\" DMXFrom=\"50/1\"/><ChannelSet DMXFrom=\"51/1\"/><ChannelSet Name=\"Medium\" DMXFrom=\"125/1\"/><ChannelSet DMXFrom=\"126/1\"/><ChannelSet Name=\"Fast\" DMXFrom=\"200/1\"/>"+end);
    for (int raw:{50,51,124,125,126,198,199,200})
        if (!verify(near(probe.raw(raw).frequency,1+19.0*(raw-50)/150),"Label-only sets retain the parent progression through Slow, Medium, Fast and adjacent encoder values")) return false;
    if (!test_shutter_preset_ingress(probe.scene,true)) return false;
    // Explicit set-local discontinuities remain authored behavior, including equal-output preset endpoints.
    probe.compile(start+"<ChannelSet DMXFrom=\"50/1\" PhysicalFrom=\"1\" PhysicalTo=\"1\"/><ChannelSet DMXFrom=\"51/1\" PhysicalFrom=\"1\" PhysicalTo=\"20\"/><ChannelSet DMXFrom=\"200/1\" PhysicalFrom=\"1\" PhysicalTo=\"1\"/>"+end);
    if (!test_shutter_preset_ingress(probe.scene,false)) return false;
    const std::array<int,5> starts{{50,51,125,126,200}};
    std::string explicit_sets;
    for (size_t index=0;index<starts.size();++index) {
        const int from=starts[index],to=index+1<starts.size()?starts[index+1]-1:200;
        explicit_sets+="<ChannelSet DMXFrom=\""+std::to_string(from)+"/1\" PhysicalFrom=\""+std::to_string(1+19.0*(from-50)/150)+"\" PhysicalTo=\""+std::to_string(1+19.0*(to-50)/150)+"\"/>";
    }
    probe.compile(start+explicit_sets+end);
    if (!test_shutter_preset_ingress(probe.scene,true)) return false;
    for (int value:{50,51,124,125,126,198,199,200})
        if (!verify(near(probe.raw(value).frequency,1+19.0*(value-50)/150),"Explicit physical set endpoints can author a continuous linear rate without a fixture-name exception")) return false;
    return true;
}
// Checks numbered Open functions with unlabeled sets and neighboring temporal ranges.
static bool test_numbered_shutter_labels() {
    Probe probe;
    probe.compile(R"xml(
        <ChannelFunction Name="Closed" Attribute="Shutter1">
            <ChannelSet Name="Closed" DMXFrom="0/1"/><ChannelSet Name="" DMXFrom="1/1"/>
        </ChannelFunction>
        <ChannelFunction Name="Strobe" Attribute="Shutter1Strobe" DMXFrom="2/1" PhysicalFrom="1" PhysicalTo="15"/>
        <ChannelFunction Name="Open" Attribute="Shutter1" DMXFrom="63/1">
            <ChannelSet Name="" DMXFrom="63/1"/><ChannelSet Name="Open" DMXFrom="64/1"/>
        </ChannelFunction>
        <ChannelFunction Name="Pulse open" Attribute="Shutter1StrobePulseOpen" DMXFrom="65/1" PhysicalFrom="1" PhysicalTo="15"/>
        <ChannelFunction Name="Open 1" Attribute="Shutter1" DMXFrom="126/1" PhysicalFrom="1" PhysicalTo="1">
            <ChannelSet Name="" DMXFrom="126/1"/><ChannelSet Name="Open" DMXFrom="127/1"/>
        </ChannelFunction>
        <ChannelFunction Name="Pulse close" Attribute="Shutter1StrobePulseClose" DMXFrom="128/1" PhysicalFrom="1" PhysicalTo="15"/>
        <ChannelFunction Name="Open 2" Attribute="Shutter1" DMXFrom="189/1" PhysicalFrom="1" PhysicalTo="1">
            <ChannelSet Name="" DMXFrom="189/1"/><ChannelSet Name="Open" DMXFrom="190/1"/>
        </ChannelFunction>
        <ChannelFunction Name="Random" Attribute="Shutter1StrobeRandom" DMXFrom="191/1" PhysicalFrom="1" PhysicalTo="15"/>
        <ChannelFunction Name="Open 3" Attribute="Shutter1" DMXFrom="252/1" PhysicalFrom="1" PhysicalTo="1">
            <ChannelSet Name="" DMXFrom="252/1"/><ChannelSet Name="Open" DMXFrom="255/1"/>
        </ChannelFunction>
    )xml");
    for (uint32_t raw=0; raw<=255; ++raw) {
        const auto expected = raw < 2 ? ShutterWave::Closed : raw < 63 ? ShutterWave::Strobe :
            raw < 65 ? ShutterWave::Open : raw < 126 ? ShutterWave::PulseOpen :
            raw < 128 ? ShutterWave::Open : raw < 189 ? ShutterWave::PulseClose :
            raw < 191 ? ShutterWave::Open : raw < 252 ? ShutterWave::RandomStrobe : ShutterWave::Open;
        const auto state = probe.raw(raw);
        if (!verify(state.wave == expected && state.status != 2 &&
                (expected != ShutterWave::Open || near(shutter_envelope(state, 0), 1)), "Every byte selects its authored polarity or waveform"))
            return false;
    }
    for (const auto &diagnostic : probe.scene.diagnostics)
        if (!verify(diagnostic.code != "PVZ-SHUTTER-SEMANTICS-UNSUPPORTED", "Numbered Open functions have known polarity")) return false;
    probe.compile(R"xml(<ChannelFunction Name="Open 1" Attribute="Shutter1"><ChannelSet Name="Closed"/></ChannelFunction>)xml");
    if (!verify(probe.raw(128).wave == ShutterWave::Closed, "An explicit set label takes precedence over its parent")) return false;
    probe.compile(R"xml(<ChannelFunction Name="Open/Closed 1" Attribute="Shutter1"/>)xml");
    return verify(probe.raw(128).wave == ShutterWave::Unsupported, "A number never makes an ambiguous polarity label valid");
}

// Verifies standards defaults, supplied values, inclusive boundaries and ordered resolution through actual GDTF ZIP parsing.
bool test_shutter_fidelity() {
    if (!test_shutter_repatch()) return false;
    if (!test_dynamic_shutter_parameters() || !test_shutter_parent_physical() ||
        !test_shutter_cadence_and_label_sets() || !test_numbered_shutter_labels()) return false;
    Probe probe;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\"/>");
    if (!verify(probe.raw(255).wave==ShutterWave::Strobe && near(probe.raw(255).frequency,1),"Omitted physical fields use valid 0/1 defaults")) return false;
    if (!verify(probe.raw(0).wave==ShutterWave::Strobe && near(probe.raw(0).frequency,0),"Zero Hz remains zero, not an arbitrary rate or malformed default")) return false;
    for (const auto &d:probe.scene.diagnostics) if (!verify(d.code!="PVZ-GDTF-PHYSICAL-MISSING" && d.code!="PVZ-SHUTTER-SEMANTICS-UNSUPPORTED","Valid defaults do not produce false diagnostics")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalTo=\"12\"/>");
    if (!verify(near(probe.raw(255).frequency,12),"Explicit PhysicalTo is read independently of missing PhysicalFrom")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalTo=\"+12.5\"/>");
    if (!verify(near(probe.raw(255).frequency,12.5),"GDTF decimal parsing is locale-independent and accepts an explicit positive sign")) return false;
    for (const auto &field:{"PhysicalFrom=\"bad\"","PhysicalTo=\"nan\"","PhysicalTo=\"inf\"","PhysicalTo=\"2oops\""}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" "+std::string(field)+"/>");
        auto p=probe.raw(128);
        if (!verify(p.wave==ShutterWave::Unsupported && p.status==2,"Malformed supplied physical metadata is diagnosed and never flashes")) return false;
    }
    for (const auto &fields:{"PhysicalFrom=\"5\"","PhysicalTo=\"6\""}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"><ChannelSet "+std::string(fields)+"/></ChannelFunction>");
        if (!verify(near(probe.raw(0).frequency,std::string(fields).find("PhysicalFrom")==0?5:2) && near(probe.raw(255).frequency,std::string(fields).find("PhysicalFrom")==0?10:6),"One-sided ChannelSet physical overrides inherit the other parent endpoint")) return false;
    }
    probe.compile("<ChannelFunction Attribute=\"StrobeRate\" PhysicalFrom=\"0.1\" PhysicalTo=\"0.2\"/>");
    bool rate_diagnosed=false;
    for (const auto &d:probe.scene.diagnostics) rate_diagnosed|=d.code=="PVZ-SHUTTER-RATE-UNSUPPORTED";
    if (!verify(rate_diagnosed && probe.raw(255).status==2,"StrobeRate remains an explicit unsupported time parameter, never frequency Hz")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"-2\" PhysicalTo=\"-1\"/>");
    if (!verify(probe.raw(0).status==2,"Negative frequency cannot produce an arbitrary positive strobe")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>",1,"","Shutter1","<Attribute Name=\"Shutter1Strobe\"><SubPhysicalUnit Type=\"Duration\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.01\"/></Attribute>");
    if (!verify(probe.raw(128).status==0 && near(probe.raw(128).duration,0.01),"Declared duration retains contextual Time semantics with default None unit")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>",1,"","Shutter1","<Attribute Name=\"Shutter1Strobe\"><SubPhysicalUnit Type=\"Duration\" PhysicalFrom=\"bad\" PhysicalTo=\"0\"/></Attribute>");
    if (!verify(probe.raw(128).status==2,"Malformed SubPhysicalUnit text cannot silently become a valid zero-duration default")) return false;
    const std::string submetadata="<Attribute Name=\"Shutter1Strobe\" PhysicalUnit=\"Frequency\"><SubPhysicalUnit Type=\"Duration\" PhysicalUnit=\"Time\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.2\"/></Attribute>";
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"><SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"0.03\" PhysicalTo=\"0.03\"/></ChannelFunction>",1,"","Shutter1",submetadata);
    if (!verify(probe.raw(128).status==0 && near(probe.raw(128).duration,0.03),"Constant SubChannelSet overrides a variable declared default without changing Hz")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1StrobePulse\" PhysicalFrom=\"2\" PhysicalTo=\"2\"><SubChannelSet SubPhysicalUnit=\"DutyCycle\" PhysicalFrom=\"50\" PhysicalTo=\"50\"/><SubChannelSet SubPhysicalUnit=\"TimeOffset\" PhysicalFrom=\"75\" PhysicalTo=\"75\"/></ChannelFunction>",1,"","Shutter1",
        "<Attribute Name=\"Shutter1StrobePulse\" PhysicalUnit=\"Frequency\"><SubPhysicalUnit Type=\"DutyCycle\" PhysicalUnit=\"Percent\" PhysicalFrom=\"0\" PhysicalTo=\"100\"/><SubPhysicalUnit Type=\"TimeOffset\" PhysicalUnit=\"Percent\" PhysicalFrom=\"0\" PhysicalTo=\"100\"/></Attribute>");
    const auto constant_pulse=probe.raw(128);
    if (!verify(constant_pulse.status==0 && near(constant_pulse.duty,0.5) && near(constant_pulse.offset,0.75) && near(shutter_envelope(constant_pulse,0.1875),0.5),"Constant DutyCycle and TimeOffset overrides use Percent units in the existing Annex F sampler")) return false;
    for (const auto &sub:{"<SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"-0.01\" PhysicalTo=\"0.02\"/>",
            "<SubChannelSet SubPhysicalUnit=\"Missing\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.01\"/>",
            "<SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalTo=\"0.01\"/>",
            "<SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"bad\" PhysicalTo=\"0.01\"/>",
            "<SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.01\" DMXProfile=\"Curve\"/>",
            "<SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"0.01\" PhysicalTo=\"0.01\"/><SubChannelSet SubPhysicalUnit=\"Duration\" PhysicalFrom=\"0.02\" PhysicalTo=\"0.02\"/>"}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\">"+std::string(sub)+"</ChannelFunction>",1,"","Shutter1",submetadata);
        if (!verify(probe.raw(128).status==2,"Unresolved/malformed/profiled/duplicate SubChannelSets remain bounded unsupported states")) return false;
    }
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/><ChannelFunction Attribute=\"Shutter1StrobePulse\"/><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\"100/1\"/>");
    bool duplicate_diagnosed=false;
    for (const auto &d:probe.scene.diagnostics) duplicate_diagnosed|=d.code=="PVZ-SHUTTER-RANGE-INVALID";
    if (!verify(duplicate_diagnosed && probe.raw(50).wave==ShutterWave::Open && probe.raw(128).wave==ShutterWave::Closed,"Duplicate unconditional function starts cannot select the first arbitrary strobe; independent valid ranges remain usable")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\"oops\"/><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\"100/1\"/>");
    if (!verify(probe.raw(128).wave==ShutterWave::Closed,"Malformed sibling start preserves an independently bounded valid function")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" DMXTo=\"20/1\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\"100/1\"/>");
    if (!verify(near(probe.raw(99).frequency,10) && probe.raw(100).wave==ShutterWave::Closed,"Nonstandard DMXTo cannot shorten a normative boundary")) return false;
    probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" DMXProfile=\"Curve\" Min=\"3\" Max=\"5\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>");
    if (!verify(probe.raw(128).status==2,"Unimplemented linked profile never silently becomes linear Hz")) return false;
    probe.compile("<ChannelFunction Name=\"Rate\" Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>",1,"","Shutter1","","",
        "<Relations><Relation Name=\"Scale\" Master=\"Root_Dimmer\" Follower=\"Root_Shutter1.Shutter1.Rate\" Type=\"Multiply\"/></Relations>");
    if (!verify(probe.raw(128).status==2,"Relation followers cannot claim unmodified frequency fidelity")) return false;
    const std::string master="<DMXChannel Offset=\"5\" Geometry=\"Root\"><LogicalChannel Attribute=\"Control\"><ChannelFunction Attribute=\"Control\"/></LogicalChannel></DMXChannel>";
    probe.compile("<ChannelFunction Name=\"A\" Attribute=\"Shutter1Strobe\" ModeMaster=\"Root_Control\" ModeFrom=\"0/1\" ModeTo=\"127/1\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>"
        "<ChannelFunction Name=\"B\" Attribute=\"Shutter1StrobePulse\" DMXFrom=\"0/1\" ModeMaster=\"Root_Control\" ModeFrom=\"128/1\" ModeTo=\"255/1\" PhysicalFrom=\"20\" PhysicalTo=\"30\"/>",1,"","Shutter1","",master);
    if (!verify(near(probe.raw(255).frequency,10),"A declared reset starts a new ModeMaster container without truncating the preceding function")) return false;
    const std::string open="<ChannelFunction Name=\"Open\" Attribute=\"Shutter1\"/>";
    const std::string closed="<ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\"40/1\"/>";
    probe.compile(open+"<ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\"20/1\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>"+closed);
    for (uint32_t raw:{19,20,39,40}) {
        const auto p=probe.raw(raw);
        if (!verify(raw==19?p.wave==ShutterWave::Open:raw==40?p.wave==ShutterWave::Closed:p.wave==ShutterWave::Strobe && near(p.frequency,raw==20?2:10),"Function start-1/start/end/end+1 select exact waveform and Hz")) return false;
    }
    probe.compile(open+"<ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\"20/1\" PhysicalFrom=\"8\" PhysicalTo=\"4\"><ChannelSet/><ChannelSet DMXFrom=\"30/1\" PhysicalFrom=\"12\" PhysicalTo=\"12\"/><ChannelSet DMXFrom=\"39/1\" PhysicalFrom=\"7\" PhysicalTo=\"7\"/></ChannelFunction>"+closed);
    for (const auto &[raw,hz]:std::array<std::pair<uint32_t,double>,6>{{{20,8},{29,8-4.0*9/19},{30,12},{38,12},{39,7},{40,0}}}) {
        const auto p=probe.raw(raw);
        if (!verify(raw==40?p.wave==ShutterWave::Closed:near(p.frequency,hz),"Default set start, inherited descending endpoints, fixed values and inclusive narrow boundaries")) return false;
    }
    for (int bytes=1;bytes<=4;++bytes) {
        const uint32_t maximum=bytes==4?UINT32_MAX:uint32_t((uint64_t(1)<<(bytes*8))-1);
        const uint32_t start=maximum/4, end=maximum/2;
        const std::string from=std::to_string(start)+"/"+std::to_string(bytes), to=std::to_string(end+1)+"/"+std::to_string(bytes);
        probe.compile(open+"<ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\""+from+"\" PhysicalFrom=\"20\" PhysicalTo=\"2\"/><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\""+to+"\"/>",bytes);
        for (uint32_t raw:{start-1,start,(start+end)/2,end,end+1}) {
            const auto p=probe.raw(raw); const double hz=20-18*double(raw-start)/double(end-start);
            if (!verify(raw<start?p.wave==ShutterWave::Open:raw>end?p.wave==ShutterWave::Closed:near(p.frequency,hz),"Ordered 8/16/24/32-bit source maps only its active function range, including descending interpolation")) return false;
            if (raw>=start && raw<=end) {
                const auto trace=probe.core.shutter_trace(probe.scene.fixtures.front().fixture_id,probe.scene.shutter_bindings.front().beam_target_id);
                bool selected=false;
                for (const auto &row:trace) if (row.active) {
                    selected=true;
                    if (!verify(row.raw==raw && row.bytes==bytes && row.from==start && row.to==end &&
                            near(row.physical_from,20) && near(row.physical_to,2) && near(row.parameters.frequency,hz),
                            "Cached trace preserves exact ordered raw resolution, effective boundaries and resolved Hz")) return false;
                }
                if (!verify(selected,"Multi-byte trace exposes its active shutter source")) return false;
            }
        }
    }
    for (int bytes=1;bytes<=4;++bytes) {
        const uint32_t maximum=bytes==4?UINT32_MAX:uint32_t((uint64_t(1)<<(bytes*8))-1);
        const uint32_t split=uint32_t(uint64_t(maximum)/2+1);
        std::string offsets="8"; for (int b=1;b<bytes;++b) offsets+=","+std::to_string(8-b);
        const std::string modes="<DMXChannel Offset=\""+offsets+"\" Geometry=\"Root\"><LogicalChannel Attribute=\"Control\"><ChannelFunction Name=\"Mode\" Attribute=\"Control\" ModeMaster=\"Root_Gate\" ModeFrom=\"128/1\" ModeTo=\"255/1\"/></LogicalChannel></DMXChannel>"
            "<DMXChannel Offset=\"12\" Geometry=\"Root\"><LogicalChannel Attribute=\"Gate\"><ChannelFunction Attribute=\"Gate\"/></LogicalChannel></DMXChannel>";
        const std::string upper=std::to_string(split)+"/"+std::to_string(bytes),lower=std::to_string(split-1)+"/"+std::to_string(bytes),last=std::to_string(maximum)+"/"+std::to_string(bytes);
        probe.compile("<ChannelFunction Name=\"A\" Attribute=\"Shutter1Strobe\" ModeMaster=\"Root_Control\" ModeFrom=\"0/1\" ModeTo=\""+lower+"\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/>"
            "<ChannelFunction Name=\"B\" Attribute=\"Shutter1StrobePulse\" ModeMaster=\"Root_Control.Control.Mode\" ModeFrom=\""+upper+"\" ModeTo=\""+last+"\" PhysicalFrom=\"20\" PhysicalTo=\"30\"/>",1,"","Shutter1","",modes);
        if (!verify(probe.raw(255,split-1,bytes,0).wave==ShutterWave::Strobe,"Channel master compares raw ordered 8/16/24/32-bit values independently of its function activation")) return false;
        if (!verify(probe.raw(255,split,bytes,0).wave==ShutterWave::Open,"ChannelFunction master follows nested activation with an unchanged frequency source")) return false;
        const auto active=probe.raw(255,split,bytes,128);
        if (!verify(active.wave==ShutterWave::Pulse && near(active.frequency,30),"Equal source starts with distinct high-resolution master conditions select exactly one temporal function")) return false;
        if (!verify(probe.raw(128,maximum,bytes,128).wave==ShutterWave::Pulse,"Reordered high-resolution master endpoints remain inclusive")) return false;
    }
    for (const auto &sets:{"<ChannelSet/><ChannelSet DMXFrom=\"0/1\"/>","<ChannelSet DMXFrom=\"oops\"/>","<ChannelSet PhysicalTo=\"junk\"/>"}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter1Strobe\" PhysicalFrom=\"2\" PhysicalTo=\"10\">"+std::string(sets)+"</ChannelFunction>");
        if (!verify(probe.raw(128).status==2,"Malformed sets never invent coverage or flashing")) return false;
    }
    probe.compile("<ChannelFunction Attribute=\"NoFeature\"/><ChannelFunction Attribute=\"Shutter1Strobe\" DMXFrom=\"20/1\" PhysicalFrom=\"2\" PhysicalTo=\"10\"/><ChannelFunction Attribute=\"NoFeature\" DMXFrom=\"40/1\"/>",1,
        "<LogicalChannel Attribute=\"Shutter1StrobePulse\"><ChannelFunction Attribute=\"NoFeature\"/><ChannelFunction Attribute=\"Shutter1StrobePulse\" DMXFrom=\"60/1\" PhysicalFrom=\"3\" PhysicalTo=\"3\"/><ChannelFunction Attribute=\"NoFeature\" DMXFrom=\"80/1\"/></LogicalChannel>");
    for (uint32_t raw:{19,20,39,40,59,60,79,80}) {
        const auto p=probe.raw(raw);
        if (!verify(raw>=20 && raw<40?p.wave==ShutterWave::Strobe:raw>=60 && raw<80?p.wave==ShutterWave::Pulse:p.wave==ShutterWave::Open,"Mutually exclusive split LogicalChannels create neither activation gaps nor overlapping shutters")) return false;
    }
    for (const auto &label:{"  Shutter: OPEN  ","open-shutter","Shutter (Closed)","CLOSED_shutter"})
        if (!verify(shutter_label(label)!=ShutterWave::Unsupported,"Normalized unambiguous polarity labels")) return false;
    for (const auto &label:{"offset","strobe off","shutter offset","closed loop","Open/Closed","off"})
        if (!verify(shutter_label(label)==ShutterWave::Unsupported,"Misleading manufacturer text never establishes polarity")) return false;
    for (const auto &family:{"StrobeRandom","StrobeRandomPulse","StrobeRandomPulseOpen","StrobeRandomPulseClose"}) {
        probe.compile("<ChannelFunction Attribute=\"Shutter12"+std::string(family)+"\" PhysicalFrom=\"5\" PhysicalTo=\"10\"/>");
        auto p=probe.raw(255);
        if (!verify(shutter_random(p.wave) && near(p.frequency,10) && p.status==1,"All numbered random families compile as explicitly approximate, physical-rate-driven waveforms")) return false;
        p.duty=0.1; p.offset=1;
        const double width=shutter_shape(p.wave)==ShutterWave::Strobe?p.duration*p.frequency:p.duty;
        double previous=shutter_event_start(p,0); bool varied=false;
        for (int event=1;event<1000;++event) {
            const double next=shutter_event_start(p,event), interval=next-previous;
            if (!verify(interval>=0.5 && interval<=1.5,"Random event intervals stay bounded without mutable RNG or catch-up loops")) return false;
            varied|=std::abs(interval-1)>0.01; previous=next;
        }
        if (!verify(varied && std::abs((shutter_event_start(p,999)-shutter_event_start(p,0))/999-1)<0.001,"Nominal physical frequency controls the long-run event rate deterministically")) return false;
        const double time=(p.offset-width+shutter_event_start(p,5)+width*0.25)/p.frequency;
        const auto shape=shutter_shape(p.wave); const double expected=shape==ShutterWave::Strobe?1:shape==ShutterWave::Pulse?0.5:shape==ShutterWave::PulseOpen?0.25:0.75;
        if (!verify(near(shutter_envelope(p,time),expected),"Random square, triangle, opening and closing shapes remain distinct")) return false;
        auto independent=p; ++independent.seed;
        if (!verify(shutter_event_start(p,5)!=shutter_event_start(independent,5),"Physical identities have independent deterministic random timing")) return false;
        auto next=p; next.frequency=5;
        if (!verify(update_shutter(p,next,100) && p.activation==next.activation && p.phase>900,"Frequency change preserves random event progression and activation identity")) return false;
        const auto revision=p.revision;
        if (!verify(!update_shutter(p,next,101) && p.revision==revision,"Identical random state never restarts its sequence")) return false;
        next=p; next.function_id+=1;
        if (!verify(update_shutter(p,next,102) && p.phase==0 && p.activation==revision+1,"A new function activation starts a distinct sequence")) return false;
    }
    probe.compile("<ChannelFunction Attribute=\"Shutter1StrobeRandom\" PhysicalFrom=\"50\" PhysicalTo=\"50\"/>");
    auto long_flash=probe.raw(255);
    const double width=long_flash.duration*long_flash.frequency;
    for (int event=2;event<100;++event) {
        const double start=(long_flash.offset-width+shutter_event_start(long_flash,event))/long_flash.frequency;
        if (!verify(near(shutter_envelope(long_flash,start+long_flash.duration*0.01),1),"Random flashes retain their full 25 ms Duration even when longer than the nominal period")) return false;
    }
    long_flash.frequency=100;
    if (!verify(near(shutter_envelope(long_flash,0),1) && near(shutter_envelope(long_flash,3.14159),1),"Overlapping long random flashes remain lit without truncating their physical duration")) return false;
    for (const auto &wave:{ShutterWave::Pulse,ShutterWave::PulseOpen,ShutterWave::PulseClose}) for (double duty:{0.01,0.95}) for (double offset:{0.0,0.25,0.75,1.0}) {
        ShutterParameters p; p.wave=wave; p.frequency=2; p.duty=duty; p.offset=offset;
        const double cycle=shutter_fraction(offset-duty+0.25*duty);
        const double expected=wave==ShutterWave::Pulse?0.5:wave==ShutterWave::PulseOpen?0.25:0.75;
        if (!verify(near(shutter_envelope(p,cycle/p.frequency),expected),"Annex F end offsets and low/high duty cycles preserve triangle/ramp samples")) return false;
    }
    // Label-only sets preserve the same parent mapping up to and including the final singleton.
    probe.compile("<ChannelFunction Name=\"Public rate\" Attribute=\"Shutter1Strobe\" DMXFrom=\"20/1\" PhysicalFrom=\"3\" PhysicalTo=\"11\"><ChannelSet Name=\"Lower label\" DMXFrom=\"20/1\"/><ChannelSet Name=\"Middle label\" DMXFrom=\"65/1\"/><ChannelSet Name=\"Upper label\" DMXFrom=\"110/1\"/></ChannelFunction><ChannelFunction Name=\"Closed\" Attribute=\"Shutter1\" DMXFrom=\"111/1\"/>");
    if (!verify(near(probe.raw(109).frequency,3+8.0*89/90) && near(probe.raw(110).frequency,11),
            "A final label-only single-value set retains the parent endpoint without a frequency reset")) return false;
    ShutterParameters short_flash; short_flash.wave=ShutterWave::Strobe; short_flash.frequency=10; short_flash.duration=0.001;
    const auto samples=shutter_sampling(short_flash);
    if (!verify(samples[1].events==20 && samples[1].visible_events<20 && near(samples[1].event_window_seconds,0.02),"Exact 1 ms flashes can alias at 30 FPS without any wrong DMX/Hz mapping")) return false;
    std::cout<<"SHUTTER_SAMPLING 10 Hz / 1 ms, 20 exact events:";
    for (const auto &sample:samples) std::cout<<" "<<sample.fps<<"fps="<<sample.visible_events;
    std::cout<<'\n';
    return true;
}

// Inspects optional external archives through the production selected-mode compiler; no fixture-name behavior is inferred.
int run_shutter_corpus(const std::string &directory) {
    int files=0,modes=0; Probe scratch;
    std::filesystem::create_directories(scratch.root);
    for (const auto &entry:std::filesystem::directory_iterator(directory)) {
        if (entry.path().extension()!=".gdtf") continue;
        archive::ZipArchive zip;
        if (!zip.open_read(entry.path())) return 1;
        const auto xml=zip.read_text_file("description.xml");
        tinyxml2::XMLDocument doc;
        if (doc.Parse(xml.c_str())!=tinyxml2::XML_SUCCESS) return 1;
        const auto *fixture=doc.RootElement()->FirstChildElement("FixtureType");
        const auto *collect=fixture?fixture->FirstChildElement("DMXModes"):nullptr;
        if (!collect) return 1;
        ++files;
        for (auto *mode=collect->FirstChildElement("DMXMode");mode;mode=mode->NextSiblingElement("DMXMode")) {
            const auto *name=mode->Attribute("Name"); if (!name) return 1;
            const auto parsed=compile_gdtf_fixture_type(entry.path().string(),name);
            tinyxml2::XMLDocument mvr_doc;
            auto *root=mvr_doc.NewElement("GeneralSceneDescription"); root->SetAttribute("verMajor","1"); root->SetAttribute("verMinor","6"); mvr_doc.InsertEndChild(root);
            auto *scene_node=mvr_doc.NewElement("Scene"); root->InsertEndChild(scene_node);
            auto *layers=mvr_doc.NewElement("Layers"); scene_node->InsertEndChild(layers);
            auto *layer=mvr_doc.NewElement("Layer"); layer->SetAttribute("uuid","corpus-layer"); layers->InsertEndChild(layer);
            auto *children=mvr_doc.NewElement("ChildList"); layer->InsertEndChild(children);
            auto *fixture_node=mvr_doc.NewElement("Fixture"); fixture_node->SetAttribute("uuid","corpus"); children->InsertEndChild(fixture_node);
            for (const auto &field:std::array<std::pair<const char *,const char *>,2>{{{"GDTFSpec","source.gdtf"},{"GDTFMode",name}}}) {
                auto *node=mvr_doc.NewElement(field.first); node->SetText(field.second); fixture_node->InsertEndChild(node);
            }
            auto *addresses=mvr_doc.NewElement("Addresses"); fixture_node->InsertEndChild(addresses);
            auto *address=mvr_doc.NewElement("Address"); address->SetText("1.1"); addresses->InsertEndChild(address);
            tinyxml2::XMLPrinter printer; mvr_doc.Print(&printer);
            std::ifstream source(entry.path(),std::ios::binary);
            const std::string resource((std::istreambuf_iterator<char>(source)),std::istreambuf_iterator<char>());
            const auto mvr=scratch.root/("corpus-"+std::to_string(modes)+".mvr");
            { archive::ZipArchive wrapper; if (!wrapper.open_create_or_modify(mvr) || !wrapper.write_file("GeneralSceneDescription.xml",std::string(printer.CStr())) || !wrapper.write_file("source.gdtf",resource) || !wrapper.close()) return 1; }
            const auto model=load_mvr(mvr.string(),false,false);
            const auto scene=compile_runtime_scene(model,-1);
            PeravizVisualRuntimeCore core; core.install_compiled_scene(scene); core.set_runtime_now_seconds_for_testing(0);
            std::array<uint8_t,512> bytes{}; bytes.fill(128);
            for (const auto &interest:core.realtime_interest_offsets()) core.submit_universe_frame(interest.first,bytes.data(),512);
            const auto frame=core.consume_latest_visual_frame();
            if (!validate_sectioned_visual_frame(core.schema(),frame).valid) return 1;
            size_t standard=0,approximate=0,unsupported=0;
            for (const auto &binding:scene.shutter_bindings) {
                standard+=binding.status==0; approximate+=binding.status==1; unsupported+=binding.status==2;
            }
            std::cout<<"SHUTTER_CORPUS "<<entry.path().filename()<<" mode="<<name<<" patch="<<parsed.dmx_patch_supported
                <<" beams="<<scene.beam_profiles.size()<<" bindings="<<standard<<"/"<<approximate<<"/"<<unsupported<<" diagnostics="<<scene.diagnostics.size()<<'\n';
            for (const auto &diagnostic:scene.diagnostics) if (diagnostic.code.find("SHUTTER")!=std::string::npos || diagnostic.code=="PVZ-GDTF-DMX-PATCH-UNSUPPORTED")
                std::cout<<"SHUTTER_CORPUS_DIAGNOSTIC "<<entry.path().filename()<<" mode="<<name<<" "<<diagnostic.code<<" "<<diagnostic.message<<'\n';
            if (!scene.fixtures.empty() && !scene.shutter_bindings.empty()) for (const auto &trace:core.shutter_trace(scene.fixtures.front().fixture_id,scene.shutter_bindings.front().beam_target_id)) if (trace.active)
                std::cout<<"SHUTTER_CORPUS_SAMPLE "<<entry.path().filename()<<" mode="<<name<<" raw="<<trace.raw<<" bounds="<<trace.from<<".."<<trace.to
                    <<" Hz="<<trace.parameters.frequency<<" seconds="<<trace.parameters.duration<<" duty="<<trace.parameters.duty<<" offset="<<trace.parameters.offset<<" status="<<trace.parameters.status<<'\n';
            ++modes;
        }
    }
    std::cout<<"SHUTTER_CORPUS inspected "<<files<<" archives, "<<modes<<" modes; counts are compiled support, not hardware fidelity certification.\n";
    return files && modes?0:1;
}

// Reuse the archive probe to verify the shared function parser on a Wash with no gobo dependencies.
bool test_iris_archive() {
    Probe probe;
    const auto sample=[&](uint32_t raw) {
        probe.raw(raw);
        const auto f=probe.core.held_domain_replay();
        for (size_t j=0;j<f.descriptors.size();j+=5) if (f.descriptors[j]==int(VisualSectionType::Iris))
            return double(f.floats[f.descriptors[j+3]]);
        return -1.;
    };
    probe.compile(R"(<ChannelFunction Attribute="Dimmer"/>)",1,"","Dimmer");
    if (!verify(probe.scene.iris_bindings.empty() && sample(0)==-1,"Absent iris has no domain")) return false;
    const std::string attr=R"(<Attribute Name="Iris"/>)";
    probe.compile(R"(<ChannelFunction Attribute="Iris" PhysicalFrom="1" PhysicalTo=".11"><ChannelSet Name="Closed" DMXFrom="24/3"/></ChannelFunction>)",3,"","Iris",attr);
    if (!verify(near(sample(0),1) && near(sample(8388608),.555) && near(sample(16777215),.11),"24-bit reversed partial diameter ignores labels")) return false;
    probe.compile(R"(<ChannelFunction Attribute="Iris" PhysicalFrom="1" PhysicalTo="100"/>)",1,"","Iris",R"(<Attribute Name="Iris" PhysicalUnit="Percent"/>)");
    if (!verify(near(sample(0),.01) && near(sample(255),1),"Static authored percentage points")) return false;
    for (const std::string spec:{"PhysicalFrom=\"NaN\"","PhysicalTo=\"40\"","DMXProfile=\"Curve\""}) {
        probe.compile("<ChannelFunction Attribute=\"Iris\" "+spec+"/>",1,"","Iris",attr);
        if (!verify(near(sample(0),1) && !probe.scene.diagnostics.empty(),"Guard invalid aperture mapping")) return false;
    }
    const std::string effect=R"(<Attribute Name="IrisStrobe" MainAttribute="Iris" PhysicalUnit="Frequency"><SubPhysicalUnit Type="MinimumOpening" PhysicalUnit="Percent" PhysicalFrom="1" PhysicalTo="100"/></Attribute>)";
    probe.compile(R"(<ChannelFunction Attribute="IrisStrobe" PhysicalFrom="1" PhysicalTo="1"/>)",1,"","Iris",attr+effect);
    if (!verify(near(sample(0),.01) && near(sample(255),1),"Minimum opening interpolation and implicit duration")) return false;
    probe.compile(R"(<ChannelFunction Attribute="IrisStrobe" PhysicalFrom="1" PhysicalTo="1"><SubChannelSet SubPhysicalUnit="MinimumOpening" PhysicalFrom="0" PhysicalTo="0"/></ChannelFunction>)",1,"","Iris",attr+effect);
    if (!verify(near(sample(0),0),"Explicit zero minimum override")) return false;
    return true;
}
