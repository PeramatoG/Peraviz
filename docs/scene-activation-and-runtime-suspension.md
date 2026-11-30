# Scene object activation

Use the eye button beside an Explorer item to change its own activation. The
Explorer menu applies Enable Selection or Disable Selection to the current
selection. Show All clears explicit disablements in one operation. The Inspector
shows Enabled, Disabled, mixed selection, or inherited disablement.

The project stores explicit disablements under canonical scene UUIDs. Effective
activation also follows the authored ancestor chain. A child's explicit choice
survives toggling a group. The source index recognizes Fixtures, Trusses,
SceneObjects, Supports, GroupObjects and Layers. In Hierarchy, a valid authored
Layer can suspend all its descendants through its UUID. A Layer requires no
Node3D. Generated GDTF geometry stays under its authored owner.

By Type categories act on all eligible members, including members outside the
current search result. When every eligible member is explicitly enabled,
the eye disables the entire category. If any member is explicitly disabled,
the eye enables the category's members. The tooltip reports how many are
effectively active. The operation preserves explicit Layer and group preferences
unless the category directly targets those groups. Bulk activation creates one
ordinary project history entry. The Explorer shows a disabled control with a
reason for ambiguous, invalid or compatibility-only objects.

Disabled objects remain selectable from the Explorer. Viewport picks, visible
selection bounds and highlights exclude hidden geometry. A graphical transform
requires every selected object to be visible. Numerical MVR editing remains
available. Turning activation on or off cancels the current graphical gesture.
The next Fit Scene refreshes visible framing bounds. Ordinary static geometry
hiding removes its shadows and visible projection receivers.

## Save and chronological history

PVZ optionally stores `scene_activation.json` with version 1 and a sorted
`disabled_objects` array of canonical UUID strings. A plain MVR or older project
defaults to enabled. Invalid or unsupported metadata is ignored and unknown
identities cannot hide other objects. The ZIP entry has a pre-decompression limit.
Duplicate UUID strings are folded on read. Ambiguous canonical identities are
excluded by the source index. No activation data is stored in MVR, UserData or
GDTF. Activation-only export preserves the complete canonical archive bytes.

The existing native history holds a typed project command alongside canonical
commands. It stores UUIDs and previous/new explicit values. The project owns
the values and saved state. The native chronological cursor is shared; activation
does not advance the MVR revision or invalidate the archive cache. The separate
project receipt is local and must be excluded from future Perastage
synchronization. PVZ save marks both persistent domains saved. MVR export
preserves the project's dirty flag.

## Native evaluation and transport

At the control boundary, the native runtime indexes enabled consumers using the
installed source, physical byte and ModeMaster edges. It retains the full compiled
plan for reuse. Steady-state source nomination walks only active edges. Under
overlapping patch, a source remains available for every enabled dependent.
Subscription interests come from the installed routing and change only when
activation or routing changes. The Art-Net receiver and its independent
Technical Monitor remain running.

Disabled fixtures remain out of semantic evaluation. When a fixture is enabled,
housing becomes visible with its mechanical rest transform and zero optical
contribution. Reactivation waits for an actual accepted ArtDmx payload for every
required universe. A receiver-owned monotonically increasing identity, captured
under the mailbox lock, establishes the activation boundary. The mailbox
temporarily admits unchanged frames from watched universes. Held replay and
payloads queued before that boundary cannot qualify. Short packets cannot qualify
for missing bytes. A receiver session change retires partial readiness. A fully
ready fixture is nominated for fresh evaluation, including first all-zero data.
Unpatched fixtures have no wait.

The presentation boundary reclaims native asynchronous ownership before
withdrawing consumers. Old snapshots are retired. The native worker pool is
reused when the next session starts. Cold retirement clears the affected physical
contribution and gobo motion, removes shutter scheduler members, and reapplies
renderer deltas through the existing aggregate and native material paths.
Meshes, materials, textures and renderer identities stay allocated. Native
instanced lenses use source visibility; hidden slots can remain allocated in a
batch. Imports still prepare resources for suspended fixtures.

Mode or patch changes install their compiled routing through the existing
transaction. The native runtime carries disabled fixture masks and rearms
pending input when its routing is replaced. Regenerated geometry inherits
hidden-state collision and visual handling from the canonical fixture UUID.
A full runtime refresh within the same scene also rearms pending input; opening
a different scene starts a new runtime generation with its own project state.

## Measured validation

Run `native/build/peraviz_native_visual_runtime_tests --activation-bench` to
repeat the CPU probe. It used compiled Dimmer, Pan and Tilt sources with three
independent bytes per fixture. For each configuration it ran 25 warm-up cycles
and 240 measured cycles that changed every slot. Mailbox timing includes native
publish and pump. Evaluation timing includes construction of the typed native
visual frame. Values are means in microseconds per cycle over this synthetic
workload. Rendering, sockets and the UI are outside these measurements.

| Fixtures | Enabled | Universes / offsets | Active consumers | Mailbox µs | Evaluate and pack µs |
| ---: | ---: | ---: | ---: | ---: | ---: |
| 100 | 100% | 1 / 300 | 300 | 2.36 | 541.82 |
| 100 | 75% | 1 / 225 | 225 | 1.72 | 359.75 |
| 100 | 50% | 1 / 150 | 150 | 1.61 | 243.15 |
| 100 | 10% | 1 / 30 | 30 | 1.31 | 52.41 |
| 100 | 0% | 0 / 0 | 0 | 0.19 | 0.51 |
| 500 | 100% | 3 / 1500 | 1500 | 7.94 | 2724.34 |
| 500 | 75% | 3 / 1125 | 1125 | 6.55 | 1919.13 |
| 500 | 50% | 2 / 750 | 750 | 11.73 | 1474.84 |
| 500 | 10% | 1 / 150 | 150 | 3.29 | 316.42 |
| 500 | 0% | 0 / 0 | 0 | 0.35 | 0.46 |
| 1000 | 100% | 6 / 3000 | 3000 | 21.82 | 5793.67 |
| 1000 | 75% | 5 / 2250 | 2250 | 30.75 | 4506.22 |
| 1000 | 50% | 3 / 1500 | 1500 | 7.95 | 2626.05 |
| 1000 | 10% | 1 / 300 | 300 | 3.02 | 553.26 |
| 1000 | 0% | 0 / 0 | 0 | 0.60 | 0.48 |

For 1,000 fixtures, the active output fell from 56,040 bytes per changing cycle
with every fixture enabled to 5,640 bytes with 10% enabled. With all fixtures
disabled, the probe counted zero subscribed slots, scheduled consumers and
visual frame bytes. With static DMX, no ordinary visual frame bytes were
published after warm-up. At 1,000 fixtures the batch mask and subscription
update took between 2.9 and 4.9 ms for the four configurations with disablements.
These are native control-boundary timings and exclude the Godot presentation
reclaim and visibility changes.

### Graphical capture

Godot 4.7.1 ran on Linux using OpenGL Compatibility with Mesa llvmpipe. The
synthetic scene received Art-Net over UDP. The following panels show a
fixture with held light, inherited group disablement, reactivation before
and after fresh unchanged input, and a mixed Explorer selection.

![Activation states in the Peraviz viewport and Inspector](images/application-ui/scene-activation.png)

Windows, graphical Forward+ and GPU timing remain unverified. The CPU probe
does not cover every optical path or quantify GPU cost. Static visibility
removes rendering, collision and visible receivers. Footprint bounds remain
conservative until the existing observer refreshes them.
