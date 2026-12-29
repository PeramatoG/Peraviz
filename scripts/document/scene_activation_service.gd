extends RefCounted

const State = preload("res://scripts/project/scene_activation_state.gd")

signal changed(ids: PackedStringArray)
var state := State.new()
const COLLISION_LAYER := &"peraviz_activation_collision_layer"
var _nodes: Dictionary = {}

func open(hierarchy: Dictionary, stored: Dictionary) -> void:
	state.open(hierarchy, stored)
	_nodes.clear()

func install(nodes: Dictionary) -> void:
	_nodes.clear()
	for id: String in nodes:
		if state.editable(id): _nodes[id.to_lower()] = nodes[id]

func apply(effective: Dictionary) -> void:
	for id: String in effective:
		var node: Node3D = _nodes.get(id)
		if not is_instance_valid(node): continue
		var enabled: bool = effective[id]
		node.visible = enabled
		var pending: Array[Node] = [node]
		while not pending.is_empty():
			var child: Node = pending.pop_back()
			var owner_id := str(child.get_meta("peraviz_object_id", "")).to_lower()
			if child != node and _nodes.get(owner_id) == child: continue
			if child is CollisionObject3D:
				if enabled and child.has_meta(COLLISION_LAYER):
					child.collision_layer = int(child.get_meta(COLLISION_LAYER))
					child.remove_meta(COLLISION_LAYER)
				elif not enabled and not child.has_meta(COLLISION_LAYER):
					child.set_meta(COLLISION_LAYER, child.collision_layer)
					child.collision_layer = 0
			for descendant in child.get_children(): pending.append(descendant)

func install_visibility() -> Dictionary:
	var changes := {}
	for id: String in state.inactive_ids(): changes[id] = false
	apply(changes)
	return changes

func fixtures(effective: Dictionary) -> Dictionary:
	var changes := {}
	for id: String in effective:
		var node: Node3D = _nodes.get(id)
		if is_instance_valid(node) and node.get_meta("peraviz_type", "") == "fixture":
			var uuid := str(node.get_meta("peraviz_fixture_uuid", id))
			changes[uuid] = effective[id]
	return changes

func notify_changed(ids: PackedStringArray) -> void:
	changed.emit(ids)
