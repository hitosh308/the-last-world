extends Control

signal destination_selected(map_id: String, spawn_id: String)
signal primary_pressed
signal back_pressed
signal save_menu_pressed
signal town_pressed
signal save_selected(slot: String, retry: bool)
signal load_selected(slot: String, to_town: bool)

const TextJA := preload("res://src/data/exploration_text_ja.gd")
const DESIGN_FONT := preload("res://assets/exploration/design/NotoSansJP-Exploration.ttf")
const JAPANESE_FONT := preload("res://assets/battle/NotoSansJP-Battle.ttf")

const KINDS := {"town": "SAFE REGION", "field": "FIELD", "dungeon": "DUNGEON"}
const ACCENTS := {"town": Color("#8fd5b3"), "field": Color("#d3cc84"), "dungeon": Color("#bcb2ef")}

@onready var _save_menu: Button = $SaveMenu
@onready var _town: Button = $TownReturn
@onready var _save_status: Label = $SaveStatus
@onready var _region_type: Label = $Region/Type
@onready var _region_name: Label = $Region/Name
@onready var _description: Label = $Region/Description
@onready var _objective: Label = $Region/Objective
@onready var _position: Label = $Region/Position
@onready var _prompt: Label = $Region/Prompt
@onready var _notice: Label = $Region/Notice
@onready var _equipment_notice: Label = $Region/EquipmentNotice
@onready var _modal: Control = $Overlay
@onready var _modal_tag: Label = $Overlay/Center/Card/Margin/Content/Tag
@onready var _modal_title: Label = $Overlay/Center/Card/Margin/Content/Title
@onready var _modal_body: Label = $Overlay/Center/Card/Margin/Content/Body
@onready var _choices: VBoxContainer = $Overlay/Center/Card/Margin/Content/Choices

@onready var _dialogue_card: PanelContainer = $Dialogue
@onready var _speaker: Label = $Dialogue/Content/Speaker
@onready var _line: Label = $Dialogue/Content/Line
@onready var _advance: Button = $Dialogue/Content/Actions/Advance
@onready var _close: Button = $Dialogue/Content/Actions/Close

var _design := false


func _ready() -> void:
	_save_menu.pressed.connect(save_menu_pressed.emit)
	_town.pressed.connect(town_pressed.emit)
	_advance.pressed.connect(primary_pressed.emit)
	_close.pressed.connect(back_pressed.emit)


func enable_design(exploration_art := false) -> void:
	_design = true
	theme = theme.duplicate()
	theme.default_font = DESIGN_FONT
	_town.remove_theme_font_override("font")
	_save_menu.text = "セーブ・ロード"
	_save_menu.offset_right = 739
	_town.offset_left = 751
	_town.offset_right = 867
	$Controls.text = "矢印キー / WASD 移動     E 話す・調べる     Esc 戻る"
	$Region/Name.add_theme_font_size_override("font_size", 21)
	if exploration_art:
		var card := _dialogue_card.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		card.bg_color = Color("#171d23fa")
		card.border_color = Color("#9c8050")
		card.corner_radius_top_left = 4
		card.corner_radius_top_right = 4
		card.corner_radius_bottom_left = 4
		card.corner_radius_bottom_right = 4
		_dialogue_card.add_theme_stylebox_override("panel", card)
		_dialogue_card.offset_top = 510
		_dialogue_card.offset_bottom = 648


func show_map(map: Dictionary, id: String = "") -> void:
	var type: String = map["type"]
	_region_type.text = TextJA.KINDS[type] if _design else KINDS[type]
	_region_type.modulate = ACCENTS[type]
	_region_name.text = map["name"]
	_description.text = map["description"]
	if _design:
		_region_name.text = TextJA.REGIONS[id][0]
		_description.text = TextJA.REGIONS[id][1]
	_objective.text = map["objective"]
	show_notice("")


func show_position(position: Vector2) -> void:
	_position.text = "X %03d   /   Y %03d" % [roundi(position.x), roundi(position.y)]


func show_interaction(label: String) -> void:
	_prompt.text = "E    %s" % label if not label.is_empty() else ""


func show_notice(message: String) -> void:
	_equipment_notice.text = ""
	_notice.text = TextJA.NOTICES.get(message, message) if _design else message


func show_equipment_notice(labels: PackedStringArray) -> void:
	show_notice("")
	if not labels.is_empty():
		_equipment_notice.text = ("装備を入手\n" if _design else "Equipment acquired\n") + "\n".join(labels)


func show_dialogue(speaker: String, line: String, last: bool, last_action: String = "Close",
		commits: bool = false) -> void:
	if _design:
		_speaker.text = speaker
		_line.text = line
		_advance.text = "[E] " + (last_action if last else "次へ")
		_advance.visible = not last or commits
		_close.text = "[Esc] 閉じる" if _advance.visible else "[E / Esc] 閉じる"
		_dialogue_card.show()
		if _advance.visible:
			_advance.grab_focus()
		else:
			_close.grab_focus()
		return
	_open("DIALOGUE", Color("#e59ce6"), speaker, line)
	var button := _add_button(last_action if last else "Continue", primary_pressed.emit)
	button.grab_focus()


func show_destinations(current: String, destinations: Array, maps: Dictionary, unlocked: Callable) -> void:
	_open("地域選択" if _design else "WORLD MAP", Color("#61e1be"),
		"行き先を選ぶ" if _design else "Choose a region",
		"上下キーと Enter、またはクリックで選択。" if _design
		else "Use Up / Down and Enter, or click a destination.")
	var focus: Button
	for destination in destinations:
		var id: String = destination["map"]
		var name: String = TextJA.REGIONS[id][0] if _design else maps[id]["name"]
		var is_unlocked: bool = unlocked.call(id)
		if id == current:
			name += "（現在地）" if _design else "  ·  Here"
		elif not is_unlocked:
			name += "（未開放）" if _design else "  ·  Locked"
		var button := _add_button(name, destination_selected.emit.bind(id, destination["spawn"]))
		button.disabled = id == current or not is_unlocked
		if not button.disabled and focus == null:
			focus = button
	var back := _add_button("戻る [Esc]" if _design else "Back", back_pressed.emit)
	if focus == null:
		focus = back
	focus.grab_focus()


func show_battle(battle: Dictionary, encounter_name: String, return_name: String) -> void:
	var fixed: bool = battle["kind"] == "fixed"
	var position: Vector2 = battle["position"]
	_open("FIXED ENCOUNTER" if fixed else "RANDOM ENCOUNTER",
		Color("#ff6957") if fixed else Color("#f2a542"), encounter_name,
		"Encounter ID  %s\nReturn  %s  ·  %d, %d" % [
			battle["encounter_id"], return_name, roundi(position.x), roundi(position.y)])
	_add_button("Return to exploration", primary_pressed.emit).grab_focus()


func show_error(message: String) -> void:
	_open("DATA ERROR", Color("#ff6957"), "Exploration could not start", message)


func dismiss() -> void:
	_modal.hide()
	_dialogue_card.hide()


func _open(tag: String, accent: Color, title: String, body: String) -> void:
	for child in _choices.get_children():
		_choices.remove_child(child)
		child.queue_free()
	_modal_tag.text = tag
	_modal_tag.add_theme_color_override("font_color", accent)
	_modal_title.text = title
	_modal_body.text = body
	_modal.show()


func _add_button(title: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = title
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.custom_minimum_size.y = 38
	button.pressed.connect(callback)
	_choices.add_child(button)
	return button


func show_objective(objective: String) -> void:
	$Region/ObjectiveHeading.text = "坑道の調査" if _design else "MINE INVESTIGATION"
	_objective.text = objective


func show_save_controls(visible_in_exploration: bool) -> void:
	_save_menu.visible = visible_in_exploration
	_town.visible = visible_in_exploration


func show_save_menu(pending: Dictionary) -> void:
	_open("セーブ・ロード" if _design else "SAVE / LOAD", Color("#61e1be"),
		"保存と再開" if _design else "Save and resume",
		"手動保存と自動保存は、それぞれ直前のデータを一つ保管します。" if _design
		else "Manual and autosave slots each keep one backup.")
	_add_button("手動保存する" if _design else "Save to manual slot",
		save_selected.emit.bind("manual", false)).grab_focus()
	if pending.has("manual"):
		_add_button("手動保存を再試行" if _design else "Retry manual save", save_selected.emit.bind("manual", true))
	if pending.has("auto"):
		_add_button("自動保存を再試行" if _design else "Retry autosave", save_selected.emit.bind("auto", true))
	for slot: String in ["manual", "auto"]:
		if _design:
			var slot_name := "手動保存" if slot == "manual" else "自動保存"
			_add_button("%sを読み込む" % slot_name, load_selected.emit.bind(slot, false))
			_add_button("街から再開  ·  " + slot_name, load_selected.emit.bind(slot, true))
		else:
			var slot_name := "Manual" if slot == "manual" else "Autosave"
			_add_button("Load  ·  " + slot_name, load_selected.emit.bind(slot, false))
			var from_town := _add_button("街から再開  ·  " + slot_name, load_selected.emit.bind(slot, true))
			from_town.add_theme_font_override("font", JAPANESE_FONT)
	_add_button("戻る [Esc]" if _design else "Back", back_pressed.emit)


func show_save_progress(label: String) -> void:
	_save_status.modulate = Color("#d3cc84")
	_save_status.text = ("%s中…" % TextJA.NOTICES[label] if _design else "%s in progress…" % label)
	for button: Button in _choices.get_children():
		button.disabled = true


func show_save_result(label: String, result: Dictionary) -> void:
	var message: String
	match result["status"]:
		"saved": message = "Saved (generation %d)" % result["generation"]
		"ok": message = "Loaded (generation %d)" % result["generation"]
		"recovered": message = "Recovered backup (generation %d, %s)" % [
			result["generation"], result["recovery_reason"]]
		"empty": message = "Empty slot"
		"corrupt": message = "Corrupt save (%s)" % result.get("reason", "invalid data")
		"unsupported_version": message = "Unsupported save version %s" % result.get("version", "")
		_: message = "Save storage unavailable (%s)" % result.get("reason", "I/O error")
	if _design:
		label = TextJA.NOTICES[label]
		message = _save_message_ja(result)
	_save_status.text = "%s  ·  %s" % [label, message]
	_save_status.modulate = Color("#8fd5b3") if result["status"] in ["saved", "ok"] else Color("#f0c48a")


func _save_message_ja(result: Dictionary) -> String:
	match result["status"]:
		"saved": return "保存しました（第%d世代）" % result["generation"]
		"ok": return "読み込みました（第%d世代）" % result["generation"]
		"recovered": return "バックアップから復旧しました（第%d世代）" % result["generation"]
		"empty": return "保存データがありません"
		"corrupt": return "保存データが壊れています"
		"unsupported_version": return "対応していない保存形式です"
	return "保存先を利用できません"
