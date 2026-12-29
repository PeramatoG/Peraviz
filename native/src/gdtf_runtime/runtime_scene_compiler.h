#pragma once
#include "dmx/input_mapping.h"

#include "runtime/visual_runtime_types.h"
#include "scene_model.h"
#include "gdtf_runtime/auto_span_policy.h"

namespace peraviz::gdtf_runtime {

runtime::CompiledRuntimeScene compile_runtime_scene(const std::vector<SceneModel::FixturePatch> &patches,
    const std::vector<SceneNode> &nodes, peraviz::dmx::InputMapping universe_offset,
    const RuntimeRoutingOptions &routing, FixtureTypeCache *cache);

runtime::CompiledRuntimeScene compile_runtime_scene(const SceneModel &scene, peraviz::dmx::InputMapping universe_offset,
    const RuntimeRoutingOptions &routing = {}, FixtureTypeCache *cache = nullptr);

} // namespace peraviz::gdtf_runtime
