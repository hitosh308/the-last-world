extends RefCounted

var map_id: String:
	get:
		return _map_id

var _maps: Dictionary
var _encounters: Dictionary
var _map_id: String
var _unlocked := {}
var _opened := {}
var _battle := {}


func _init(world: Dictionary) -> void:
	_maps = world["maps"]
	_encounters = world["encounters"]
	for id in world["initial_unlocks"]:
		_unlocked[id] = true
	visit(world["start_map"], world["start_spawn"])


func is_unlocked(id: String) -> bool:
	return _unlocked.has(id)


func visit(id: String, spawn: String) -> bool:
	if not _battle.is_empty() or not is_unlocked(id) or not _maps[id]["spawns"].has(spawn):
		return false
	_map_id = id
	for unlocked_id in _maps[id]["unlock_on_visit"]:
		_unlocked[unlocked_id] = true
	return true


func open_chest(id: String) -> bool:
	if _opened.has(id):
		return false
	_opened[id] = true
	return true


func is_chest_open(id: String) -> bool:
	return _opened.has(id)


func begin_battle(kind: String, encounter_id: String, position: Vector2) -> Dictionary:
	if not _battle.is_empty() or not _encounters.has(encounter_id):
		return {}
	if _encounters[encounter_id]["kind"] != kind:
		return {}
	_battle = {
		"kind": kind,
		"encounter_id": encounter_id,
		"map_id": _map_id,
		"position": position,
	}
	return _battle.duplicate()


func finish_battle() -> Dictionary:
	var result := _battle
	_battle = {}
	return result
