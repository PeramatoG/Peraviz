# Scene editing architecture


Project-local visibility follows the same history cursor. See [Scene object activation](scene-activation-and-runtime-suspension.md).

## Canonical ownership

The scene editor builds on the canonical MVR document introduced for inversion,
patch and mode editing. The native document owns the source ZIP snapshot, XML
spans, canonical property values, pending command, history cursor and save point.
The app's editing service stages changes and publishes them through the current
Godot and native presentation owners. The SceneModel and Node3D graph are
runtime projections. Save PVZ and Export MVR continue using the same canonical
archive for a given revision.

The placement index pairs each editable UUID with its object type, parent,
source Matrix span, and original/current/saved value and field presence. UUID
lookup is case-insensitive. Editing leaves source spelling intact. A valid
published Fixture, Truss, SceneObject, Support or GroupObject can be edited.
Layer supplies the coordinate frame for its children. Its standard matrix
permits vertical elevation only and its runtime representation is folded into
its children, so the Inspector has no Layer editing operation. Other MVR object
types without published placement nodes, including FocusPoint and VideoScreen,
remain unavailable. Generated GDTF geometry, unsupported paths and ambiguous or
invalid UUIDs do not participate in the placement index as editable targets.
Ambiguity in a target's parent chain blocks the operation.
Layer UUIDs are checked against the canonical Layers collection. A vendor
metadata reference to the same UUID, such as Perastage's layer appearance
record, does not define another scene Layer.

The supported XML profile is the existing unprefixed MVR 1.0–1.6 profile with
a canonical Scene and Layers collection. The MVR 1.6 Matrix consists of three
basis vectors and one origin in millimetres, with identity defaults for an
omitted field. Editing a missing Matrix inserts the authored value in the
object's direct children. Undo restores the original field absence or exact
source representation. An edit to position alone leaves the original basis
text intact when the source basis is still current. Unrelated XML, UUIDs,
resource entries and GDTF definitions remain byte-preserved by the serializer.

## Coordinates and rigid placement

The Inspector uses right-handed MVR X/Y/Z with Z vertical. It displays position
in metres and rotation in degrees. Parent Local refers to the parent's actual
coordinate frame, including Layer elevation where present. World values compose
the complete parent chain, then project the edit back to the canonical local
frame. Singular or ill-conditioned frames reject the operation.

The displayed Euler convention uses fixed axes X, Y, then Z, represented by
`Rz * Ry * Rx`. At gimbal lock the extraction uses a deterministic Z of zero.
The matrix remains the authored authority at all times. A proper orthonormal
frame is extracted from the first two basis columns using Gram–Schmidt and a
right-handed third column. Rotation premultiplies the old basis by the
difference between old and new frames, retaining the residual scale, shear and
reflection. Local and world Gram matrices and the determinant sign are checked
before publication. Under a non-uniformly scaled parent, rotations that would
change physical dimensions or shear are rejected. Position-only edits carry
the original basis through unchanged. Double-precision canonical values are
serialized to round-trip decimal text. The runtime reuses the native importer's
coordinate conversion. Peraviz does not provide scale editing.

The Inspector applies one absolute axis value to the selected roots. When the
same selection contains a parent and descendant, the parent moves or rotates
and the descendant follows its hierarchy. The entire selection is validated
before descendant filtering. Enter commits once. Escape and focus loss discard
the draft. Default displayed precision is three decimals for metres and one for
degrees. Arrow buttons and Up or Down adjust a draft by 1 cm or 1°; enter an explicit value first in a mixed field. Underlying matrices retain full double precision.

## Transaction and runtime boundaries

Each command stages affected UUIDs and old/new property values before touching
presentation. A native batch can contain multiple placement targets and commits
as one chronological operation in the same bounded history as inversion, patch
and mode. Undo and Redo use the same presentation validation. Save marks the
current canonical values as the save point. New forward commits discard an
abandoned redo branch.

The service preflights published root nodes and validates the previous local
transform against the canonical runtime projection. It applies the candidate on
the main thread without yielding. The loader validates its indexed SceneModel
records and publishes their placement and authored table projections with the
document commit. A loader rejection restores the staged nodes. Dirty tracking
counts changed object/fixture records instead of scanning the document on every
edit. The document reads the ancestor chain by UUID and the runtime uses its
published model/node indexes. XML and ZIP materialization occur on Save or
Export, outside ordinary editing.

Placement mutations write the existing root Node3D transform. Godot propagates
world placement to attached lights, fixture mechanics, shafts, gobos and
grouped or instanced lenses attached below their existing anchors. Custom
footprints and receiver bounds use transform notifications. Picking and
selection bounds read the live node graph. Selection overlays follow their
sources through existing RemoteTransform3D links. Native DMX evaluation and
asynchronous presentation carry fixture-local control and optical values, with
Godot applying them at the existing main-thread boundary to the retained
targets. Their plans and held state remain live through placement; there is no
worker retirement or routing reinstallation for this operation.

[Interactive transform gizmos](interactive-transform-gizmos.md) use the same canonical placement and MVR coordinate mapping.

## Extension points

Canonical placement can be requested without Inspector controls with
`apply_transforms(changes, revision, origin)`. The inputs are parent-local
matrices keyed by UUID with an expected local revision. The same planner can
produce rigid world deltas for selection roots around a shared pivot.
`preview_transforms` uses the same validation and changes presentation only.
Cancel restores the original root transforms. A completed interaction submits its
final candidate once against the initial revision. Editing and scene replacement
are guarded while a preview is active.

The editing service's committed notification publishes an engine-independent
receipt with the document-session identity, unique operation identity, origin,
base and committed local revision, description and canonical changes. Rejected,
unchanged and preview operations publish no receipt. An external-origin command
retains its origin so a future adapter can avoid feedback. This local document
sequence is separate from future authoritative session revisions. MVR-xchange
continues to exchange complete MVR documents. A future incremental synchronization
protocol needs separate transport, authority and conflict handling. Peraviz
operates without a Perastage connection.

Project-local activation belongs to the PVZ state owner. The document retains
typed chronological commands and a common Undo/Redo cursor. Activation emits a
project-local receipt, leaving the canonical revision and MVR archive available
for Perastage synchronization. The native runtime removes individual suspended
consumers and preserves shared dependencies. Reactivation requires fresh accepted
ArtDmx for every required input, including unchanged payloads.

The Explorer reads the document's scene declarations at publication. Definition
identity is scoped to admitted objects under Layers and ChildLists. Vendor
appearance, truss and hoist records, and references inside metadata do not own
scene UUIDs. Duplicate definitions across admitted types remain ambiguous.
Layer and group names are presentation labels. The hierarchy uses source
membership and preserves empty, duplicate or invalid Layer records for
inspection. Activation requires standard spelling and an unambiguous canonical
identity. Compatibility previews may still show supported runtime roots.

## Validation

Native tests exercise the Matrix reader, canonical indexing, batch and history
semantics, layer composition, rotated/non-uniform parents, reflected and
sheared bases, singular rejection and export/reopen. The Godot regression
exercises Inspector input, preview cancellation, revision-checked external
commands, placement during real loopback Art-Net, stable resources, PVZ reopen
and an independent ZIP/XML check.

A Linux headless Debug build measured 64 single-root translation commits
through the editing service with one selected object. A 35-node scene recorded
a median of 223 µs and a 95th percentile of 477 µs. The corresponding 2,035-node
scene recorded a median of 236 µs and a 95th percentile of 319 µs. Every commit
published one root change, and the DMX runtime generation stayed constant.
These samples exclude import, archive export, GPU rendering and frame
scheduling.


The placement rules follow the [MVR 1.6 file format](https://gdtf-share.com/help/developers/mvr_1_6/file-format-definition/index.html) and the [MVR specification repository](https://github.com/mvrdevelopment/spec/blob/098d3791f77f0895bd859adf01864b4826e2006f/mvr-spec.md).

## Inspector captures

Captured in Godot 4.7.1 on Linux with OpenGL Compatibility using a synthetic MVR.

![Fixture placement and DMX controls](images/application-ui/transform-inspector.png)

![Mixed position values for two scene objects](images/application-ui/transform-mixed-selection.png)
