# macOS 26 ARM64 app and DMG (experimental)

Peraviz builds a **native Apple Silicon ARM64** application on GitHub Actions `macos-26`, following Perastage's supported macOS runner. There is **no macOS 15 CI job**.

## Workflow

The separate [macOS 26 workflow](../.github/workflows/package-macos26.yml):

1. Uses the same pinned vcpkg revision as the Windows and Linux packaging jobs, with the native `arm64-osx` triplet and macOS 13 minimum for the native binary.
2. Compiles `bin/libperaviz_native.dylib` with CMake in Release mode and validates its ARM64 Mach-O architecture.
3. Downloads the pinned editor and matching official export templates. The archive provides a dedicated ARM64 executable for the export preset.
4. Exports the `macOS ARM64` preset and checks the actual app bundle, project PCK, embedded native GDExtension, version and bundle identifier.
5. Copies project licensing notices, signs the full app ad hoc and tests it **headlessly on a macOS ARM64 runner**, requiring the normal splash-to-Viewer transition.
6. Builds and mounts a `.dmg`, verifies its bundle signature, and uploads a portable `.app.zip` and DMG to GitHub Actions.

The app icon comes from `assets/icons/app/peraviz_app.icns`. The current provisional reverse-DNS bundle identifier is `org.peramato.peraviz`, which should be confirmed before a stable release. The macOS export uses Godot's `Contents/Frameworks` layout for the native GDExtension. Do not copy the dylib into a different path without checking the actual Godot export mapping.

All packages are experimental and unsigned with an Apple Developer ID. **Ad-hoc signatures are not notarization.** A downloaded app can be blocked by Gatekeeper on another Mac, and that is expected until a real Developer ID and Apple notarization are integrated through protected credentials.

The CI smoke test cannot establish correct GPU-driven rendering on real Apple Silicon, import of substantial MVR/GDTF projects, Art-Net reception, Finder file associations, or macOS security prompts. These require interactive testing on a physical Mac.

## Download

After the workflow passes, open **Actions > macOS 26 ARM64 DMG (experimental)**, choose the successful run, and download the DMG/ZIP artifact.

The workflow names its files:

- `Peraviz-<VERSION>-macOS26-arm64.dmg`
- `Peraviz-<VERSION>-macOS26-arm64-app.zip`

This is **not a Universal 2 build**: the official Godot export is restricted to ARM64 and the GDExtension is also ARM64. Intel Macs are outside this first workflow. Using macOS 26 as the build runner does not mean the minimum runtime is macOS 26; the export preset currently specifies macOS 13 as its minimum ARM64 target.

## Before public release

Confirm the actual minimum supported macOS version, a unique bundle identifier, notarized Developer ID signing, project file association behavior, Art-Net network permissions and interactive Vulkan/Metal rendering on physical Apple Silicon. Keep the final release packaging separate from the experimental Action until those conditions are met.
