extends Control

signal equipment_selected(unit_id: String, slot_id: String, instance_id: Variant)

const Style := preload("res://src/view/battle/battle_style.gd")
const SLOT_NAMES := {
	"weapon": "Weapon", "armor": "Armor",
	"accessory_1": "Accessory 1", "accessory_2": "Accessory 2",
}
const STAT_NAMES := {
	"max_hp": "Max HP", "max_ap": "Max AP", "physical_attack": "Physical attack",
	"physical_defense": "Physical defense", "art_power": "Art power",
	"art_resistance": "Art resistance", "speed": "Speed",
}
const REASONS := {
	"battle_active": "Editing locked during battle",
	"invalid_equipment_slot": "This equipment slot is unavailable.",
	"equipment_not_owned": "Not in the shared inventory",
	"wrong_equipment_slot": "Wrong equipment slot",
	"equipment_in_use": "Equipped in another slot",
	"incompatible_equipment": "Incompatible with this job",
}

var _unit_id := ""
var _slots: Array = []
var _slot_id := ""
var _editable := false
var _candidate_index := -1
var _title: Label
var _slot_buttons: GridContainer
var _candidates: VBoxContainer
var _comparison: VBoxContainer
var _apply: Button


func _ready() -> void:
	_title = Style.label("", 19, Style.MINT)
	Style.place(_title, self, Rect2(0, 0, 796, 28))
	_slot_buttons = GridContainer.new()
	_slot_buttons.columns = 2
	_slot_buttons.add_theme_constant_override("h_separation", 6)
	_slot_buttons.add_theme_constant_override("v_separation", 5)
	Style.place(_slot_buttons, self, Rect2(0, 34, 796, 73))

	Style.place(Style.label("Shared inventory", 16, Style.MINT), self, Rect2(0, 119, 230, 26))
	_candidates = _scroll(Rect2(0, 151, 237, 248))
	_comparison = _scroll(Rect2(251, 119, 545, 280))
	var comparison_scroll := _comparison.get_parent() as ScrollContainer
	comparison_scroll.get_v_scroll_bar().focus_mode = FOCUS_ALL

	_apply = Style.button("Equip selected item")
	_apply.name = "ApplyEquipment"
	_apply.disabled = true
	_apply.pressed.connect(_apply_selection)
	Style.place(_apply, self, Rect2(251, 407, 545, 36))


func render(member: Dictionary, equipment: Dictionary, editable: bool) -> void:
	var unit_id: String = member.get("unit_id", "")
	if unit_id != _unit_id:
		_slot_id = ""
	_unit_id = unit_id
	_editable = editable
	_slots = equipment.get(_unit_id, {}).get("slots", [])
	_title.text = "%s  ·  Equipment" % member["name"] if not member.is_empty() else "Equipment"
	if _selected_slot().is_empty():
		_slot_id = _slots[0]["slot_id"] if not _slots.is_empty() else ""
	_clear(_slot_buttons)
	for slot: Dictionary in _slots:
		var id: String = slot["slot_id"]
		var item: Variant = slot["current"]
		var caption := "%s  ·  %s" % [SLOT_NAMES[id], _item_name(item, "Empty")]
		if item != null and not item["enabled"]:
			caption += "  ·  Inactive"
		if not slot["enabled"]:
			caption += "  ·  Locked"
		var button := _picker(_slot_buttons, "Slot_" + id, caption, _select_slot.bind(id))
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.set_pressed_no_signal(id == _slot_id)
	_render_candidates()


func cancel_preview() -> bool:
	if _candidate_index < 0:
		return false
	var button := _candidates.get_child(_candidate_index) as Button
	button.set_pressed_no_signal(false)
	button.grab_focus()
	_candidate_index = -1
	_render_comparison()
	return true


func _select_slot(id: String) -> void:
	_slot_id = id
	for button: Button in _slot_buttons.get_children():
		button.set_pressed_no_signal(button.name == "Slot_" + id)
	_render_candidates()


func _selected_slot() -> Dictionary:
	for slot: Dictionary in _slots:
		if slot["slot_id"] == _slot_id:
			return slot
	return {}


func _render_candidates() -> void:
	_candidate_index = -1
	_clear(_candidates)
	var slot := _selected_slot()
	if not slot.is_empty():
		for candidate: Dictionary in slot["candidates"]:
			var index := _candidates.get_child_count()
			var item: Variant = candidate["item"]
			var text := _item_name(item, "Unequip")
			if item != null:
				text += "\n" + candidate["instance_id"]
			if not candidate["enabled"]:
				text += "\n" + _reason(candidate["reason"])
			var button := _picker(_candidates, "Candidate_%d" % index, text, _select_candidate.bind(index))
			button.add_theme_font_size_override("font_size", 14)
			if not candidate["enabled"]:
				button.add_theme_color_override("font_color", Style.AMBER)
				button.add_theme_color_override("font_hover_color", Style.AMBER)
				button.add_theme_color_override("font_focus_color", Style.AMBER)
		(_candidates.get_parent() as ScrollContainer).scroll_vertical = 0
	if _candidates.get_child_count() == 0:
		_line(_candidates, "No choices available.", Style.MUTED)
	_render_comparison()


func _select_candidate(index: int) -> void:
	_candidate_index = index
	for button: Button in _candidates.get_children():
		button.set_pressed_no_signal(button.get_index() == index)
	_render_comparison()


func _render_comparison() -> void:
	_clear(_comparison)
	(_comparison.get_parent() as ScrollContainer).scroll_vertical = 0
	_apply.disabled = true
	_apply.text = "Equip selected item"
	var slot := _selected_slot()
	if slot.is_empty():
		_line(_comparison, "No equipment slots available.", Style.MUTED)
		return
	if not slot["enabled"] or not _editable:
		_line(_comparison, _reason(slot["reason"] if not slot["enabled"] else "battle_active"), Style.AMBER)

	if _candidate_index < 0:
		_line(_comparison, "Select a candidate to compare.", Style.MUTED)
		_item_column(_comparison, "Current", slot["current"])
		return

	var candidate: Dictionary = slot["candidates"][_candidate_index]
	if not candidate["enabled"]:
		_line(_comparison, _reason(candidate["reason"]), Style.AMBER)
	_stat_changes(candidate["stat_changes"])
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	_comparison.add_child(columns)
	_item_column(columns, "Current", slot["current"])
	_item_column(columns, "After change", candidate["item"])
	_apply.text = "Unequip item" if candidate["instance_id"] == null else "Equip selected item"
	_apply.disabled = not (_editable and slot["enabled"] and candidate["enabled"])


func _stat_changes(changes: Array) -> void:
	_line(_comparison, "Stat changes", Style.MINT)
	if changes.is_empty():
		_line(_comparison, "No stat changes listed.", Style.MUTED)
		return
	var row := HFlowContainer.new()
	row.add_theme_constant_override("h_separation", 16)
	_comparison.add_child(row)
	for change: Dictionary in changes:
		var delta: int = change["after"] - change["before"]
		var text := "%s   %d  →  %d   (%+d)" % [
			_stat_name(change["stat"]), change["before"], change["after"], delta]
		var color := Style.MINT if delta > 0 else (Style.AMBER if delta < 0 else Style.TEXT)
		var label := Style.label(text, 14, color)
		label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		row.add_child(label)


func _item_column(parent: Container, title: String, item: Variant) -> void:
	var column := VBoxContainer.new()
	column.size_flags_horizontal = SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 2)
	parent.add_child(column)
	_line(column, title, Style.MINT)
	_line(column, _item_name(item, "Empty"))
	if item == null:
		return
	_line(column, "%s  ·  %s" % [item["rarity"], item["instance_id"]], Style.MUTED)
	if not item["enabled"]:
		_line(column, "Effects inactive", Style.AMBER)
		_line(column, _reason(item["reason"]), Style.AMBER)
	_line(column, "Base modifiers", Style.BLUE)
	var modifiers: Dictionary = item["base_modifiers"]
	if modifiers.is_empty():
		_line(column, "None", Style.MUTED)
	for stat: String in modifiers:
		_line(column, "%s  %+d" % [_stat_name(stat), modifiers[stat]])
	_line(column, "Affixes", Style.BLUE)
	if item["affixes"].is_empty():
		_line(column, "None", Style.MUTED)
	for affix: Dictionary in item["affixes"]:
		_line(column, "%s  ·  %s  %+d" % [affix["label"], _stat_name(affix["stat"]), affix["value"]])


func _apply_selection() -> void:
	if _apply.disabled:
		return
	var slot := _selected_slot()
	var candidate: Dictionary = slot["candidates"][_candidate_index]
	# The next reply resets the preview, so repeated activation needs a fresh selection.
	_apply.disabled = true
	equipment_selected.emit(_unit_id, _slot_id, candidate["instance_id"])


func _item_name(item: Variant, empty: String) -> String:
	return empty if item == null else item["label"]


func _reason(code: Variant) -> String:
	return REASONS.get(code, str(code)) if code != null else "Unavailable"


func _stat_name(stat: String) -> String:
	return STAT_NAMES.get(stat, stat.capitalize())


func _picker(parent: Node, id: String, text: String, callback: Callable) -> Button:
	var button := Style.button(text)
	button.name = id
	button.tooltip_text = text
	button.toggle_mode = true
	button.pressed.connect(callback)
	parent.add_child(button)
	return button


func _scroll(rect: Rect2) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	Style.place(scroll, self, rect)
	var contents := VBoxContainer.new()
	contents.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(contents)
	return contents


func _line(parent: Node, text: String, color := Style.TEXT) -> void:
	var label := Style.label(text, 14, color)
	label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(label)


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
