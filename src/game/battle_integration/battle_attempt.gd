extends RefCounted

const Session := preload("res://src/domain/battle/battle_session.gd")
const Battle := preload("res://scenes/battle/battle.tscn")

var start: Dictionary
var seed: int
var session: RefCounted
var scene: Control
var catalog: Dictionary
var lynx: Dictionary
var loot_context: Dictionary
var last_exit_request := 0


static func prepare(data: Dictionary, catalog_data: Dictionary, battle_seed: int,
		extension: Dictionary = {}, create_lynx: Callable = Callable(),
		make_scene: Callable = Callable(), encounter_loot: Dictionary = {}) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = battle_seed
	var roll := func(_tag: String) -> float:
		return rng.randi() / 4294967296.0
	var created: Dictionary
	if extension.is_empty():
		created = Session.create(data, catalog_data, roll)
	else:
		var factory := create_lynx if create_lynx.is_valid() else Session.create_lynx
		created = factory.call(data, catalog_data, extension["context"], extension["rules"], roll)
	if created["error"] != null:
		return {"attempt": null, "error": created["error"]}
	var node := (make_scene.call() if make_scene.is_valid() else Battle.instantiate()) as Control
	if node == null:
		return {"attempt": null, "error": {"message": "Could not instantiate the battle scene."}}
	var error: Variant = node.bind_session(created["session"])
	if error != null:
		node.free()
		return {"attempt": null, "error": error}
	var attempt := new()
	attempt.start = data.duplicate(true)
	attempt.seed = battle_seed
	attempt.session = created["session"]
	attempt.scene = node
	attempt.loot_context = encounter_loot.duplicate(true)
	if not extension.is_empty():
		attempt.catalog = catalog_data.duplicate(true)
	attempt.lynx = extension.duplicate(true)
	return {"attempt": attempt, "error": null}
