# Interactive transform gizmos

The viewport toolbar provides Select, Move and Rotate. Press Q, W or E while
the scene viewport owns keyboard input. Move has three colored axes, three
plane squares and a central camera-plane handle. Rotate shows three colored
flat rings. Their width follows the rotation plane. Yellow identifies the hovered or active handle. A readout shows the
signed delta and snap state during the drag. Click a scene object away from a
gizmo to keep selecting normally. Escape cancels and retains the selection.

World axes use MVR X (red), Y (green) and Z (blue, vertical). Local axes use
the active selection root's authored orientation and the same proper
orthonormal-frame extraction as the numerical Inspector. The Inspector's
Parent Local representation continues to refer to the object's parent frame.
The latest selected object is active. When an ancestor is also selected, its
root represents the active descendant. All targets are validated before
removing nested selected descendants from the operation.

Selection Center averages the roots' canonical insertion points and is the
default. Active Object uses the active root's insertion point. Individual
Origins rotates each root around its own insertion point. All roots share the
active object's axes in Local orientation. Translation always moves all roots
by the same constrained delta. The interaction holds its starting frame and
pivots until the next drag.

Snap is disabled by default. The initial increments are 0.100 m and 15°.
Choose presets or custom positive finite values under Increments. Ctrl inverts
snap during a drag. Delta snapping leaves each starting placement unchanged
until a snapped delta exists. The move step accepts 10⁻⁸–10⁹ m and the rotation
step accepts 10⁻⁸–360°. The preference is stored in the application's existing
user settings.


Disabled objects remain available for numerical editing. Graphical transforms and highlights require visible selection roots. See [Scene object activation](scene-activation-and-runtime-suspension.md).

## Interaction and rendering

The controller owns the drag, the drag session owns ray/plane constraints and
signed rotation accumulation, and the canvas overlay owns projection, draw
commands and picking. The overlay projects a bounded set of lines, plane
polygons and flat annuli at an approximately 92-pixel radius. The inner and
outer edges are projected from the same rotation plane, and the filled band
is clickable. A viewport
change invalidates cached projections. Screen distances and polygons determine
the winning handle. Rotation rings viewed nearly edge-on have a minimum screen
width and use the displayed ellipse to interpret pointer angles. Handles that
cannot be projected safely near the camera clip plane are omitted. Canvas
drawing stays outside the 3D model, physics, light transport, renderer targets,
scene bounds and archive.

A shaft uses a camera-facing plane containing the selected world axis. Plane
squares use the two indicated basis vectors. The central handle uses a plane
parallel to the camera image. Raw motion samples accumulate signed angles with
atan2 so they can cross ±180° and complete multiple turns. Native code converts
the final proper axis-angle rotation into canonical matrices and validates
local and world basis shape. Rotations incompatible with a scaled ancestor
produce an actionable rejection. Placement preserves imported scale, mirroring
and shear. Peraviz omits scale editing to preserve those physical dimensions.

GUI dispatch has priority when beginning a gesture. Once a handle accepts input,
the controller holds the camera pose and consumes the drag's pointer and key
events until release or cancellation. Focus loss, selection change, tool switch,
scene retirement, unsafe placement, camera/layout changes and stale revisions
cancel the session. Escape has priority during a drag. Undo and Redo shortcuts
cancel an active drag first. Invoke the shortcut again to traverse history.
Release over a dock still terminates the active gesture. Applications receive
window focus loss as a cancellation fallback.

## Canonical editing and preview

Every candidate derives from the original committed matrices. The native
document provides the canonical roots, authored world frame and rigid delta
planner. Pointer events do bounded constraint math. The controller coalesces
updates per frame and flushes the final pointer sample on release. The document
validates temporary candidates through a non-committable stage. The editing
service applies changed root transforms directly against the preceding preview
and retains each original transform once. Identical accepted previews perform
zero root writes. Cancel restores only the roots with active changes.

A completed drag commits one ordinary canonical operation with a local origin,
description, document-session identity and revision precondition. Save and
Export consume the existing canonical archive. Temporary transforms never
enter XML, project metadata, Undo/Redo or the committed notification boundary.
The numerical Inspector continues showing committed values during a drag. The
viewport readout supplies live feedback. Pose, context and committed edits
refresh the handles and Inspector through existing selection/change signals.

Godot transforms propagate through the existing render hierarchy while native
DMX keeps its held inputs and processes live updates. Placement keeps renderer
resources and active workers. Static picking checks its cached object placement
before using bounds on a click. Activation uses published node visibility for
selection admission and clears affected picking bounds. It cancels open drag
previews through the existing gesture lifecycle. Future synchronization can use
the canonical operation receipt.

## Validation

Native tests cover right-handed axis-angle planning, individual insertion points,
hierarchy validation, shape preservation and canonical persistence. Godot tests
exercise actual pointer events and camera ownership, cancellation, relative
snapping, wraparound, root normalization, loopback Art-Net, and archive
reopen and preservation. The preview boundary is shared with numerical placement
and the existing shutter, beam and renderer regressions.

### Preview measurements

The Linux headless probe used a synthetic MVR with four active fixture
definitions and repeated static objects, 80 measured samples per case after
eight warm-up samples. Values are CPU microseconds per sample, shown as
median / 95th percentile. Planning includes conversion across the Godot
binding and the native rigid transform planner. Preview includes canonical
validation, Godot node lookup and updating the changed root transforms.
These measurements exclude drawing and archive commits.

| MVR objects | Case | Art-Net | Plan µs | Preview µs |
| ---: | --- | --- | ---: | ---: |
| ~100 | One fixture | Off | 17 / 102 | 29 / 148 |
| ~1,000 | One fixture | Off | 17 / 125 | 29 / 88 |
| ~5,000 | One fixture | Off | 17 / 250 | 29 / 174 |
| ~5,000 | One fixture | On | 17 / 172 | 30 / 121 |
| ~5,000 | Two roots | On | 28 / 179 | 54 / 132 |
| ~5,000 | Group | On | 15 / 149 | 30 / 123 |
| ~5,000 | Rotate | On | 17 / 132 | 30 / 106 |
| ~5,000 | Stationary | On | 17 / 108 | 29 / 101 |
| ~5,000 | Snapped | On | 17 / 113 | 30 / 97 |

The probe submits every sample directly to the service. Interactive input
skips planning and validation when the effective snapped delta repeats.
The service also skips repeated root writes. The document revision and DMX
runtime generation stayed constant across all measured preview cases. The
live probe observed 65 Pan updates from loopback packets across its six cases.

### Graphical checks

The captures show Godot 4.7.1 on Linux with OpenGL Compatibility and Mesa
llvmpipe software rendering. The test used the synthetic canonical fixture scene
with viewport sizes of 1440 × 900 and 1280 × 800. The Forward+ graphical attempt
fell back to Compatibility because the available Vulkan ICD did not expose the
Xlib surface extension. Hardware-specific optics, pixel output during an active
gobo or strobe, and Windows presentation require separate graphical validation.
The selection tint was also checked on a MegaPointe in perspective and
orthographic views. Its small depth bias keeps the tint aligned with the
original surface through the camera changes.

![Move in perspective with an X-axis drag, plane handles and snap feedback](images/application-ui/gizmo-move.png)

![Rotate in orthographic view with a mixed selection and Local axes around the active object](images/application-ui/gizmo-rotate.png)

![All three rotation rings in an axis-aligned orthographic view](images/application-ui/gizmo-rotate-edge-on.png)
