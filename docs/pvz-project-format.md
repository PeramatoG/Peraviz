# Peraviz PVZ Project Format

Peraviz `.pvz` files are zip-based project archives. The archive is versioned as `format_version: 1` so future releases can extend the format without changing MVR or GDTF source files.

The optional versioned `scene_activation.json` member stores explicit project-local disablements by canonical UUID. See [Scene object activation](scene-activation-and-runtime-suspension.md).

## Version 1 archive structure

```text
project.pvz
├── project.json
├── scene.mvr
├── visual_settings.json
├── fixture_overrides.json
├── dmx_settings.json
├── app_state.json
└── scene_activation.json (optional)
```

## Files

### `project.json`

Project metadata for the archive. Version 1 stores at least:

```json
{
  "format": "PeravizProject",
  "format_version": 1,
  "peraviz_version": "0.1.0",
  "scene_mvr": "scene.mvr"
}
```

### `scene.mvr`

The **current canonical MVR document**, rather than an independently reconstructed
scene or a stale copy of the initially imported file. Standard MVR properties,
including `DMXInvertPan` / `DMXInvertTilt`, live here.

Save PVZ and File > Export MVR consume one native validated serialization cache.
Without intervening edits, embedded `scene.mvr` and standalone export are
byte-identical, even across ZIP timestamp boundaries. Unmodified accepted MVRs
retain their original archive bytes. Modified MVRs retain unrelated XML bytes
and binary resource contents; only supported field text/new children and
necessary XML-entry ZIP metadata change. Native validation and streaming
resource comparison occur before publication.

PVZ writing stages and verifies an archive before replacing the destination.
Failures retain the prior project and pending document edits. Reopening imports
this embedded edited MVR. Existing version-1 PVZ archives and missing optional
JSON metadata remain supported; the project format version is unchanged.

Canonical placement edits are included as Matrix children in scene.mvr. See [Scene editing architecture](scene-editing-architecture.md).

### `visual_settings.json`

Peraviz visual settings captured from the current runtime settings where available. The file is a JSON object and is ready for future expansion as additional visual-only project state becomes stable.

An optional `appearance` object records `version: 2` and a stable
`profile` ID. Built-in profiles save only optional working overrides.
`custom_1` through `custom_4` require a self-contained `snapshot` with its
schema version, name, source, environment and captured optical settings.
A live Custom can save a separate `playhead`. Optional `ambient`, `haze`
and `gains` preserve working adjustments, including explicit zero. Custom
`haze` is keyed by medium and uses internal density units, while the
factory `haze` field uses a normalized ratio.

A reader validates the primitive snapshot fields, including RGBA arrays,
two-component directions, bounded numbers and known identifiers. The
underlying visual settings remain independent. Missing or unsupported
appearance records use Standard. A version 1 factory record, including
optional normalized ambient and haze, migrates on read. Reopening a Custom
project uses its embedded snapshot irrespective of global slot contents.
[Visual Appearance Profiles](visual-appearance-profiles.md)

### `fixture_overrides.json`

Reserved for future visual-only per-fixture overrides. Intended use cases include pan visual invert, tilt visual invert, dimmer visual multiplier, beam correction, and temporary visualization compensation. Version 1 readers and writers should not rely on this file for DMX output, MVR data, or GDTF data.

### `dmx_settings.json`

DMX and Art-Net project settings. Version 1 stores at least:

```json
{
  "universe_offset": -1,
  "auto_start_dmx": false,
  "dmx_enabled_when_saved": false
}
```

`auto_start_dmx` defaults to `false`; opening a project must not unexpectedly bind Art-Net unless a future user-facing workflow explicitly enables that behavior.

### `scene_activation.json` (optional)

Version 1 stores explicit disablements by canonical scene UUID in a sorted
`disabled_objects` array. The effective state also follows authored ancestors.
Missing metadata defaults to enabled. Activation is project-local, shares the
Undo/Redo history and is never exported into the canonical MVR. See
[Scene object activation](scene-activation-and-runtime-suspension.md).

### `app_state.json`

Lightweight Peraviz application state. Version 1 stores a minimal object such as:

```json
{
  "last_loaded_file_type": "pvz"
}
```

## Compatibility rules

Readers should tolerate missing optional JSON files, including older archives without `fixture_overrides.json`, and missing optional keys. Safe defaults should be used instead of failing the project load. A project is invalid when the archive cannot be opened or does not contain `scene.mvr`.

DMX metadata may include `auto_span_policy`: `off`, `auto_safe` (default when absent),
or `auto_overlap`. Invalid identifiers recover to `auto_safe` with a diagnostic.
Only the preference is saved; derived occupancy/routing and held DMX are runtime data.

### Canonical DMX Patch edits

Edited ordered Address entries, their MVR break identities and Pan/Tilt inversion
are stored together in the canonical `scene.mvr`. There is no JSON patch override.
Save PVZ and direct Export MVR use the same current canonical serialization, so
the embedded and exported MVR bytes match without intervening edits. Reopening
PVZ imports that embedded edited document. DMX Auto Span settings retain their
existing JSON policy ownership; inferred runtime continuations are not authored
Address entries. Existing optional project metadata and visual-only overrides
remain separate and preserved.

The native document's staged GDTF mode operation writes the standard
`GDTFMode` value into the canonical MVR archive. Its serialization uses the
same archive path available to PVZ Save and standalone Export MVR. The
GDTFSpec, GDTF resource bytes, and authored Addresses remain source data.
Reopening PVZ compiles the selected mode from the embedded MVR and referenced GDTF.


A combined DMX mode and break edit writes its exact MVR `GDTFMode` and ordered
authored `Address` values into the embedded canonical `scene.mvr`. Unused
addresses remain present until explicitly removed. Auto Span stays in the
project DMX settings. Personal layout, navigation and global quality
preferences remain in the existing user configuration.
