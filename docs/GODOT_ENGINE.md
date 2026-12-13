# Godot baseline and upgrades

[`native/cmake/GodotCompatibility.cmake`](../native/cmake/GodotCompatibility.cmake) selects the official stable editor, the target GDExtension API, the minimum runtime accepted by the extension and the immutable `godot-cpp` commit. CI and the Windows, Linux and macOS packaging workflows derive the release URL, distribution names and template version from this contract. The compatibility checker also verifies the editor and extension declarations required by Godot.

The Godot 4.8 stable migration uses the 4.8 GDExtension API and minimum. The pinned `godot-cpp` commit `7d69bf214ce5f4bd2a75ce9047f606bdd536e679` contains the extension API generated from the official Godot 4.8 stable source. The previous baseline used Godot 4.7.1 with the 4.7 API and minimum. Historical measurements retain their original engine and driver versions. [Godot 4.8 release](https://github.com/godotengine/godot/releases/tag/4.8-stable) · [Migration guide](https://docs.godotengine.org/en/4.8/tutorials/migrating/upgrading_to_godot_4.8.html) · [Binding sync commit](https://github.com/godotengine/godot-cpp/commit/7d69bf214ce5f4bd2a75ce9047f606bdd536e679)

## Upgrade procedure

1. Review the stable release and migration guide. Select a binding API and a revision that provides that API. Set the minimum deliberately based on compatibility.
2. Update the CMake contract, `project.godot` feature, `peraviz.gdextension` minimum and README declarations. Run `python3 .github/scripts/validate_godot_compatibility.py` and verify the editor using its `--verify-engine` mode.
3. Rebuild the extension and run native and GDScript suites, class registration and the clean-runtime startup and scene lifecycle checks. Review the engine changes that affect Godot-facing bindings, scene resources and main-thread mutation. Check that clean imports preserve tracked resource metadata.
4. Run all platform package workflows with matching official export templates. Verify shader inclusion, native library staging and exported startup. Compare representative rendering and scene interaction with matching assets and settings, identifying the renderer and hardware used.

## Godot 4.8 migration notes

- Peraviz disables the engine's new fullscreen shortcut and continues to own F11 and Alt+Enter, including restoration of the previous window mode.
- The new post-transparent depth resolve described in the migration guide applies to compositor effects that request resolved depth. The beam, footprint and technical edge shaders sample the viewport depth texture through their existing shader uniforms.
- Godot 4.8's macOS template archive provides an ARM64 executable directly. The package workflow continues to check the exported app and extension architecture. The macOS texture import override, Windows console wrapper and lazy startup resource loading retain their existing jobs.
- Possible follow-up work includes evaluating mipmap streaming for large imported scenes, alpha coverage for cutout textures, multi-bounce ambient occlusion and contact shadows for technical views, and non-allocating physics queries for picking. Evaluate each against visual fidelity and performance on supported hardware.

Peraviz follows recent stable Godot releases and supports older engines when a project requirement calls for it. Prefer documented APIs and capability detection where it helps. Validate a new baseline before adoption, keeping Godot, Peraviz, MVR and GDTF versions independent.
