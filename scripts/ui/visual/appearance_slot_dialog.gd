extends ConfirmationDialog

const Snapshot = preload("res://scripts/rendering/appearance_snapshot.gd")
const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")

enum Action { SAVE, RENAME, CLEAR }

var _appearance: RefCounted
var _entry: LineEdit
var _status: Label
var _slot := ""
var _action := Action.SAVE

func configure(appearance: RefCounted) -> void:
	_appearance = appearance
	dialog_hide_on_ok = false
	transient = true
	exclusive = true
	var fields := VBoxContainer.new()
	add_child(fields)
	_entry = LineEdit.new()
	_entry.placeholder_text = "Profile name"
	_entry.max_length = Snapshot.NAME_LIMIT
	_entry.custom_minimum_size.x = 280
	_entry.text_changed.connect(_validate)
	fields.add_child(_entry)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fields.add_child(_status)
	confirmed.connect(_commit)

func open_for(action: Action, id: String) -> void:
	_action = action
	_slot = id
	var saved: Dictionary = _appearance.slot(id)
	_entry.text = saved.get("name", Profiles.label(id))
	_entry.visible = action != Action.CLEAR
	_status.text = ""
	match action:
		Action.SAVE:
			title = "Save appearance" if saved.is_empty() else "Overwrite appearance"
			dialog_text = "Save the current appearance to this slot." if saved.is_empty() else "Replace the saved appearance in %s?" % Profiles.label(id)
			ok_button_text = "Save" if saved.is_empty() else "Overwrite"
		Action.RENAME:
			title = "Rename appearance"
			dialog_text = "Enter a new name for this appearance."
			ok_button_text = "Rename"
		Action.CLEAR:
			title = "Clear appearance"
			dialog_text = "Clear the saved appearance from %s?" % Profiles.label(id)
			ok_button_text = "Clear"
	_validate(_entry.text)
	popup_centered(Vector2i(320, 0))
	if _entry.visible:
		_entry.grab_focus()
		_entry.select_all()

func _validate(value: String) -> void:
	get_ok_button().disabled = _action != Action.CLEAR and Snapshot.valid_name(value).is_empty()

func _commit() -> void:
	var result: Error
	match _action:
		Action.SAVE: result = _appearance.save_custom(_slot, _entry.text)
		Action.RENAME: result = _appearance.rename_custom(_slot, _entry.text)
		Action.CLEAR: result = _appearance.clear_custom(_slot)
	if result == OK: hide()
	else: _status.text = "Could not save appearance preferences. %s" % error_string(result)
