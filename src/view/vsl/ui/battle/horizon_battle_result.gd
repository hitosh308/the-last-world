extends PanelContainer

signal exit_selected(action: String)
signal cancel_selected

const UI := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const Stage := preload("res://src/view/vsl/ui/battle/horizon_battle_stage.gd")
const ResultScroll := preload("res://src/view/vsl/ui/battle/horizon_result_scroll.gd")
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

var _projection: Dictionary
var _catalogs: Dictionary
var _stage: Stage
var _actions: Dictionary[String, Button]
var _primary: Button
var _cancel: Button
var _loot_scroll: ScrollContainer
var _skip: Button
var _notice: Label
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
	theme_type_variation = &"HorizonPage"
	var surround: StyleBoxFlat = Tokens.shared().get_stylebox("panel", "PanelContainer").duplicate()
	surround.bg_color = Tokens.IVORY
	surround.border_color = Tokens.BORDER
	surround.set_border_width_all(3)
	surround.set_corner_radius_all(14)
	add_theme_stylebox_override("panel", surround)
	mouse_filter = MOUSE_FILTER_STOP
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	add_child(page)
	page.add_child(_heading("戦闘結果", true))
	var header := HBoxContainer.new()
	page.add_child(header)
	var outcome_bar := UI.panel()
	outcome_bar.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(outcome_bar)
	var outcome_label := UI.label(OUTCOMES[result["outcome"]], &"HorizonSection")
	outcome_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var outcome_style: StyleBoxFlat = get_theme_stylebox("panel", "PanelContainer").duplicate()
	outcome_style.bg_color = Tokens.WARNING_SURFACE if result["outcome"] == "victory" else Tokens.SURFACE
	outcome_style.content_margin_top = 0
	outcome_style.content_margin_bottom = 0
	outcome_bar.add_theme_stylebox_override("panel", outcome_style)
	outcome_bar.add_child(outcome_label)
	if not projection.is_empty() and projection["kind"] == "fixed":
		header.add_child(UI.label("イベント完了時に確定", &"HorizonMuted"))

	if not projection.is_empty():
		_build_victory(page)
	else:
		var message: String = {
			"victory": "戦闘を中止して探索へ戻れます。", "defeat": "再戦または保存地点からの復旧を選べます。",
			"escaped": "戦闘から離脱しました。",
		}[result["outcome"]]
		var message_box := UI.panel()
		message_box.size_flags_vertical = SIZE_EXPAND_FILL
		page.add_child(message_box)
		message_box.add_child(UI.label(message, &"", true))

	var footer := HBoxContainer.new()
	page.add_child(footer)
	_notice = UI.label("", &"HorizonMuted", true)
	footer.add_child(_notice)
	_cancel = UI.button("戦闘を中止", true)
	_cancel.name = "CancelBattle"
	_cancel.hide()
	footer.add_child(_cancel)
	_cancel.pressed.connect(cancel_selected.emit)
	if not projection.is_empty():
		_skip = UI.button("成長演出をスキップ")
		footer.add_child(_skip)
		_skip.pressed.connect(_finish_animation)
	for action: String in result["available_actions"]:
		if action == "return" and result["outcome"] == "victory" and projection.is_empty():
			continue
		var caption: String = ACTIONS.get(action, action)
		if action == "return" and projection.get("kind") == "fixed":
			caption = "つづける"
		var button := UI.button(caption, _primary == null)
		button.name = "Exit_" + action
		footer.add_child(button)
		_actions[action] = button
		button.pressed.connect(exit_selected.emit.bind(action))
		if _primary == null:
			_primary = button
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


func show_return_unavailable(message: String) -> void:
	_notice.text = message
	for button: Button in _actions.values():
		button.disabled = true
	_cancel.show()
	_cancel.grab_focus()


func set_exit_status(locked: bool, message: String, action := "") -> void:
	if _cancel.visible:
		return
	_notice.text = message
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


func _heading(text: String, centered := false) -> PanelContainer:
	var plaque := UI.panel()
	var style: StyleBoxFlat = Tokens.shared().get_stylebox("panel", "PanelContainer").duplicate()
	style.bg_color = Tokens.INK_NAVY
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	style.set_border_width_all(2)
	plaque.add_theme_stylebox_override("panel", style)
	var title := UI.label(text, &"HorizonSection")
	if centered:
		title.add_theme_font_size_override("font_size", 27)
	title.add_theme_color_override("font_color", Tokens.SURFACE)
	if centered:
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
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
	left.size_flags_stretch_ratio = 1.75
	columns.add_child(left)
	left.add_child(_heading("成長"))
	var right := VBoxContainer.new()
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(right)
	_build_loot(right)
	var details := UI.panel()
	details.size_flags_vertical = SIZE_EXPAND_FILL
	details.size_flags_stretch_ratio = 2.15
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
	_loot_scroll.focus_neighbor_right = _loot_scroll.get_path_to(_detail_scroll)
	_detail_scroll.focus_neighbor_left = _detail_scroll.get_path_to(_loot_scroll)
	_detail = VBoxContainer.new()
	_detail.size_flags_horizontal = SIZE_EXPAND_FILL
	_detail.add_theme_constant_override("separation", 3)
	_detail_scroll.add_child(_detail)

	var active_group := ButtonGroup.new()
	var extra_details: Array[Callable] = []
	var paired := {}
	for member: Dictionary in _projection["members"]:
		paired[member["lynx_instance_id"]] = true
		if member["standby"]:
			reserves.add_item("%s（スタンバイ）" % _name(member))
			extra_details.append(_select.bind(member))
		else:
			_add_member(left, member, active_group, reserves)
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


func _add_member(left: VBoxContainer, member: Dictionary, group: ButtonGroup, reserves: OptionButton) -> void:
	var lynx := _lynx(member)
	var card := UI.panel()
	card.name = "Growth_" + str(member["unit_id"]).validate_node_name()
	card.size_flags_vertical = SIZE_EXPAND_FILL
	left.add_child(card)
	var surface: StyleBoxFlat = card.get_theme_stylebox("panel").duplicate()
	surface.content_margin_top = 5
	surface.content_margin_bottom = 5
	card.add_theme_stylebox_override("panel", surface)

	var pair := HBoxContainer.new()
	pair.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	card.add_child(pair)
	var spacious := (get_parent() as Control).size.x >= 1400.0
	var extent := Vector2(75, 80) if spacious else Vector2(43, 49)
	pair.add_child(_stage.unit_icon(member["unit_id"], _stage.party_art(member["unit_id"]), extent))
	if not lynx.is_empty():
		var companion := TextureRect.new()
		companion.texture = _stage.lynx_icon(member["unit_id"])
		companion.texture_filter = TEXTURE_FILTER_NEAREST
		companion.size_flags_vertical = SIZE_SHRINK_CENTER
		if spacious or _stage.astera_art != null:
			companion.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			companion.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			companion.custom_minimum_size = Vector2(50, 48) if spacious else Vector2(36, 38)
		pair.add_child(companion)

	var row := VBoxContainer.new()
	row.size_flags_horizontal = SIZE_EXPAND_FILL
	row.size_flags_vertical = SIZE_SHRINK_CENTER
	row.add_theme_constant_override("separation", 1)
	pair.add_child(row)
	var title := "%s   /   %s" % [_name(member), _lynx_name(lynx)]
	var choice := UI.row(title)
	choice.add_theme_font_size_override("font_size", 20 if spacious else 16)
	choice.button_group = group
	row.add_child(choice)
	var advances := VBoxContainer.new()
	advances.add_theme_constant_override("separation", 0)
	row.add_child(advances)
	_add_advances(advances, member, lynx)

	var counters: Array[Label] = []
	for title_text: String in ["人物EXP", "学習データ", "シンクロ率"]:
		var metric := VBoxContainer.new()
		metric.custom_minimum_size.x = 94.0 if spacious else 72.0
		metric.size_flags_vertical = SIZE_SHRINK_CENTER
		metric.add_theme_constant_override("separation", 0)
		pair.add_child(metric)
		var caption := _growth_label(title_text)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		caption.add_theme_font_size_override("font_size", 13)
		metric.add_child(caption)
		var counter := UI.label("", &"HorizonSection")
		counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		counter.add_theme_font_size_override("font_size", 26 if spacious else 18)
		metric.add_child(counter)
		counters.append(counter)
	_counter_labels.append({"labels": counters, "member": member, "advances": advances})
	choice.pressed.connect(func() -> void:
		reserves.select(0)
		_select(member)
	)
	if _selected.is_empty():
		choice.set_pressed_no_signal(true)
		_select(member)


func _build_loot(parent: VBoxContainer) -> void:
	var panel := UI.panel()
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
		var parts: PackedStringArray = [definition.get("label", drop["definition_id"])]
		for affix: Dictionary in drop["affixes"]:
			var data: Dictionary = affixes.get(affix["id"], {})
			parts.append("%s %+d" % [data.get("label", affix["id"]), affix["value"]])
		list.add_child(UI.label("  /  ".join(parts), &"", true))


func _select(member: Dictionary) -> void:
	_selected = member
	_selected_lynx = {}
	_clear_detail()
	var lynx := _lynx(member)
	_detail.add_child(UI.label("%s   /   %s" % [_name(member), _lynx_name(lynx)], &"HorizonSection", true))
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
		_detail.add_child(UI.label("戦闘能力の差分", &"HorizonMuted"))
	for change: Dictionary in changes:
		var delta: int = change["after"] - change["before"]
		_add_comparison("%s (%+d)" % [STAT_LABELS.get(change["stat"], change["stat"]), delta],
			change["before"], change["after"])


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


func _add_comparison(caption: String, before: int, after: int) -> void:
	var row := UI.comparison(caption, before, after)
	row.get_child(1).size_flags_stretch_ratio = 1.15
	_detail.add_child(row)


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
		var level := _growth_label("LEVEL UP!  Lv %d → %d" % [member["level_before"], member["level_after"]])
		level.add_theme_color_override("font_color", Tokens.LINK.darkened(0.18))
		parent.add_child(level)
	_add_version_badge(parent, lynx)


func _add_version_badge(parent: Container, lynx: Dictionary) -> void:
	if not lynx.is_empty() and lynx["version_after"] > lynx["version_before"]:
		var version := _growth_label("VERSION UP!  Ver. %d → %d" % [lynx["version_before"], lynx["version_after"]])
		version.add_theme_color_override("font_color", Tokens.OCEAN_BLUE)
		parent.add_child(version)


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
	badges.modulate.a = smoothstep(0.28, 0.85, progress)
	var flash := sin(smoothstep(0.38, 1.0, progress) * PI) * 0.45
	badges.modulate.b = 1.0 + flash
	badges.modulate.g = 1.0 + flash


func _finish_animation() -> void:
	if _tween:
		_tween.kill()
		_tween = null
	_set_progress(1.0)
	if _skip.has_focus() and _primary != null and not _primary.disabled:
		_primary.grab_focus()
	_skip.hide()
