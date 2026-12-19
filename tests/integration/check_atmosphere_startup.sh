#!/usr/bin/env bash
# Run with a graphical Vulkan display and the built Linux extension in bin/.
set -euo pipefail
cd "$(dirname "$0")/../.."
godot="$(command -v "${1:-godot}")"
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
export XDG_DATA_HOME="$scratch/data" XDG_CACHE_HOME="$scratch/cache" XDG_CONFIG_HOME="$scratch/config"
project="$scratch/project"
mkdir -p "$project"
cp -R assets scripts resources bin packaging VERSION *.tscn *.gdextension* icon.svg* project.godot "$project/"
run_stage() {
    local stage="$1"
    shift
    "$godot" --path "$project" --audio-driver Dummy "$@" 2>&1 | tee "$scratch/$stage.log"
    if grep -Eq 'SCRIPT ERROR:|ERROR:' "$scratch/$stage.log"; then
        echo "Unexpected Godot error during $stage" >&2
        exit 1
    fi
}
run_stage import --headless --import
run_stage editor --editor --rendering-method forward_plus --quit-after 80
for stage in cold warm; do
    run_stage "$stage" --rendering-method forward_plus --quit-after 80
    grep -Fq 'Viewer ready; renderer=forward_plus' "$scratch/$stage.log"
done
