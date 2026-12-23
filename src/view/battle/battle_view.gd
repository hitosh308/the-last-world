extends Control

signal intent_selected(request_id: String, option_id: String, target_id: Variant)
signal exit_selected(action: String)

const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const Stage := preload("res://src/view/battle/battle_stage.gd")
const Style := preload("res://src/view/battle/battle_style.gd")
const Field := preload("res://src/view/battle/battle_field.gd")

const COMMANDS := {
	"attack": "Attack", "art": "Arts", "guard": "Guard",
	"item": "Items", "swap": "Swap", "escape": "Escape", "link_art": "Link Arts",
}
const CATEGORIES := ["art", "item", "link_art"]
const REASONS := {
	"no_link_gauge": "Not enough link gauge", "insufficient_sync": "Sync too low",
	"no_ap": "Not enough AP", "out_of_stock": "Out of stock",
	"no_target": "No valid target", "no_reserve": "No reserve",
	"escape_forbidden": "Forbidden",
}
const EXIT_LABELS := {
	"return": "Return to exploration", "retry": "Retry battle",
	"load_checkpoint": "Load checkpoint", "return_to_town": "街へ戻る",
}
const RESULTS := {
	"victory": ["Victory", "The encounter is clear.", Style.MINT],
	"defeat": ["Defeat", "The party can no longer fight.", Style.CORAL],
	"escaped": ["Escaped", "The party broke away.", Style.AMBER],
}

var design_enabled := false
var in_mine := false
var snapshot: Dictionary
var field: Control
var _request: Dictionary
var _group := ""
var _option: Dictionary
var _command_buttons: Dictionary
var _command_grid: GridContainer
var _order: HBoxContainer
var _round: Label
var _name: Label
var _kind: Label
var _log: RichTextLabel
var _log_lines: PackedStringArray
var _menu_title: Label
var _selection_title: Label
var _description: Label
var _notice: Label
var _options_scroll: ScrollContainer
var _options: VBoxContainer
var _back: Button
var _modal: Control
var _result_message: Label
var _result_actions: HBoxContainer


func _ready() -> void:
	theme = Style.theme()
	if design_enabled:
		theme.default_font = BattleText.FONT
	var matte := ColorRect.new()
	matte.color = Style.BG
	add_child(matte)
	matte.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var canvas := Control.new()
	canvas.name = "Canvas"
	canvas.set_anchors_and_offsets_preset(PRESET_CENTER)
	canvas.offset_left = -560
	canvas.offset_right = 560
	canvas.offset_top = -352
	canvas.offset_bottom = 352
	add_child(canvas)

	if design_enabled:
		_place_field(Stage.new(), canvas, Rect2(20, 18, 1080, 660))
		_panel(canvas, Rect2(20, 27, 683, 108))

	_kind = _label_at(canvas, "", 12, Style.MINT, Rect2(33, 31, 270, 22) if design_enabled else Rect2(22, 13, 270, 22))
	_name = _label_at(canvas, _text("Battle"), 28 if design_enabled else 34, Style.TEXT,
		Rect2(32, 49, 490, 38) if design_enabled else Rect2(20, 32, 780, 48))
	_round = _label_at(canvas, "", 19, Style.AMBER, Rect2(530, 45, 157, 44) if design_enabled else Rect2(920, 34, 178, 44))
	_round.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	if not design_enabled:
		_panel(canvas, Rect2(20, 88, 1080, 38))
	_label_at(canvas, _text("TURN ORDER"), 12, Style.MUTED,
		Rect2(33, 94, 63, 29) if design_enabled else Rect2(30, 92, 91, 29))
	var turn_scroll := ScrollContainer.new()
	turn_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Style.place(turn_scroll, canvas, Rect2(102, 91, 586, 40) if design_enabled else Rect2(123, 90, 962, 34))
	_order = HBoxContainer.new()
	_order.add_theme_constant_override("separation", 8)
	turn_scroll.add_child(_order)
	if not design_enabled:
		_place_field(Field.new(), canvas, Rect2(20, 137, 1080, 332))

	var menu := _panel(canvas, Rect2(400, 485, 167, 192) if design_enabled else Rect2(20, 481, 394, 174))
	_menu_title = _label_at(menu, _text("Commands"), 15 if design_enabled else 18, Style.TEXT,
		Rect2(9, 2, 149, 27) if design_enabled else Rect2(12, 6, 365, 27))
	var grid := GridContainer.new()
	_command_grid = grid
	grid.columns = 1 if design_enabled else 2
	grid.name = "Commands"
	grid.add_theme_constant_override("h_separation", 7)
	grid.add_theme_constant_override("v_separation", 1 if design_enabled else 6)
	Style.place(grid, menu, Rect2(8, 29, 151, 155) if design_enabled else Rect2(12, 39, 370, 116))
	for kind: String in COMMANDS:
		var button := Style.button(_text(COMMANDS[kind]))
		if design_enabled:
			button.add_theme_font_size_override("font_size", 13)
			button.custom_minimum_size.y = 20
			if kind == "link_art":
				button.add_theme_color_override("font_color", Style.MINT)
		button.name = "LinkArt" if kind == "link_art" else kind.capitalize()
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.size_flags_vertical = Control.SIZE_EXPAND_FILL
		button.pressed.connect(_choose_kind.bind(kind))
		grid.add_child(button)
		_command_buttons[kind] = button
	_command_buttons["link_art"].hide()

	var selection := _panel(canvas, Rect2(575, 485, 236, 192) if design_enabled else Rect2(425, 481, 337, 174))
	_selection_title = _label_at(selection, "", 17, Style.TEXT, Rect2(10, 4, 217, 29) if design_enabled else Rect2(12, 6, 312, 27))
	_description = _label_at(selection, "", 14, Style.MUTED, Rect2(10, 39, 216, 100) if design_enabled else Rect2(12, 39, 310, 94))
	_description.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_description.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_options_scroll = ScrollContainer.new()
	_options_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_options_scroll.follow_focus = true
	Style.place(_options_scroll, selection, Rect2(9, 37, 218, 112) if design_enabled else Rect2(12, 38, 313, 94))
	_options = VBoxContainer.new()
	_options.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_options.add_theme_constant_override("separation", 2)
	_options_scroll.add_child(_options)
	_back = Style.button(_text("Back   Esc"))
	_back.name = "Back"
	_back.add_theme_font_size_override("font_size", 13)
	Style.place(_back, selection, Rect2(9, 151, 118, 29) if design_enabled else Rect2(12, 135, 113, 29))
	_back.pressed.connect(cancel_selection)

	var transcript := _panel(canvas, Rect2(819, 485, 281, 192) if design_enabled else Rect2(773, 481, 327, 174))
	_label_at(transcript, _text("Battle log"), 17 if design_enabled else 18, Style.AMBER if design_enabled else Style.TEXT,
		Rect2(12, 4, 255, 27) if design_enabled else Rect2(12, 6, 300, 27))
	_log = RichTextLabel.new()
	_log.name = "Log"
	_log.scroll_following = true
	_log.add_theme_font_size_override("normal_font_size", 14)
	_log.add_theme_color_override("default_color", Style.MUTED)
	_log.add_theme_constant_override("line_separation", 4)
	Style.place(_log, transcript, Rect2(12, 35, 257, 149) if design_enabled else Rect2(13, 39, 301, 123))

	_label_at(canvas, _text("Arrows / Tab   Navigate     Enter   Confirm     Esc   Back"),
		12, Style.MUTED, Rect2(21, 681, 394, 20) if design_enabled else Rect2(21, 672, 394, 20))
	_notice = _label_at(canvas, "", 13, Style.AMBER, Rect2(425, 678, 675, 24) if design_enabled else Rect2(425, 666, 675, 26))
	_build_result(canvas)
	show_progress("Waiting for session")


func _place_field(node: Control, canvas: Control, rect: Rect2) -> void:
	field = node
	field.name = "Field"
	field.design_enabled = design_enabled
	field.in_mine = in_mine
	field.texture_filter = TEXTURE_FILTER_LINEAR if design_enabled else TEXTURE_FILTER_NEAREST
	Style.place(field, canvas, rect)
	field.target_pressed.connect(_pick_target)


func _text(english: String) -> String:
	return BattleText.UI.get(english, english) if design_enabled else english


func _panel(parent: Node, rect: Rect2) -> Panel:
	var panel := Panel.new()
	panel.add_theme_stylebox_override("panel", Style.surface(Color("#101d28f8"), Color("#49616d"), 3) if design_enabled and parent != _modal
		else Style.surface(Style.PANEL, Style.EDGE))
	Style.place(panel, parent, rect)
	return panel


func _label_at(parent: Node, text: String, font_size: int, tint: Color, rect: Rect2) -> Label:
	var node := Style.label(text, font_size, tint)
	Style.place(node, parent, rect)
	return node


func show_snapshot(value: Dictionary, effect: Dictionary = {}, fx: Dictionary = {}) -> void:
	snapshot = value
	var expanded := value.has("lynx")
	if expanded != _command_buttons["link_art"].visible:
		_command_buttons["link_art"].visible = expanded
		if not design_enabled:
			_command_grid.add_theme_constant_override("v_separation", 4 if expanded else 6)
			for button: Button in _command_buttons.values():
				button.custom_minimum_size.y = 28 if expanded else 34
	_kind.text = _text("FIXED ENCOUNTER" if value["encounter_kind"] == "fixed" else "FIELD ENCOUNTER")
	_name.text = value["encounter_name"]
	if design_enabled:
		_name.text = BattleText.NAMES.get(_name.text, _name.text)
	_round.text = _text("Preparing")
	if value["round"] > 0:
		_round.text = ("第%dラウンド" if design_enabled else "Round %02d") % value["round"]
	_clear(_order)
	if value["actor_id"] != null:
		_add_turn(value["actor_id"], true)
	for id: String in value["turn_order"]:
		_add_turn(id, false)
	if _order.get_child_count() == 0:
		_order.add_child(Style.label("—", 13, Style.MUTED))
	field.show_state(snapshot, [], false, effect, fx)


func _add_turn(id: String, acting: bool) -> void:
	var name_text := Field.unit_name(snapshot, id, design_enabled)
	var side: String = snapshot["units"][id]["side"]
	var tag := name_text if not acting else ("行動中  " if design_enabled else "Now  ") + name_text
	var label := Style.label("  " + tag + "  ", 13, Style.MINT if side == "party" else Style.CORAL)
	label.custom_minimum_size = Vector2(clampf(theme.default_font.get_string_size(label.text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x, 40, 194), 26)
	var pill := PanelContainer.new()
	pill.add_theme_stylebox_override("panel", Style.surface(
		Color("#29424b") if acting else Color("#192a34"), Style.EDGE, 4))
	pill.add_child(label)
	_order.add_child(pill)


func add_log(message: String) -> void:
	if message.is_empty():
		return
	_log_lines.append(message)
	if _log_lines.size() > 64:
		_log_lines.remove_at(0)
	_log.text = "\n".join(_log_lines)


func show_notice(message: String) -> void:
	_notice.text = _text(message)


func show_progress(title: String = "Resolving action") -> void:
	_request = {}
	_group = ""
	_option = {}
	_menu_title.text = _text("Commands")
	if design_enabled:
		field.set_navigation_enabled(false)
	for kind: String in _command_buttons:
		_command_buttons[kind].disabled = true
		_command_buttons[kind].text = _text(COMMANDS[kind])
		_command_buttons[kind].tooltip_text = ""
	_set_selection(_text(title), "", false)


func show_request(request: Dictionary) -> void:
	_request = request
	_group = ""
	_option = {}
	_menu_title.text = ("%sの手番" if design_enabled else "%s  /  Commands") % field.display_name(request["actor_id"])
	if design_enabled:
		field.set_navigation_enabled(true)
	for kind: String in _command_buttons:
		var button: Button = _command_buttons[kind]
		var candidates := _matching(kind)
		var enabled := false
		var reason := _text("No learned arts" if kind == "art" else "No options")
		for option: Dictionary in candidates:
			if option["enabled"]:
				enabled = true
			elif not enabled:
				reason = _reason(option)
		# Category panels can be opened to inspect disabled entries and their costs.
		var category := kind in CATEGORIES
		button.disabled = not button.visible or (not enabled and (not category or candidates.is_empty()))
		button.text = _text(COMMANDS[kind])
		if not enabled and design_enabled and (not category or candidates.is_empty()):
			button.text += "・" + reason
		elif not enabled and not design_enabled:
			button.text += "  ·  " + ("Unavailable" if category and not candidates.is_empty() else reason)
		button.tooltip_text = reason if not enabled else ""
	_set_selection(_text("Choose a command"), _text("Choose an action for the highlighted combatant."), false)
	_focus_command()


func cancel_selection() -> bool:
	if _request.is_empty() or _group.is_empty():
		return false
	if not _option.is_empty() and _group in CATEGORIES:
		var previous_id: String = _option["option_id"]
		_show_group(previous_id)
		return true
	var kind := _group
	_group = ""
	_option = {}
	_set_selection(_text("Choose a command"), _text("Choose an action for the highlighted combatant."), false)
	_refresh_targets()
	_focus_command(kind)
	return true


func _choose_kind(kind: String) -> void:
	if _request.is_empty() or _command_buttons[kind].disabled:
		return
	show_notice("")
	_group = kind
	if kind in CATEGORIES:
		_show_group()
		return
	var candidates := _matching(kind)
	if not candidates.is_empty():
		_choose_option(candidates[0])


func _show_group(previous_id := "") -> void:
	_option = {}
	_set_selection(_text(COMMANDS[_group]), "", true)
	_refresh_targets()
	var focus: Button
	for option: Dictionary in _matching(_group):
		var text: String = option["label"]
		if option["ap_cost"] > 0:
			text += "  ·  %d AP" % option["ap_cost"]
		if option.get("link_gauge_cost") != null:
			text += ("  ·  リンク%d" if design_enabled else "  ·  %d Link") % option["link_gauge_cost"]
		if option["item_count"] != null:
			text += "  ·  ×%d" % option["item_count"]
		if not option["enabled"]:
			text += "  ·  " + _reason(option)
		var button := _choice(text, _choose_option.bind(option))
		button.name = "Option_" + str(option["option_id"]).validate_node_name()
		button.disabled = not option["enabled"]
		if not button.disabled and (focus == null or option["option_id"] == previous_id):
			focus = button
	if focus != null:
		focus.grab_focus()
	else:
		_back.grab_focus()


func _choose_option(option: Dictionary) -> void:
	if _request.is_empty() or not option["enabled"]:
		return
	if option["target_mode"] == "none":
		_send(option, null)
		return
	_option = option
	_refresh_targets()
	var first: Button
	if option["target_mode"] == "choose_one":
		var title := _text("Choose a reserve" if option["kind"] == "swap" else "Choose a target")
		_set_selection(title if design_enabled else title + "  /  " + option["label"] + _link_cost(option), "", true)
		for id: String in option["target_ids"]:
			var info: Dictionary = snapshot["units"][id]
			var detail := ("  ·  戦闘不能" if design_enabled else "  ·  KO") if info["ko"] else "  ·  HP %d/%d" % [info["hp"], info["max_hp"]]
			if info["lynx_name"] != null and not design_enabled:
				detail += "  ·  " + info["lynx_name"]
			var profile: Dictionary = snapshot.get("lynx", {}).get("party", {}).get(id, {})
			if not profile.is_empty() and not design_enabled:
				detail += "  ·  Link %d/%d" % [profile["link_gauge"], profile["link_gauge_max"]]
			var button := _choice(field.display_name(id) + detail, _pick_target.bind(id))
			button.name = "Target_" + id.validate_node_name()
			if first == null:
				first = button
	else:
		_set_selection(_text("Confirm") + "  /  " + option["label"] + _link_cost(option), "", true)
		first = _choice(_text("Confirm"), _send.bind(option, null))
		first.name = "Confirm"
		var names: PackedStringArray = []
		for id: String in option["target_ids"]:
			names.append(field.display_name(id))
		var preview := ("、" if design_enabled else ", ").join(names)
		if not preview.is_empty():
			var label := Style.label(preview, 13, Style.MUTED)
			label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_options.add_child(label)
	if first != null:
		first.grab_focus()
	else:
		_back.grab_focus()


func _link_cost(option: Dictionary) -> String:
	var cost: Variant = option.get("link_gauge_cost")
	return ("  ·  リンク%d" if design_enabled else "  ·  %d Link") % cost if cost != null else ""


func _set_selection(title: String, description: String, show_back: bool) -> void:
	_selection_title.text = title
	_description.text = description
	_description.visible = not description.is_empty()
	_clear(_options)
	_options_scroll.scroll_vertical = 0
	_options_scroll.visible = show_back
	_back.visible = show_back


func _choice(text: String, callback: Callable) -> Button:
	var button := Style.button(text)
	button.custom_minimum_size.y = 30
	if design_enabled:
		button.add_theme_font_size_override("font_size", 13)
	button.tooltip_text = text
	button.pressed.connect(callback)
	_options.add_child(button)
	return button


func _refresh_targets() -> void:
	if not snapshot.is_empty():
		field.show_state(snapshot, _option.get("target_ids", []),
			_option.get("target_mode") == "choose_one")


func _pick_target(id: String) -> void:
	if _option.get("target_mode") == "choose_one" and id in _option["target_ids"]:
		_send(_option, id)


func _send(option: Dictionary, id: Variant) -> void:
	if not _request.is_empty():
		intent_selected.emit(_request["request_id"], option["option_id"], id)


func _focus_command(preferred := "") -> void:
	var button: Button = _command_buttons.get(preferred)
	if button and not button.disabled:
		button.grab_focus()
		return
	for candidate: Button in _command_buttons.values():
		if not candidate.disabled:
			candidate.grab_focus()
			return


func _matching(kind: String) -> Array:
	var matches := []
	for option: Dictionary in _request["options"]:
		if option["kind"] == kind:
			matches.append(option)
	return matches


func _reason(option: Dictionary) -> String:
	return _text(REASONS.get(option["reason"], "Unavailable"))


func _build_result(canvas: Control) -> void:
	_modal = ColorRect.new()
	_modal.name = "Result"
	_modal.color = Color("#071018b9")
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	Style.place(_modal, canvas, Rect2(0, 0, 1120, 704))
	_modal.hide()


func show_result(result: Dictionary) -> void:
	_clear(_modal)
	var lynx: Dictionary = result.get("lynx", {})
	var extra_height := 94 if not lynx.is_empty() else 0
	var panel := _panel(_modal, Rect2(242, 145 - extra_height * 0.5, 636, 414 + extra_height))
	var outcome: Array = RESULTS[result["outcome"]]
	_label_at(panel, _text(outcome[0]), 44, outcome[2], Rect2(26, 11, 584, 64))
	_label_at(panel, _text(outcome[1]), 17, Style.MUTED, Rect2(28, 78, 580, 28))
	var body := ScrollContainer.new()
	body.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	Style.place(body, panel, Rect2(28, 125, 580, 174 + extra_height))
	var rows := VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(rows)
	var rewards: Dictionary = result["rewards"]["character_exp"]
	if result["outcome"] == "victory" and not lynx.is_empty():
		rows.add_child(Style.label(("所持リンクスの学習値  各＋%d" if design_enabled else "Lynx learning  +%d per owned Lynx") % lynx["learning_per_owned"], 16))
		rows.add_child(Style.label(("ペアのシンクロ  各＋%d" if design_enabled else "Sync  +%d per linked pair") % lynx["sync_per_pair"], 16))
		var experienced := PackedStringArray()
		for id: String in lynx["experienced_unit_ids"]:
			experienced.append(field.display_name(id))
		var names := ("、" if design_enabled else ", ").join(experienced)
		if experienced.is_empty():
			names = "なし" if design_enabled else "None"
		var protocol := Style.label(("プロトコル経験  ·  " if design_enabled else "Protocol experience  ·  ") + names, 14, Style.MUTED)
		protocol.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		protocol.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		protocol.custom_minimum_size.y = 23
		rows.add_child(protocol)
	var heading := Style.label(_text("Party status") + ("   /   " + _text("Character EXP") if not rewards.is_empty() else ""),
		14, Style.MINT)
	rows.add_child(heading)
	for id: String in result["party_vitals"]:
		var vitals: Dictionary = result["party_vitals"][id]
		var line := "%s     HP %d   /   AP %d" % [field.display_name(id), vitals["hp"], vitals["ap"]]
		if rewards.has(id):
			line += ("     経験値＋%d" if design_enabled else "     +%d EXP") % rewards[id]
		if lynx.get("link_gauge_by_unit", {}).has(id):
			line += ("     リンク %d" if design_enabled else "     Link %d") % lynx["link_gauge_by_unit"][id]
		rows.add_child(Style.label(line, 16))
	_result_message = _label_at(panel, "", 15, Style.AMBER, Rect2(28, 303 + extra_height, 580, 42))
	_result_message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_actions = HBoxContainer.new()
	_result_actions.add_theme_constant_override("separation", 10)
	Style.place(_result_actions, panel, Rect2(28, 354 + extra_height, 580, 40))
	for action: String in result["available_actions"]:
		var button := Style.button(_text(EXIT_LABELS[action]))
		button.name = action.capitalize().replace(" ", "")
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if design_enabled:
			button.alignment = HORIZONTAL_ALIGNMENT_CENTER
			if action == "load_checkpoint":
				button.size_flags_stretch_ratio = 1.65
		button.pressed.connect(exit_selected.emit.bind(action))
		_result_actions.add_child(button)
	_modal.show()
	field.set_navigation_enabled(false)
	set_exit_status(false, "")


func set_exit_status(locked: bool, message: String, action := "") -> void:
	_result_message.text = _text(message)
	var focus: Button
	for button: Button in _result_actions.get_children():
		button.disabled = locked
		if not locked and (focus == null or button.name == action.capitalize().replace(" ", "")):
			focus = button
	if focus != null:
		focus.grab_focus()


func _clear(parent: Node) -> void:
	for child: Node in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
