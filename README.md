# Peraviz

**A standards-driven, real-time lighting visualizer for stage and entertainment lighting.**

Peraviz loads MVR scenes, interprets GDTF fixture definitions and visualizes live Art-Net or sACN DMX. Its native C++ simulation core runs through a Godot GDExtension, while Godot provides the 3D presentation and user interface.

Peraviz is a standalone application and a companion to [Perastage](https://github.com/PeramatoG/Perastage). Perastage focuses on lighting design, technical planning and documentation; Peraviz focuses on live visualization, fixture behavior and selected scene adjustments.

<img width="1890" height="1002" alt="Peraviz" src="https://github.com/user-attachments/assets/68ff7d73-55f4-4252-9eec-6d9de47bdcb4" />

**Development status:** experimental, pre-release software under active development. No official packaged release is available yet. Fixture and rendering coverage is incremental; consult the [GDTF support matrix](docs/gdtf-support-matrix.md) before relying on a particular feature.

## Standards and interoperability

Official MVR and GDTF specifications are the authority for interpreting scene data and fixture behavior. Peraviz aims to preserve their semantics, units, coordinate systems, geometry hierarchies, references and physical properties.

- Valid GDTF data is not silently overridden to improve appearance.
- Unsupported semantics, malformed inputs and rendering approximations are distinguished and documented.
- Compatibility policies, such as [DMX Auto Span](docs/dmx-auto-span.md), remain separate from canonical source data.
- Peraviz is not a GDTF editor or a formal certification tool.

See the [standards-first development policy](AGENTS.md#standards-first-development-policy) and the official [MVR and GDTF developer documentation](https://gdtf-share.com/help/developers/).

## Current capabilities

### Scene import and navigation

- Native MVR/GDTF import, selected-mode geometry reconstruction, 3DS and GLB resources, shared model resources and bounded presentation LOD.
- Scene Explorer with type-based and authored hierarchy views, search, natural sorting by name or Fixture ID, selection and contextual Inspector.
- Perspective and orthographic navigation, interactive navigation cube, framing, resizable panels and fullscreen visualization.
- Project-local activation of eligible objects, groups, layers and categories, with suspension of disabled fixture consumers from live runtime evaluation.

### Live lighting and fixture behavior

Art-Net™ Designed by and Copyright Artistic Licence

See [source selection and mapping](docs/realtime-dmx-runtime.md) for the latest-sender policy.

- Live Art-Net or sACN DMX reception through [PeraNet](native/peranet/README.md), connection settings, universe offset, technical monitoring and fixture diagnostics.
- Selected-mode native compilation with supported multi-byte channels, multiple DMX breaks, GeometryReference instances and bounded ModeMaster evaluation.
- Native Dimmer, Pan, Tilt and Zoom evaluation; partial additive and subtractive color, CIE/CCT/Tint and color-wheel support.
- Independently addressed emitters, including supported RGB/RGBW pixel configurations and color-only intensity handling.
- Two independent moving gobo stages with indexed rotation, wheel travel, shake and random selection. Vector Prism and Custom footprints also support two spatial color splits.
- [GDTF iris](docs/gdtf-iris-control.md) with physical diameter, timed movement, strobe and pulse effects.
- Native shutter and strobe evaluation, including supported pulse and explicitly approximate random variants.

These bullets summarize implemented scopes, not complete coverage of every GDTF attribute or fixture. The [support matrix](docs/gdtf-support-matrix.md) is authoritative.

### Rendering and visual appearance

- Vector Gobo Prism beam presentation with cached gobo topology, lens emission and independent surface footprint projection; Custom footprints are the production default on supported Forward+ opaque receivers.
- Adjustable beam, surface and lens gains, environmental lighting, haze and rendering quality controls.
- Four built-in appearance profiles: **Peraviz Standard**, **Studio**, **Technical Neutral** and **Programming**, with live ambient and haze adjustments.
- Shared renderer resources, compatible grouped shaft presentation and GPU-instanced independent apertures where eligible.

Appearance profiles and renderer choices are presentation settings, not changes to GDTF semantics. Rendering features and quality differ between Godot backends. See [beam rendering modes](docs/BEAM_RENDERING_MODES.md) and [visual appearance profiles](docs/visual-appearance-profiles.md).

### Scene editing and exchange

- Canonical MVR fixture editing: authored DMX patch and break assignments, selected GDTF mode, Pan/Tilt DMX inversion.
- Numerical position and rotation editing for supported scene objects in world or parent-local MVR coordinates.
- Interactive Move and Rotate gizmos, world/local axes, selection pivots and snapping.
- Shared Undo/Redo for supported canonical edits and project-local activation; pending-edit protection on scene replacement and application close.
- PVZ project saving and explicit MVR export through the same validated native serialization path.
- MVR-xchange TCP client: station discovery, joining, revision selection, manual request and import of complete MVR files.

MVR-xchange currently provides a manual receive/update workflow, not bidirectional incremental synchronization or a real-time collaborative editing session.

## Project files

| Format | Role |
| --- | --- |
| MVR (`.mvr`) | Canonical scene, fixture instances, authored patch, selected modes, placements and referenced resources. Supported edits can be exported to MVR. |
| GDTF (`.gdtf`) | Source fixture definitions, geometry, channels and physical capabilities. Source definitions are read-only in Peraviz. |
| PVZ (`.pvz`) | Peraviz project archive containing the current canonical MVR and application-specific project settings, including visual appearance, DMX policy and explicit scene activation. |

An unmodified accepted MVR retains its original archive bytes. Supported MVR edits preserve unrelated XML and resource contents. Without intervening edits, the MVR embedded in a saved PVZ and a standalone MVR export are byte-identical. Project-local activation and inferred Auto Span routing are not written into the MVR.

See [project data ownership](docs/peraviz-project-architecture.md), the [PVZ format](docs/pvz-project-format.md) and [MVR document editing](docs/mvr-document-editing.md).

## Architecture and performance

- **Native C++:** archive and fixture interpretation, Art-Net and sACN reception, compiled DMX evaluation, dependency scheduling, physical composition and compact render-state preparation.
- **Godot:** scene resources, renderer-facing updates, temporal presentation where documented, camera, interaction and UI.
- **Performance:** separate structural setup and live playback, dirty sectioned updates, adaptive native parallel evaluation, resource reuse, render grouping, instancing, bounded import preparation and runtime suspension.

Performance and rendering fidelity remain active development areas. Measurements are workload-, hardware- and renderer-specific; no universal FPS or fixture-count guarantee is made. See the [runtime architecture](docs/architecture.md) and [performance foundation](docs/performance-foundation.md).

## Development status and limitations

- GDTF coverage is partial: Focus, Frost and prism behavior are deferred. Vendor iris controls, some wheel effects, Relations, virtual attributes and DMXProfiles remain incomplete or unsupported.
- Beam and surface rendering use documented approximations; calibrated photometry and complete optical fidelity are not claimed.
- Full scene authoring, GDTF editing, real-time bidirectional MVR synchronization and NDI video reception are not implemented.
- The source build targets Windows, Linux and macOS. Linux Debug CI runs native and headless Godot tests. An experimental Windows x64 packaging pipeline produces portable ZIP and per-user installer test builds; GUI/GPU and installer validation remain manual. These unsigned artifacts are not official releases.

The [GDTF support matrix](docs/gdtf-support-matrix.md), [development release notes](docs/release-notes-draft.md) and [versioning policy](docs/versioning-policy.md) describe the current scope.

## Build and run

- **Godot runtime/editor:** 4.8 stable
- **GDExtension API:** Godot 4.8, using the pinned `godot-cpp` revision in [GodotCompatibility.cmake](native/cmake/GodotCompatibility.cmake).
- **Build tools:** CMake, compatible C++ compiler, Ninja for the commands below, and vcpkg for native dependencies.

### Windows (x64)

From an x64 Visual Studio Developer Command Prompt, with vcpkg configured as described in the native build guide:

```powershell
cd native
cmake --preset win-x64-debug-ninja
cmake --build --preset win-x64-debug-ninja
ctest --preset win-x64-debug-ninja --output-on-failure
```

### Linux

From the repository root, with `VCPKG_ROOT` pointing to an installed vcpkg checkout:

```bash
cmake -S native -B out/linux-debug -G Ninja \
  -DCMAKE_BUILD_TYPE=Debug \
  -DCMAKE_TOOLCHAIN_FILE="$VCPKG_ROOT/scripts/buildsystems/vcpkg.cmake" \
  -DVCPKG_TARGET_TRIPLET=x64-linux \
  -DBUILD_TESTING=ON
cmake --build out/linux-debug
ctest --test-dir out/linux-debug --output-on-failure
```

The native build copies the extension into `bin/`. Open `project.godot` in the matching Godot editor and run the project. Open an MVR or PVZ file, then choose Art-Net or [sACN](docs/sacn.md) and a local IPv4 interface under **Tools → DMX connection**. Start reception from the toolbar.

See [Native build](docs/NATIVE_BUILD.md) for dependency configuration and test instructions, and [Windows export](docs/WINDOWS_EXPORT.md) for packaging.

## Documentation

| Area | Guides |
| --- | --- |
| Using Peraviz | [Application UI and shortcuts](docs/application-ui.md) · [Navigation cube](docs/navigation-cube.md) · [Visual appearance profiles](docs/visual-appearance-profiles.md) |
| Editing and projects | [MVR editing](docs/mvr-document-editing.md) · [Scene editing architecture](docs/scene-editing-architecture.md) · [Transform gizmos](docs/interactive-transform-gizmos.md) · [Scene activation](docs/scene-activation-and-runtime-suspension.md) · [PVZ format](docs/pvz-project-format.md) · [Project data ownership](docs/peraviz-project-architecture.md) |
| Fixture semantics | [GDTF support matrix](docs/gdtf-support-matrix.md) · [Gobo control](docs/GDTF_GOBO_CONTROL.md) · [Physical color pipeline](docs/uniform-physical-color-pipeline.md) · [Shutter fidelity](docs/gdtf-shutter-fidelity-audit.md) |
| Protocols | [Real-time DMX runtime](docs/realtime-dmx-runtime.md) · [DMX Auto Span](docs/dmx-auto-span.md) · [MVR-xchange](docs/MVR_XCHANGE.md) |
| Rendering | [Coordinate system](docs/COORDINATE_SYSTEM.md) · [Beam geometry](docs/BEAM_GEOMETRY_AND_VISUAL_LENGTH.md) · [Beam rendering modes](docs/BEAM_RENDERING_MODES.md) · [Surface light ownership](docs/surface-light-ownership.md) |
| Architecture and performance | [Runtime architecture](docs/architecture.md) · [Performance foundation](docs/performance-foundation.md) · [Large MVR import](docs/large-mvr-import-performance.md) · [Idle runtime](docs/idle-runtime-efficiency.md) · [Godot performance guidelines](docs/godot_performance_guidelines.md) |
| Build and development | [Native build](docs/NATIVE_BUILD.md) · [Windows export](docs/WINDOWS_EXPORT.md) · [Versioning policy](docs/versioning-policy.md) · [Development release notes](docs/release-notes-draft.md) |

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) and [AGENTS.md](AGENTS.md) for contributor guidance, architecture boundaries, standards-first policy and testing expectations.

## License

Peraviz is licensed under the [GNU General Public License v3.0](LICENSE.txt). See [third-party notices](THIRD_PARTY_NOTICES.md).

Optional official NDI video reception is planned but not implemented. The [prepared linking exception](LICENSE-NDI-EXCEPTION.txt) applies only where expressly granted by the relevant rights holders. See [NDI compliance](docs/NDI_COMPLIANCE.md) and [integration design](docs/NDI_INTEGRATION.md).
