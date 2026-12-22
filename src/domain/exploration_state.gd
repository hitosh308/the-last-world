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


func pending_battle() -> Dictionary:
	return _battle.duplicate()


func progress() -> Dictionary:
	return {"map_id": _map_id, "unlocked": _unlocked.duplicate(), "opened": _opened.duplicate()}


static func restore(world: Dictionary, saved: Variant, spawn: Variant) -> RefCounted:
	if not saved is Dictionary or not saved.get("map_id") is String or not spawn is String:
		return null
	var maps: Dictionary = world["maps"]
	var region: String = saved["map_id"]
	var unlocked: Variant = saved.get("unlocked")
	var opened: Variant = saved.get("opened")
	if not maps.has(region) or not maps[region]["spawns"].has(spawn) \
			or not unlocked is Dictionary or not opened is Dictionary or not unlocked.has(region):
		return null
	for id in unlocked:
		if not maps.has(id) or not unlocked[id] is bool or not unlocked[id]:
			return null
	var known_chests := {}
	for map: Dictionary in maps.values():
		for event: Dictionary in map["events"]:
			if event["kind"] == "chest":
				known_chests[event["id"]] = true
	for id in opened:
		if not known_chests.has(id) or not opened[id] is bool or not opened[id]:
			return null
	var state := new(world)
	state._map_id = region
	state._unlocked = unlocked.duplicate()
	state._opened = opened.duplicate()
	return state
