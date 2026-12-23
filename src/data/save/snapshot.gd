extends RefCounted

const State := preload("res://src/domain/exploration_state.gd")
const GrowthDomain := preload("res://src/domain/lynx/growth_domain.gd")
const GrowthState := preload("res://src/data/lynx/growth_state.gd")
const GrowthRules := preload("res://src/domain/lynx/growth_rules.gd")
const Values := preload("res://src/data/lynx/value_reader.gd")

const FORMAT_VERSION := 1
const MAX_COUNTER := Values.MAX_AMOUNT
const SAFE_SPAWNS := {"ashford": "square", "reedmarch": "road", "hollow_mine": "landing"}
const QUEST_STAGES := ["not_started", "investigating", "defeated", "complete"]

var _world: Dictionary
var _growth_catalog: Dictionary
var _battle_catalog: Dictionary


func _init(world: Dictionary, growth_catalog: Dictionary, battle_catalog: Dictionary) -> void:
	_world = world
	_growth_catalog = growth_catalog
	_battle_catalog = battle_catalog


## Capture at a committed exploration boundary. Generation 0 is only for in-memory captures.
func capture(state: State, growth: Dictionary, quest_stage: String, encounter_number: int) -> Dictionary:
	if not state.pending_battle().is_empty():
		return {"status": "save_unavailable", "reason": "battle_pending"}
	return _validated({
		"format_version": FORMAT_VERSION, "generation": 0, "progress": state.progress(),
		"spawn_id": SAFE_SPAWNS.get(state.map_id), "growth": growth,
		"quest_stage": quest_stage, "encounter_number": encounter_number,
	})


## Return a detached candidate. The scene owns authorization and applying it as one transition.
func prepare_restore(value: Variant, live_encounter_number: int = 0, to_town: bool = false) -> Dictionary:
	var checked := _validated(value)
	if checked["status"] != "ok":
		return checked
	if not _integer(live_encounter_number, 0):
		return _invalid("live_encounter_number")
	var snapshot: Dictionary = checked["snapshot"]
	var state: State = checked["state"]
	var spawn: String = snapshot["spawn_id"]
	var growth: Dictionary = snapshot["growth"]
	if to_town:
		var progress := state.progress()
		progress["map_id"] = "ashford"
		spawn = SAFE_SPAWNS["ashford"]
		state = State.restore(_world, progress, spawn)
		if state == null:
			return _invalid("town_spawn")
		var checked_growth := GrowthState.checked_inputs(growth, _growth_catalog, _battle_catalog)
		if checked_growth["error"] != null:
			return _invalid("growth", checked_growth["error"])
		var reader := Values.new("invalid_state")
		if not GrowthRules.cap_vitals(growth, checked_growth["growth"], checked_growth["battle"], reader, true):
			return _invalid("growth", reader.problem)
	return {
		"status": "ok",
		"candidate": {
			"state": state, "spawn_id": spawn, "growth": growth,
			"quest_stage": snapshot["quest_stage"],
			"boss_defeated": snapshot["quest_stage"] in ["defeated", "complete"],
			"encounter_number": maxi(snapshot["encounter_number"], live_encounter_number),
			"await_movement_release": true, "encounter_grace": float(_world["entry_grace"]),
		},
	}


func validate_file(value: Variant) -> Dictionary:
	var checked := _validated(value)
	if checked["status"] == "ok" and checked["snapshot"]["generation"] == 0:
		return _invalid("generation")
	return checked


func _validated(value: Variant) -> Dictionary:
	if not value is Dictionary or not _integer(value.get("format_version"), 1):
		return _invalid("format_version")
	if value["format_version"] != FORMAT_VERSION:
		return {"status": "unsupported_version", "reason": "format_version", "version": int(value["format_version"])}
	if not _integer(value.get("generation"), 0):
		return _invalid("generation")
	if not _integer(value.get("encounter_number"), 0):
		return _invalid("encounter_number")

	var progress: Variant = value.get("progress")
	var spawn: Variant = value.get("spawn_id")
	if not progress is Dictionary or not progress.get("map_id") is String \
			or not spawn is String or spawn != SAFE_SPAWNS.get(progress["map_id"]):
		return _invalid("spawn_id")
	var state: State = State.restore(_world, progress, spawn)
	if state == null:
		return _invalid("progress")
	for map_id: String in _world["initial_unlocks"]:
		if not state.is_unlocked(map_id):
			return _invalid("progress.unlocked")

	var quest: Variant = value.get("quest_stage")
	if not quest is String or quest not in QUEST_STAGES:
		return _invalid("quest_stage")
	if quest in ["defeated", "complete"] and not state.is_unlocked("hollow_mine"):
		return _invalid("quest_stage")

	var growth: Variant = value.get("growth")
	if not growth is Dictionary or growth.get("version") != 2:
		return _invalid("growth.version")
	var checked := GrowthDomain.validate_state(growth, _growth_catalog, _battle_catalog)
	if checked["error"] != null:
		return _invalid("growth", checked["error"])
	return {
		"status": "ok", "state": state,
		"snapshot": {
			"format_version": FORMAT_VERSION, "generation": int(value["generation"]),
			"progress": state.progress(), "spawn_id": spawn, "quest_stage": quest,
			"growth": checked["state"], "encounter_number": int(value["encounter_number"]),
		},
	}


static func _integer(value: Variant, minimum: int) -> bool:
	if value is int:
		return value >= minimum and value <= MAX_COUNTER
	return value is float and is_finite(value) and value == floor(value) \
		and value >= minimum and value <= MAX_COUNTER


static func _invalid(reason: String, detail: Variant = null) -> Dictionary:
	return {"status": "corrupt", "reason": reason, "detail": detail}
