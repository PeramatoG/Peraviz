extends RefCounted

const TYPES := {
	"Fixture": "Fixtures", "Truss": "Trusses", "Support": "Supports",
	"SceneObject": "Scene Objects", "GroupObject": "Groups", "Layer": "Layers",
}
const LABELS := {
	"Fixture": "Fixture", "Truss": "Truss", "Support": "Support",
	"SceneObject": "Scene Object", "GroupObject": "Group", "Layer": "Layer",
}
const RUNTIME_TYPES := {
	"fixture": "Fixture", "truss": "Truss", "support": "Support",
	"scene_object": "SceneObject", "group": "GroupObject",
}

var rows: Dictionary = {}
var categories: Dictionary = {}
var children: Dictionary = {}
var by_activation: Dictionary = {}
var _sorted_modes: Dictionary = {}

func publish(source: Array, nodes: Dictionary, provider: FixtureRowProvider, canonical_available: bool) -> void:
	rows.clear()
	categories.clear()
	children.clear()
	by_activation.clear()
	_sorted_modes.clear()
	var lookup := {}
	for id: String in nodes:
		var node: Node3D = nodes[id]
		if not is_instance_valid(node) or runtime_type(node).is_empty(): continue
		var normalized := id.to_lower()
		lookup[normalized] = "" if lookup.has(normalized) else id
	var layer_names := {}
	for entry: Dictionary in source:
		if entry.type == "Layer":
			var normalized: String = entry.name.strip_edges().to_lower()
			layer_names[normalized] = int(layer_names.get(normalized, 0)) + 1
	for entry: Dictionary in source:
		var type: String = entry.type
		var key := str(entry.source_id)
		var parent := "" if entry.parent_id == -1 else str(entry.parent_id)
		var fixture_id: String = entry.fixture_id.strip_edges()
		var label: String = entry.name.strip_edges()
		var uuid: String = entry.uuid
		var activation: String = uuid.to_lower() if entry.activation_reason.is_empty() else ""
		var runtime: String = lookup.get(uuid.to_lower(), "") if entry.unique_uuid and type != "Layer" else ""
		if not runtime.is_empty() and runtime_type(nodes[runtime]) != type: runtime = ""
		if type == "Layer" and (label.is_empty() or layer_names[label.to_lower()] > 1):
			var suffix := uuid if entry.unique_uuid else "row %d" % (rows.size() + 1)
			label = "%s [%s]" % [label if not label.is_empty() else "Unnamed layer", suffix]
		elif label.is_empty():
			label = LABELS[type]
		var layer: String = entry.name.strip_edges() if type == "Layer" else rows.get(parent, {}).get("layer", "")
		_add(key, parent, type, label, layer, uuid, runtime, fixture_id, activation, entry.activation_reason)
	# Read-only previews can still project meaningful published roots.
	if canonical_available: return
	for id: String in nodes:
		var node: Node3D = nodes[id]
		if not is_instance_valid(node): continue
		var type := runtime_type(node)
		if type.is_empty(): continue
		var key := "runtime:" + id
		var owner := node.get_parent()
		var parent := ""
		while owner is Node3D:
			var owner_id := str(owner.get_meta("peraviz_object_id", ""))
			if not owner_id.is_empty() and nodes.get(owner_id) == owner and not runtime_type(owner).is_empty():
				parent = "runtime:" + owner_id
				break
			owner = owner.get_parent()
		var name_text := str(node.get_meta("peraviz_name", LABELS[type]))
		var fixture_id: String = str(provider.get_fixture_row(id).get("fixture_id", "")) if provider != null and type == "Fixture" else ""
		_add(key, parent, type, name_text, "", id, id, fixture_id, "", "No admitted canonical declaration matches this imported object.")

func _add(key: String, parent: String, type: String, label: String, layer: String,
		uuid: String, runtime: String, fixture_id: String, activation: String, reason: String) -> void:
	rows[key] = {"key": key, "type": type, "label": label, "uuid": uuid, "runtime": runtime,
		"fixture_id": fixture_id, "layer": layer, "activation": activation, "reason": reason,
		"search": " ".join([label, fixture_id, type, LABELS[type], TYPES[type], layer, uuid]).to_lower()}
	if not activation.is_empty(): by_activation[activation] = key
	if not children.has(parent): children[parent] = []
	children[parent].append(key)
	if type == "Layer": return
	if not categories.has(type): categories[type] = []
	categories[type].append(key)

func sort(mode: int, fixture_id_first: bool) -> void:
	if _sorted_modes.get(mode) == fixture_id_first: return
	var groups := categories if mode == 0 else children
	for keys: Array in groups.values(): keys.sort_custom(_compare.bind(fixture_id_first))
	_sorted_modes[mode] = fixture_id_first

func _compare(a: String, b: String, fixture_id_first: bool) -> bool:
	var first: Dictionary = rows[a]
	var second: Dictionary = rows[b]
	var order := 0
	# Keep sibling comparisons transitive when fixture and scenic rows are interleaved.
	if fixture_id_first and first.type != second.type: return first.type < second.type
	if fixture_id_first and first.type == "Fixture":
		var left: String = first.fixture_id
		var right: String = second.fixture_id
		if left.is_empty() != right.is_empty(): return not left.is_empty()
		order = left.naturalnocasecmp_to(right)
	if order == 0: order = first.label.naturalnocasecmp_to(second.label)
	if order == 0: order = first.uuid.nocasecmp_to(second.uuid)
	return a < b if order == 0 else order < 0

static func runtime_type(node: Node) -> String:
	return RUNTIME_TYPES.get(str(node.get_meta("peraviz_type", "")), "")
