# Repository guidance

## Scope

These rules apply to the entire repository. Direct task instructions take precedence.

## Architecture

- Treat Peraviz as a low-latency visualizer fed by a native data pipeline.
- Keep protocol handling, MVR/GDTF interpretation, DMX resolution, interpolation, dirty-state generation, and render-data preparation in native C++ whenever practical.
- Keep Godot focused on presentation, interaction, scene resources, renderer-facing mutation, and UI. Native worker threads must not mutate Godot scene nodes.
- C++ is the simulation and calculation core; Godot is the presentation engine. Keep native dependency evaluation, physical composition and Render Group reduction connected directly, delivering complete compact snapshots to Godot. Do not shuttle physical-state buffers through Godot for further native semantic calculation. Any future parallel evaluation and race resolution belong entirely in C++; do not create Godot worker threads.
- Keep structural setup separate from live playback. Prefer versioned, sectioned, batched contracts with stable numeric IDs and packed payloads.
- Avoid per-frame `Array`, `Dictionary`, `String`, `Variant`, allocation, and scene-tree churn. Reuse renderer resources and nodes.
- Do not restore the removed fixed visual-frame row or obsolete visual-frame buffer path.
- Use [docs/architecture.md](docs/architecture.md) as the active runtime source of truth. Do not duplicate its implementation detail here.

## Standards-first development policy

Peraviz is a standards-driven, real-time lighting visualizer.

Its primary objective is to provide a faithful visual and functional interpretation of MVR and GDTF files according to the applicable official specifications.

- Official MVR and GDTF specifications are the authoritative source for interpretation.
- Preserve the semantics, units, coordinate systems, transformations, geometry hierarchies, references and physical properties defined by the standards.
- Do not introduce fixture-specific or manufacturer-specific behavior into the standards interpretation core.
- Do not silently override valid GDTF data to achieve visually preferable results.
- Keep non-standard compatibility workarounds isolated, identifiable and documented.
- Clearly distinguish malformed input, unsupported standard features, rendering approximations and internal implementation errors.
- Separate standards interpretation from rendering and performance optimizations wherever practical.
- Add regression tests for new or corrected standards-related functionality.
- Maintain documentation describing implemented features, known limitations and deviations from the specifications.
- Visual correctness must not be achieved at the expense of standards compliance.

Peraviz is not intended to become a GDTF editor or a formal certification tool. Its reliability as a functional visualization tool should allow users to quickly assess whether a GDTF file is suitable for their production, within the documented capabilities of the application.

## GDTF policy

- GDTF specification correctness takes priority for fixture semantics. Preserve and report unknown or unsupported behavior rather than guessing or silently ignoring it.
- Model repeated GDTF families as identified collections, not fixed one-off fields.
- Keep parser and serialization-neutral semantic changes compatible with Perastage unless a task explicitly approves divergence.
- Extend the compiled native runtime for new live semantics; do not make legacy Dictionary-driven Godot resolution authoritative.
- Update [docs/gdtf-support-matrix.md](docs/gdtf-support-matrix.md), focused documentation, and regression tests when capability coverage changes. Do not claim unsupported attributes.

## Change discipline

- Preserve supported public behavior unless architectural replacement or a breaking migration is explicitly approved.
- Keep ownership boundaries clear among project data, UI, runtime logic, parsing/writing, and rendering.
- Keep changes focused and avoid parallel authoritative states. Temporary bridges require an owner, an expiration condition, and a deletion guardrail.
- Consider extraction as touched files approach 1,000–1,200 lines; prioritize extraction near 1,200–1,500 lines.
- Keep explicit source ownership in build files. Do not introduce broad recursive registration without a documented reason.
- Add a concise English comment above each new or substantially changed C++ function definition.
- Write comments, developer documentation, and commit-facing notes in English. Do not wrap imports in `try`/`catch` blocks.
- Keep generated caches, temporary files, and build artifacts out of source control.
- Always track Godot-generated `.uid` and resource `.import` sidecar files in Git. These are persistent resource metadata, not disposable cache files.
- Preserve existing resource UIDs. When moving or deleting a resource, also move or delete its corresponding metadata files.
- Never add `.uid` or resource `.import` files to `.gitignore`.
- After adding or modifying resources, run a headless Godot import using the project's pinned Godot version, when available.
- Include newly generated resource metadata in the same commit as its associated resource.
- A clean checkout followed by a Godot import should not introduce untracked or modified resource metadata.
- If Godot is unavailable, explicitly report that resource metadata generation and validation could not be performed.
- Update `docs/release-notes-draft.md` for meaningful user-facing or internal changes and keep it release-ready.

## Godot engine baseline

- Follow recent stable Godot releases during active development. Maintain a reproducible baseline and pin the reference editor, binding API, extension minimum and immutable `godot-cpp` revision in the [engine contract](docs/GODOT_ENGINE.md).
- Keep engine upgrades localized and validate them before changing the reference version. Support for historical Godot releases requires an explicit project requirement.
- Prefer documented Godot APIs. Use capability detection where it solves a real compatibility problem, and avoid unnecessary version checks and workarounds for limitations fixed upstream.
- Consider the capabilities of the current baseline when designing changes. Adopt new features when they have a clear functional, quality, performance or maintenance benefit.
- Keep engine versioning independent of Peraviz versions and the MVR and GDTF specifications.

## Validation

Run checks relevant to the change. The normal baseline is:

- `tests/check_no_large_files.sh`
- `tests/check_runtime_architecture.sh`
- native CTest tests for the touched subsystem
- headless Godot tests for touched GDScript behavior
- `git diff --check`

Record the exact command and reason when the environment prevents a check.
