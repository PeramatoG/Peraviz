#include "runtime/compiled_runtime_scene_codec.h"
#include "runtime/peraviz_visual_runtime.h"

#include <cmath>
#include <cstdint>
#include <iostream>
#include <vector>

// Verifies seated Gobo(n) selection emits exact indexed wheel, slot, asset, and
// dirty-only revision data.
bool test_native_seated_gobo_selection_section() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 10, 1, 10000.0, 25.0, 1.0, 20.0});
    scene.source_programs.push_back({90, CompiledSemantic::Unknown, {{10, 9, 0}}, 0, 255, 0.0, 1.0, "Gobo2", "Gobo2"});
    scene.gobo_assets.push_back({5001, 7002, 1, "gobos/star.png", "/cache/star.png", "scene_lease", 64, 64, false, true});
    scene.gobo_assets.push_back({0, 7002, 2, "", "", "open_slot", 0, 0, true, false});
    scene.gobo_bindings.push_back(
        {9001, 1, 77, 7002, 2, 90, CompiledGoboSelectionMode::SeatedStatic, {{0, 127, 1, "Star"}, {128, 255, 2, "Open"}}});
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(scene);
    std::vector<uint8_t> dmx(512, 0);
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    const SectionedVisualFrame selected = runtime.consume_latest_visual_frame();
    int32_t offset = -1;
    for (size_t index = 0; index < selected.descriptors.size(); index += kVisualSectionDescriptorStride) {
        if (selected.descriptors[index] == static_cast<int32_t>(VisualSectionType::GoboSelection))
            offset = selected.descriptors[index + 2];
    }
    if (offset < 0 || selected.integers[offset + GoboSelectionWheelId] != 7002 ||
        selected.integers[offset + GoboSelectionWheelInstanceIndex] != 2 || selected.integers[offset + GoboSelectionSlotIndex] != 1 ||
        selected.integers[offset + GoboSelectionAssetId] != 5001) {
        std::cerr << "Expected exact seated Gobo2 slot and asset identity" << std::endl;
        return false;
    }
    const uint32_t selection_mask = static_cast<uint32_t>(selected.integers[offset + GoboSelectionChangedMask]);
    if ((selection_mask & VisualChangeGobo) == 0U || (selection_mask & VisualChangeBeamTopology) == 0U) {
        std::cerr << "Expected seated gobo selection to retain topology semantics" << std::endl;
        return false;
    }
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    if (!runtime.consume_latest_visual_frame().descriptors.empty()) {
        std::cerr << "Unchanged seated gobo must not emit another row" << std::endl;
        return false;
    }
    dmx[9] = 200;
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    const SectionedVisualFrame open = runtime.consume_latest_visual_frame();
    offset = open.descriptors.empty() ? -1 : open.descriptors[2];
    if (offset < 0 || open.integers[offset + GoboSelectionSlotIndex] != 2 || open.integers[offset + GoboSelectionAssetId] != 0) {
        std::cerr << "Expected open slot to preserve exact index with asset zero" << std::endl;
        return false;
    }
    if (runtime.stats().gobo_selection_rows != 2 || runtime.stats().gobo_topology_updates != 2) {
        std::cerr << "Expected two dirty-only gobo selection updates" << std::endl;
        return false;
    }
    return true;
}

// Verifies indexed selected-gobo angles emit dirty-only parametric rows in
// physical degrees.
bool test_native_indexed_gobo_rotation_section() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 10, 1, 10000.0, 25.0, 1.0, 20.0});
    scene.source_programs.push_back({91, CompiledSemantic::Unknown, {{10, 10, 0}}, 0, 255, -180.0, 180.0, "Gobo1Pos", "Index"});
    CompiledGoboMotionBinding binding;
    binding.binding_id = 9101;
    binding.fixture_id = 1;
    binding.beam_render_target_id = 77;
    binding.wheel_id = 7001;
    binding.wheel_instance_index = 1;
    binding.source_program_id = 91;
    binding.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::Pos;
    binding.controlled_scope = peraviz::gdtf_runtime::GoboControlledScope::SelectedGobo;
    binding.physical_from = -180.0;
    binding.physical_to = 180.0;
    binding.physical_unit = "Angle";
    binding.scalar_evaluable = true;
    scene.gobo_motion_bindings.push_back(binding);
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(scene);
    std::vector<uint8_t> dmx(512, 0);
    dmx[10] = 128;
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    const SectionedVisualFrame first = runtime.consume_latest_visual_frame();
    int32_t int_offset = -1, float_offset = -1;
    for (size_t index = 0; index < first.descriptors.size(); index += kVisualSectionDescriptorStride) {
        if (first.descriptors[index] == static_cast<int32_t>(VisualSectionType::GoboRotation)) {
            int_offset = first.descriptors[index + 2];
            float_offset = first.descriptors[index + 3];
        }
    }
    if (int_offset < 0 || first.integers[int_offset + GoboRotationWheelInstanceIndex] != 1 ||
        std::abs(first.floats[float_offset + GoboRotationAuthoritativePhaseDegrees] - 0.705882f) > 0.01f)
        return false;
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    if (!runtime.consume_latest_visual_frame().descriptors.empty())
        return false;
    dmx[10] = 255;
    runtime.submit_universe_frame(10, dmx.data(), static_cast<int>(dmx.size()));
    const SectionedVisualFrame changed = runtime.consume_latest_visual_frame();
    if (changed.descriptors.empty() || runtime.stats().gobo_parametric_updates != 2 || runtime.stats().gobo_topology_updates != 0)
        return false;
    return true;
}

// Verifies v7 packed setup round-trips DPT, gobo selection, Pos, and activation
// identities.
bool test_v7_packed_runtime_scene_round_trip() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture-a", "type", "mode", 0, 1});
    scene.fixtures.push_back({2, "fixture-b", "type", "mode", 0, 101});
    scene.source_programs.push_back({10, CompiledSemantic::Pan, {{0, 0, 0}, {0, 1, 1}}, 0, 65535, -270, 270});
    scene.source_programs.push_back({11, CompiledSemantic::Tilt, {{0, 2, 0}, {0, 3, 1}}, 0, 65535, -135, 135});
    scene.source_programs.push_back({12, CompiledSemantic::Dimmer, {{0, 4, 0}}, 0, 255, 0, 1});
    scene.source_programs.push_back({13, CompiledSemantic::Zoom, {{0, 5, 0}}, 0, 255, 10, 50});
    scene.source_programs.push_back({14, CompiledSemantic::Unknown, {{0, 6, 0}}, 0, 255, 0, 1});
    scene.source_programs.push_back({15, CompiledSemantic::Unknown, {{0, 7, 0}}, 0, 255, -180, 180});
    scene.source_programs.back().activation = {peraviz::gdtf_runtime::ModeMasterTargetKind::DmxChannel, 0, 14, 128, 255, 1, {}, true, 0};
    scene.source_programs.push_back({20, CompiledSemantic::Dimmer, {{0, 104, 0}}, 0, 255, 0, 1});
    scene.properties.push_back({100, 1, 1001, 0, CompiledSemantic::Pan, {{10, 1.0}}});
    scene.properties.push_back({101, 1, 1002, 0, CompiledSemantic::Tilt, {{11, 1.0}}});
    scene.properties.push_back({102, 1, 1003, 2001, CompiledSemantic::Dimmer, {{12, 1.0}}});
    scene.properties.push_back({103, 1, 1004, 2001, CompiledSemantic::Zoom, {{13, 1.0}}});
    scene.properties.push_back({200, 2, 2003, 3001, CompiledSemantic::Dimmer, {{20, 1.0}}});
    scene.gobo_bindings.push_back({300, 1, 2001, 7001, 1, 14, CompiledGoboSelectionMode::SeatedStatic, {{0, 255, 1}}});
    CompiledGoboMotionBinding motion;
    motion.binding_id = 301;
    motion.fixture_id = 1;
    motion.beam_render_target_id = 2001;
    motion.wheel_id = 7001;
    motion.wheel_instance_index = 1;
    motion.source_program_id = 15;
    motion.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::Pos;
    motion.controlled_scope = peraviz::gdtf_runtime::GoboControlledScope::SelectedGobo;
    motion.physical_from = -180;
    motion.physical_to = 180;
    motion.physical_unit = "Angle";
    motion.scalar_evaluable = true;
    scene.gobo_motion_bindings.push_back(motion);
    const PackedCompiledRuntimeScene packed = encode_compiled_runtime_scene(scene);
    const CompiledRuntimeSceneDecodeResult decoded = decode_compiled_runtime_scene(packed.integers, packed.floats);
    if (!decoded.valid || decoded.consumed_integers != packed.integers.size() || decoded.scene.fixtures.size() != 2 ||
        decoded.scene.source_programs.size() != scene.source_programs.size() ||
        decoded.scene.properties.size() != scene.properties.size() || decoded.scene.gobo_bindings.size() != 1 ||
        decoded.scene.gobo_motion_bindings.size() != 1)
        return false;
    for (size_t index = 0; index < scene.source_programs.size(); ++index) {
        const auto &expected = scene.source_programs[index];
        const auto &actual = decoded.scene.source_programs[index];
        if (actual.program_id != expected.program_id || actual.sources.size() != expected.sources.size())
            return false;
        for (size_t source = 0; source < expected.sources.size(); ++source)
            if (actual.sources[source].universe_id != expected.sources[source].universe_id ||
                actual.sources[source].address != expected.sources[source].address ||
                actual.sources[source].byte_order != expected.sources[source].byte_order)
                return false;
    }
    if (decoded.scene.source_programs[5].activation.master_program_id != 14 || decoded.scene.properties[0].component_id != 1001 ||
        decoded.scene.properties[2].render_target_id != 2001)
        return false;
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(decoded.scene);
    std::vector<uint8_t> dmx(512, 0);
    dmx[6] = 200;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    runtime.consume_latest_visual_frame();
    dmx[0] = 255;
    dmx[1] = 255;
    dmx[2] = 128;
    dmx[4] = 255;
    dmx[5] = 255;
    dmx[7] = 255;
    dmx[104] = 255;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    const SectionedVisualFrame frame = runtime.consume_latest_visual_frame();
    bool transform = false, intensity = false, optics = false, rotation = false;
    bool fixture_a_intensity = false, fixture_b_intensity = false;
    for (size_t x = 0; x < frame.descriptors.size(); x += kVisualSectionDescriptorStride) {
        const auto type = static_cast<VisualSectionType>(frame.descriptors[x]);
        transform |= type == VisualSectionType::GeometryTransform;
        intensity |= type == VisualSectionType::EmitterIntensity;
        optics |= type == VisualSectionType::BeamOptics;
        rotation |= type == VisualSectionType::GoboRotation;
        if (type == VisualSectionType::EmitterIntensity) {
            const int32_t rows = frame.descriptors[x + 1], offset = frame.descriptors[x + 2];
            for (int32_t row = 0; row < rows; ++row) {
                const int32_t target = frame.integers[static_cast<size_t>(offset + row * 3 + EmitterIntensityTargetId)];
                fixture_a_intensity |= target == 2001;
                fixture_b_intensity |= target == 3001;
            }
        }
    }
    std::vector<int32_t> truncated = packed.integers;
    truncated.pop_back();
    return transform && intensity && optics && rotation && fixture_a_intensity && fixture_b_intensity &&
           !decode_compiled_runtime_scene(truncated, packed.floats).valid;
}

// Verifies master-only transitions activate, suppress, and reassert indexed Pos
// rows.
bool test_native_gobo_pos_mode_master_transitions() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 0, 1});
    CompiledDmxSourceProgram master{40, CompiledSemantic::Unknown, {{0, 0, 0}}, 0, 255, 0, 1};
    CompiledDmxSourceProgram pos{41, CompiledSemantic::Unknown, {{0, 1, 0}}, 0, 255, -180, 180};
    pos.activation = {peraviz::gdtf_runtime::ModeMasterTargetKind::DmxChannel, 0, 40, 128, 255, 1, {}, true, 0};
    scene.source_programs = {master, pos};
    CompiledGoboMotionBinding binding;
    binding.binding_id = 42;
    binding.fixture_id = 1;
    binding.beam_render_target_id = 77;
    binding.wheel_id = 7;
    binding.wheel_instance_index = 1;
    binding.source_program_id = 41;
    binding.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::Pos;
    binding.controlled_scope = peraviz::gdtf_runtime::GoboControlledScope::SelectedGobo;
    binding.physical_from = -180;
    binding.physical_to = 180;
    binding.physical_unit = "Angle";
    binding.scalar_evaluable = true;
    scene.gobo_motion_bindings.push_back(binding);
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(scene);
    std::vector<uint8_t> dmx(512, 0);
    dmx[1] = 200;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    if (!runtime.consume_latest_visual_frame().descriptors.empty())
        return false;
    dmx[0] = 200;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    if (runtime.consume_latest_visual_frame().descriptors.empty())
        return false;
    dmx[0] = 0;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    const SectionedVisualFrame held = runtime.consume_latest_visual_frame();
    if (held.descriptors.empty() || held.integers[GoboRotationModeField] != static_cast<int32_t>(GoboRotationMode::Hold))
        return false;
    dmx[0] = 200;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    return !runtime.consume_latest_visual_frame().descriptors.empty() && runtime.stats().gobo_parametric_updates == 3;
}
// Verifies signed continuous speed changes preserve the authoritative phase and emit dirty-only commands.
bool test_native_continuous_gobo_rotation_section() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 10, 1});
    scene.source_programs.push_back({92, CompiledSemantic::Unknown, {{10, 11, 0}}, 0, 255, -90.0, 90.0, "Gobo1PosRotate", "Rotate"});
    CompiledGoboMotionBinding binding;
    binding.binding_id = 9201; binding.fixture_id = 1; binding.beam_render_target_id = 77; binding.wheel_id = 7001;
    binding.wheel_instance_index = 1; binding.source_program_id = 92; binding.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::PosRotate;
    binding.controlled_scope = peraviz::gdtf_runtime::GoboControlledScope::SelectedGobo; binding.physical_from = -90.0; binding.physical_to = 90.0;
    binding.physical_unit = "AngularSpeed"; binding.scalar_evaluable = true; scene.gobo_motion_bindings.push_back(binding);
    PeravizVisualRuntimeCore runtime; runtime.install_compiled_scene(scene); runtime.set_runtime_now_seconds_for_testing(10.0);
    std::vector<uint8_t> dmx(512, 0); dmx[11] = 255; runtime.submit_universe_frame(10, dmx.data(), 512);
    SectionedVisualFrame first = runtime.consume_latest_visual_frame();
    if (first.descriptors.empty() || first.integers[GoboRotationModeField] != static_cast<int32_t>(GoboRotationMode::Continuous) ||
        std::abs(first.floats[GoboRotationAngularVelocityDegreesPerSecond] - 90.0f) > 0.01f) return false;
    runtime.set_runtime_now_seconds_for_testing(12.0); dmx[11] = 0; runtime.submit_universe_frame(10, dmx.data(), 512);
    SectionedVisualFrame reversed = runtime.consume_latest_visual_frame();
    if (reversed.descriptors.empty() || std::abs(reversed.floats[GoboRotationAuthoritativePhaseDegrees] - 180.0f) > 0.01f ||
        std::abs(reversed.floats[GoboRotationAngularVelocityDegreesPerSecond] + 90.0f) > 0.01f) return false;
    runtime.submit_universe_frame(10, dmx.data(), 512);
    if (!runtime.consume_latest_visual_frame().descriptors.empty()) return false;
    auto next_mode = scene;
    next_mode.source_programs[0].program_id = 123;
    next_mode.gobo_motion_bindings[0].source_program_id = 123;
    next_mode.gobo_motion_bindings[0].binding_id = 456;
    PeravizVisualRuntimeCore mode_runtime;
    mode_runtime.install_compiled_scene(next_mode);
    mode_runtime.inherit_mode_input(runtime, 1, next_mode, true);
    const auto replayed = mode_runtime.consume_latest_visual_frame();
    if (replayed.descriptors.empty() ||
        std::abs(replayed.floats[GoboRotationAuthoritativePhaseDegrees] - 180.0f) > 0.01f ||
        std::abs(replayed.floats[GoboRotationAngularVelocityDegreesPerSecond] + 90.0f) > 0.01f) return false;
    PeravizVisualRuntimeCore alternate_geometry;
    alternate_geometry.install_compiled_scene(next_mode);
    alternate_geometry.inherit_mode_input(runtime, 1, next_mode, false);
    const auto restarted = alternate_geometry.consume_latest_visual_frame();
    if (restarted.descriptors.empty() ||
        std::abs(restarted.floats[GoboRotationAuthoritativePhaseDegrees]) > 0.01f) return false;
    // A routing-only transaction retains the running oscillator and its clock, including held input.
    scene.source_programs[0].sources[0].address = 100;
    if (!runtime.replace_routes(scene)) return false;
    runtime.set_runtime_now_seconds_for_testing(13.0);
    runtime.consume_latest_visual_frame();
    runtime.set_runtime_now_seconds_for_testing(14.0);
    dmx[100] = 255;
    runtime.submit_universe_frame(10, dmx.data(), 512);
    const auto repatched = runtime.consume_latest_visual_frame();
    return !repatched.descriptors.empty() && std::abs(repatched.floats[GoboRotationAuthoritativePhaseDegrees]) < 0.01f &&
        std::abs(repatched.floats[GoboRotationAngularVelocityDegreesPerSecond] - 90.0f) < 0.01f;
}

// Verifies simultaneous Pos and PosRotate contributions are independent of hashed binding-ID ordering.
bool test_eight_fixture_physical_gobo_rotation_ownership() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    std::vector<uint8_t> dmx(512, 0);
    for (int fixture = 0; fixture < 8; ++fixture) {
        const int32_t fixture_id = fixture + 1;
        const int32_t target_id = 1000 + fixture;
        const int32_t pos_program_id = 2000 + fixture * 2;
        const int32_t rotate_program_id = pos_program_id + 1;
        const int pos_offset = fixture * 2;
        const int rotate_offset = pos_offset + 1;
        scene.fixtures.push_back({fixture_id, "fixture-" + std::to_string(fixture), "type", "mode", 0, fixture * 10 + 1});
        scene.source_programs.push_back({pos_program_id, CompiledSemantic::Unknown, {{0, pos_offset, 0}}, 0, 255, 30.0, 30.0, "Gobo1Pos", "Position"});
        scene.source_programs.push_back({rotate_program_id, CompiledSemantic::Unknown, {{0, rotate_offset, 0}}, 0, 255, 45.0, 90.0, "Gobo1PosRotate", "Rotate"});
        CompiledGoboMotionBinding pos;
        pos.binding_id = fixture % 2 == 0 ? 9000 + fixture : 1000 + fixture;
        pos.fixture_id = fixture_id; pos.beam_render_target_id = target_id; pos.wheel_id = 71; pos.wheel_instance_index = 1;
        pos.source_program_id = pos_program_id; pos.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::Pos;
        pos.controlled_scope = peraviz::gdtf_runtime::GoboControlledScope::SelectedGobo; pos.physical_from = 30.0; pos.physical_to = 30.0; pos.physical_unit = "Angle"; pos.scalar_evaluable = true;
        CompiledGoboMotionBinding rotate = pos;
        rotate.binding_id = fixture % 2 == 0 ? 1000 + fixture : 9000 + fixture;
        rotate.source_program_id = rotate_program_id; rotate.semantic_kind = peraviz::gdtf_runtime::GoboSemanticKind::PosRotate;
        rotate.physical_from = 45.0; rotate.physical_to = 90.0; rotate.physical_unit = "AngularSpeed";
        scene.gobo_motion_bindings.push_back(pos);
        scene.gobo_motion_bindings.push_back(rotate);
    }
    scene.source_programs.push_back({9999, CompiledSemantic::Unknown, {{0, 0, 0}}, 0, 255, 150.0, 150.0, "Gobo1Pos", "AmbiguousPosition"});
    CompiledGoboMotionBinding ambiguous_pos = scene.gobo_motion_bindings.front();
    ambiguous_pos.binding_id = 1;
    ambiguous_pos.source_program_id = 9999;
    ambiguous_pos.physical_from = 150.0;
    ambiguous_pos.physical_to = 150.0;
    scene.gobo_motion_bindings.push_back(ambiguous_pos);
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(scene);
    runtime.set_runtime_now_seconds_for_testing(1.0);
    runtime.submit_universe_frame(0, dmx.data(), 512);
    SectionedVisualFrame first = runtime.consume_latest_visual_frame();
    int32_t row_count = 0, int_offset = 0, float_offset = 0;
    for (size_t index = 0; index < first.descriptors.size(); index += kVisualSectionDescriptorStride) {
        if (first.descriptors[index] != static_cast<int32_t>(VisualSectionType::GoboRotation)) continue;
        row_count = first.descriptors[index + 1]; int_offset = first.descriptors[index + 2]; float_offset = first.descriptors[index + 3];
    }
    if (row_count != 8) return false;
    for (int row = 0; row < row_count; ++row) {
        if (first.integers[int_offset + row * 7 + GoboRotationModeField] != static_cast<int32_t>(GoboRotationMode::Continuous)) return false;
        if (std::abs(first.floats[float_offset + row * 3 + GoboRotationAngularVelocityDegreesPerSecond] - 45.0f) > 0.01f) return false;
    }
    runtime.set_runtime_now_seconds_for_testing(3.0);
    for (int fixture = 0; fixture < 8; ++fixture) dmx[fixture * 2 + 1] = 255;
    runtime.submit_universe_frame(0, dmx.data(), 512);
    SectionedVisualFrame changed = runtime.consume_latest_visual_frame();
    row_count = 0;
    for (size_t index = 0; index < changed.descriptors.size(); index += kVisualSectionDescriptorStride) {
        if (changed.descriptors[index] == static_cast<int32_t>(VisualSectionType::GoboRotation)) row_count = changed.descriptors[index + 1];
    }
    return row_count == 8 && runtime.stats().simultaneous_gobo_pos_posrotate_layers == 16 && runtime.stats().ambiguous_gobo_pos_layers == 2;
}

// Verifies selection deduplication follows the physical layer across alternating ChannelFunctions.
bool test_physical_gobo_selection_clear_reapply_cycles() {
    using namespace peraviz::runtime;
    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1, "fixture", "type", "mode", 0, 1});
    scene.source_programs.push_back({3001, CompiledSemantic::Unknown, {{0, 20, 0}}, 128, 255, 0, 1, "Gobo1", "Visible"});
    scene.source_programs.push_back({3002, CompiledSemantic::Unknown, {{0, 20, 0}}, 0, 127, 0, 1, "Gobo1", "Open"});
    scene.gobo_assets.push_back({501, 71, 1, "gobo.png", "gobo.png", "test", 8, 8, false, true});
    scene.gobo_assets.push_back({0, 71, 2, "", "", "test", 0, 0, true, false});
    scene.gobo_bindings.push_back({4001, 1, 100, 71, 1, 3001, CompiledGoboSelectionMode::SeatedStatic, {{128, 255, 1, "Visible"}}});
    scene.gobo_bindings.push_back({4002, 1, 100, 71, 1, 3002, CompiledGoboSelectionMode::SeatedStatic, {{0, 127, 2, "Open"}}});
    PeravizVisualRuntimeCore runtime;
    runtime.install_compiled_scene(scene);
    std::vector<uint8_t> dmx(512, 0);
    const int values[] = {200, 0, 200, 0, 200};
    int emitted = 0;
    for (int value : values) {
        dmx[20] = static_cast<uint8_t>(value);
        runtime.submit_universe_frame(0, dmx.data(), 512);
        const SectionedVisualFrame frame = runtime.consume_latest_visual_frame();
        for (size_t index = 0; index < frame.descriptors.size(); index += kVisualSectionDescriptorStride) {
            if (frame.descriptors[index] == static_cast<int32_t>(VisualSectionType::GoboSelection)) emitted += frame.descriptors[index + 1];
        }
    }
    runtime.submit_universe_frame(0, dmx.data(), 512);
    const bool unchanged_dirty_free = runtime.consume_latest_visual_frame().descriptors.empty();
    if (emitted != 5 || runtime.stats().gobo_selection_rows != 5 || !unchanged_dirty_free) return false;

    // Drop the explicit Open function. Exercise both seated and motorized
    // selection when the channel switches to an unrelated function.
    scene.gobo_bindings.pop_back();
    for (double fade : {0., 0.5}) {
        scene.gobo_bindings.front().fade = fade;
        PeravizVisualRuntimeCore core;
        core.install_compiled_scene(scene);
        for (int value : {200, 0, 200, 0}) {
            dmx[20] = static_cast<uint8_t>(value);
            core.submit_universe_frame(0, dmx.data(), 512);
            const auto update = core.consume_latest_visual_frame();
            const auto held = core.held_domain_replay();
            for (const auto *frame : {&update, &held}) {
                if (frame->integers.size() != 9 || frame->integers[5] != (value ? 501 : 0)) return false;
            }
            if (core.wheels_moving() || !core.consume_latest_visual_frame().descriptors.empty()) return false;
        }
    }
    return true;
}

// Exercise the same numeric transport used in production, including the packed
// 16-bit function ranges and elapsed-time updates without fresh source bytes.
bool test_gobo_passage_transport() {
    using namespace peraviz::runtime;
    using Kind=peraviz::gdtf_runtime::GoboSemanticKind;
    const auto near=[](double a,double b){return std::abs(a-b)<1e-5;};
    GoboOscillator shake;
    shake.set(0,1,20);
    if (!near(shake.displacement(.25),.2)) return false;
    shake.set(.25,2,.2);
    if (!near(shake.displacement(.25),.002) || !near(shake.displacement(.5),-.002)) return false;
    shake.set(.5,0,20);
    if (shake.moving() || shake.displacement(.75)!=0) return false;
    shake.set(.75,5,0);
    if (shake.moving() || GoboTransport::sub({},.25,20)!=20) return false;

    CompiledRuntimeScene scene;
    scene.fixtures.push_back({1,"head","lab","mode",0,1});
    scene.source_programs.push_back({3,CompiledSemantic::Unknown,{{0,0,0},{0,1,1}},0,65535});
    for (int i=1;i<=4;++i) scene.gobo_assets.push_back({0,5,i});
    CompiledGoboMotionBinding b;
    b.fixture_id=1; b.beam_render_target_id=17; b.wheel_instance_index=1;
    b.source_program_id=3; b.binding_id=1; b.wheel_id=5;
    b.scalar_evaluable=true; b.semantic_kind=Kind::WheelSpin;
    b.channel_sets={{0,32767,0,"",90,-90},{32768,65535,0,"",0,0}};
    scene.gobo_motion_bindings.push_back(b);
    const auto packed=encode_compiled_runtime_scene(scene);
    const auto decoded=decode_compiled_runtime_scene(packed.integers,packed.floats);
    if (!decoded.valid || decoded.scene.gobo_motion_bindings.front().channel_sets.size()!=2) return false;
    PeravizVisualRuntimeCore core;
    core.install_compiled_scene(decoded.scene);
    std::array<uint8_t,512> data{};
    const auto tick=[&](double now,int value) {
        core.set_runtime_now_seconds_for_testing(now);
        if (value>=0) {
            data[0]=uint8_t(value>>8); data[1]=uint8_t(value);
            core.submit_universe_frame(0,data.data(),512);
        }
        return core.consume_latest_visual_frame();
    };
    auto start=tick(0,0);
    if (start.descriptors.empty() || start.descriptors[0]!=17 || start.floats[1]!=270) return false;
    auto half=tick(.5,-1);
    if (half.floats.empty() || !near(half.floats[0],.5)) return false;
    tick(.5,32767);
    auto wrap=tick(1.25,-1);
    if (wrap.integers.size()!=9 || wrap.integers[4]!=4 || !near(wrap.floats[0],.75)) return false;
    tick(1.25,32768);
    if (core.wheels_moving() || !tick(2,-1).descriptors.empty()) return false;
    auto held=core.held_domain_replay();
    if (held.floats.empty() || !near(held.floats.back(),0) || !near(held.floats[0],.75)) return false;
    tick(2,1);
    auto fine=tick(2.5,-1);
    if (fine.floats.empty() || !near(fine.floats[0],.25-1./32767)) return false;

    GoboTransport stage;
    EvaluatedGoboScalar v;
    b.semantic_kind=Kind::WheelIndex;
    b.physical_to=360; b.fade=1; b.acceleration=.2;
    stage.command(b,v,4,0,0);
    v.physical_value=180;
    stage.command(b,v,4,1,.5);
    stage.motor.advance(1.3);
    if (!near(stage.motor.wrapped(),1) || !stage.moving()) return false;
    v.physical_value=360;
    stage.command(b,v,4,1.3,1);
    stage.motor.advance(2);
    if (!near(stage.motor.wrapped(),0) || stage.moving()) return false;
    b.semantic_kind=Kind::WheelRandom; b.binding_id=4; b.fade=0;
    v.physical_value=3;
    GoboTransport other,copy;
    stage.command(b,v,4,2,0);
    copy.command(b,v,4,2,0);
    b.beam_render_target_id++;
    other.command(b,v,4,2,0);
    bool different=false,open=false;
    for (int i=0;i<60;++i) {
        const double now=2+i*.125;
        stage.motor.advance(now);
        copy.motor.advance(now);
        other.motor.advance(now);
        if (stage.motor.position!=copy.motor.position) return false;
        different|=stage.motor.position!=other.motor.position;
        open|=stage.motor.position==0;
    }
    stage.motor.advance(1e6);
    return different && open && stage.motor.next_pick>1e6;
}
