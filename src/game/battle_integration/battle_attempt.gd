extends RefCounted

const Session := preload("res://src/domain/battle/battle_session.gd")
const Battle := preload("res://scenes/battle/battle.tscn")

var start: Dictionary
var seed: int
var session: Session
var scene: Control
var last_exit_request := 0


static func prepare(data: Dictionary, catalog: Dictionary, battle_seed: int) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = battle_seed
	var created := Session.create(data, catalog, func(_tag: String) -> float:
		return rng.randi() / 4294967296.0)
	if created["error"] != null:
		return {"attempt": null, "error": created["error"]}
	var node := Battle.instantiate() as Control
	if node == null:
		return {"attempt": null, "error": {"message": "Could not instantiate the battle scene."}}
	var attempt := new()
	attempt.start = data.duplicate(true)
	attempt.seed = battle_seed
	attempt.session = created["session"]
	attempt.scene = node
	node.bind_session(attempt.session)
	return {"attempt": attempt, "error": null}
