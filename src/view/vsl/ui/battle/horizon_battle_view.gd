extends Control

signal intent_selected(request_id: String, option_id: String, target_id: Variant)
signal exit_selected(action: String)

const UI := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Stage := preload("res://src/view/vsl/ui/battle/horizon_battle_stage.gd")
const Result := preload("res://src/view/vsl/ui/battle/horizon_battle_result.gd")
const Field := preload("res://src/view/battle/battle_field.gd")
const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const BACKDROP := preload("res://assets/battle/relay.png")
const MineBackdrop := preload("res://assets/battle/design/mine.webp")
const IDENTITY := ["battle_id", "attempt", "run_token", "base_revision"]
const COMMANDS := {
	"attack": "攻撃", "art": "アーツ", "guard": "防御", "item": "アイテム", "swap": "交代", "escape": "逃走",
}
const REASONS := {
	"no_link_gauge": "LINK不足", "insufficient_sync": "シンクロ不足", "no_ap": "AP不足",
	"out_of_stock": "在庫なし", "no_target": "対象なし", "no_reserve": "控えなし",
	"escape_forbidden": "逃走不可",
}
const STATUS_COLUMNS := 4
const DOCK_HEIGHT := 140
const ASTERA_GUIDE_ART := "art/astera_aimed_cut"
const ASTERA_GUIDE_ENEMY := "enemy_first"
const COMMAND_FILL := Color("#182a3c")
const EMPTY_FILL := Color("#182a3cba")
const PAD_INPUT := {
	JOY_BUTTON_DPAD_UP: &"ui_up", JOY_BUTTON_DPAD_DOWN: &"ui_down",
	JOY_BUTTON_DPAD_LEFT: &"ui_left", JOY_BUTTON_DPAD_RIGHT: &"ui_right",
	JOY_BUTTON_A: &"ui_accept", JOY_BUTTON_B: &"ui_cancel",
}
const KEYBOARD_HELP := "矢印・Tab 移動 / Enter 決定 / Esc 戻る"
const GAMEPAD_HELP := "十字キー 移動 / A 決定 / B 戻る"

# The existing controller configures these properties on its View child.
var design_enabled := false
var in_mine := false

var _identity: Dictionary
var _screen: WeakRef
var _read_result: Callable
var _cancel_battle: Callable
var _catalogs: Dictionary
var _projection: Dictionary
var _snapshot: Dictionary
var _request: Dictionary
var _kind := ""
var _option: Dictionary
var _token := 0

var _page: VBoxContainer
var _backdrop: TextureRect
var _encounter: Label
var _round: Label
var _order: HBoxContainer
var _field_name: Label
var _field_value: Label
var _field_break: Label
var _field_previous: Button
var _field_next: Button
var _field_ids: Array[String]
var _selected_field := ""
var _field_panel: PanelContainer
var _field_gauge: ProgressBar
var astera_art: Stage.AsteraArt
var confirmed_cast: Callable
var astera_guide_enabled := false

var _stage: Stage
var _palette: PanelContainer
var _actor: Label
var _buttons: Dictionary[String, Button]
var _choices_panel: PanelContainer
var _choices_heading: Label
var _choices_detail: Label
var _choices_scroll: ScrollContainer
var _choices: VBoxContainer
var _back: Button
var _cards: HBoxContainer
var _slots: Array[Control]
var _status: Label
var _guide: Label
var _notice: Label
var _command_availability: Label
var _input_help: Label
var _pad_controls := false
var _result_view: Result
var _result_victory := false


func bind_result(identity: Dictionary, source: Control, reader: Callable, catalogs: Dictionary,
		cancel_battle: Callable) -> bool:
	if is_inside_tree() or _screen != null or source == null or not reader.is_valid() or not cancel_battle.is_valid():
		return false
	if (not identity.get("battle_id") is String or not identity.get("attempt") is int
			or not identity.get("run_token") is String or not identity.get("base_revision") is int):
		return false
	for field: String in IDENTITY:
		_identity[field] = identity[field]
	_screen = weakref(source)
	_read_result = reader
	_cancel_battle = cancel_battle
	_catalogs = catalogs
	return true


func _ready() -> void:
	var ground := ColorRect.new()
	ground.color = Tokens.INK_NAVY.darkened(0.33)
	ground.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(ground)
	ground.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_backdrop = TextureRect.new()
	_backdrop.texture = (astera_art.background if astera_art != null and astera_art.background != null
		else (MineBackdrop if in_mine else BACKDROP))
	_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	if astera_art != null and astera_art.cover_backdrop():
		_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_backdrop.texture_filter = (TEXTURE_FILTER_LINEAR if astera_art != null and astera_art.cover_backdrop()
		and not astera_art.quay_presentation else TEXTURE_FILTER_NEAREST)
	_backdrop.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_backdrop)
	_backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var margin := MarginContainer.new()
	add_child(margin)
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.mouse_filter = MOUSE_FILTER_IGNORE
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, Tokens.GAP)
	_page = VBoxContainer.new()
	_page.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	margin.add_child(_page)
	_build_header()

	_stage = Stage.new()
	_stage.name = "Combatants"
	_stage.astera_art = astera_art
	_stage.custom_minimum_size.y = 142
	_stage.size_flags_vertical = SIZE_EXPAND_FILL
	_page.add_child(_stage)
	_stage.target_pressed.connect(_pick_target)
	_build_feedback()
	_build_dock()
	_build_choices()

	resized.connect(_update_theme)
	resized.connect(_layout_result)
	_stage.resized.connect(_layout_choices)
	_stage.resized.connect(_layout_backdrop)
	_update_theme()



func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if event.is_pressed() and (event is InputEventKey or event is InputEventMouseButton):
		set_pad_controls(false)
	if not event is InputEventJoypadButton:
		return
	var action: StringName = PAD_INPUT.get(event.button_index, &"")
	var focus := get_viewport().gui_get_focus_owner()
	if action.is_empty():
		return
	if event.is_pressed():
		set_pad_controls(true)
	if focus == null or not is_ancestor_of(focus):
		return
	if PAD_INPUT.values().any(func(bound_action: StringName) -> bool: return event.is_action(bound_action)):
		return
	# The shared project binds keyboard UI actions. Provide pad input only for this focused screen.
	var mapped := InputEventAction.new()
	mapped.action = action
	mapped.pressed = event.pressed
	mapped.device = event.device
	get_viewport().push_input(mapped, true)
	get_viewport().set_input_as_handled()


func set_pad_controls(enabled: bool) -> void:
	if _pad_controls == enabled:
		return
	_pad_controls = enabled
	if _input_help != null:
		_input_help.text = GAMEPAD_HELP if enabled else KEYBOARD_HELP
	if is_instance_valid(_result_view):
		_result_view.show_recovery_controls(enabled)


func _build_header() -> void:
	var panel := _panel(7, Color(Tokens.INK_NAVY, 0.94))
	_page.add_child(panel)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 3)
	panel.add_child(body)
	var title := HBoxContainer.new()
	body.add_child(title)
	_encounter = _trimmed("", &"HorizonSection")
	_encounter.add_theme_color_override("font_color", Tokens.SURFACE)
	_encounter.size_flags_horizontal = SIZE_EXPAND_FILL
	title.add_child(_encounter)
	_round = UI.label("", &"HorizonMuted")
	_round.add_theme_color_override("font_color", Tokens.IVORY)
	title.add_child(_round)
	var turns := HBoxContainer.new()
	body.add_child(turns)
	var turn_label := UI.label("行動順", &"HorizonMuted")
	turn_label.size_flags_vertical = SIZE_SHRINK_BEGIN
	turn_label.add_theme_color_override("font_color", Tokens.IVORY)
	turns.add_child(turn_label)
	var scroll := ScrollContainer.new()
	scroll.name = "TurnOrderScroll"
	scroll.custom_minimum_size.y = 43
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	turns.add_child(scroll)
	_order = HBoxContainer.new()
	_order.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	scroll.add_child(_order)
	_field_panel = _panel(3, Tokens.OTHERWORLD.darkened(0.53))
	_field_panel.custom_minimum_size.x = 300
	_field_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	_field_panel.size_flags_stretch_ratio = 0.40
	turns.add_child(_field_panel)
	var field_body := VBoxContainer.new()
	field_body.add_theme_constant_override("separation", 0)
	_field_panel.name = "OtherworldField"
	_field_panel.add_child(field_body)
	var field_title := HBoxContainer.new()
	field_title.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	field_body.add_child(field_title)
	_field_name = _trimmed("", &"HorizonMuted")
	_field_name.size_flags_horizontal = SIZE_EXPAND_FILL
	_field_name.add_theme_font_size_override("font_size", 15)
	_field_name.add_theme_color_override("font_color", Color("#f3dcff"))
	field_title.add_child(_field_name)
	_field_previous = _field_button("‹", "前の異界場", -1)
	field_title.add_child(_field_previous)
	_field_next = _field_button("›", "次の異界場", 1)
	field_title.add_child(_field_next)

	var field_row := HBoxContainer.new()
	field_row.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	field_body.add_child(field_row)
	_field_value = UI.label("", &"HorizonMuted")
	_field_value.name = "OtherworldValue"
	_field_value.add_theme_font_size_override("font_size", 16)
	_field_value.add_theme_color_override("font_color", Color("#f3dcff"))
	_field_value.size_flags_horizontal = SIZE_EXPAND_FILL
	field_row.add_child(_field_value)
	_field_break = UI.label("", &"HorizonMuted")
	_field_break.name = "OtherworldBreak"
	_field_break.add_theme_font_size_override("font_size", 15)
	_field_break.add_theme_color_override("font_color", Color("#f3dcff"))
	field_body.add_child(_field_break)
	_field_gauge = ProgressBar.new()
	_field_gauge.custom_minimum_size = Vector2(58, 8)
	_field_gauge.size_flags_vertical = SIZE_SHRINK_CENTER
	_field_gauge.show_percentage = false
	_field_gauge.mouse_filter = MOUSE_FILTER_IGNORE
	var fill := StyleBoxFlat.new()
	fill.bg_color = Color("#d8a7ff")
	fill.set_corner_radius_all(3)
	_field_gauge.add_theme_stylebox_override("fill", fill)
	var track: StyleBoxFlat = fill.duplicate()
	track.bg_color = Tokens.OTHERWORLD.darkened(0.18)
	_field_gauge.add_theme_stylebox_override("background", track)
	field_row.add_child(_field_gauge)
	_field_panel.hide()


func _build_feedback() -> void:
	var feedback := _panel(4)
	feedback.name = "BattleFeedback"
	_page.add_child(feedback)
	var line := HBoxContainer.new()
	feedback.add_child(line)
	_status = _trimmed("戦闘準備中", &"HorizonMuted")
	_status.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(_status)
	if astera_guide_enabled:
		_guide = UI.label("", &"HorizonMuted", true)
		_guide.name = "BattleGuide"
		_guide.hide()
		line.add_child(_guide)
	_notice = _trimmed("", &"HorizonNegative")
	_notice.size_flags_horizontal = SIZE_EXPAND_FILL
	line.add_child(_notice)
	_notice.hide()
	_command_availability = UI.label("", &"HorizonWarningText")
	_command_availability.name = "CommandAvailability"
	_command_availability.add_theme_font_size_override("font_size", 14)
	line.add_child(_command_availability)
	_command_availability.hide()
	_input_help = UI.label(GAMEPAD_HELP if _pad_controls else KEYBOARD_HELP, &"HorizonMuted")
	_input_help.name = "BattleInputHelp"
	_input_help.add_theme_font_size_override("font_size", 14)
	line.add_child(_input_help)


func _build_dock() -> void:
	_cards = HBoxContainer.new()
	_cards.name = "ActiveStatus"
	_cards.custom_minimum_size.y = DOCK_HEIGHT
	_cards.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	_page.add_child(_cards)
	for index in STATUS_COLUMNS:
		_slots.append(_dock_slot("FrontSlot_%d" % (index + 1)))

	var command_frame := Panel.new()
	_dock_slot("CommandSlot", command_frame)
	_palette = _panel(7, COMMAND_FILL, 8)
	_palette.name = "CommandPalette"
	var idle_face := _palette.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	idle_face.set_content_margin_all(0)
	command_frame.add_theme_stylebox_override("panel", idle_face)
	command_frame.add_child(_palette)
	_palette.visibility_changed.connect(func() -> void:
		command_frame.self_modulate.a = 0.0 if _palette.visible else 1.0)
	_palette.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", 4)
	_palette.add_child(body)
	_actor = _command_heading("戦闘コマンド")
	_actor.name = "CommandActor"
	_actor.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	body.add_child(_actor)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = SIZE_EXPAND_FILL
	var compact_faces: Dictionary[StringName, StyleBox] = {}
	for state: StringName in [&"normal", &"hover", &"pressed", &"hover_pressed", &"disabled"]:
		var face := Tokens.shared().get_stylebox(state, &"Button").duplicate() as StyleBox
		face.content_margin_left = 5
		face.content_margin_right = 5
		face.content_margin_top = 1
		face.content_margin_bottom = 1
		compact_faces[state] = face
	grid.add_theme_constant_override("v_separation", 4)
	grid.add_theme_constant_override("h_separation", 6)
	body.add_child(grid)
	for kind: String in COMMANDS:
		var button := UI.button(COMMANDS[kind])
		button.name = "Command_" + kind
		button.size_flags_horizontal = SIZE_EXPAND_FILL
		button.size_flags_vertical = SIZE_EXPAND_FILL
		button.custom_minimum_size.y = 28
		button.add_theme_font_size_override("font_size", 17)
		for state: StringName in compact_faces:
			button.add_theme_stylebox_override(state, compact_faces[state])
		button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		button.pressed.connect(_choose_kind.bind(kind))
		grid.add_child(button)
		_buttons[kind] = button
	_palette.hide()
	_update_cards({})


func _dock_slot(slot_name: String, frame: Panel = null) -> Control:
	# Keep the contents' minimum widths out of the five equal divisions.
	var slot: Control = frame if frame != null else Control.new()
	slot.name = slot_name
	slot.size_flags_horizontal = SIZE_EXPAND_FILL
	slot.mouse_filter = MOUSE_FILTER_IGNORE
	slot.clip_contents = true
	_cards.add_child(slot)
	return slot


func _command_heading(caption: String) -> Label:
	var label := _trimmed(caption, &"HorizonSection")
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", Tokens.BRASS_LIGHT)
	return label


func _build_choices() -> void:
	_choices_panel = _panel(7, COMMAND_FILL)
	_choices_panel.name = "CommandChoices"
	add_child(_choices_panel)
	var choices_body := VBoxContainer.new()
	choices_body.add_theme_constant_override("separation", 3)
	_choices_panel.add_child(choices_body)
	var heading := HBoxContainer.new()
	choices_body.add_child(heading)
	_choices_heading = _command_heading("")
	_choices_heading.size_flags_horizontal = SIZE_EXPAND_FILL
	heading.add_child(_choices_heading)
	_back = UI.button("戻る")
	_back.name = "Back"
	_back.add_theme_font_size_override("font_size", 18)
	_back.pressed.connect(cancel_selection)
	heading.add_child(_back)
	_choices_detail = _trimmed("", &"HorizonMuted")
	_choices_detail.add_theme_color_override("font_color", Tokens.IVORY)
	_choices_detail.add_theme_font_size_override("font_size", 16)
	choices_body.add_child(_choices_detail)
	_choices_scroll = ScrollContainer.new()
	_choices_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_choices_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	_choices_scroll.follow_focus = true
	choices_body.add_child(_choices_scroll)
	_choices = VBoxContainer.new()
	_choices.add_theme_constant_override("separation", 3)
	_choices.size_flags_horizontal = SIZE_EXPAND_FILL
	_choices_scroll.add_child(_choices)
	_choices_panel.hide()


func _update_theme() -> void:
	theme = Tokens.shared(size.x < 1400.0)


func show_snapshot(snapshot: Dictionary, effect: Dictionary = {}, fx: Dictionary = {}) -> void:
	_snapshot = snapshot
	if confirmed_cast.is_valid() and effect.get("motion") == "cast":
		effect = effect.merged(confirmed_cast.call(effect["id"]))
	_stage.present(snapshot, effect, fx)
	_encounter.text = BattleText.NAMES.get(snapshot["encounter_name"], snapshot["encounter_name"])
	_encounter.tooltip_text = _encounter.text
	_round.text = "第%dラウンド" % snapshot["round"]
	_clear(_order)
	var turns: Array = snapshot["turn_order"]
	var actor: Variant = snapshot["actor_id"]
	if actor != null:
		_add_turn(actor, true)
	for id: String in turns:
		if id != actor:
			_add_turn(id, false)
	if _order.get_child_count() == 0:
		_order.add_child(UI.label("—", &"HorizonMuted"))

	var lynx: Dictionary = snapshot.get("lynx", {})
	_field_ids.clear()
	for id: String in snapshot["enemy_order"]:
		if lynx.get("field_id_by_enemy", {}).has(id) and not snapshot["units"][id]["ko"]:
			_field_ids.append(id)
	_update_field()
	_update_cards(lynx.get("party", {}))


func _field_button(caption: String, description: String, direction: int) -> Button:
	var button := UI.button(caption)
	button.name = "FieldPrevious" if direction < 0 else "FieldNext"
	button.custom_minimum_size.y = 24
	button.tooltip_text = description
	button.accessibility_name = description
	button.pressed.connect(_step_field.bind(direction))
	return button


func _step_field(direction: int) -> void:
	if _field_ids.size() > 1:
		_selected_field = _field_ids[posmod(_field_ids.find(_selected_field) + direction, _field_ids.size())]
		_update_field()


func _update_field() -> void:
	_field_panel.visible = not _field_ids.is_empty()
	if _field_ids.is_empty():
		_selected_field = ""
		return
	if _selected_field not in _field_ids:
		_selected_field = _field_ids[0]
	var multiple := _field_ids.size() > 1
	_field_previous.visible = multiple
	_field_next.visible = multiple
	var prefix := "異界場 %d/%d" % [_field_ids.find(_selected_field) + 1, _field_ids.size()] if multiple else "異界場"
	_field_name.text = "%s　%s" % [prefix, _unit_name(_selected_field)]
	_field_name.tooltip_text = _field_name.text

	var lynx: Dictionary = _snapshot["lynx"]
	var field: Dictionary = lynx["fields"][lynx["field_id_by_enemy"][_selected_field]]
	var broken: bool = field["state"] == "broken"
	_field_value.text = "%d / %d" % [field["current"], field["maximum"]]
	_field_gauge.visible = not broken
	_field_gauge.max_value = field["maximum"]
	_field_gauge.value = field["current"]
	_field_break.visible = broken
	_field_break.text = "法則ブレイク　残り%dラウンド" % field["break_rounds_remaining"]


func _add_turn(id: String, acting: bool) -> void:
	var chip := _panel(1, Tokens.OCEAN_BLUE if acting else Tokens.IVORY)
	var contents := HBoxContainer.new()
	contents.add_theme_constant_override("separation", 4)
	chip.add_child(contents)
	var info: Dictionary = _snapshot["units"][id]
	contents.add_child(_stage.unit_icon(id, _stage.art_for_unit(id, info), Vector2(25, 29)))
	var label := UI.label(("▶ " if acting else "") + _unit_name(id), &"HorizonMuted")
	label.add_theme_font_size_override("font_size", 15)
	if acting:
		label.add_theme_color_override("font_color", Color.WHITE)
	contents.add_child(label)
	chip.tooltip_text = label.text
	_order.add_child(chip)


func _update_cards(links: Dictionary) -> void:
	var active_slots: Array = _snapshot.get("active_slots", [])
	for index in _slots.size():
		var slot := _slots[index]
		_clear(slot)
		var id: Variant = active_slots[index] if index < active_slots.size() else null
		if id == null:
			var empty := _panel(0, EMPTY_FILL)
			empty.name = "EmptyStatus"
			var empty_style := empty.get_theme_stylebox("panel") as StyleBoxFlat
			empty_style.border_color = Tokens.BRASS_DEEP.lightened(0.13)
			slot.add_child(empty)
			empty.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
			continue
		var unit: Dictionary = _snapshot["units"][id]
		var link: Dictionary = links.get(id, {})
		var acting: bool = id == _snapshot["actor_id"] and _snapshot["phase"] == "awaiting_command"
		var card := _panel(6, Tokens.HOVER if acting else Tokens.SURFACE, 9)
		if acting:
			var highlight := card.get_theme_stylebox("panel") as StyleBoxFlat
			highlight.border_color = Tokens.OCEAN_BLUE
			highlight.set_border_width_all(3)
		card.name = "Status_" + str(id).validate_node_name()
		slot.add_child(card)
		card.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
		var group := HBoxContainer.new()
		group.add_theme_constant_override("separation", 4)
		card.add_child(group)
		group.add_child(_stage.unit_icon(id, _stage.party_art(id), Vector2(32, 44)))
		var body := VBoxContainer.new()
		body.size_flags_horizontal = SIZE_EXPAND_FILL
		body.add_theme_constant_override("separation", 1)
		group.add_child(body)
		var title := _trimmed(("▶ " if acting else "") + _unit_name(id), &"HorizonSection")
		title.add_theme_font_size_override("font_size", 18)
		title.tooltip_text = _unit_name(id)
		body.add_child(title)
		var caption := "操作中" if acting else ""
		if unit["ko"]:
			caption = "戦闘不能"
		elif unit["guarding"]:
			caption = caption + ("  /  " if not caption.is_empty() else "") + "防御中"
		var companion: Variant = unit["lynx_name"]
		var lynx_name := "" if companion == null else str(BattleText.NAMES.get(companion, companion))
		var descriptors: PackedStringArray = []
		if not caption.is_empty():
			descriptors.append(caption)
		if not lynx_name.is_empty():
			descriptors.append(lynx_name)
		var state := _trimmed("  /  ".join(descriptors), &"HorizonNegative" if unit["ko"] else &"HorizonMuted")
		state.name = "StatusState"
		state.tooltip_text = state.text
		state.add_theme_font_size_override("font_size", 15)
		body.add_child(state)
		_add_gauge(body, UI.GaugeKind.HP, unit["hp"], unit["max_hp"])
		_add_gauge(body, UI.GaugeKind.AP, unit["ap"], unit["max_ap"])
		_add_gauge(body, UI.GaugeKind.LINK, link.get("link_gauge", 0), link.get("link_gauge_max", 0))


func _add_gauge(parent: VBoxContainer, kind: UI.GaugeKind, current: int, maximum: int) -> void:
	var gauge := UI.gauge(kind, current, maximum)
	gauge.add_theme_constant_override("separation", 4)
	gauge.caption.add_theme_font_size_override("font_size", 14)
	gauge.caption.custom_minimum_size.x = 30
	gauge.track.custom_minimum_size.x = 20
	gauge.value_label.add_theme_font_size_override("font_size", 14)
	parent.add_child(gauge)


func show_progress(title := "Resolving action") -> void:
	_token += 1
	_request = {}
	_option = {}
	_kind = ""
	_palette.hide()
	_choices_panel.hide()
	_command_availability.hide()
	_status.text = _text(title)
	_update_guide()
	_stage.highlight([], false)


func add_log(message: String) -> void:
	_status.text = message
	_status.tooltip_text = message


func show_notice(message: String) -> void:
	_notice.text = _text(message)
	_notice.tooltip_text = _notice.text
	_notice.visible = not message.is_empty()
	_update_guide()


func show_request(request: Dictionary) -> void:
	_token += 1
	_request = request
	_kind = ""
	_option = {}
	_status.text = "%sの手番" % _unit_name(request["actor_id"])
	_status.tooltip_text = _status.text
	_actor.text = _status.text
	_actor.tooltip_text = _actor.text
	_status.text = "コマンドを選択"
	_choices_panel.hide()
	var unavailable := PackedStringArray()
	for kind: String in _buttons:
		var candidates := _matching(kind)
		var button := _buttons[kind]
		var catalog := _is_list(kind)
		var enabled := candidates.any(func(option: Dictionary) -> bool: return option["enabled"])
		button.disabled = not enabled and (not catalog or candidates.is_empty())
		button.tooltip_text = COMMANDS[kind]
		if button.disabled:
			var reason := "候補なし" if candidates.is_empty() else _reason(candidates[0])
			var explanation := "%s：%s" % [COMMANDS[kind], reason]
			button.tooltip_text = explanation
			unavailable.append(explanation)
	_command_availability.text = "  /  ".join(unavailable)
	_command_availability.visible = not unavailable.is_empty()
	_palette.show()
	_update_guide()
	_focus_command()


func _update_guide() -> void:
	if _guide == null:
		return
	var message := _astera_guide_text()
	_guide.text = message
	_guide.visible = not message.is_empty()
	_status.visible = message.is_empty()


func _astera_guide_text() -> String:
	if _request.is_empty() or _choices_panel.visible or _notice.visible:
		return ""
	var part: Dictionary = _snapshot.get("linked_part", {})
	if not part.is_empty():
		if part["kind"] == "repair":
			return ("給水管の水：残り%d回分。管を断つと修理が止まる。" % part["repair_charges"]
				if part["operational"] else "給水管が止まり、鉄の獣は修理できない。")
		if not part["operational"]:
			return "外側の留め金が外れた。打ち込み機まで攻撃が届く。"
		return ("鐘が鳴っている。外側の留め金を狙うと干渉を止められる。"
			if part["interference"] else "鐘が止んでいる。打ち込み機を直接狙える。")
	var lynx: Dictionary = _snapshot.get("lynx", {})
	var field_id: String = lynx.get("field_id_by_enemy", {}).get(ASTERA_GUIDE_ENEMY, "")
	var field: Dictionary = lynx.get("fields", {}).get(field_id, {})
	if field.get("state") == "broken":
		return "法則ブレイク中。黒い獣の強攻撃が止まっている。"
	if field.get("state") != "active":
		return ""
	for option: Dictionary in _matching("art"):
		if option["option_id"] != ASTERA_GUIDE_ART:
			continue
		if option["enabled"]:
			return "強攻撃には防御。『アーツ』の照準・工具斬りで異界場を崩せる。"
		if option["reason"] == "no_ap":
			return "強攻撃には防御。照準・工具斬りにはAPが%d必要。" % option["ap_cost"]
	return "強攻撃には防御。"


func _layout_choices() -> void:
	if not _choices_panel.visible:
		return
	var stage_bounds := _stage.get_global_rect()
	var width := minf(410.0, stage_bounds.size.x * 0.44)
	var height := _choices_panel.get_combined_minimum_size().y + _choices.get_combined_minimum_size().y
	var targets: Array = _option.get("target_ids", [])
	var has_party_target := targets.any(func(id: String) -> bool:
		return _snapshot["units"][id]["side"] == "party")
	var x := stage_bounds.position.x if has_party_target else stage_bounds.end.x - width
	_choices_panel.position = Vector2(x, stage_bounds.position.y) - global_position
	_choices_panel.size = Vector2(width, minf(height, minf(304.0, stage_bounds.size.y)))


func cancel_selection() -> bool:
	if is_instance_valid(_result_view):
		return _result_view.leave_scroll()
	if _kind.is_empty() or _request.is_empty():
		return false
	if not _option.is_empty() and _is_list(_kind):
		_show_group(_option["option_id"])
	else:
		var from := _kind
		_kind = ""
		_option = {}
		_choices_panel.hide()
		_update_guide()
		_stage.highlight([], false)
		_focus_command(from)
	return true


func _choose_kind(kind: String) -> void:
	if _request.is_empty() or _buttons[kind].disabled:
		return
	show_notice("")
	_kind = kind
	if _is_list(kind):
		_show_group()
	else:
		_choose_option(_matching(kind)[0], _token)


func _show_group(previous := "") -> void:
	_option = {}
	_stage.highlight([], false)
	_prepare_choices(COMMANDS[_kind])
	var focus: Button
	for option: Dictionary in _matching(_kind):
		var text := _option_text(option)
		if not option["enabled"]:
			text += "  ·  " + _reason(option)
		var button := _choice("Option_" + str(option["option_id"]), text, _choose_option.bind(option, _token))
		button.disabled = not option["enabled"]
		if not button.disabled and (focus == null or option["option_id"] == previous):
			focus = button
	_layout_choices()
	(focus if focus != null else _back).grab_focus()


func _choose_option(option: Dictionary, token: int) -> void:
	if token != _token or _request.is_empty() or not option["enabled"]:
		return
	if option["target_mode"] == "none":
		_send(option, null, token)
		return
	_option = option
	var selectable: bool = option["target_mode"] == "choose_one"
	var heading := "交代する味方" if option["kind"] == "swap" else "対象を選択"
	_prepare_choices(heading if selectable else "決定", _option_text(option))
	_stage.highlight(option["target_ids"], selectable)
	var focus: Button
	if selectable:
		for id: String in option["target_ids"]:
			var unit: Dictionary = _snapshot["units"][id]
			var text := "%s  /  HP %d / %d" % [_unit_name(id), unit["hp"], unit["max_hp"]]
			if unit["ko"]:
				text += "  戦闘不能"
			var target := _choice("Target_" + id, text, _pick_target.bind(id, token))
			if focus == null:
				focus = target
	else:
		var targets: PackedStringArray = []
		for id: String in option["target_ids"]:
			targets.append(_unit_name(id))
		focus = _choice("Confirm", "決定  " + "、".join(targets), _send.bind(option, null, token))
	_layout_choices()
	(focus if focus != null else _back).grab_focus()


func _pick_target(id: String, token := -1) -> void:
	if (token == -1 or token == _token) and _option.get("target_mode") == "choose_one" and id in _option["target_ids"]:
		_send(_option, id, _token)


func _send(option: Dictionary, target: Variant, token: int) -> void:
	if _request.is_empty() or token != _token:
		return
	intent_selected.emit(_request["request_id"], option["option_id"], target)


func _prepare_choices(text: String, detail := "") -> void:
	_clear(_choices)
	_choices_heading.text = text
	_choices_heading.tooltip_text = text
	_choices_detail.text = detail
	_choices_detail.tooltip_text = detail
	_choices_detail.visible = not detail.is_empty()
	_choices_panel.show()
	_update_guide()
	_choices_scroll.scroll_vertical = 0


func _choice(id: String, text: String, callback: Callable) -> Button:
	var button := UI.row(text)
	button.toggle_mode = false
	button.name = id.validate_node_name()
	button.add_theme_font_size_override("font_size", 18)
	button.pressed.connect(callback)
	_choices.add_child(button)
	return button


func _focus_command(preferred := "") -> void:
	if _buttons.has(preferred) and not _buttons[preferred].disabled:
		_buttons[preferred].grab_focus()
		return
	for button: Button in _buttons.values():
		if not button.disabled:
			button.grab_focus()
			return


func _matching(kind: String) -> Array:
	return _request["options"].filter(func(option: Dictionary) -> bool:
		return option["kind"] == kind or (kind == "art" and option["kind"] == "link_art"))


func _is_list(kind: String) -> bool:
	return kind in ["art", "item"]


func _option_text(option: Dictionary) -> String:
	var text := _text(option["label"])
	if option["kind"] == "link_art":
		text += "  ·  リンクアーツ / LINK %d" % option["link_gauge_cost"]
	if option["kind"] in ["art", "link_art", "item"] or option["ap_cost"] > 0:
		text += "  ·  AP %d" % option["ap_cost"]
	if option["item_count"] != null:
		text += "  ·  在庫 %d" % option["item_count"]
	return text


func _reason(option: Dictionary) -> String:
	return REASONS.get(option["reason"], "使用不可")


func _unit_name(id: String) -> String:
	return Field.unit_name(_snapshot, id, true)


func show_result(result: Dictionary) -> void:
	if is_instance_valid(_result_view):
		return
	_choices_panel.hide()
	_result_victory = result["outcome"] == "victory"
	if _result_victory:
		_projection = _read_current_victory(result)
	_result_view = Result.new()
	_result_view.name = "BattleResult"
	add_child(_result_view)
	_layout_result()
	# Retain the battlefield and bring the party into the space beside the result.
	_page.mouse_behavior_recursive = MOUSE_BEHAVIOR_DISABLED
	for control: Control in _page.get_children():
		if control != _stage:
			control.hide()
	_backdrop.self_modulate = Color("#d7dfeb")
	_stage.show_result_party(result["outcome"])
	_layout_backdrop()
	_result_view.exit_selected.connect(_select_exit.bind(result))
	_result_view.cancel_selected.connect(_cancel_unavailable_result)
	_result_view.present(result, _projection, _catalogs, _stage)
	_result_view.show_recovery_controls(_pad_controls)




func _layout_backdrop() -> void:
	# Align the ground plane with the active sprites above the bottom panels.
	if is_instance_valid(_result_view):
		_backdrop.offset_bottom = 0.0
		_layout_result_party()
	elif astera_art != null and astera_art.cover_backdrop():
		_backdrop.offset_bottom = 0.0
	else:
		var floor := _stage.get_global_rect().end.y - get_global_rect().position.y
		var ground_line := 0.71
		if astera_art != null:
			floor -= maxf(26.0, _stage.size.y * 0.10)
			ground_line = 0.78
		else:
			floor -= 18.0
		_backdrop.offset_bottom = minf(0.0, floor / ground_line - size.y)


func _layout_result() -> void:
	if not is_instance_valid(_result_view):
		return
	var right := maxf(12.0, roundf(size.x * 0.014))
	var wide := smoothstep(1024.0, 1720.0, size.x)
	var left := roundf(size.x * lerpf(0.18, 0.262, wide))
	var top := roundf(size.y * (lerpf(0.034, 0.0903, wide) if _result_victory else 0.27))
	_result_view.apply_viewport_size(size)
	_result_view.position = Vector2(left, top)
	_result_view.size = Vector2(size.x - left - right, size.y - top * 2.0)
	_layout_result_party()


func _layout_result_party() -> void:
	# The rear contact is below the floor line in each background; the front
	# contact stays behind the foreground edge. Match the centered cover crop.
	var floor := Vector2(0.77, 0.90) if in_mine else Vector2(0.79, 0.91)
	var image_height := size.y
	if astera_art != null:
		floor = Vector2(0.70, 0.85)
		if astera_art.cover_backdrop():
			var texture_size := astera_art.background.get_size()
			image_height = maxf(size.y, size.x * texture_size.y / texture_size.x)
	var top := (size.y - image_height) * 0.5 + global_position.y - _stage.global_position.y
	var width := _result_view.global_position.x - _stage.global_position.x - 4.0
	_stage.set_result_space(width, floor * image_height + Vector2.ONE * top)


func _read_current_victory(result: Dictionary) -> Dictionary:
	if _screen == null or _screen.get_ref() != get_parent() or get_parent().is_queued_for_deletion() \
		or not is_inside_tree() or not _read_result.is_valid() or result["battle_id"] != _identity["battle_id"] \
		or result["attempt"] != _identity["attempt"]:
		return {}
	var view: Dictionary = _read_result.call(_identity.duplicate())
	if view.get("outcome") != "victory":
		return {}
	for key: String in IDENTITY:
		if view.get(key) != _identity[key]:
			return {}
	return view


func _select_exit(action: String, result: Dictionary) -> void:
	if result["outcome"] == "victory":
		var current := _read_current_victory(result)
		if current.is_empty() or not is_same(current, _projection):
			_result_view.show_return_unavailable("戦闘結果を確認できません。戦闘を中止できます。")
			return
	exit_selected.emit(action)


func _cancel_unavailable_result() -> void:
	var source := get_parent() as Control
	if source == null or source.is_queued_for_deletion() or not source.is_visible_in_tree():
		return
	if _cancel_battle.is_valid():
		_cancel_battle.call()
	else:
		# BattlePort treats removal of its current screen as an interrupted battle.
		source.queue_free()


func set_exit_status(locked: bool, message: String, action := "") -> void:
	if is_instance_valid(_result_view):
		var caption := _text(message)
		if message == "Result accepted." and _projection.get("kind") == "fixed":
			caption = "イベントを再開します。"
		_result_view.set_exit_status(locked, caption, action)


func _panel(vertical_pad: int, fill := Tokens.SURFACE, horizontal_pad := Tokens.PAD) -> PanelContainer:
	var panel := UI.panel()
	var style: StyleBoxFlat = Tokens.shared().get_stylebox("panel", "PanelContainer").duplicate()
	style.bg_color = fill
	style.content_margin_top = vertical_pad
	style.content_margin_bottom = vertical_pad
	style.content_margin_left = horizontal_pad
	style.content_margin_right = horizontal_pad
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _trimmed(text: String, style: StringName) -> Label:
	var label := UI.label(text, style)
	label.mouse_filter = MOUSE_FILTER_PASS
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return label


func _text(message: String) -> String:
	return BattleText.UI.get(message, message)


func _clear(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()
