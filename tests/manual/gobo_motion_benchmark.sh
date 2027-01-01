#!/usr/bin/env bash
set -eu
src="${1:-native/src}"
out="$(mktemp -d)"
trap 'rm -f "$out/bench"; rmdir "$out"' EXIT
extra=()
if [[ -f "$src/runtime/visual_runtime_iris.cpp" ]]; then extra+=("$src/runtime/visual_runtime_iris.cpp"); fi
g++ "${extra[@]}" -std=c++17 -O2 -pthread -ffunction-sections -fdata-sections -Wl,--gc-sections -I"$src" \
    "${2:-tests/manual/gobo_motion_benchmark.cpp}" \
    "$src"/runtime/{color_science,compiled_evaluation_plan,gobo_motion_evaluator,native_worker_pool,parallel_evaluation_prefetch,peraviz_visual_runtime,visual_frame_schema,visual_runtime_activation,visual_runtime_evaluation,visual_runtime_install,visual_runtime_inversion,visual_runtime_plan,visual_runtime_replay,visual_runtime_shutter,wheel_runtime_core}.cpp -o "$out/bench"
"$out/bench"
