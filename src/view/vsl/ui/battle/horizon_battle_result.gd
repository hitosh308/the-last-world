extends PanelContainer

signal exit_selected(action: String)
signal cancel_selected

const UI := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const Stage := preload("res://src/view/vsl/ui/battle/horizon_battle_stage.gd")
const ResultScroll := preload("res://src/view/vsl/ui/battle/horizon_result_scroll.gd")
const NAVY := Color("#14283d")
const NAVY_LIGHT := Color("#29445b")
const GOLD := Color("#ffe0a1")
const METRICS := ["人物EXP", "学習データ", "シンクロ率"]
const ANIMATION_SECONDS := 0.65
const STAT_LABELS := {
	"max_hp": "最大HP", "max_ap": "最大AP", "physical_attack": "物理攻撃",
	"physical_defense": "物理防御", "art_power": "アーツ威力",
	"art_resistance": "アーツ耐性", "speed": "速度",
}
const OUTCOMES := {"victory": "勝利", "defeat": "敗北", "escaped": "逃走"}
const ACTIONS := {
	"return": "探索へ戻る", "retry": "再戦", "load_checkpoint": "保存地点から再開", "return_to_town": "街へ戻る",
}
const RECOVERY_MESSAGES := {
	"retry": "再戦　戦闘開始時の状態でやり直します。",
	"load_checkpoint": "保存地点から再開　最後に確認した保存地点へ戻ります。",
	"return_to_town": "街へ戻る　探索を街から再開します。",
}

var _projection: Dictionary
var _catalogs: Dictionary
var _stage: Stage
var _actions: Dictionary[String, Button]
var _primary: Button
var _outcome: Label
var _title: Label
var _headings: Array[Label]
var _cancel: Button
var _loot_scroll: ScrollContainer
var _skip: Button
var _notice: Label
var _recovery_help: Label
var _detail: VBoxContainer
var _detail_scroll: ScrollContainer
var _counter_labels: Array[Dictionary]
var _detail_counter: Label
var _detail_advances: Control
var _selected_lynx: Dictionary
var _selected: Dictionary
var _tween: Tween
var _progress := 0.0


func present(result: Dictionary, projection: Dictionary, catalogs: Dictionary, stage: Stage) -> void:
	_stage = stage
	_projection = projection
	_catalogs = catalogs
	add_theme_stylebox_override("panel", Tokens.plaque(Tokens.IVORY, Tokens.IVORY, Tokens.BRASS_DEEP,
		Vector4(14, 12, 14, 12)))
	mouse_filter = MOUSE_FILTER_STOP
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	add_child(page)
	_build_header(page, result["outcome"])

	if not projection.is_empty():
		_build_victory(page)
	elif result["outcome"] == "defeat":
		_build_recovery_message(page, result["available_actions"])
	else:
		var message: String = {
			"victory": "戦闘を中止して探索へ戻れます。",
			"escaped": "戦闘から離脱しました。",
		}[result["outcome"]]
		var message_box := _paper_panel(Vector4(20, 12, 20, 12))
		message_box.size_flags_vertical = SIZE_EXPAND_FILL
		page.add_child(message_box)
		var caption := UI.label(message, &"HorizonSection", true)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		message_box.add_child(caption)

	_build_footer(page, result)
	apply_viewport_size(get_parent().size)
	if _primary != null:
		if _loot_scroll != null:
			_primary.focus_neighbor_top = _primary.get_path_to(_detail_scroll)
			_detail_scroll.focus_neighbor_right = _detail_scroll.get_path_to(_primary)
		_primary.grab_focus()
	elif result["outcome"] == "victory":
		show_return_unavailable("帰還候補を取得できませんでした。")
	if _skip != null:
		_set_progress(0.0)
		_tween = create_tween()
		_tween.tween_method(_set_progress, 0.0, 1.0, ANIMATION_SECONDS).set_trans(Tween.TRANS_CUBIC)
		_tween.finished.connect(_finish_animation)


func _build_recovery_message(page: VBoxContainer, actions: Array) -> void:
	var panel := _paper_panel(Vector4(20, 12, 20, 12))
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(panel)
	var group := VBoxContainer.new()
	group.alignment = BoxContainer.ALIGNMENT_CENTER
	group.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	panel.add_child(group)
	var messages: PackedStringArray = []
	for action: String in actions:
		if RECOVERY_MESSAGES.has(action):
			messages.append(RECOVERY_MESSAGES[action])
	var instructions := UI.label("\n".join(messages), &"HorizonSection", true)
	instructions.name = "RecoveryDirections"
	instructions.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	group.add_child(instructions)
	if not messages.is_empty():
		_recovery_help = UI.label("", &"HorizonMuted", true)
		_recovery_help.name = "RecoveryInputHelp"
		_recovery_help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		group.add_child(_recovery_help)


func show_recovery_controls(gamepad: bool) -> void:
	if _recovery_help != null:
		_recovery_help.text = "十字キー 選択 / A 決定" if gamepad else "矢印・Tab 選択 / Enter 決定"


func _build_header(page: VBoxContainer, outcome: String) -> void:
	var banner := UI.panel()
	banner.add_theme_stylebox_override("panel", Tokens.plaque(NAVY_LIGHT, NAVY, Tokens.BRASS_DEEP,
		Vector4(16, 0, 16, 0)))
	page.add_child(banner)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	banner.add_child(row)
	_title = UI.label("戦闘結果", &"HorizonSection")
	_title.name = "ResultTitle"
	_title.add_theme_color_override("font_color", Tokens.SURFACE)
	row.add_child(_title)
	_outcome = UI.label(OUTCOMES[outcome], &"HorizonTitle")
	_outcome.name = "ResultOutcome"
	_outcome.size_flags_horizontal = SIZE_EXPAND_FILL
	_outcome.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_outcome.add_theme_color_override("font_color", GOLD if outcome == "victory" else Tokens.SURFACE)
	row.add_child(_outcome)
	var note := UI.label("イベント完了時に確定" if _projection.get("kind") == "fixed" else "", &"HorizonMuted", true)
	note.add_theme_color_override("font_color", Tokens.SURFACE)
	note.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(note)
	_title.resized.connect(func() -> void: note.custom_minimum_size.x = _title.size.x)


func _build_footer(page: VBoxContainer, result: Dictionary) -> void:
	_notice = UI.label("", &"HorizonMuted", true)
	_notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_notice.hide()
	page.add_child(_notice)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 8)
	page.add_child(footer)
	var left := Control.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(left)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	footer.add_child(actions)
	var right := Control.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	footer.add_child(right)

	_cancel = UI.button("戦闘を中止", true)
	_cancel.name = "CancelBattle"
	_cancel.hide()
	actions.add_child(_cancel)
	_cancel.pressed.connect(cancel_selected.emit)
	var previous: Button
	for action: String in result["available_actions"]:
		if action == "return" and result["outcome"] == "victory" and _projection.is_empty():
			continue
		var caption: String = ACTIONS.get(action, action)
		if action == "return" and result["outcome"] == "victory":
			caption = "つづける"
		var button := UI.button(caption, _primary == null)
		button.name = "Exit_" + action
		actions.add_child(button)
		_actions[action] = button
		button.pressed.connect(exit_selected.emit.bind(action))
		if previous != null:
			previous.focus_neighbor_right = previous.get_path_to(button)
			button.focus_neighbor_left = button.get_path_to(previous)
		previous = button
		if _primary == null:
			_primary = button
			_style_primary(button)

	if not _projection.is_empty():
		# Keep the footer and its focus order stable when the cue finishes.
		_skip = UI.button("成長演出をスキップ")
		_skip.name = "SkipGrowth"
		right.add_child(_skip)
		_skip.set_anchors_and_offsets_preset(PRESET_CENTER)
		_skip.grow_horizontal = GROW_DIRECTION_BOTH
		_skip.grow_vertical = GROW_DIRECTION_BOTH
		_skip.add_theme_font_size_override("font_size", 14)
		_skip.pressed.connect(_finish_animation)


func _style_primary(button: Button) -> void:
	var inset := Vector4(14, 0, 14, 0)
	button.add_theme_stylebox_override("normal", Tokens.plaque(NAVY_LIGHT, NAVY, Tokens.OCEAN_BLUE, inset))
	button.add_theme_stylebox_override("hover", Tokens.plaque(Color("#35566d"), NAVY, Tokens.OCEAN_BLUE, inset))
	button.add_theme_stylebox_override("pressed", Tokens.plaque(NAVY, NAVY_LIGHT, Tokens.OCEAN_BLUE, inset))
	button.add_theme_stylebox_override("hover_pressed", button.get_theme_stylebox("pressed"))
	button.add_theme_stylebox_override("disabled", Tokens.plaque(Tokens.DISABLED, Tokens.PAPER_EDGE, Tokens.BRASS_DEEP, inset))
	button.add_theme_font_override("font", get_theme_font("font", "HorizonTitle"))
	button.add_theme_color_override("font_color", Tokens.SURFACE)
	button.add_theme_color_override("font_focus_color", Tokens.SURFACE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)


func apply_viewport_size(viewport_size: Vector2) -> void:
	if _outcome == null:
		return
	var scale_hint := _font_scale(viewport_size)
	_title.add_theme_font_size_override("font_size", roundi(22 * scale_hint))
	_title.custom_minimum_size.x = roundf(152 * scale_hint)
	_outcome.add_theme_font_size_override("font_size", roundi(34 * scale_hint))
	_outcome.custom_minimum_size.y = roundf(51 * scale_hint)
	for heading in _headings:
		heading.add_theme_font_size_override("font_size", roundi(19 * scale_hint))
	if _primary != null:
		_primary.custom_minimum_size = Vector2(roundf(viewport_size.x * 0.271),
			maxf(48, roundf(viewport_size.y * 0.0694)))
		_primary.add_theme_font_size_override("font_size", roundi(28 * scale_hint))
		_cancel.custom_minimum_size.y = _primary.custom_minimum_size.y


func _font_scale(viewport_size: Vector2) -> float:
	return clampf(minf(viewport_size.x / 1120.0, viewport_size.y / 704.0), 0.9, 1.7)


func show_return_unavailable(message: String) -> void:
	_notice.text = message
	_notice.visible = not message.is_empty()
	for button: Button in _actions.values():
		button.disabled = true
		button.hide()
	_cancel.show()
	_cancel.grab_focus()


func set_exit_status(locked: bool, message: String, action := "") -> void:
	if _cancel.visible:
		return
	_notice.text = message
	_notice.visible = not message.is_empty()
	for button: Button in _actions.values():
		button.disabled = locked
	if not locked and _actions.has(action):
		_actions[action].grab_focus()


func leave_scroll() -> bool:
	var focus := get_viewport().gui_get_focus_owner()
	if focus == null or (focus != _loot_scroll and focus != _detail_scroll):
		return false
	if _cancel.visible:
		_cancel.grab_focus()
	elif _primary != null and not _primary.disabled:
		_primary.grab_focus()
	else:
		return false
	return true


func _paper_panel(inset: Vector4) -> PanelContainer:
	var panel := UI.panel()
	panel.add_theme_stylebox_override("panel", Tokens.plaque(Tokens.PAPER_HIGHLIGHT, Tokens.IVORY,
		Tokens.BRASS_DEEP, inset))
	return panel


func _heading(text: String) -> PanelContainer:
	var plaque := UI.panel()
	plaque.add_theme_stylebox_override("panel", Tokens.plaque(NAVY_LIGHT, NAVY, Tokens.BRASS_DEEP,
		Vector4(12, 1, 12, 1)))
	var title := UI.label(text, &"HorizonSection")
	title.add_theme_color_override("font_color", Tokens.SURFACE)
	_headings.append(title)
	plaque.add_child(title)
	return plaque


func _build_victory(page: VBoxContainer) -> void:
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	page.add_child(columns)
	var left := VBoxContainer.new()
	left.name = "ActiveGrowth"
	left.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.65
	columns.add_child(left)
	left.add_child(_heading("成長"))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(right)
	_build_loot(right)
	var details := _paper_panel(Vector4(7, 7, 7, 7))
	details.size_flags_vertical = SIZE_EXPAND_FILL
	details.size_flags_stretch_ratio = 1.65
	right.add_child(details)
	var body := VBoxContainer.new()
	body.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	details.add_child(body)
	body.add_child(_heading("成長詳細"))
	var reserves := OptionButton.new()
	reserves.name = "StandbyGrowth"
	reserves.fit_to_longest_item = false
	reserves.custom_minimum_size.y = Tokens.CONTROL_HEIGHT
	reserves.size_flags_horizontal = SIZE_EXPAND_FILL
	reserves.add_item("スタンバイの成長")
	reserves.set_item_disabled(0, true)
	body.add_child(reserves)
	_detail_scroll = ResultScroll.new()
	_detail_scroll.name = "GrowthDetailScroll"
	_detail_scroll.accessibility_name = "成長詳細"
	body.add_child(_detail_scroll)
	_loot_scroll.focus_next = _loot_scroll.get_path_to(_detail_scroll)
	_loot_scroll.focus_neighbor_right = _loot_scroll.get_path_to(_detail_scroll)
	_detail_scroll.focus_neighbor_left = _detail_scroll.get_path_to(_loot_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 3)
	_detail_scroll.add_child(_detail)

	var active_count := 0
	for member: Dictionary in _projection["members"]:
		if not member["standby"]:
			active_count += 1
	if active_count == 1:
		var upper := left.add_spacer(false)
		upper.size_flags_stretch_ratio = 0.17
	var active_group := ButtonGroup.new()
	var extra_details: Array[Callable] = []
	var paired := {}
	for member: Dictionary in _projection["members"]:
		paired[member["lynx_instance_id"]] = true
		if member["standby"]:
			reserves.add_item("%s（スタンバイ）" % _name(member))
			extra_details.append(_select.bind(member))
		else:
			_add_member(left, member, active_group, reserves, active_count == 1)
	if active_count == 1:
		var lower := left.add_spacer(false)
		lower.size_flags_stretch_ratio = 0.25
	for id: String in _projection["lynxes"]:
		var lynx: Dictionary = _projection["lynxes"][id]
		if not paired.has(id) and lynx["learning_gained"] > 0:
			reserves.add_item("%s（ペア未編成）" % _lynx_name(lynx))
			extra_details.append(_select_unpaired.bind(lynx))
	reserves.set_item_text(0, "スタンバイ・その他の成長")
	reserves.select(0)
	reserves.visible = not extra_details.is_empty()
	reserves.item_selected.connect(func(index: int) -> void:
		if index <= 0:
			return
		var active := active_group.get_pressed_button()
		if active != null:
			active.set_pressed_no_signal(false)
		extra_details[index - 1].call()
	)
	if _selected.is_empty() and not extra_details.is_empty():
		reserves.select(1)
		extra_details[0].call()


func _add_member(left: VBoxContainer, member: Dictionary, group: ButtonGroup,
		reserves: OptionButton, solo: bool) -> void:
	var lynx := _lynx(member)
	var card := _paper_panel(Vector4(8, 4, 8, 4))
	card.name = "Growth_" + str(member["unit_id"]).validate_node_name()
	card.custom_minimum_size.y = 82
	card.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(card)

	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", 6)
	card.add_child(pair)
	var art := HBoxContainer.new()
	art.name = "PairArt_" + str(member["unit_id"]).validate_node_name()
	art.add_theme_constant_override("separation", -3)
	pair.add_child(art)
	var portraits := _stage.result_portraits(member["unit_id"], not lynx.is_empty())
	for picture: TextureRect in portraits:
		picture.size_flags_vertical = SIZE_EXPAND_FILL
		art.add_child(picture)

	var summary := VBoxContainer.new()
	summary.custom_minimum_size.x = 116
	summary.size_flags_horizontal = SIZE_EXPAND_FILL
	summary.size_flags_vertical = SIZE_SHRINK_CENTER
	summary.add_theme_constant_override("separation", 12 if solo else 2)
	pair.add_child(summary)
	var values := HBoxContainer.new()
	values.add_theme_constant_override("separation", 4)
	summary.add_child(values)
	var title := "%s / %s" % [_name(member), _lynx_name(lynx)]
	var choice := UI.row(title)
	choice.name = "GrowthChoice_" + str(member["unit_id"]).validate_node_name()
	choice.theme_type_variation = &"HorizonPair"
	choice.add_theme_font_override("font", get_theme_font("font", "HorizonSection"))
	choice.add_theme_font_size_override("font_size", 17)
	choice.add_theme_color_override("font_pressed_color", NAVY)
	choice.add_theme_color_override("font_hover_pressed_color", NAVY)
	if solo:
		summary.add_child(choice)
		summary.move_child(choice, 0)
	else:
		values.add_child(choice)
	choice.add_theme_stylebox_override("hover_pressed", choice.get_theme_stylebox("pressed"))
	choice.custom_minimum_size.y = 38
	choice.size_flags_horizontal = SIZE_EXPAND_FILL
	choice.size_flags_vertical = SIZE_SHRINK_CENTER
	choice.button_group = group

	var counters: Array[Label] = []
	for caption: String in METRICS:
		var metric := VBoxContainer.new()
		metric.custom_minimum_size.x = 65
		if solo:
			metric.size_flags_horizontal = SIZE_EXPAND_FILL
		metric.size_flags_vertical = SIZE_SHRINK_CENTER
		metric.add_theme_constant_override("separation", 0)
		values.add_child(metric)
		var heading := _growth_label(caption)
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		heading.add_theme_font_size_override("font_size", 13)
		metric.add_child(heading)
		var counter := UI.label("", &"HorizonSection")
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.add_theme_font_size_override("font_size", 20)
		metric.add_child(counter)
		counters.append(counter)

	var advances := HBoxContainer.new()
	advances.add_theme_constant_override("separation", 4)
	summary.add_child(advances)
	_add_advances(advances, member, lynx)
	advances.visible = advances.get_child_count() > 0
	_counter_labels.append({"labels": counters, "member": member, "advances": advances})
	pair.resized.connect(func() -> void:
		# Base the columns on the parent lane so changing their minima cannot widen it.
		var lane := left.size.x - 16.0
		var art_fraction := 0.43 if solo else 0.225
		var art_limit := 420.0 if solo else 240.0
		var portrait_width := clampf(lane * art_fraction, 76.0, clampf(pair.size.y * 1.65, 76.0, art_limit))
		for i in portraits.size():
			portraits[i].custom_minimum_size.x = portrait_width * (1.0 if portraits.size() == 1 else (0.59 if i == 0 else 0.41))
		for counter in counters:
			var metric: VBoxContainer = counter.get_parent()
			metric.custom_minimum_size.x = clampf(lane * 0.125, 65.0, 106.0)
			metric.get_child(0).add_theme_font_size_override("font_size", clampi(roundi(lane / 49.0), 13, 18))
			counter.add_theme_font_size_override("font_size", clampi(roundi(lane / 24.0), 17, 30))
		choice.add_theme_font_size_override("font_size", clampi(roundi(lane / (26.0 if solo else 33.0)), 16, 26))
	)
	choice.pressed.connect(func() -> void:
		reserves.select(0)
		_select(member)
	)
	if _selected.is_empty():
		choice.set_pressed_no_signal(true)
		_select(member)


func _build_loot(parent: VBoxContainer) -> void:
	var panel := _paper_panel(Vector4(7, 7, 7, 7))
	panel.size_flags_vertical = SIZE_EXPAND_FILL
	parent.add_child(panel)
	var area := VBoxContainer.new()
	area.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	panel.add_child(area)
	var drops: Dictionary = _projection["equipment_drops"]
	area.add_child(_heading("戦利品  %d" % drops.size()))
	_loot_scroll = ResultScroll.new()
	_loot_scroll.name = "LootScroll"
	_loot_scroll.accessibility_name = "戦利品"
	area.add_child(_loot_scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	_loot_scroll.add_child(list)
	if drops.is_empty():
		list.add_child(UI.label("戦利品なし", &"HorizonMuted"))
		return
	var equipment: Dictionary = _catalogs.get("equipment", {})
	var definitions: Dictionary = equipment.get("definitions", {})
	var affixes: Dictionary = equipment.get("affixes", {})
	var ids := drops.keys()
	ids.sort()
	for id: String in ids:
		var drop: Dictionary = drops[id]
		var definition: Dictionary = definitions.get(drop["definition_id"], {})
		var item := _paper_panel(Vector4(9, 5, 9, 5))
		list.add_child(item)
		var entry := VBoxContainer.new()
		entry.add_theme_constant_override("separation", 0)
		item.add_child(entry)
		entry.add_child(UI.label(definition.get("label", drop["definition_id"]), &"HorizonValue", true))
		var parts: PackedStringArray = []
		for affix: Dictionary in drop["affixes"]:
			var data: Dictionary = affixes.get(affix["id"], {})
			parts.append("%s %+d" % [data.get("label", affix["id"]), affix["value"]])
		if not parts.is_empty():
			entry.add_child(UI.label("  /  ".join(parts), &"HorizonMuted", true))


func _select(member: Dictionary) -> void:
	_selected = member
	_selected_lynx = {}
	_clear_detail()
	var lynx := _lynx(member)
	var name := UI.label("%s   /   %s" % [_name(member), _lynx_name(lynx)], &"HorizonSection", true)
	name.name = "SelectedGrowthName"
	_detail.add_child(name)
	_detail_counter = UI.label(_gains(member), &"HorizonMuted", true)
	_detail.add_child(_detail_counter)
	if member["standby"]:
		_detail_advances = VBoxContainer.new()
		_detail_advances.add_theme_constant_override("separation", 0)
		_detail.add_child(_detail_advances)
		_add_advances(_detail_advances, member, lynx)
		_pulse(_detail_advances, _progress)
	_add_comparison("人物 Lv", member["level_before"], member["level_after"])
	if not lynx.is_empty():
		_add_comparison("リンクス Ver.", lynx["version_before"], lynx["version_after"])
	var changes: Array = member["stat_changes"]
	if changes.is_empty():
		_detail.add_child(UI.label("能力値の変化なし", &"HorizonMuted"))
	if not changes.is_empty():
		_detail.add_child(UI.label("戦闘能力の差分", &"HorizonValue"))
	for change: Dictionary in changes:
		var delta: int = change["after"] - change["before"]
		_add_comparison(STAT_LABELS.get(change["stat"], change["stat"]), change["before"], change["after"],
			"%+d" % delta)


func _select_unpaired(lynx: Dictionary) -> void:
	_selected = {}
	_selected_lynx = lynx
	_clear_detail()
	_detail.add_child(UI.label(_lynx_name(lynx) + "（ペア未編成）", &"HorizonSection", true))
	_detail_counter = UI.label(_learning(lynx), &"HorizonMuted", true)
	_detail.add_child(_detail_counter)
	_detail_advances = VBoxContainer.new()
	_detail.add_child(_detail_advances)
	_add_version_badge(_detail_advances, lynx)
	_pulse(_detail_advances, _progress)
	_add_comparison("リンクス Ver.", lynx["version_before"], lynx["version_after"])


func _clear_detail() -> void:
	_detail_advances = null
	for child: Node in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	_detail_scroll.scroll_vertical = 0


func _add_comparison(caption: String, before: int, after: int, delta := "") -> void:
	var panel := _paper_panel(Vector4(7, 3, 7, 3))
	_detail.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 3)
	panel.add_child(row)
	var label := UI.label(caption, &"HorizonMuted", true)
	row.add_child(label)
	var numeric: Array[Label] = []
	for index in 4:
		var text: String = [str(before), "→", str(after), delta][index]
		var value := UI.label(text, &"HorizonValue")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		if index != 1:
			numeric.append(value)
		if index == 3 or (index == 2 and after != before):
			value.add_theme_color_override("font_color", Tokens.POSITIVE if after >= before else Tokens.ERROR)
		row.add_child(value)
	row.resized.connect(func() -> void:
		var font_size := clampi(roundi(row.size.x / 23.0), 15, 21)
		for column: Label in row.get_children():
			column.add_theme_font_size_override("font_size", font_size)
		for value: Label in numeric:
			value.custom_minimum_size.x = roundf(font_size * 2.7)
	)


func _name(member: Dictionary) -> String:
	var people: Dictionary = _catalogs.get("battle", {}).get("characters", {})
	var value: String = people.get(member["character_id"], {}).get("name", member["character_id"])
	return BattleText.NAMES.get(value, value)


func _lynx(member: Dictionary) -> Dictionary:
	return _projection["lynxes"].get(member["lynx_instance_id"], {})


func _lynx_name(lynx: Dictionary) -> String:
	if lynx.is_empty():
		return "リンクスなし"
	var species: Dictionary = _catalogs.get("growth", {}).get("species", {})
	var value: String = species.get(lynx["species_id"], {}).get("name", lynx["species_id"])
	return BattleText.NAMES.get(value, value)


func _add_advances(parent: Container, member: Dictionary, lynx: Dictionary) -> void:
	if member["level_after"] > member["level_before"]:
		_add_badge(parent, "LEVEL UP!  Lv %d → %d" % [member["level_before"], member["level_after"]],
			Color("#784a0e"), Color("#f4db9a"))
	_add_version_badge(parent, lynx)


func _add_version_badge(parent: Container, lynx: Dictionary) -> void:
	if not lynx.is_empty() and lynx["version_after"] > lynx["version_before"]:
		_add_badge(parent, "VERSION UP!  Ver. %d → %d" % [lynx["version_before"], lynx["version_after"]],
			Color("#1a5679"), Color("#cce7f5"))


func _add_badge(parent: Container, text: String, ink: Color, light: Color) -> void:
	var panel := UI.panel()
	panel.add_theme_stylebox_override("panel", Tokens.plaque(light.lightened(0.6), light, ink,
		Vector4(6, 0, 6, 0)))
	if parent is HBoxContainer:
		panel.size_flags_horizontal = SIZE_EXPAND_FILL
	parent.add_child(panel)
	var badge := UI.label(text, &"HorizonValue", true)
	badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	badge.add_theme_font_size_override("font_size", 14)
	panel.resized.connect(func() -> void:
		var scale_hint := _font_scale(get_parent().size)
		var font_size := mini(roundi(14 * scale_hint), clampi(roundi(panel.size.x / 10.5), 13, 20))
		badge.add_theme_font_size_override("font_size", font_size)
	)
	badge.add_theme_color_override("font_color", ink)
	badge.add_theme_color_override("font_shadow_color", light)
	panel.add_child(badge)


func _growth_label(text: String) -> Label:
	var label := UI.label(text, &"HorizonMuted")
	label.add_theme_font_size_override("font_size", 16)
	return label


func _gains(member: Dictionary) -> String:
	var lynx := _lynx(member)
	var text := "人物EXP +%d" % _count(member["exp_gained"])
	if not lynx.is_empty():
		text += "   学習データ +%d   シンクロ +%dpt" % [
			_count(lynx["learning_gained"]), _count(member["sync_gained"])]
	return text


func _learning(lynx: Dictionary) -> String:
	return "学習データ +%d" % _count(lynx["learning_gained"])


func _count(total: int) -> int:
	return total if _progress >= 1.0 else int(float(total) * _progress)


func _set_progress(progress: float) -> void:
	_progress = progress
	for counter: Dictionary in _counter_labels:
		var member: Dictionary = counter["member"]
		var lynx := _lynx(member)
		var labels: Array[Label] = counter["labels"]
		labels[0].text = "+%d" % _count(member["exp_gained"])
		labels[1].text = "—" if lynx.is_empty() else "+%d" % _count(lynx["learning_gained"])
		labels[2].text = "—" if lynx.is_empty() else "+%dpt" % _count(member["sync_gained"])
		_pulse(counter["advances"], progress)
	if is_instance_valid(_detail_counter):
		_detail_counter.text = _gains(_selected) if _selected_lynx.is_empty() else _learning(_selected_lynx)
	if is_instance_valid(_detail_advances):
		_pulse(_detail_advances, progress)


func _pulse(badges: Control, progress: float) -> void:
	badges.modulate.a = lerpf(0.30, 1.0, smoothstep(0.14, 0.75, progress))
	var flash := sin(smoothstep(0.20, 1.0, progress) * PI) * 0.36
	badges.modulate.r = 1.0 + flash
	badges.modulate.g = 1.0 + flash
	badges.modulate.b = 1.0 + flash


func _finish_animation() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_set_progress(1.0)
	if _skip.has_focus() and _primary != null and not _primary.disabled:
		_primary.grab_focus()
	_skip.hide()
