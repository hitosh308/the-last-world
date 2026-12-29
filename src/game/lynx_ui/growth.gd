extends Control

signal close_requested

const EquipmentView := preload("res://src/view/lynx/equipment_view.gd")
const TextJA := preload("res://src/view/lynx/growth_text_ja.gd")
const ERRORS := {
	"stale_view": "This growth session changed. Review the refreshed choices.",
	"stale_revision": "The formation changed. Review the refreshed choices.",
	"stale_request": "The formation changed. Review the refreshed choices.",
	"battle_active": "Editing is locked during battle.",
	"invalid_growth_command": "That change could not be accepted.",
	"growth_option_disabled": "That choice is no longer available.",
	"insufficient_materials": "Not enough evolution materials.",
	"not_learned": "This art has not been learned.",
	"not_inheritable": "This art cannot be inherited.",
}

var _port: RefCounted
var _shown: Dictionary
var _pending_confirmation: Dictionary
var _submitting := false

@onready var _view := $View


func bind_growth_port(port: RefCounted, initial_tab := -1) -> void:
	assert(not is_node_ready(), "Bind the growth port before adding the scene to the tree.")
	_port = port
	# Older growth ports and mocks do not provide a display mode.
	$View.design_enabled = port != null and port.has_method("is_design_enabled") and port.call("is_design_enabled")
	if initial_tab >= 0:
		$View.design_enabled = true
		$View.embed(initial_tab)


func _ready() -> void:
	_view.choice_selected.connect(_choose)
	_view.inheritance_selected.connect(_inherit)
	_view.equipment_selected.connect(_equip)
	_view.confirmed.connect(_confirm_choice)
	_view.confirmation_cancelled.connect(_cancel_confirmation)
	_view.close_selected.connect(_close)
	refresh_growth_view()


func refresh_growth_view() -> void:
	if _port != null and not _submitting:
		_cancel_confirmation()
		_show(_port.call("get_view"), "")


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_echo() and event.is_action("ui_accept"):
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") and cancel_detail():
		get_viewport().set_input_as_handled()


func cancel_detail() -> bool:
	if not _pending_confirmation.is_empty():
		_cancel_confirmation()
		return true
	return _view.cancel_equipment_preview()


func _choose(choice: Dictionary) -> void:
	if not _can_submit() or not choice["enabled"]:
		return
	var command := _command("choose", choice["option_id"], null, [])
	if choice["kind"] in ["swap_link", "evolve"]:
		_pending_confirmation = command
		_view.show_confirmation(choice)
	else:
		_submit(command)


func _inherit(unit_id: String, art_ids: Array) -> void:
	if _can_submit():
		_submit(_command("set_inherited", null, unit_id, art_ids))


func _equip(unit_id: String, slot_id: String, instance_id: Variant) -> void:
	if _can_submit() and _shown["version"] == 2:
		_submit({"view_id": _shown["view_id"], "revision": _shown["revision"],
			"action": "set_equipment", "unit_id": unit_id, "slot_id": slot_id,
			"instance_id": instance_id})


func _can_submit() -> bool:
	return not _submitting and _pending_confirmation.is_empty() and _shown.get("editable", false)


func _command(action: String, option_id: Variant, unit_id: Variant, art_ids: Array) -> Dictionary:
	return {"view_id": _shown["view_id"], "revision": _shown["revision"],
		"action": action, "option_id": option_id, "unit_id": unit_id, "inherited_art_ids": art_ids}


func _confirm_choice() -> void:
	if _pending_confirmation.is_empty() or _submitting:
		return
	var command := _pending_confirmation
	_cancel_confirmation()
	_submit(command)


func _cancel_confirmation() -> void:
	_pending_confirmation = {}
	_view.hide_confirmation()


func _submit(command: Dictionary) -> void:
	_submitting = true
	var reply: Dictionary = _port.call("submit", command)
	var notice := _text("Change applied.")
	if not reply["ok"]:
		var error: Dictionary = reply["error"]
		notice = ERRORS.get(error["code"],
			EquipmentView.REASONS.get(error["code"], error.get("message", error["code"])))
		if _view.design_enabled:
			notice = TextJA.REASONS.get(error["code"], "変更を反映できませんでした。")
		if command["action"] == "set_equipment" and error["code"] == "stale_revision":
			notice = _text("Equipment data changed. Review the refreshed choices.")
	_show(reply["view"], notice)
	_submitting = false


func _show(value: Dictionary, notice: String) -> void:
	if value.get("version") not in [1, 2]:
		_shown = {}
		var message := notice if _view.design_enabled and not notice.is_empty() else _text("Unsupported growth view version.")
		_view.render({}, message)
		return
	_shown = value
	_view.render(_shown, notice)


func _close() -> void:
	if not _submitting and _pending_confirmation.is_empty():
		close_requested.emit()


func _text(english: String) -> String:
	return TextJA.UI[english] if _view.design_enabled else english
