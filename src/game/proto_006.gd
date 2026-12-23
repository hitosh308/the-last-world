extends RefCounted

const Snapshot := preload("res://src/data/save/snapshot.gd")
const State := preload("res://src/domain/exploration_state.gd")
const SaveService := preload("res://src/data/save/save_service.gd")
const Story := preload("res://src/domain/story/mine_investigation.gd")

var stage := Story.NOT_STARTED
var text: Dictionary
var committed: Dictionary
var checkpoint: Dictionary
var pending_saves := {}
var _snapshots: Snapshot
var _service: SaveService


func _init(world: Dictionary, growth_catalog: Dictionary, battle_catalog: Dictionary, directory: String) -> void:
	_snapshots = Snapshot.new(world, growth_catalog, battle_catalog)
	_service = SaveService.new(_snapshots, directory)


func commit(state: State, growth: Dictionary, encounter_number: int) -> Dictionary:
	var captured := _snapshots.capture(state, growth, stage, encounter_number)
	if captured["status"] == "ok":
		committed = captured["snapshot"]
	return captured


func restore_checkpoint(encounter_number: int) -> Dictionary:
	return _snapshots.prepare_restore(checkpoint, encounter_number)


func return_to_town(encounter_number: int) -> Dictionary:
	return _snapshots.prepare_restore(committed, encounter_number, true)


func save(slot: String, retry: bool = false) -> Dictionary:
	if not retry:
		pending_saves[slot] = committed
	if not pending_saves.has(slot):
		return {"status": "save_unavailable", "reason": "no_pending_save"}
	var snapshot: Dictionary = pending_saves[slot]
	var written := await _service.save(slot, snapshot)
	if written["status"] == "saved":
		checkpoint = snapshot
		pending_saves.erase(slot)
	return written


func load_slot(slot: String, encounter_number: int, to_town: bool) -> Dictionary:
	var loaded := await _service.load(slot, encounter_number)
	if loaded["status"] not in ["ok", "recovered"]:
		return loaded
	var candidate: Dictionary = loaded["candidate"]
	var captured := _snapshots.capture(candidate["state"], candidate["growth"],
		candidate["quest_stage"], candidate["encounter_number"])
	if captured["status"] != "ok":
		return captured
	if to_town:
		var town := _snapshots.prepare_restore(captured["snapshot"], encounter_number, true)
		if town["status"] != "ok":
			return town
		loaded["candidate"] = town["candidate"]
	checkpoint = captured["snapshot"]
	pending_saves.clear()
	return loaded
