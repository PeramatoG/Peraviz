#!/usr/bin/env bash
set -euo pipefail

mode="${1:?expected headless or forward_plus}"
package="$(realpath -e -- "${2:?expected exported executable or AppImage}")"
log="$(realpath -m -- "${3:?expected output log}")"
runtime="$(mktemp -d)"
trap 'rm -rf -- "$runtime"' EXIT
cd "$runtime"
export HOME="$runtime/home"
export XDG_DATA_HOME="$HOME/.local/share" XDG_CONFIG_HOME="$HOME/.config" XDG_CACHE_HOME="$HOME/.cache"
export XDG_RUNTIME_DIR="$runtime/run"
mkdir -p "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME"
install -d -m700 "$XDG_RUNTIME_DIR"
export APPIMAGE_EXTRACT_AND_RUN=1

case "$mode" in
    headless)
        timeout --signal=INT --kill-after=10s 60s "$package" --headless --audio-driver Dummy \
            --rendering-method gl_compatibility --quit-after 12 2>&1 | tee "$log"
        grep -q 'Viewer ready; renderer=gl_compatibility driver=opengl3' "$log"
        ;;
    forward_plus)
        icd="${VK_DRIVER_FILES:-$(find /usr/share/vulkan/icd.d -maxdepth 1 -name 'lvp_icd*.json' -print -quit)}"
        test -s "$icd" || { echo "Mesa lavapipe Vulkan ICD unavailable" >&2; exit 1; }
        export VK_DRIVER_FILES="$icd"
        # Jammy's Vulkan loader also recognizes the older environment name.
        export VK_ICD_FILENAMES="$icd"
        timeout --signal=INT --kill-after=10s 180s \
            xvfb-run -a -s '-screen 0 1600x900x24' "$package" --audio-driver Dummy \
            --rendering-method forward_plus --rendering-driver vulkan -- --peraviz-package-smoke \
            2>&1 | tee "$log"
        grep -q 'Viewer ready; renderer=forward_plus driver=vulkan' "$log"
        grep -q '^\[PeravizPackage\] rendered Clay, Custom Footprint' "$log"
        ;;
    *) echo "Unknown smoke mode: $mode" >&2; exit 2 ;;
esac
if grep -Eqi '(^|[[:space:]])(SCRIPT ERROR:|ERROR:)|Failed to (load script|compile shader)|GDExtension dynamic library not found' "$log"; then
    echo "Packaged application reported a script, shader or resource error." >&2
    exit 1
fi
