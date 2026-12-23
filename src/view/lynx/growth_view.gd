extends Control

signal choice_selected(choice: Dictionary)
signal inheritance_selected(unit_id: String, art_ids: Array)
signal equipment_selected(unit_id: String, slot_id: String, instance_id: Variant)
signal confirmed
signal confirmation_cancelled
signal close_selected

const Style := preload("res://src/view/battle/battle_style.gd")
const EquipmentView := preload("res://src/view/lynx/equipment_view.gd")
const TABS := ["Overview", "Link & evolve", "Inheritance", "Formation"]
const EQUIPMENT_TAB := 4
const REASONS := {
	"not_learned": "Not learned",
	"not_inheritable": "Cannot be inherited",
	"native_art": "Already native to this job",
	"incompatible": "Incompatible with this job",
	"incompatible_equipment": "Incompatible equipment for this job",
	"over_capacity": "Not enough inheritance capacity",
	"insufficient_materials": "Not enough materials",
	"insufficient_learning": "Not enough learning data",
	"battle_active": "Editing locked during battle",
	"already_evolved": "Already evolved",
	"last_active_member": "Keep at least one active member",
	"no_link_to_swap": "This member has no link to exchange",
	"already_in_slot": "This member already has an active slot",
}
const STATS := {
	"physical_attack": "Physical attack", "physical_defense": "Physical defense",
	"art_power": "Art power", "art_resistance": "Art resistance", "speed": "Speed",
}

var _data: Dictionary
var _member_id: Variant
var _lynx_id: Variant
var _tab := 0
var _notice: Label
var _mode: Label
var _members: VBoxContainer
var _lynxes: VBoxContainer
var _details: VBoxContainer
var _equipment: EquipmentView
var _tabs: HBoxContainer
var _modal: ConfirmationDialog


func _ready() -> void:
	theme = Style.theme()
	var background := ColorRect.new()
	background.color = Style.BG
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var canvas := Control.new()
	add_child(canvas)
	canvas.set_anchors_and_offsets_preset(PRESET_CENTER)
	canvas.offset_left = -560
	canvas.offset_right = 560
	canvas.offset_top = -352
	canvas.offset_bottom = 352

	Style.place(Style.label("Growth & Formation", 34), canvas, Rect2(22, 21, 660, 50))
	_mode = Style.label("", 14, Style.MINT)
	Style.place(_mode, canvas, Rect2(24, 74, 780, 26))
	var close := Style.button("Close")
	close.pressed.connect(close_selected.emit)
	Style.place(close, canvas, Rect2(974, 32, 126, 36))

	_members = _column(canvas, Rect2(20, 113, 241, 258), "Party")
	_lynxes = _column(canvas, Rect2(20, 383, 241, 254), "Owned Lynxes")
	var right := _panel(canvas, Rect2(274, 113, 826, 524))
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 8)
	Style.place(_tabs, right, Rect2(14, 13, 798, 38))
	var labels := TABS + ["Equipment"]
	for index in labels.size():
		var button := Style.button(labels[index])
		button.name = "Tab%d" % index
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.pressed.connect(_select_tab.bind(index))
		_tabs.add_child(button)
	_details = _scroll(right, Rect2(15, 66, 796, 443))
	_equipment = EquipmentView.new()
	_equipment.name = "EquipmentView"
	_equipment.equipment_selected.connect(equipment_selected.emit)
	Style.place(_equipment, right, Rect2(15, 66, 796, 443))
	_notice = Style.label("", 15, Style.AMBER)
	_notice.name = "Notice"
	Style.place(_notice, canvas, Rect2(23, 642, 1074, 30))
	Style.place(Style.label("Arrows / Tab   Navigate     Enter   Confirm     Esc   Cancel confirmation",
		12, Style.MUTED), canvas, Rect2(23, 674, 1050, 22))

	_modal = ConfirmationDialog.new()
	_modal.name = "ConfirmChange"
	_modal.title = "Confirm change"
	_modal.ok_button_text = "Confirm"
	_modal.min_size = Vector2i(390, 140)
	_modal.confirmed.connect(confirmed.emit)
	_modal.canceled.connect(confirmation_cancelled.emit)
	add_child(_modal)
	render({}, "")


func render(value: Dictionary, notice: String) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	var previous := get_path_to(focus) if focus != null and is_ancestor_of(focus) else NodePath()
	var scroll := _details.get_parent() as ScrollContainer
	var offset := scroll.scroll_vertical
	_data = value
	var has_equipment: bool = value.get("version") == 2
	if not has_equipment and _tab == EQUIPMENT_TAB:
		_tab = 0
	var show_equipment := has_equipment and _tab == EQUIPMENT_TAB
	scroll.visible = not show_equipment
	_equipment.visible = show_equipment
	_notice.text = notice
	_mode.text = "Waiting for growth data"
	for area: VBoxContainer in [_members, _lynxes, _details]:
		for child in area.get_children():
			area.remove_child(child)
			child.queue_free()
	for index in _tabs.get_child_count():
		var tab: Button = _tabs.get_child(index)
		tab.visible = index != EQUIPMENT_TAB or has_equipment
		tab.disabled = value.is_empty()
		tab.set_pressed_no_signal(index == _tab)
	if value.is_empty():
		return
	_mode.text = "Formation editing available" if value["editable"] else "Read only  ·  Formation editing locked"
	_member_id = _selected_id(value["members"], "unit_id", _member_id)
	_lynx_id = _selected_id(value["lynxes"], "lynx_instance_id", _lynx_id)
	for member: Dictionary in value["members"]:
		var id: String = member["unit_id"]
		var slot: int = value["slots"].find(id)
		var placement := "Reserve" if slot < 0 else "Slot %d" % (slot + 1)
		_picker(_members, "Member_" + id, "%s  ·  %s" % [member["name"], placement],
			id == _member_id, _select_member.bind(id))
	for lynx: Dictionary in value["lynxes"]:
		var id: String = lynx["lynx_instance_id"]
		var pairing := "Unlinked" if lynx["linked_unit_id"] == null else _member_name(lynx["linked_unit_id"])
		_picker(_lynxes, "Lynx_" + id, "%s  ·  %s" % [lynx["species_name"], pairing],
			id == _lynx_id, _select_lynx.bind(id))
	var member := _find(value["members"], "unit_id", _member_id)
	match _tab:
		0: _overview(member)
		1: _links(member)
		2: _inheritance(member)
		3: _formation()
		EQUIPMENT_TAB: _equipment.render(member, value["equipment"]["members"], value["editable"])
	var restored := get_node_or_null(previous) as Button if not previous.is_empty() else null
	if restored != null and restored.is_visible_in_tree() and not restored.disabled:
		restored.grab_focus()
	elif focus == null or not is_instance_valid(focus) or not focus.is_inside_tree() \
			or not focus.is_visible_in_tree() or (focus is Button and focus.disabled):
		_tabs.get_child(_tab).grab_focus()
	scroll.set_deferred("scroll_vertical", offset)


func cancel_equipment_preview() -> bool:
	return _equipment.is_visible_in_tree() and _equipment.cancel_preview()


func _select_tab(index: int) -> void:
	var scroll := _details.get_parent() as ScrollContainer
	scroll.scroll_vertical = 0
	_tab = index
	render(_data, _notice.text)


func _select_member(id: String) -> void:
	_member_id = id
	var member := _find(_data["members"], "unit_id", id)
	if member["lynx_instance_id"] != null:
		_lynx_id = member["lynx_instance_id"]
	render(_data, _notice.text)


func _select_lynx(id: String) -> void:
	_lynx_id = id
	if _tab == 2 or _tab == 3:
		_select_tab(1)
	else:
		render(_data, _notice.text)


func _overview(member: Dictionary) -> void:
	if not member.is_empty():
		_heading(member["name"])
		var stats: Dictionary = member["stats"]
		_line("Level %d   ·   EXP %s" % [member["level"], _progress(member["exp"], member["next_level_exp"])])
		_line("HP %d/%d     AP %d/%d" % [member["hp"], stats["max_hp"], member["ap"], stats["max_ap"]])
		_line("Job  ·  %s" % _optional(member["job_name"]))
		_line("Link gauge %d/%d     Pair sync %s     Inheritance capacity %d/%d" % [
			member["link_gauge"], member["link_gauge_max"], _optional(member["sync"]),
			member["capacity_used"], member["capacity_max"]], Style.BLUE)
		var stats_line := PackedStringArray()
		for stat: String in STATS:
			stats_line.append("%s %d" % [STATS[stat], stats[stat]])
		_line("     ".join(stats_line))
		if _data["version"] == 1:
			_heading("Equipment")
			if member["equipment"].is_empty():
				_line("No equipment configured.", Style.MUTED)
			for item: Dictionary in member["equipment"]:
				var state := "Compatible" if item["enabled"] else "Kept in settings  ·  " + _reason(item["reason"])
				_line("%s  ·  %s" % [item["label"], state], Style.MINT if item["enabled"] else Style.AMBER)
	_lynx_summary()


func _lynx_summary() -> void:
	var lynx := _find(_data["lynxes"], "lynx_instance_id", _lynx_id)
	if lynx.is_empty():
		return
	_heading("%s  ·  Stage %d" % [lynx["species_name"], lynx["stage"]])
	var owner: Variant = lynx["linked_unit_id"]
	var pairing := "Unlinked" if owner == null else "Linked to " + _member_name(owner)
	_line("%s  ·  %s" % [pairing, lynx["lynx_instance_id"]])
	var member := _find(_data["members"], "unit_id", owner)
	if not member.is_empty():
		_line("Job %s   ·   Pair sync %s" % [_optional(member["job_name"]), _optional(member["sync"])])
	_line("Learning data %s   ·   Evolution %s" % [
		_progress(lynx["learning"], lynx["next_stage_learning"]), _optional(lynx["evolution_id"])],
		Style.MUTED)


func _links(member: Dictionary) -> void:
	_lynx_summary()
	_heading("Link choices" if member.is_empty() else "Link choices for " + member["name"])
	_show_choices(["change_link", "swap_link"], "unit_id", _member_id)
	_heading("Evolution candidates")
	_show_choices(["evolve"], "lynx_instance_id", _lynx_id)


func _formation() -> void:
	_heading("Active slots")
	for index in _data["slots"].size():
		var id: Variant = _data["slots"][index]
		_line("Slot %d  ·  %s" % [index + 1, "Empty" if id == null else _member_name(id)])
	_heading("Reserves")
	var names := PackedStringArray()
	for member: Dictionary in _data["members"]:
		if member["unit_id"] not in _data["slots"]:
			names.append(member["name"])
	_line("None" if names.is_empty() else ", ".join(names))
	_heading("Formation changes")
	_show_choices(["set_slot", "clear_slot"])


func _show_choices(kinds: Array, key := "", subject: Variant = null) -> void:
	var found := false
	for choice: Dictionary in _data["choices"]:
		if choice["kind"] not in kinds or (key != "" and choice[key] != subject):
			continue
		found = true
		var parts := PackedStringArray([choice["label"]])
		if choice["kind"] == "swap_link" and choice["other_unit_id"] != null:
			parts.append("Exchange with " + _member_name(choice["other_unit_id"]))
		if choice["slot_index"] != null:
			parts.append("Slot %d" % (choice["slot_index"] + 1))
		var materials := _materials(choice)
		if not materials.is_empty():
			parts.append(materials)
		if not choice["enabled"]:
			parts.append(_reason(choice["reason"]))
		_button(_details, "Choice_" + choice["option_id"], "  ·  ".join(parts),
			choice_selected.emit.bind(choice), not _data["editable"] or not choice["enabled"])
	if not found:
		_line("No choices available.", Style.MUTED)


func _inheritance(member: Dictionary) -> void:
	if member.is_empty():
		return
	_heading("%s  ·  Inheritance capacity %d/%d" % [member["name"], member["capacity_used"], member["capacity_max"]])
	var wanted := []
	for art: Dictionary in member["arts"]:
		if art["configured"]:
			wanted.append(art["art_id"])
	_heading("Configured arts in priority order")
	if wanted.is_empty():
		_line("No inheritance settings.", Style.MUTED)
	for art: Dictionary in member["arts"]:
		if art["configured"]:
			_art_row(member["unit_id"], art, wanted)
	_heading("Other arts & learning progress")
	for art: Dictionary in member["arts"]:
		if not art["configured"]:
			_art_row(member["unit_id"], art, wanted)


func _art_row(unit_id: String, art: Dictionary, wanted: Array) -> void:
	var id: String = art["art_id"]
	var summary := PackedStringArray([art["label"], art["origin"].capitalize()])
	if art["learned"]:
		summary.append("Learned")
	if art["progress"] != null and art["required"] != null:
		summary.append("Progress %d/%d" % [art["progress"], art["required"]])
	if art["capacity_cost"] != null:
		summary.append("Capacity %d" % art["capacity_cost"])
	if art["configured"]:
		summary.append("Active" if art["enabled"] else "Kept in settings")
	if art["reason"] != null:
		summary.append(_reason(art["reason"]))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	_details.add_child(row)
	var label := Style.label("  ·  ".join(summary), 15, Style.TEXT if art["enabled"] else Style.MUTED)
	label.size_flags_horizontal = SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	label.custom_minimum_size.y = 23
	row.add_child(label)
	var locked: bool = not _data["editable"]
	var index := wanted.find(id)
	if index == -1:
		if art["learned"] and art["capacity_cost"] != null and art["reason"] != "not_inheritable":
			_art_action(row, "Add_" + id, "Inherit", inheritance_selected.emit.bind(unit_id, wanted + [id]), locked)
		return
	for delta: int in [-1, 1]:
		var dest := index + delta
		var reordered := wanted.duplicate()
		var boundary := dest < 0 or dest >= wanted.size()
		if not boundary:
			reordered[index] = wanted[dest]
			reordered[dest] = id
		_art_action(row, ("Earlier_" if delta < 0 else "Later_") + id, "Earlier" if delta < 0 else "Later",
			inheritance_selected.emit.bind(unit_id, reordered), locked or boundary)
	var removed := wanted.duplicate()
	removed.erase(id)
	_art_action(row, "Remove_" + id, "Remove", inheritance_selected.emit.bind(unit_id, removed), locked)


func _art_action(row: HBoxContainer, id: String, text: String, callback: Callable, locked: bool) -> void:
	var button := _button(row, id, text, callback, locked)
	button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING


func show_confirmation(choice: Dictionary) -> void:
	var question: String = choice["label"]
	if choice["kind"] == "swap_link":
		question += "\nExchange links between %s and %s?" % [
			_member_name(choice["unit_id"]), _member_name(choice["other_unit_id"])]
	else:
		question += "\n" + _materials(choice)
	_modal.dialog_text = question
	_modal.popup_centered()
	_modal.get_cancel_button().grab_focus()


func hide_confirmation() -> void:
	_modal.hide()


func _materials(choice: Dictionary) -> String:
	var materials := PackedStringArray()
	for id: String in choice["material_cost"]:
		materials.append("%s ×%d" % [id, choice["material_cost"][id]])
	return "" if materials.is_empty() else "Materials  " + ", ".join(materials)


func _member_name(id: Variant) -> String:
	return _find(_data["members"], "unit_id", id).get("name", str(id))


func _selected_id(rows: Array, key: String, previous: Variant) -> Variant:
	if not _find(rows, key, previous).is_empty():
		return previous
	return rows[0][key] if not rows.is_empty() else null


func _find(rows: Array, key: String, id: Variant) -> Dictionary:
	for row: Dictionary in rows:
		if row[key] == id:
			return row
	return {}


func _reason(code: Variant) -> String:
	return REASONS.get(code, str(code)) if code != null else "Unavailable"


func _optional(value: Variant) -> String:
	return "—" if value == null else str(value)


func _progress(value: int, next: Variant) -> String:
	return "%d / %d" % [value, next] if next != null else "%d" % value


func _panel(parent: Node, rect: Rect2) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", Style.surface(Style.PANEL, Style.EDGE))
	Style.place(panel, parent, rect)
	return panel


func _column(parent: Node, rect: Rect2, title: String) -> VBoxContainer:
	var panel := _panel(parent, rect)
	Style.place(Style.label(title, 18, Style.MINT), panel, Rect2(12, 6, rect.size.x - 24, 32))
	return _scroll(panel, Rect2(10, 43, rect.size.x - 20, rect.size.y - 53))


func _scroll(parent: Node, rect: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.follow_focus = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Style.place(scroll, parent, rect)
	var contents := VBoxContainer.new()
	contents.size_flags_horizontal = SIZE_EXPAND_FILL
	contents.add_theme_constant_override("separation", 5)
	scroll.add_child(contents)
	return contents


func _heading(text: String) -> void:
	var label := Style.label(text, 19, Style.MINT)
	label.custom_minimum_size.y = 32
	_details.add_child(label)


func _line(text: String, tint := Style.TEXT) -> void:
	var label := Style.label(text, 15, tint)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	label.custom_minimum_size.y = 23
	_details.add_child(label)


func _picker(parent: Node, id: String, text: String, selected: bool, callback: Callable) -> void:
	var button := _button(parent, id, text, callback)
	button.toggle_mode = true
	button.set_pressed_no_signal(selected)


func _button(parent: Node, id: String, text: String, callback: Callable, locked := false) -> Button:
	var button := Style.button(text)
	button.name = id.validate_node_name()
	button.tooltip_text = text
	button.disabled = locked
	button.pressed.connect(callback)
	parent.add_child(button)
	return button
