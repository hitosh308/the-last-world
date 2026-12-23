extends Control

signal destination_selected(map_id: String, spawn_id: String)
signal primary_pressed
signal back_pressed

const KINDS := {"town": "SAFE REGION", "field": "FIELD", "dungeon": "DUNGEON"}
const ACCENTS := {"town": Color("#8fd5b3"), "field": Color("#d3cc84"), "dungeon": Color("#bcb2ef")}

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


func show_map(map: Dictionary) -> void:
	var type: String = map["type"]
	_region_type.text = KINDS[type]
	_region_type.modulate = ACCENTS[type]
	_region_name.text = map["name"]
	_description.text = map["description"]
	_objective.text = map["objective"]
	show_notice("")


func show_position(position: Vector2) -> void:
	_position.text = "X %03d   /   Y %03d" % [roundi(position.x), roundi(position.y)]


func show_interaction(label: String) -> void:
	_prompt.text = "E    %s" % label if not label.is_empty() else ""


func show_notice(message: String) -> void:
	_equipment_notice.text = ""
	_notice.text = message


func show_equipment_notice(labels: PackedStringArray) -> void:
	show_notice("")
	if not labels.is_empty():
		_equipment_notice.text = "Equipment acquired\n" + "\n".join(labels)


func show_dialogue(speaker: String, line: String, last: bool) -> void:
	_open("DIALOGUE", Color("#e59ce6"), speaker, line)
	var button := _add_button("Close" if last else "Continue", primary_pressed.emit)
	button.grab_focus()


func show_destinations(current: String, destinations: Array, maps: Dictionary, unlocked: Callable) -> void:
	_open("WORLD MAP", Color("#61e1be"), "Choose a region",
		"Use Up / Down and Enter, or click a destination.")
	var focus: Button
	for destination in destinations:
		var id: String = destination["map"]
		var name: String = maps[id]["name"]
		var is_unlocked: bool = unlocked.call(id)
		if id == current:
			name += "  ·  Here"
		elif not is_unlocked:
			name += "  ·  Locked"
		var button := _add_button(name, destination_selected.emit.bind(id, destination["spawn"]))
		button.disabled = id == current or not is_unlocked
		if not button.disabled and focus == null:
			focus = button
	var back := _add_button("Back", back_pressed.emit)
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
