extends ConfirmationDialog

const Snapshot = preload("res://scripts/rendering/appearance_snapshot.gd")
const Profiles = preload("res://scripts/rendering/appearance_profiles.gd")

var _appearance: RefCounted
var _entry: LineEdit
var _status: Label
var _clear_button: Button
var _slot := ""
var _clearing := false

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
	_clear_button = add_button("Clear slot…", false, "clear_slot")
	custom_action.connect(func(_action: StringName) -> void: _confirm_clear())
	confirmed.connect(_commit)

func open_for(id: String) -> void:
	_slot = id
	_clearing = false
	_entry.text = _appearance.slot(id).get("name", Profiles.label(id))
	_entry.show()
	_clear_button.show()
	_status.text = ""
	title = "Rename appearance"
	dialog_text = "Enter a new name for this appearance."
	ok_button_text = "Rename"
	_validate(_entry.text)
	popup_centered(Vector2i(320, 0))
	_entry.grab_focus()
	_entry.select_all()

func _confirm_clear() -> void:
	_clearing = true
	_entry.hide()
	_clear_button.hide()
	_status.text = ""
	title = "Clear appearance"
	dialog_text = "Clear the saved appearance from %s?" % Profiles.label(_slot)
	ok_button_text = "Clear"
	_validate(_entry.text)
	get_cancel_button().grab_focus()

func _validate(value: String) -> void:
	get_ok_button().disabled = not _clearing and Snapshot.valid_name(value).is_empty()

func _commit() -> void:
	var result: Error = _appearance.clear_custom(_slot) if _clearing else _appearance.rename_custom(_slot, _entry.text)
	if result == OK: hide()
	else: _status.text = "Could not save appearance preferences. %s" % error_string(result)
