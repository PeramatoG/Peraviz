# Linux AppImage (experimental)

The Peraviz Linux packaging workflow follows the [Perastage AppImage pipeline](https://github.com/PeramatoG/Perastage/blob/main/.github/workflows/linux-installer.yml) but uses Godot 4.7.1 Linux export templates and the Peraviz GDExtension.

## Scope

- Linux x86_64 only. The Windows installer remains a separate workflow.
- Builds within an Ubuntu 22.04 container on an Actions runner to match Perastage's conservative compatibility target.
- Reuses Perastage's ELF ceilings: GLIBC 2.35, GLIBCXX 3.4.30, CXXABI 1.3.13.
- Pins vcpkg to the same revision as Peraviz's Linux CI and both Godot editor and templates to 4.7.1 stable.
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

A virtual framebuffer is not a GPU validation environment. CI does not establish Forward+ Vulkan behavior, large real MVR/GDTF workloads, Art-Net reception, or hardware compatibility.

## Linux manual test

    chmod +x Peraviz-0.1.0-x86_64.AppImage
    ./Peraviz-0.1.0-x86_64.AppImage

If FUSE is unavailable:

    APPIMAGE_EXTRACT_AND_RUN=1 ./Peraviz-0.1.0-x86_64.AppImage

Before a public release, validate startup, real MVR/GDTF imports, playback, DMX/Art-Net, project save and re-open, and shutdown on at least two Linux distributions with actual GPUs.

## Platform roadmap

Windows x64, Linux x86_64, and supported modern macOS targets can share consistent versioning, branding, and publishing conventions. Keep their native builds separate and independently testable. Do **not** add macOS 15 to the new distribution matrix. Other Linux package formats and signing remain future work.
