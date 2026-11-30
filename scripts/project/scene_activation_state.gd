extends RefCounted

# Maps UUIDs from the native document's authored scene hierarchy.
var _parents: Dictionary = {}
var _children: Dictionary = {}
var _disabled: Dictionary = {}
var _inactive: Dictionary = {}
var _saved: Dictionary = {}
var _dirty_count := 0
var revision := 0

func open(hierarchy: Dictionary, stored: Dictionary) -> void:
	_parents = hierarchy
	_children.clear()
	_disabled.clear()
	_inactive.clear()
	_saved.clear()
	revision = 0
	_dirty_count = 0
	for id: String in _parents:
		var parent: String = _parents[id]
		if not _children.has(parent): _children[parent] = []
		_children[parent].append(id)
	if stored.get("version") != 1 or not stored.get("disabled_objects") is Array: return
	if stored.disabled_objects.size() > 100000: return
	for raw: Variant in stored.disabled_objects:
		if raw is String and _parents.has(raw.to_lower()):
			_disabled[raw.to_lower()] = true
	_saved = _disabled.duplicate()
	var all := PackedStringArray(_disabled.keys())
	var effective := _project(all, _disabled)
	for id: String in effective:
		if not effective[id]: _inactive[id] = true

func editable(id: String) -> bool:
	return _parents.has(id.to_lower())

func explicit_enabled(id: String) -> bool:
	return not _disabled.has(id.to_lower())

func effective_enabled(id: String) -> bool:
	return not _inactive.has(id.to_lower())

func is_dirty() -> bool:
	return _dirty_count != 0

func metadata() -> Dictionary:
	var ids: Array = _disabled.keys()
	ids.sort()
	return {"version": 1, "disabled_objects": ids}

func mark_saved() -> void:
	_saved = _disabled.duplicate()
	_dirty_count = 0

func disabled_ids() -> PackedStringArray:
	return PackedStringArray(_disabled.keys())

func requests(ids: PackedStringArray, enabled: bool) -> Variant:
	var rows: Array = []
	var seen := {}
	for raw: String in ids:
		var id := raw.to_lower()
		if not editable(id) or seen.has(id): return null
		seen[id] = true
		var before := explicit_enabled(id)
		if before != enabled:
			rows.append({"object_uuid": id, "previous_enabled": before, "enabled": enabled})
	return rows

func stage(rows: Array) -> Variant:
	var explicit := _disabled.duplicate()
	var ids := PackedStringArray()
	for row: Dictionary in rows:
		var id: String = row.object_uuid
		if not editable(id) or explicit_enabled(id) != row.previous_enabled: return null
		if row.enabled: explicit.erase(id)
		else: explicit[id] = true
		ids.append(id)
	return _project(ids, explicit)

# Visit each affected subtree once, even if its root and descendants were selected.
func _project(ids: PackedStringArray, explicit: Dictionary) -> Dictionary:
	var requested := {}
	for id: String in ids: requested[id] = true
	var changes := {}
	for id: String in requested:
		var parent: String = _parents[id]
		var inherited := true
		var covered := false
		while not parent.is_empty():
			if requested.has(parent):
				covered = true
				break
			inherited = inherited and not explicit.has(parent)
			parent = _parents[parent]
		if covered: continue
		var pending: Array = [[id, inherited]]
		while not pending.is_empty():
			var item: Array = pending.pop_back()
			var child: String = item[0]
			var enabled: bool = item[1] and not explicit.has(child)
			if enabled != effective_enabled(child): changes[child] = enabled
			for descendant: String in _children.get(child, []): pending.append([descendant, enabled])
	return changes

func commit(rows: Array, effective: Dictionary) -> void:
	for row: Dictionary in rows:
		var id: String = row.object_uuid
		var saved_enabled := not _saved.has(id)
		_dirty_count += int(row.enabled != saved_enabled) - int(row.previous_enabled != saved_enabled)
		if row.enabled: _disabled.erase(id)
		else: _disabled[id] = true
	for id: String in effective:
		if effective[id]: _inactive.erase(id)
		else: _inactive[id] = true
	revision += 1

func inactive_ids() -> Dictionary:
	return _inactive
