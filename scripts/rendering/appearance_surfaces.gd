extends RefCounted

const CLAY := preload("res://scripts/shaders/technical_clay.gdshader")

var _mode := ""
var _originals: Dictionary = {}
var _polished: Dictionary = {}
var _clay: ShaderMaterial

func apply(root: Node, mode: String) -> void:
	if mode != _mode:
		_restore()
		_mode = mode
	apply_subtree(root)

func apply_subtree(root: Node) -> void:
	if _mode.is_empty() or not is_instance_valid(root): return
	_prune()
	_visit(root)

func clear() -> void:
	_restore()
	_polished.clear()
	_mode = ""

func _restore() -> void:
	for record: Dictionary in _originals.values():
		var instance: MeshInstance3D = record.node.get_ref()
		if instance == null: continue
		if record.override != null:
			instance.material_override = record.override
		else:
			for surface: int in record.surfaces:
				if surface < instance.get_surface_override_material_count():
					instance.set_surface_override_material(surface, record.surfaces[surface])
	_originals.clear()

func _prune() -> void:
	for id: int in _originals.keys():
		if _originals[id].node.get_ref() == null: _originals.erase(id)

func _visit(node: Node) -> void:
	if node is Light3D or bool(node.get_meta("peraviz_is_emitter", false)) \
			or bool(node.get_meta("peraviz_is_beam", false)) or bool(node.get_meta("peraviz_is_lens", false)):
		return
	if node is MeshInstance3D and node.mesh != null: _apply_mesh(node)
	for child in node.get_children(): _visit(child)

func _apply_mesh(instance: MeshInstance3D) -> void:
	var id := instance.get_instance_id()
	if _originals.has(id): return
	var original := instance.material_override
	if original != null:
		var variant := _styled(original)
		if variant == null: return
		_originals[id] = {"node": weakref(instance), "override": original}
		instance.material_override = variant
		return
	var sources := {}
	for surface in range(instance.get_surface_override_material_count()):
		var variant := _styled(instance.get_active_material(surface))
		if variant == null: continue
		sources[surface] = instance.get_surface_override_material(surface)
		instance.set_surface_override_material(surface, variant)
	if not sources.is_empty():
		_originals[id] = {"node": weakref(instance), "override": null, "surfaces": sources}

func _styled(source: Material) -> Material:
	if source != null and (not source is BaseMaterial3D or source.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED \
			or source.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED or source.next_pass != null):
		return null
	if _mode == "clay":
		if _clay == null:
			_clay = ShaderMaterial.new()
			_clay.shader = CLAY
		return _clay
	if source == null or source.emission_enabled: return null
	var id := source.get_instance_id()
	if not _polished.has(id):
		var finish := source.duplicate() as BaseMaterial3D
		finish.roughness = clampf(source.roughness * 0.76, 0.18, 1.0)
		finish.metallic_specular = maxf(source.metallic_specular, 0.53)
		# Keep the original resource alive so its instance ID cannot be reused.
		_polished[id] = [source, finish]
	return _polished[id][1]
