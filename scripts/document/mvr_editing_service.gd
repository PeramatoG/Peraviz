extends RefCounted

signal changed
signal operation_committed(operation: Dictionary)
signal project_operation_committed(operation: Dictionary)

const LOCAL_ATMOSPHERE = preload("res://scripts/runtime/local_atmosphere_settings.gd")
const TransformValidation = preload("res://scripts/scene_loading/transform_validation.gd")

var activation := preload("res://scripts/document/scene_activation_service.gd").new()
var _document_identity := ""
var _saved_atmosphere := LOCAL_ATMOSPHERE.DEFAULTS
var _preview: Dictionary = {}
var transform_error := ""
var native: RefCounted
var context: Dictionary = {}
var _owner: Node
var _shell: Node
var _export_dialog: FileDialog
var _edit_menu: PopupMenu
var _busy: bool = false
var mode_error: String = ""
var mode_warnings: Array = []
var patch_error: String = ""
var patch_warnings: Array = []
var _discard_dialog: ConfirmationDialog
var _pending_open: Callable
var _pending_generation: int = -1

func configure(owner: Node, shell: Node) -> void:
	_owner = owner
	_shell = shell
	var file := MenuButton.new()
	file.text = "File"
	_shell._toolbar_menus.add_child(file)
	_shell._toolbar_menus.move_child(file, 0)
	file.get_popup().add_item("Export MVR…", 0)
	file.get_popup().id_pressed.connect(func(_id: int) -> void: export_dialog())
	file.get_popup().about_to_popup.connect(func() -> void: file.get_popup().set_item_disabled(0, native == null or not native.state().ready or _owner._scene_loading))
	var edit := MenuButton.new()
	edit.text = "Edit"
	_shell._toolbar_menus.add_child(edit)
	_shell._toolbar_menus.move_child(edit, 1)
	_edit_menu = edit.get_popup()
	_edit_menu.add_item("Undo scene edit (Ctrl+Z)", 0)
	_edit_menu.add_item("Redo scene edit (Ctrl+Y / Ctrl+Shift+Z)", 1)
	_edit_menu.id_pressed.connect(func(id: int) -> void: history(id == 1))
	_edit_menu.about_to_popup.connect(_sync_menu)
	_export_dialog = FileDialog.new()
	_export_dialog.title = "Export current MVR document"
	_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_export_dialog.filters = PackedStringArray(["*.mvr ; MVR document"])
	_owner.get_node("UIRoot").add_child(_export_dialog)
	_export_dialog.file_selected.connect(func(path: String) -> void: export_mvr(path))
	_discard_dialog = ConfirmationDialog.new()
	_discard_dialog.title = "Unsaved project edits"
	_discard_dialog.dialog_text = "Save a PVZ to retain project edits. Discard the unsaved edits?"
	_discard_dialog.ok_button_text = "Discard and continue"
	_discard_dialog.cancel_button_text = "Keep editing"
	_owner.get_node("UIRoot").add_child(_discard_dialog)
	_discard_dialog.confirmed.connect(_discard_confirmed)
	_discard_dialog.canceled.connect(func() -> void: _pending_open = Callable())
	_owner._ui_controller.open_guard = guard_open
	_owner.get_tree().auto_accept_quit = false
	_owner.get_window().close_requested.connect(_request_quit)
	changed.connect(_on_changed)

func _on_changed() -> void:
	_shell.set_project_name(_shell._project_label.tooltip_text)
	_sync_menu()

func open_scene(path: String, project_context: Dictionary = {}) -> void:
	retire()
	if _owner._status_presenter != null: _owner._status_presenter.clear_critical()
	context = project_context.duplicate(true)
	_saved_atmosphere = LOCAL_ATMOSPHERE.read(context.get("visual_settings", {}).get(LOCAL_ATMOSPHERE.KEY))
	_document_identity = Crypto.new().generate_random_bytes(16).hex_encode()
	if ClassDB.class_exists("PeravizMvrDocument"):
		native = ClassDB.instantiate("PeravizMvrDocument")
		if not native.open(ProjectSettings.globalize_path(path)): _message("MVR editing unavailable: " + str(native.state().error))
		var stored: Variant = context.get("scene_activation", {})
		activation.open(native.activation_hierarchy(), stored if stored is Dictionary else {})
	changed.emit()

func retire() -> void:
	cancel_transform_preview()
	_document_identity = ""
	_pending_open = Callable()
	if _discard_dialog != null: _discard_dialog.hide()
	native = null
	activation.open({}, {})
	context.clear()
	changed.emit()

func state() -> Dictionary:
	if native == null: return {"ready": false, "dirty": false, "can_undo": false, "can_redo": false}
	var report: Dictionary = native.state()
	report["dirty"] = report.dirty or activation.state.is_dirty() or local_atmosphere() != _saved_atmosphere
	report["project_revision"] = activation.state.revision
	return report

func project_context_for_save() -> Dictionary:
	var preserved := context.duplicate()
	preserved["scene_activation"] = activation.state.metadata()
	return preserved

func reinstall_runtime_activation() -> bool:
	var suspended := {}
	for id: String in activation.state.inactive_ids(): suspended[id] = false
	return _install_runtime_activation(activation.fixtures(suspended))

func install_activation() -> bool:
	activation.install(_owner._node_index)
	var effective := activation.install_visibility()
	if effective.is_empty(): return true
	_owner._rebuild_loaded_bounds()
	return _install_runtime_activation(activation.fixtures(effective))

func _install_runtime_activation(fixtures: Dictionary) -> bool:
	if fixtures.is_empty(): return true
	var runtime = _owner._dmx_controller._dmx_fixture_runtime
	var adapter = _owner._fixture_light_apply_service._dense_adapter
	return runtime != null and adapter != null and runtime.install_fixture_activation(fixtures, adapter,
		_owner._dmx_controller._dmx_receiver, _owner._native_target_registry)

func apply_activation(ids: PackedStringArray, enabled: bool) -> bool:
	if _shell._placement_tools != null: _shell._placement_tools.cancel()
	var error := _edit_error()
	if not error.is_empty():
		_message(error)
		return false
	var rows: Variant = activation.state.requests(ids, enabled)
	if rows == null:
		_message("Selection contains an unavailable or ambiguous activation identity.")
		return false
	if rows.is_empty(): return true
	if not native.prepare_activation(rows):
		_message(str(native.state().error))
		return false
	return _commit_activation(rows, "Enable objects" if enabled else "Disable objects")

func _commit_activation(rows: Array, description: String) -> bool:
	var effective: Variant = activation.state.stage(rows)
	if effective == null or not _install_runtime_activation(activation.fixtures(effective)):
		native.cancel()
		_message("Object activation could not be applied at the current runtime boundary.")
		return false
	if not native.commit(): return false
	activation.apply(effective)
	activation.state.commit(rows, effective)
	var affected := PackedStringArray(effective.keys())
	for row: Dictionary in rows:
		if not effective.has(row.object_uuid): affected.append(row.object_uuid)
	activation.notify_changed(affected)
	_shell._highlight._refresh()
	project_operation_committed.emit({"scope": "project", "description": description,
		"operation_id": "%s:project:%d" % [_document_identity, activation.state.revision],
		"revision": activation.state.revision, "changes": rows})
	changed.emit()
	return true

func fixture(id: String) -> Dictionary:
	return native.fixture(id) if native != null else {"editable": false, "reason": "Unavailable in this preview: no canonical MVR document"}

func _edit_error(allow_preview: bool = false) -> String:
	if native == null: return "No canonical MVR document is open."
	if _owner._scene_load_failed: return "Reopen the scene before editing its presentation."
	if _busy or (not allow_preview and not _preview.is_empty()) or _owner._scene_loading or _owner._dmx_controller.is_rebuilding():
		return "Wait for the current scene operation to finish."
	return ""

func object_transform(id: String, world: bool) -> Dictionary:
	if native == null or _shell.selection.node_for(id) == null:
		return {"editable": false, "reason": "Select an editable canonical MVR scene object."}
	return native.object_transform(id, world)

func apply_transform_component(ids: PackedStringArray, world: bool, rotate: bool, axis: int, value: float) -> bool:
	var error := _edit_error()
	if not error.is_empty(): return _transform_failure(error)
	if not native.prepare_transform_component(ids, world, rotate, axis, value):
		return _transform_failure(str(native.state().error))
	transform_error = ""
	return await _commit_pending("local", "Rotate objects" if rotate else "Move objects")

# The caller supplies canonical parent-local matrices and the revision on which they were based.
func apply_transforms(changes: Array, revision: int, origin: String = "external", description: String = "Set placement") -> bool:
	var error := _edit_error(true)
	if not error.is_empty():
		cancel_transform_preview()
		return _transform_failure(error)
	if not native.prepare_transforms(changes, revision):
		cancel_transform_preview()
		return _transform_failure(str(native.state().error))
	transform_error = ""
	var committed: bool = await _commit_pending(origin, description)
	cancel_transform_preview()
	return committed

# Each accepted preview replaces the previous one directly, preserving canonical rollback baselines.
func preview_transforms(changes: Array, revision: int) -> bool:
	transform_error = _edit_error(true)
	if not transform_error.is_empty(): return false
	if not native.prepare_transforms(changes, revision, true):
		transform_error = str(native.state().error)
		return false
	var values: Array = native.pending_values()
	native.cancel()
	var staged := _stage_placement_nodes(values)
	if staged.size() != values.size():
		transform_error = "A published object is missing or its runtime placement disagrees with the source matrix."
		return false
	_apply_placement_preview(staged)
	return true

func cancel_transform_preview() -> void:
	_apply_placement_preview({})

func _transform_failure(error: String) -> bool:
	transform_error = error if not error.is_empty() else "Invalid placement request."
	_message(transform_error)
	return false

func _stage_placement_nodes(values: Array) -> Dictionary:
	var staged := {}
	for row in values:
		var id: String = row.object_uuid
		var node: Node3D = _shell.selection.node_for(id)
		var placement: Transform3D = row.runtime_transform
		if not is_instance_valid(node) or not node.is_inside_tree() or node.top_level or not placement.is_finite():
			return {}
		var previous: Dictionary = _preview.get(id, {})
		var committed: Transform3D = previous.get("before", node.transform)
		var expected: Transform3D = previous.get("after", committed)
		if not TransformValidation.is_basis_valid(placement.basis) or not committed.is_equal_approx(row.runtime_before):
			return {}
		if not node.transform.is_equal_approx(expected) or (not previous.is_empty() and previous.node != node):
			return {}
		staged[id] = {"node": node, "before": committed, "after": placement}
	return staged

func _apply_placement_preview(staged: Dictionary) -> void:
	for id: String in _preview:
		if not staged.has(id):
			var previous: Dictionary = _preview[id]
			if is_instance_valid(previous.node) and previous.node.transform != previous.before:
				previous.node.transform = previous.before
	for entry: Dictionary in staged.values():
		if entry.node.transform != entry.after:
			entry.node.transform = entry.after
	_preview = staged

func _commit_transforms(values: Array) -> bool:
	if values.is_empty(): return native.commit()
	var staged := _stage_placement_nodes(values)
	if staged.size() != values.size():
		cancel_transform_preview()
		native.cancel()
		return _transform_failure("A published object is missing or its runtime placement disagrees with the source matrix.")
	_apply_placement_preview(staged)
	if not _owner._loader.commit_document_transforms(native):
		cancel_transform_preview()
		native.cancel()
		return _transform_failure("The native scene could not publish the prepared placement.")
	_preview = {}
	return true

# This local commit receipt is separate from any future shared-session sequence.
func _publish_operation(values: Array, origin: String, description: String, base: int) -> void:
	var revision: int = native.state().revision
	if revision == base: return
	var canonical: Array = []
	for row: Dictionary in values:
		var result := row.duplicate()
		result.erase("runtime_transform")
		result.erase("runtime_before")
		canonical.append(result)
	operation_committed.emit({"scope": "canonical", "document_id": _document_identity,
		"operation_id": "%s:%d" % [_document_identity, revision], "origin": origin,
		"base_revision": base, "revision": revision, "description": description, "changes": canonical})
	changed.emit()

func apply(ids: PackedStringArray, axis: int, value: bool) -> bool:
	var error := _edit_error()
	if not error.is_empty():
		_message(error)
		return false
	for id in ids:
		var node: Node = _shell.selection.node_for(id)
		if node == null or str(node.get_meta("peraviz_type","")) != "fixture":
			_message("Select canonical published fixtures only; no document change was made.")
			return false
	if not native.prepare(ids,axis,value):
		_message(str(native.state().error))
		return false
	return await _commit_pending()

# Canonical rows come from the document; parser capabilities only annotate supported routing.
func patch_fixture(id: String) -> Dictionary:
	var result := fixture(id).duplicate(true)
	var capabilities: Dictionary = _owner._loader.document_patch_info(id)
	result["breaks"] = capabilities.get("breaks", [])
	var runtime = _owner._dmx_controller._dmx_fixture_runtime
	result["clipped"] = runtime != null and runtime.clipped_fixtures.has(id)
	if not capabilities.get("editable", false):
		result["patch_editable"] = false
		result["patch_reason"] = capabilities.get("reason", "Selected GDTF mode is unavailable")
	return result

func apply_patch(id: String, break_id: int, universe: int, address: int, operation: String = "set") -> bool:
	patch_error = ""
	patch_warnings.clear()
	patch_error = _edit_error()
	if not patch_error.is_empty():
		_message(patch_error)
		return false
	var node: Node = _shell.selection.node_for(id)
	if node == null or str(node.get_meta("peraviz_type", "")) != "fixture":
		patch_error = "Select a canonical published fixture."
		return false
	if not native.prepare_patch(id, break_id, universe, address, operation):
		patch_error = str(native.state().error)
		_message(patch_error)
		return false
	return await _commit_pending()

func mode_fixture(id: String) -> Dictionary:
	var result := fixture(id)
	var catalog: Dictionary = _owner._loader.document_mode_catalog(id)
	result.merge(catalog)
	if not catalog.get("current_available", false):
		result["mode_unavailable"] = catalog.get("diagnostic", "")
		if result["mode_unavailable"].is_empty():
			result["mode_unavailable"] = "The authored mode is unavailable. Choose a usable GDTF mode."
	return result

func mode_has_potential_overlap(id: String, mode: String, assignments: Array = []) -> bool:
	return _owner._loader.document_mode_has_potential_overlap(id, mode, assignments)

func apply_mode(id: String, mode: String, assignments: Array = []) -> bool:
	mode_error = _edit_error()
	if not mode_error.is_empty():
		_message(mode_error)
		return false
	var node: Node = _shell.selection.node_for(id)
	if node == null or str(node.get_meta("peraviz_type", "")) != "fixture": return false
	_busy = true
	return await _commit_mode(id, mode, assignments)

func _commit_mode(id: String, mode: String, assignments: Array = [], description: String = "Change DMX mode") -> bool:
	mode_error = ""
	mode_warnings.clear()
	var base: int = native.state().revision
	var started := Time.get_ticks_usec()
	var stage: Dictionary = _owner._loader.stage_document_mode(native, id, mode, int(_owner._dmx_controller._dmx_universe_offset_input.value), assignments)
	_owner._scene_setup_resource_metrics["mode_prepare_ms"] = (Time.get_ticks_usec() - started) / 1000.0
	if stage.get("unchanged", false):
		_busy = false
		return true
	var values: Array = native.pending_values()
	if stage.get("ok", false):
		mode_error = await preload("res://scripts/document/fixture_mode_transaction.gd").install(_owner, native, stage, _owner._scene_load_generation)
	else:
		mode_error = str(stage.get("error", "The mode is unavailable."))
	if not mode_error.is_empty():
		_owner._loader.cancel_document_mode()
		native.cancel()
		_busy = false
		_message(mode_error, StatusPresenter.Severity.CRITICAL if _owner._scene_load_failed else StatusPresenter.Severity.ERROR)
		return false
	mode_warnings = stage.get("warnings", [])
	_busy = false
	_publish_operation(values, "local", description, base)
	if _owner._status_presenter != null: _owner._status_presenter.notify_warnings(mode_warnings)
	return true

func local_atmosphere() -> Dictionary:
	return _owner._project_visual_settings.get(LOCAL_ATMOSPHERE.KEY, LOCAL_ATMOSPHERE.DEFAULTS)

func set_local_atmosphere(value: Dictionary) -> bool:
	var settings := LOCAL_ATMOSPHERE.read(value)
	var before := local_atmosphere()
	if before == settings: return true
	var error := _edit_error()
	if not error.is_empty():
		_message(error)
		return false
	if not native.prepare_local_atmosphere(JSON.stringify(before, "", true, true), JSON.stringify(settings, "", true, true)):
		_message(str(native.state().error))
		return false
	return _commit_local_atmosphere()

func _commit_local_atmosphere() -> bool:
	var rows: Array = native.pending_values()
	if rows.size() != 1 or LOCAL_ATMOSPHERE.read(JSON.parse_string(rows[0].previous_atmosphere)) != local_atmosphere():
		native.cancel()
		_message("The atmosphere changed before the operation could be applied.")
		return false
	var settings := LOCAL_ATMOSPHERE.read(JSON.parse_string(rows[0].atmosphere))
	if not native.commit(): return false
	_owner._apply_visual_settings({LOCAL_ATMOSPHERE.KEY: settings})
	if _owner.visual_settings_window != null:
		_owner.visual_settings_window.configure.call_deferred(_owner._project_visual_settings)
	changed.emit()
	return true

func history(redo: bool) -> bool:
	var error := _edit_error()
	if not error.is_empty():
		_message(error)
		return false
	if not native.prepare_history(redo): return false
	if native.pending_local_atmosphere(): return _commit_local_atmosphere()
	if native.pending_activation():
		return _commit_activation(native.pending_values(), "Redo object activation" if redo else "Undo object activation")
	return await _commit_pending("local", "Redo scene edit" if redo else "Undo scene edit")

# The staged native document command is published only after the exclusive runtime boundary succeeds.
func _commit_pending(origin: String = "local", description: String = "") -> bool:
	_busy = true
	if native.pending_mode(): return await _commit_mode("", "", [], description)
	var values: Array = native.pending_values()
	var base: int = native.state().revision
	if native.pending_transform():
		var placed := _commit_transforms(values)
		_busy = false
		if placed: _publish_operation(values, origin, description, base)
		return placed
	var runtime = _owner._dmx_controller._dmx_fixture_runtime
	if native.pending_patch(): return await _commit_patch(values, runtime, base, description)
	var triples := PackedInt32Array()
	if runtime != null:
		for row in values:
			var id: int = int(runtime._native_fixture_ids_by_uuid.get(row.fixture_uuid, -1))
			if id > 0: triples.append_array(PackedInt32Array([id,int(row.pan),int(row.tilt)]))
	if not triples.is_empty():
		var adapter = _owner._fixture_light_apply_service._dense_adapter
		if adapter == null or not adapter._native.set_fixture_inversions(runtime._native_visual_runtime,adapter._generation,triples):
			native.cancel()
			_busy = false
			_message("MVR edit rejected: the native runtime is not at a safe document transaction boundary.")
			return false
	_owner._loader.sync_document_inversions(values)
	var committed: bool = native.commit()
	if runtime != null and not triples.is_empty():
		# Poll the existing presentation owner with held native input; no packet or geometry rebuild is required.
		runtime.apply_visual_frame(_owner._dmx_controller._dmx_receiver,_owner,_owner._fixture_light_apply_service,0.0)
	_busy = false
	if committed: _publish_operation(values, origin, description if not description.is_empty() else "Change Pan/Tilt inversion", base)
	return committed

# Replace routes in place, or install a new renderer layout when clipping changes the available controls.
func _commit_patch(values: Array, runtime, base: int, description: String) -> bool:
	var row: Dictionary = values[0]
	var candidate: Dictionary = _owner._loader.stage_document_patch(row.fixture_uuid, row.addresses, int(_owner._dmx_controller._dmx_universe_offset_input.value), native)
	var adapter = _owner._fixture_light_apply_service._dense_adapter
	var ok: bool = candidate.get("ok", false) and runtime != null and adapter != null
	var rebind: bool = candidate.get("rebind", false)
	var error: String = candidate.get("error", "Native runtime could not safely install the patch; no edit was committed.")
	if ok and rebind:
		error = await preload("res://scripts/document/fixture_mode_transaction.gd").install(_owner, native, candidate, _owner._scene_load_generation)
		ok = error.is_empty()
	elif ok:
		ok = adapter._native.apply_document_patch(runtime._native_visual_runtime, adapter._generation, _owner._loader)
	if not ok:
		native.cancel()
		_owner._loader.cancel_document_patch()
		if rebind: _owner._loader.cancel_document_mode()
		patch_error = "MVR break %d: %s" % [int(row.patch_break), error]
		_busy = false
		_message(patch_error, StatusPresenter.Severity.CRITICAL if _owner._scene_load_failed else StatusPresenter.Severity.ERROR)
		return false
	var committed: bool = rebind or native.commit()
	patch_error = ""
	patch_warnings = candidate.get("warnings", [])
	if not rebind:
		runtime.clipped_fixtures = candidate.clipped_fixtures
		runtime._receiver_subscription_generation = -1
		_owner._fixture_row_provider.set_dmx_state(runtime._bindings, runtime._unbound)
		runtime.apply_visual_frame(_owner._dmx_controller._dmx_receiver, _owner, _owner._fixture_light_apply_service, 0.0)
	_busy = false
	if committed: _publish_operation(values, "local", description if not description.is_empty() else "Change DMX patch", base)
	if _owner._status_presenter != null: _owner._status_presenter.notify_warnings(patch_warnings)
	return committed

func mark_saved() -> void:
	if native != null: native.mark_saved()
	activation.state.mark_saved()
	_saved_atmosphere = local_atmosphere().duplicate(true)
	changed.emit()

func export_dialog() -> void:
	if native == null or not native.state().ready: return
	_export_dialog.current_file = "edited-scene.mvr"
	_export_dialog.popup_centered_ratio(0.75)

func export_mvr(path: String) -> bool:
	if native == null or _busy or _owner._scene_loading: return false
	if path.get_extension().to_lower() != "mvr": path += ".mvr"
	var ok: bool = native.export_mvr(ProjectSettings.globalize_path(path))
	_message("Exported current MVR: " + path if ok else "MVR export failed: " + str(native.state().error), StatusPresenter.Severity.INFO if ok else StatusPresenter.Severity.ERROR)
	return ok

func _sync_menu() -> void:
	var current := state()
	_edit_menu.set_item_disabled(0, not current.can_undo or _busy or _owner._scene_loading)
	_edit_menu.set_item_disabled(1, not current.can_redo or _busy or _owner._scene_loading)

func _message(text: String, severity: StatusPresenter.Severity = StatusPresenter.Severity.ERROR) -> void:
	if _owner._status_presenter != null: _owner._status_presenter.notify(text, severity)

func is_busy() -> bool:
	return _busy or not _preview.is_empty()

func guard_open(action: Callable) -> bool:
	if is_busy() or _owner._dmx_controller.is_rebuilding():
		_message("Wait for the current scene operation to finish.", StatusPresenter.Severity.WARNING)
		return false
	if not state().dirty: return true
	_pending_open = action
	_pending_generation = _owner._scene_load_generation
	_discard_dialog.popup_centered()
	return false

func _discard_confirmed() -> void:
	var action := _pending_open
	_pending_open = Callable()
	if _pending_generation == _owner._scene_load_generation and action.is_valid(): action.call()

func _request_quit() -> void:
	var action := Callable(_owner.get_tree(), "quit")
	if guard_open(action): action.call()
