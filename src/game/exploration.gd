extends Node2D

const Data := preload("res://src/data/exploration_loader.gd")
const State := preload("res://src/domain/exploration_state.gd")
const EncounterMeter := preload("res://src/domain/encounter_meter.gd")
const INTERACT_RADIUS := 46.0
const LEGACY_SCENE := "res://scenes/prototype.tscn"
const MOVE_ACTIONS := [&"move_left", &"move_right", &"move_up", &"move_down"]

enum Mode { LOADING, EXPLORE, DIALOGUE, WORLD, BATTLE }

# Tests can supply a roll source before the scene enters the tree.
var encounter_roll: Callable

@onready var _ground := $Board/Viewport/World/Ground
@onready var _solids: StaticBody2D = $Board/Viewport/World/Solids
@onready var _player: CharacterBody2D = $Board/Viewport/World/Player
@onready var _camera: Camera2D = $Board/Viewport/World/Player/Camera
@onready var _hud := $UI/HUD

var _world: Dictionary
var _map: Dictionary
var _state: State
var _meter: EncounterMeter
var _mode := Mode.LOADING
var _await_release := false
var _dialogue: Dictionary
var _dialogue_index := 0


func _ready() -> void:
	# Keep the original exported prototype accessible for trial and regression checks.
	if OS.has_feature("web") and JavaScriptBridge.eval(
			"new URLSearchParams(location.search).get('prototype') ?? ''") == "001":
		get_tree().change_scene_to_file.call_deferred(LEGACY_SCENE)
		return
	var result := Data.load_world()
	if result.has("error"):
		_hud.show_error(result["error"])
		push_error(result["error"])
		return
	_world = result["data"]
	_state = State.new(_world)
	_meter = EncounterMeter.new(encounter_roll)
	_hud.destination_selected.connect(_travel)
	_hud.primary_pressed.connect(_advance_modal)
	_hud.back_pressed.connect(_cancel_modal)
	_load_region(_world["start_spawn"])


func _physics_process(_delta: float) -> void:
	if _mode != Mode.EXPLORE:
		return
	if _await_release:
		_await_release = _movement_held()
		return
	var direction := Input.get_vector(MOVE_ACTIONS[0], MOVE_ACTIONS[1], MOVE_ACTIONS[2], MOVE_ACTIONS[3])
	if direction == Vector2.ZERO:
		_player.velocity = Vector2.ZERO
		return
	var before := _player.position
	_player.velocity = direction * float(_world["movement_speed"])
	_player.move_and_slide()
	_refresh_position()
	var encounter := _meter.advance(before.distance_to(_player.position))
	if not encounter.is_empty():
		_begin_battle("random", encounter)


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("explore_interact"):
		get_viewport().set_input_as_handled()
		if _mode == Mode.EXPLORE:
			_interact()
		else:
			_advance_modal()
	elif event.is_action_pressed("explore_cancel") and _mode in [Mode.WORLD, Mode.DIALOGUE]:
		get_viewport().set_input_as_handled()
		_cancel_modal()


func _interact() -> void:
	var event := _nearest_event()
	if event.is_empty():
		return
	match event["kind"]:
		"npc":
			_mode = Mode.DIALOGUE
			_dialogue = event
			_dialogue_index = 0
			_show_dialogue_line()
		"chest":
			if _state.open_chest(event["id"]):
				_ground.show_open_chest(event["id"])
				_hud.show_notice("Found  ·  %s" % event["item"])
			else:
				_hud.show_notice("The chest is empty.")
		"world":
			_mode = Mode.WORLD
			_hud.show_destinations(_state.map_id, _world["destinations"], _world["maps"], _state.is_unlocked)
		"exit":
			_travel(event["map"], event["spawn"])
		"fixed":
			_begin_battle("fixed", event["encounter"])


func _travel(map_id: String, spawn_id: String) -> void:
	if _mode not in [Mode.EXPLORE, Mode.WORLD]:
		return
	if not _state.visit(map_id, spawn_id):
		_hud.show_notice("That region is unavailable.")
		return
	_load_region(spawn_id)


func _load_region(spawn_id: String) -> void:
	_map = _world["maps"][_state.map_id]
	_replace_colliders()
	_ground.show_map(_map)
	var rows: Array = _map["layout"]
	_camera.limit_right = rows[0].length() * Data.TILE_SIZE
	_camera.limit_bottom = rows.size() * Data.TILE_SIZE
	_place_player(_cell_center(_map["spawns"][spawn_id]))
	_meter.reset(_map["random"], float(_world["entry_grace"]))
	_hud.show_map(_map)
	_resume_exploration()


func _replace_colliders() -> void:
	for child in _solids.get_children():
		_solids.remove_child(child)
		child.queue_free()
	var rows: Array = _map["layout"]
	var tiles: Dictionary = _map["tiles"]
	for y in rows.size():
		var row: String = rows[y]
		# Each contiguous run of solid cells shares one collision shape.
		var start := -1
		for x in row.length() + 1:
			var solid: bool = x < row.length() and tiles[row[x]]["solid"]
			if solid and start == -1:
				start = x
			elif not solid and start != -1:
				var rectangle := RectangleShape2D.new()
				rectangle.size = Vector2((x - start) * Data.TILE_SIZE, Data.TILE_SIZE)
				var collider := CollisionShape2D.new()
				collider.shape = rectangle
				collider.position = Vector2(start, y) * Data.TILE_SIZE + rectangle.size * 0.5
				_solids.add_child(collider)
				start = -1


func _nearest_event() -> Dictionary:
	var nearest := {}
	var best := INTERACT_RADIUS * INTERACT_RADIUS
	for event in _map["events"]:
		var squared_distance := _player.position.distance_squared_to(_cell_center(event["at"]))
		if squared_distance < best:
			nearest = event
			best = squared_distance
	return nearest


func _refresh_position() -> void:
	var event := _nearest_event()
	_ground.set_nearby(event.get("id", ""))
	_hud.show_interaction(event.get("label", ""))
	_hud.show_position(_player.position)


func _show_dialogue_line() -> void:
	var lines: Array = _dialogue["lines"]
	_hud.show_dialogue(_dialogue["label"], lines[_dialogue_index], _dialogue_index == lines.size() - 1)


func _advance_modal() -> void:
	match _mode:
		Mode.DIALOGUE:
			_dialogue_index += 1
			if _dialogue_index == _dialogue["lines"].size():
				_resume_exploration()
			else:
				_show_dialogue_line()
		Mode.BATTLE:
			var result := _state.finish_battle()
			_place_player(result["position"])
			_meter.reset(_map["random"], float(_world["return_grace"]))
			_resume_exploration()


func _cancel_modal() -> void:
	if _mode in [Mode.DIALOGUE, Mode.WORLD]:
		_resume_exploration()


func _begin_battle(kind: String, encounter_id: String) -> void:
	var battle := _state.begin_battle(kind, encounter_id, _player.position)
	if not battle.is_empty():
		_mode = Mode.BATTLE
		_hud.show_battle(battle, _world["encounters"][encounter_id]["name"],
			_world["maps"][battle["map_id"]]["name"])


func _place_player(position: Vector2) -> void:
	_player.position = position
	_player.velocity = Vector2.ZERO
	_camera.reset_smoothing()
	_camera.force_update_scroll()


func _resume_exploration() -> void:
	_await_release = _movement_held()
	_mode = Mode.EXPLORE
	_hud.dismiss()
	_refresh_position()


func _movement_held() -> bool:
	for action in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			return true
	return false


func _cell_center(cell: Array) -> Vector2:
	return (Vector2(float(cell[0]), float(cell[1])) + Vector2(0.5, 0.5)) * Data.TILE_SIZE
