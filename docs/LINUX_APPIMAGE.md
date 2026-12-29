# Linux AppImage (experimental)

The Peraviz Linux packaging workflow follows the [Perastage AppImage pipeline](https://github.com/PeramatoG/Perastage/blob/main/.github/workflows/linux-installer.yml) but uses the pinned Godot Linux export templates and the Peraviz GDExtension.

## Scope

- Linux x86_64 only. The Windows installer remains a separate workflow.
- Builds within an Ubuntu 22.04 container on an Actions runner to match Perastage's conservative compatibility target.
- Reuses Perastage's ELF ceilings: GLIBC 2.35, GLIBCXX 3.4.30, CXXABI 1.3.13.
- Pins vcpkg to the same revision as Peraviz's Linux CI and both Godot editor and templates to the [engine contract](GODOT_ENGINE.md).
- Uses the pinned, SHA-256-verified linuxdeploy and appimagetool releases from Perastage.
- Uploads an experimental AppImage to GitHub Actions as an artifact, not a public GitHub Release.
- Uses the existing 512px Linux icon from assets/icons/app/linux/hicolor/512x512/apps/peraviz_app.png.

## AppDir and export contract

Godot exports the Linux x86_64 preset with a separate PCK. The packaged tree looks like this:

    Peraviz.AppDir/
      AppRun
      Peraviz.desktop
      Peraviz.png
      usr/
        bin/
          Peraviz
          Peraviz.pck
          bin/libperaviz_native.so
        lib/
          [third-party runtime dependencies supplied by linuxdeploy]

The Linux .gdextension entry references res://bin/libperaviz_native.so. The workflow compiles this exact native Release .so, stages it alongside the export at the expected relative location, and checks its contents against the build artifact. Windows DLLs and local Debug binaries cannot be substituted.

## Continuous integration checks

After merging, run Actions > Linux AppImage (experimental) > Run workflow. The action also executes automatically on its own PR.

1. Compile native C++ Release on Ubuntu 22.04 and audit missing dependencies.
2. Use matching Godot Linux export templates to export the game and its PCK.
3. Stage the native sidecar and build the AppDir.
4. Bundle external shared libraries using the pinned upstream utilities.
5. Extract the final AppImage and audit its files and ELF ABI compatibility.
6. Run startup smoke tests using the actual final AppImage, both headless and under Xvfb/Mesa. The splash must hand off to the Viewer.
7. Upload AppImage and logs. Logs are retained even on failure.

The Xvfb check establishes software Vulkan startup and rendering. Physical GPU compatibility, large real MVR/GDTF workloads and Art-Net reception require separate validation.

## Linux manual test

    chmod +x Peraviz-0.1.0-x86_64.AppImage
    ./Peraviz-0.1.0-x86_64.AppImage

If FUSE is unavailable:

    APPIMAGE_EXTRACT_AND_RUN=1 ./Peraviz-0.1.0-x86_64.AppImage

Before a public release, validate startup, real MVR/GDTF imports, playback, DMX/Art-Net, project save and re-open, and shutdown on at least two Linux distributions with actual GPUs.

## Platform roadmap

Windows x64, Linux x86_64, and supported modern macOS targets can share consistent versioning, branding, and publishing conventions. Keep their native builds separate and independently testable. Do **not** add macOS 15 to the new distribution matrix. Other Linux package formats and signing remain future work.

## Godot 4.7.1 startup investigation

In Actions run 47052790378, the pack and ABI checks passed and the headless
Compatibility Viewer started. The X11 Vulkan launch rejected the GDScript
preloads for Custom Footprint and Technical Clay. The same shader preload
errors also occurred in run 46975075051, before atmospheric PR1.
[PR1 job log](https://github.com/PeramatoG/Peraviz/actions/runs/47052790378/job/144068632559)
[Earlier job log](https://github.com/PeramatoG/Peraviz/actions/runs/46975075051/job/143800131498)

The Godot 4.7.1 release template reproduced the failure with only the
exported executable, matching PCK and native sidecar under X11/Vulkan,
from an external working directory. Verbose output found the shader
dependencies in the pack. Warming the two reported shaders while retaining
the background scene load still failed and exposed a preload error for a
third shader. Acquiring the Viewer on the main thread resolved both shader
preloads and allowed normal Viewer initialization. The failure is specific
to the tested threaded loading route for exported GDScript. Headless starts
already used the main-thread route. Exported graphical builds now acquire the
scene after the initial splash draw from that same route. Source project
execution retains its threaded load. The pinned-engine preload code reports
this error when an existing named resource resolves to a null reference.
The deeper engine implementation failure has no confirmed upstream issue.
[Godot 4.7.1 preload analyzer](https://github.com/godotengine/godot/blob/a13da4feb8d8aefc283c3763d33a2f170a18d541/modules/gdscript/gdscript_analyzer.cpp#L4744-L4775)

The workflow validates the precise checkout path before adding it to Git
safe directories, then verifies HEAD against the workflow SHA. It inspects
the PCK directory and checks the packed shaders, includes and density
volumes against their source bytes. The extracted AppImage PCK must match
the exported PCK. The graphical smoke command exercises the actual native
presentation class and renders and compares pixels for Technical Clay, a
Custom Footprint, ordinary and depth-enabled shafts, and both density
volumes. It runs from an empty directory with isolated XDG paths. The
workflow retains an ABI-checked experimental artifact and separately labels
the artifact that passes graphics validation.

After exporting and staging the separate Linux executable, use these
commands on a machine with Xvfb and lavapipe. The same smoke script accepts
the staged executable, extracted AppRun or complete AppImage.

```sh
python3 packaging/linux/check_shader_pack.py dist/Peraviz/Peraviz.pck
packaging/linux/smoke_appimage.sh headless dist/Peraviz-0.1.0-x86_64.AppImage /tmp/peraviz-headless.log
packaging/linux/smoke_appimage.sh forward_plus dist/Peraviz-0.1.0-x86_64.AppImage /tmp/peraviz-forward-plus.log
```

The Windows packaging workflow checks a headless startup. macOS validates
the native template and bundle. Those checks have different graphics
coverage from the Linux X11 material probe.

The packaging correction passed the Ubuntu 22.04 workflow, including
the ABI audit, headless Compatibility startup, X11/Vulkan Forward+ render
probe and publication of the graphically validated artifact. Locally, a
Debian-built reproduction also passed the exported executable, AppDir
AppRun, extracted executable, extracted AppRun and final AppImage entry
points. The Debian native library was used for local graphics diagnosis.
The Ubuntu CI build established the distribution ABI.
[Validated packaging run](https://github.com/PeramatoG/Peraviz/actions/runs/47060728977)
