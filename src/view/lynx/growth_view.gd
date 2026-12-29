extends Control

signal choice_selected(choice: Dictionary)
signal inheritance_selected(unit_id: String, art_ids: Array)
signal equipment_selected(unit_id: String, slot_id: String, instance_id: Variant)
signal confirmed
signal confirmation_cancelled
signal close_selected

const Style := preload("res://src/view/battle/battle_style.gd")
const EquipmentView := preload("res://src/view/lynx/equipment_view.gd")
const TextJA := preload("res://src/view/lynx/growth_text_ja.gd")
const Horizon := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const EQUIPMENT_TAB := 4
const CANVAS_SIZE := Vector2(1120, 704)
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

var design_enabled := false
var _data: Dictionary
var _member_id: Variant
var _lynx_id: Variant
var _tab := 0
var _embedded := false
var _notice: Label
var _mode: Label
var _members: VBoxContainer
var _lynxes: VBoxContainer
var _details: VBoxContainer
var _equipment: EquipmentView
var _tabs: HBoxContainer
var _modal: ConfirmationDialog


func embed(tab: int) -> void:
	_embedded = true
	_tab = tab


func _ready() -> void:
	theme = Style.theme()
	if design_enabled:
		theme.default_font = Horizon.JAPANESE_FONT if _embedded else TextJA.FONT
	var background := ColorRect.new()
	background.color = Style.BG
	add_child(background)
	background.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var canvas := Control.new()
	add_child(canvas)
	if _embedded:
		canvas.size = CANVAS_SIZE
		resized.connect(_fit_canvas.bind(canvas))
		_fit_canvas(canvas)
	else:
		canvas.set_anchors_and_offsets_preset(PRESET_CENTER)
		canvas.offset_left = -CANVAS_SIZE.x / 2
		canvas.offset_right = CANVAS_SIZE.x / 2
		canvas.offset_top = -CANVAS_SIZE.y / 2
		canvas.offset_bottom = CANVAS_SIZE.y / 2

	Style.place(Style.label(_text("Growth & Formation"), 34), canvas, Rect2(22, 21, 660, 50))
	_mode = Style.label("", 14, Style.MINT)
	Style.place(_mode, canvas, Rect2(24, 74, 780, 26))
	var close := Style.button("メニューへ戻る" if _embedded else _text("Close"))
	close.pressed.connect(close_selected.emit)
	Style.place(close, canvas, Rect2(974, 32, 126, 36))

	_members = _column(canvas, Rect2(20, 113, 241, 258), _text("Party"))
	_lynxes = _column(canvas, Rect2(20, 383, 241, 254), _text("Owned Lynxes"))
	var right := _panel(canvas, Rect2(274, 113, 826, 524))
	_tabs = HBoxContainer.new()
	_tabs.add_theme_constant_override("separation", 8)
	Style.place(_tabs, right, Rect2(14, 13, 798, 38))
	var labels := ["Overview", "Link & evolve", "Inheritance", "Formation", "Equipment"]
	for index in labels.size():
		var button := Style.button(_text(labels[index]))
		button.name = "Tab%d" % index
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.toggle_mode = true
		button.pressed.connect(_select_tab.bind(index))
		_tabs.add_child(button)
	_details = _scroll(right, Rect2(15, 66, 796, 443))
	_equipment = EquipmentView.new()
	_equipment.name = "EquipmentView"
	_equipment.design_enabled = design_enabled
	_equipment.equipment_selected.connect(equipment_selected.emit)
	Style.place(_equipment, right, Rect2(15, 66, 796, 443))
	_notice = Style.label("", 15, Style.AMBER)
	_notice.name = "Notice"
	Style.place(_notice, canvas, Rect2(23, 642, 1074, 30))
	Style.place(Style.label(_text("Arrows / Tab   Navigate     Enter   Confirm     Esc   Cancel confirmation"),
		12, Style.MUTED), canvas, Rect2(23, 674, 1050, 22))

	_modal = ConfirmationDialog.new()
	_modal.name = "ConfirmChange"
	_modal.title = _text("Confirm change")
	_modal.ok_button_text = _text("Confirm")
	if design_enabled:
		_modal.cancel_button_text = "取消"
		_modal.theme = theme
	_modal.min_size = Vector2i(390, 140)
	_modal.confirmed.connect(confirmed.emit)
	_modal.canceled.connect(confirmation_cancelled.emit)
	add_child(_modal)
	if not _embedded:
		render({}, "")


func _fit_canvas(canvas: Control) -> void:
	var factor := minf(1.0, minf(size.x / CANVAS_SIZE.x, size.y / CANVAS_SIZE.y))
	if factor > 0.0:
		canvas.scale = Vector2.ONE * factor
		canvas.position = (size - CANVAS_SIZE * factor) / 2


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
	_mode.text = _text("Waiting for growth data")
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
	_mode.text = _text("Formation editing available") if value["editable"] else _text("Read only  ·  Formation editing locked")
	_member_id = _selected_id(value["members"], "unit_id", _member_id)
	_lynx_id = _selected_id(value["lynxes"], "lynx_instance_id", _lynx_id)
	for member: Dictionary in value["members"]:
		var id: String = member["unit_id"]
		var slot: int = value["slots"].find(id)
		var placement := _text("Reserve") if slot < 0 else _text("Slot %d") % (slot + 1)
		_picker(_members, "Member_" + id, "%s  ·  %s" % [_member_name(id), placement],
			id == _member_id, _select_member.bind(id))
	for lynx: Dictionary in value["lynxes"]:
		var id: String = lynx["lynx_instance_id"]
		var pairing := _text("Unlinked") if lynx["linked_unit_id"] == null else _member_name(lynx["linked_unit_id"])
		_picker(_lynxes, "Lynx_" + id, "%s  ·  %s" % [_lynx_name(lynx), pairing],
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
		_heading(_member_name(member["unit_id"]))
		var stats: Dictionary = member["stats"]
		_line(_text("Level %d   ·   EXP %s") % [member["level"], _progress(member["exp"], member["next_level_exp"])])
		_line("HP %d/%d     AP %d/%d" % [member["hp"], stats["max_hp"], member["ap"], stats["max_ap"]])
		_line(_text("Job  ·  %s") % _optional(member["job_name"]))
		_line(_text("Link gauge %d/%d     Pair sync %s     Inheritance capacity %d/%d") % [
			member["link_gauge"], member["link_gauge_max"], _optional(member["sync"]),
			member["capacity_used"], member["capacity_max"]], Style.BLUE)
		var stats_line := PackedStringArray()
		for stat: String in STATS:
			stats_line.append("%s %d" % [TextJA.STATS[stat] if design_enabled else STATS[stat], stats[stat]])
		_line("     ".join(stats_line))
		if _data["version"] == 1:
			_heading(_text("Equipment"))
			if member["equipment"].is_empty():
				_line(_text("No equipment configured."), Style.MUTED)
			for item: Dictionary in member["equipment"]:
				var state := _text("Compatible") if item["enabled"] else _text("Kept in settings  ·  ") + _reason(item["reason"])
				_line("%s  ·  %s" % [item["label"], state], Style.MINT if item["enabled"] else Style.AMBER)
	_lynx_summary()


func _lynx_summary() -> void:
	var lynx := _find(_data["lynxes"], "lynx_instance_id", _lynx_id)
	if lynx.is_empty():
		return
	_heading(_text("%s  ·  Stage %d") % [_lynx_name(lynx), lynx["stage"]])
	var owner: Variant = lynx["linked_unit_id"]
	var pairing := _text("Unlinked") if owner == null else _text("Linked to ") + _member_name(owner)
	_line(pairing if design_enabled else "%s  ·  %s" % [pairing, lynx["lynx_instance_id"]])
	var member := _find(_data["members"], "unit_id", owner)
	if not member.is_empty():
		_line(_text("Job %s   ·   Pair sync %s") % [_optional(member["job_name"]), _optional(member["sync"])])
	var evolution: Variant = lynx["evolution_id"]
	if design_enabled and evolution != null:
		evolution = TextJA.EVOLUTIONS.get(evolution, "進化済み")
	_line(_text("Learning data %s   ·   Evolution %s") % [
		_progress(lynx["learning"], lynx["next_stage_learning"]), _optional(evolution)],
		Style.MUTED)


func _links(member: Dictionary) -> void:
	_lynx_summary()
	_heading(_text("Link choices") if member.is_empty() else _text("Link choices for ") + _member_name(_member_id))
	_show_choices(["change_link", "swap_link"], "unit_id", _member_id)
	_heading(_text("Evolution candidates"))
	_show_choices(["evolve"], "lynx_instance_id", _lynx_id)


func _formation() -> void:
	_heading(_text("Active slots"))
	for index in _data["slots"].size():
		var id: Variant = _data["slots"][index]
		_line(_text("Slot %d  ·  %s") % [index + 1, _text("Empty") if id == null else _member_name(id)])
	_heading(_text("Reserves"))
	var names := PackedStringArray()
	for member: Dictionary in _data["members"]:
		if member["unit_id"] not in _data["slots"]:
			names.append(_member_name(member["unit_id"]))
	_line(_text("None") if names.is_empty() else ", ".join(names))
	_heading(_text("Formation changes"))
	_show_choices(["set_slot", "clear_slot"])


func _show_choices(kinds: Array, key := "", subject: Variant = null) -> void:
	var found := false
	for choice: Dictionary in _data["choices"]:
		if choice["kind"] not in kinds or (key != "" and choice[key] != subject):
			continue
		found = true
		var parts := PackedStringArray([_choice_caption(choice)])
		if not design_enabled and choice["kind"] == "swap_link" and choice["other_unit_id"] != null:
			parts.append(_text("Exchange with ") + _member_name(choice["other_unit_id"]))
		if not design_enabled and choice["slot_index"] != null:
			parts.append(_text("Slot %d") % (choice["slot_index"] + 1))
		var materials := _materials(choice)
		if not materials.is_empty():
			parts.append(materials)
		if not choice["enabled"]:
			parts.append(_reason(choice["reason"]))
		_button(_details, "Choice_" + choice["option_id"], "  ·  ".join(parts),
			choice_selected.emit.bind(choice), not _data["editable"] or not choice["enabled"])
	if not found:
		_line(_text("No choices available."), Style.MUTED)


func _choice_caption(choice: Dictionary) -> String:
	if design_enabled:
		match choice["kind"]:
			"change_link":
				var lynx := _find(_data["lynxes"], "lynx_instance_id", choice["lynx_instance_id"])
				return "%sとリンクする" % _lynx_name(lynx)
			"swap_link":
				var lynx := _find(_data["lynxes"], "lynx_instance_id", choice["lynx_instance_id"])
				return "%sと交換（%s）" % [_member_name(choice["other_unit_id"]), _lynx_name(lynx)]
			"evolve":
				return "%sに進化" % TextJA.EVOLUTIONS.get(choice["evolution_id"], choice["label"])
			"set_slot":
				return "出場枠 %dに%sを編成" % [choice["slot_index"] + 1, _member_name(choice["unit_id"])]
			"clear_slot":
				return "出場枠 %dを空ける" % (choice["slot_index"] + 1)
	return choice["label"]


func _inheritance(member: Dictionary) -> void:
	if member.is_empty():
		return
	_heading(_text("%s  ·  Inheritance capacity %d/%d") % [
		_member_name(member["unit_id"]), member["capacity_used"], member["capacity_max"]])
	var wanted := []
	for art: Dictionary in member["arts"]:
		if art["configured"]:
			wanted.append(art["art_id"])
	_heading(_text("Configured arts in priority order"))
	if wanted.is_empty():
		_line(_text("No inheritance settings."), Style.MUTED)
	for art: Dictionary in member["arts"]:
		if art["configured"]:
			_art_row(member["unit_id"], art, wanted)
	_heading(_text("Other arts & learning progress"))
	for art: Dictionary in member["arts"]:
		if not art["configured"]:
			_art_row(member["unit_id"], art, wanted)


func _art_row(unit_id: String, art: Dictionary, wanted: Array) -> void:
	var id: String = art["art_id"]
	var origin: String = art["origin"]
	var summary := PackedStringArray([art["label"],
		TextJA.ART_ORIGINS.get(origin, "—") if design_enabled else origin.capitalize()])
	if art["learned"]:
		summary.append(_text("Learned"))
	if art["progress"] != null and art["required"] != null:
		summary.append(_text("Progress %d/%d") % [art["progress"], art["required"]])
	if art["capacity_cost"] != null:
		summary.append(_text("Capacity %d") % art["capacity_cost"])
	if art["configured"]:
		summary.append(_text("Active") if art["enabled"] else _text("Kept in settings"))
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
			_art_action(row, "Add_" + id, _text("Inherit"), inheritance_selected.emit.bind(unit_id, wanted + [id]), locked)
		return
	for delta: int in [-1, 1]:
		var dest := index + delta
		var reordered := wanted.duplicate()
		var boundary := dest < 0 or dest >= wanted.size()
		if not boundary:
			reordered[index] = wanted[dest]
			reordered[dest] = id
		_art_action(row, ("Earlier_" if delta < 0 else "Later_") + id, _text("Earlier") if delta < 0 else _text("Later"),
			inheritance_selected.emit.bind(unit_id, reordered), locked or boundary)
	var removed := wanted.duplicate()
	removed.erase(id)
	_art_action(row, "Remove_" + id, _text("Remove"), inheritance_selected.emit.bind(unit_id, removed), locked)


func _art_action(row: HBoxContainer, id: String, text: String, callback: Callable, locked: bool) -> void:
	var button := _button(row, id, text, callback, locked)
	button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING


func show_confirmation(choice: Dictionary) -> void:
	var question := _choice_caption(choice)
	if choice["kind"] == "swap_link":
		question += _text("\nExchange links between %s and %s?") % [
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
		var material_name: String = TextJA.MATERIALS.get(id, "進化素材") if design_enabled else id
		materials.append("%s ×%d" % [material_name, choice["material_cost"][id]])
	return "" if materials.is_empty() else _text("Materials  ") + ", ".join(materials)


func _member_name(id: Variant) -> String:
	var member_name: String = _find(_data["members"], "unit_id", id).get("name", "—" if design_enabled else str(id))
	return TextJA.name_of(member_name) if design_enabled else member_name


func _lynx_name(lynx: Dictionary) -> String:
	var label: String = lynx.get("species_name", "—")
	if not design_enabled:
		return label
	var matching: Array = _data["lynxes"].filter(func(row: Dictionary) -> bool: return row["species_name"] == label)
	var species_name := TextJA.name_of(label)
	return "%s %d" % [species_name, matching.find(lynx) + 1] if matching.size() > 1 else species_name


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
	if design_enabled:
		return TextJA.REASONS.get(code, "利用不可")
	return REASONS.get(code, str(code)) if code != null else "Unavailable"


func _text(english: String) -> String:
	return TextJA.UI[english] if design_enabled else english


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
