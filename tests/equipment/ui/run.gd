extends SceneTree

const Growth := preload("res://scenes/lynx/growth.tscn")
const Port := preload("res://tests/equipment/ui/mock_growth_port.gd")

var _screen: Control
var _port: Port
var _checks := 0
var _failures := 0


func _initialize() -> void:
	root.size = Vector2i(1120, 704)
	_run.call_deferred()


func _run() -> void:
	await _mount()
	await _compare_and_equip()
	await _switch_member_and_unequip()
	await _stale_revision()
	await _locks_and_versions()
	await _accessories()
	_screen.queue_free()
	await process_frame
	print("EQUIPMENT UI: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _mount() -> void:
	_port = Port.new()
	_screen = Growth.instantiate()
	_screen.bind_growth_port(_port)
	root.add_child(_screen)
	await process_frame
	_check(_button("Tab4").visible and not _has_text("No equipment configured."), "v2 adds the Equipment tab")
	await _press("Tab4")


func _compare_and_equip() -> void:
	var slots := _button("Slot_weapon").get_parent().get_children()
	var names := PackedStringArray()
	for slot: Button in slots:
		names.append(slot.name)
	_check(names == PackedStringArray(["Slot_weapon", "Slot_armor", "Slot_accessory_1", "Slot_accessory_2"]),
		"four slots appear in contract order")
	_check(_has_text("Rowan  ·  Equipment") and _has_text("Weapon  ·  Flame Sword  ·  Inactive")
		and _has_text("Effects inactive") and _has_text("Incompatible with this job"),
		"link-ineligible incumbent remains visible in an editable slot")
	_check(_button("Candidate_0").text == "Unequip" and _button("ApplyEquipment").disabled,
		"removal appears first and requires a preview")

	await _press("Candidate_1")
	_check(_has_text("Iron Sword") and _has_text("Common  ·  iron-01") and _has_text("Base modifiers")
		and _has_text("Physical attack  +4") and _has_text("Swift  ·  Speed  +2")
		and _has_text("Physical attack   33  →  37   (+4)") and _has_text("Speed   19  →  21   (+2)"),
		"first instance compares fixed properties, affixes and before/after totals")
	await _press("Candidate_2")
	_check(_has_text("Common  ·  iron-02") and _has_text("Heavy  ·  Physical attack  +2")
		and _has_text("Weight  ·  Speed  -1") and not _has_text("Swift  ·  Speed")
		and _has_text("Physical attack   33  →  39   (+6)") and _has_text("Speed   19  →  18   (-1)"),
		"same-name instance has its own ID, affixes and signed deltas")
	_key(KEY_ESCAPE)
	_check(_button("ApplyEquipment").disabled and _port.submit_calls == 0, "Escape clears the preview")

	await _press("Candidate_3")
	_check(_has_text("Wrong equipment slot") and _button("ApplyEquipment").disabled,
		"ineligible shared inventory entry can be inspected but cannot submit")
	await _press("Slot_armor")
	await _press("Candidate_0")
	_check(_has_text("Equipped in another slot") and _button("ApplyEquipment").disabled,
		"other member's armor shows the in-use reason")
	await _press("Slot_weapon")
	_button("Candidate_2").grab_focus()
	_key(KEY_ENTER)
	await process_frame
	_check(not _button("ApplyEquipment").disabled and _port.submit_calls == 0,
		"keyboard activates a candidate preview without equipping")

	_button("ApplyEquipment").grab_focus()
	_key(KEY_ENTER, true)
	for key: Key in [KEY_W, KEY_A, KEY_S, KEY_D, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT, KEY_TAB]:
		_key(key)
	await process_frame
	_check(_port.submit_calls == 0, "accept key echo, WASD, arrows and Tab send no command")
	var apply_at := _button("ApplyEquipment").get_global_rect().get_center()
	_click_at(apply_at)
	_click_at(apply_at)
	_key(KEY_ENTER, true)
	await process_frame
	_check(_port.calls == [{"view_id": "mock-growth", "revision": 5, "action": "set_equipment",
		"unit_id": Port.ROWAN, "slot_id": "weapon", "instance_id": "iron-02"}],
		"rapid clicks and key repeat submit exactly one contract command")
	_check(_has_text("Weapon  ·  Iron Sword") and _has_text("Current") and not _has_text("Effects inactive")
		and _button("ApplyEquipment").disabled, "exchange uses returned current item and resets apply")


func _switch_member_and_unequip() -> void:
	await _press("Candidate_0")
	_check(_has_text("Physical attack   39  →  33   (-6)") and _has_text("Speed   18  →  19   (+1)"),
		"unequip previews the authoritative totals")
	await _press("Member_p_mira")
	_check(_has_text("Mira  ·  Equipment") and _has_text("Weapon  ·  Empty")
		and _has_text("Armor  ·  Chain Mail") and _button("ApplyEquipment").disabled,
		"member selection switches gear and clears the previous member's preview")
	await _press("Candidate_2")
	_check(_has_text("Equipped in another slot") and _button("ApplyEquipment").disabled,
		"same instance is unavailable to another member")
	await _press("Member_p_rowan")
	await _press("Candidate_0")
	_button("ApplyEquipment").grab_focus()
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	await process_frame
	_check(_port.submit_calls == 2 and _port.calls.back()["instance_id"] == null
		and _port.calls.back()["revision"] == 6 and _has_text("Weapon  ·  Empty"),
		"Enter confirms null-instance removal once even on rapid presses")


func _stale_revision() -> void:
	await _press("Candidate_1")
	_port.submit({"view_id": "mock-growth", "revision": 7, "action": "set_equipment",
		"unit_id": Port.MIRA, "slot_id": "weapon", "instance_id": "iron-01"})
	await _press("ApplyEquipment")
	_check(_port.submit_calls == 4 and _port.calls.back()["revision"] == 7
		and _has_text("Equipment data changed. Review the refreshed choices.")
		and _has_text("Weapon  ·  Empty") and _button("ApplyEquipment").disabled,
		"stale revision is sent once and displays the latest view and rejection")
	await _press("Candidate_1")
	_check(_has_text("Equipped in another slot") and _button("ApplyEquipment").disabled,
		"the returned view updates eligibility immediately after rejection")
	await _press("Candidate_2")
	await _press("ApplyEquipment")
	_check(_port.submit_calls == 5 and _port.calls.back()["revision"] == 8
		and _has_text("Weapon  ·  Iron Sword"), "reselection uses the refreshed revision")


func _locks_and_versions() -> void:
	_port.locked_slot = "weapon"
	_screen.refresh_growth_view()
	await _press("Candidate_0")
	_check(_has_text("Weapon  ·  Iron Sword  ·  Locked")
		and _has_text("This equipment slot is unavailable.") and _button("ApplyEquipment").disabled,
		"slot lock blocks an otherwise enabled removal")
	_port.locked_slot = ""
	_port.editable = false
	_screen.refresh_growth_view()
	await _press("Candidate_0")
	await _press("ApplyEquipment")
	_check(_has_text("Editing locked during battle") and _port.submit_calls == 5,
		"read-only battle view permits inspection without submission")
	_port.version = 1
	_screen.refresh_growth_view()
	await process_frame
	_check(not _button("Tab4").visible and not _button("Slot_weapon").is_visible_in_tree()
		and _has_text("耐熱バンド（試作）  ·  Compatible"), "switching to v1 restores the legacy overview")
	_port.version = 3
	_screen.refresh_growth_view()
	_check(_has_text("Unsupported growth view version."), "unknown version displays an error")

	_screen.queue_free()
	await process_frame
	await _mount()
	await _press("Candidate_0")
	_check(_has_text("No stat changes listed.") and not _button("ApplyEquipment").disabled,
		"removing inactive equipment has no stat changes and remains available")
	await _press("ApplyEquipment")
	_check(_port.submit_calls == 1 and _port.calls.back()["instance_id"] == null
		and _has_text("Weapon  ·  Empty"), "an inactive incumbent can be removed directly")


func _accessories() -> void:
	await _press("Slot_accessory_1")
	await _press("Candidate_0")
	_check(_has_text("Max AP   10  →  12   (+2)"), "accessory previews a maximum AP change")
	await _press("ApplyEquipment")
	await _press("Slot_accessory_2")
	await _press("Candidate_0")
	_check(_has_text("Accessory 1  ·  Copper Ring") and _has_text("Accessory 2  ·  Empty")
		and _button("ApplyEquipment").disabled, "one accessory instance cannot occupy both slots")
	await _press("Slot_accessory_1")
	await _press("Candidate_0")
	await _press("ApplyEquipment")
	await _press("Slot_accessory_2")
	await _press("Candidate_0")
	await _press("ApplyEquipment")
	_check(_port.calls.back()["slot_id"] == "accessory_2" and _has_text("Accessory 1  ·  Empty")
		and _has_text("Accessory 2  ·  Copper Ring"), "shared accessory can move to the second slot after removal")


func _has_text(fragment: String, node: Node = _screen) -> bool:
	if (node is Label or node is Button) and node.is_visible_in_tree() and fragment in node.text:
		return true
	for child in node.get_children():
		if _has_text(fragment, child):
			return true
	return false


func _button(id: String) -> Button:
	return _screen.find_child(id, true, false)


func _press(id: String) -> void:
	var button := _button(id)
	if button == null:
		_check(false, "Missing button " + id)
		return
	_click_at(button.get_global_rect().get_center())
	await process_frame


func _click_at(point: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = point
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)


func _key(code: Key, echo := false) -> void:
	for pressed: bool in [true, false]:
		if echo and not pressed:
			break
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = pressed
		event.echo = echo
		root.push_input(event)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + description)
