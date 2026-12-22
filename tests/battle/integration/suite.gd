extends RefCounted

const Exploration := preload("res://scenes/exploration.tscn")
const Driver := preload("res://tests/battle/integration/battle_driver.gd")
const Party := preload("res://src/game/battle_integration/party.gd")

var _tree: SceneTree
var _check: Callable
var _game: Node
var _player: CharacterBody2D
var _rolls := 0


func run(tree: SceneTree, check: Callable) -> void:
	_tree = tree
	_check = check
	_game = Exploration.instantiate()
	_game.encounter_roll = func() -> float:
		_rolls += 1
		return 0.0
	_game._battle_seeds.seed = 420
	_tree.root.add_child(_game)
	_player = _game.get_node("Board/Viewport/World/Player")
	await _d01()
	await _d02()
	await _d03()
	Input.action_release("move_right")
	_game.free()


func _d01() -> void:
	var expected := {"mire_fox": "reedmarch_fox", "reed_wisp": "reedmarch_wisp",
		"shale_bat": "mine_bats", "cave_wisp": "mine_wisp", "gate_warden": "mine_warden"}
	for id: String in expected:
		var definition: Dictionary = _game._world["encounters"][id]
		var formation: Dictionary = _game._catalog["formations"][expected[id]]
		_check.call("D01 %s maps to %s" % [id, expected[id]], formation["kind"] == definition["kind"]
			and formation["encounter_id"] == id)
	_game._travel("reedmarch", "road")
	_player.position = Vector2(272, 368)
	_game._interact()
	var initial_party: Dictionary = _game._party.duplicate(true)
	var initial_progress: Dictionary = _game._state.progress()
	var location := _player.position
	var formations: Dictionary = _game._catalog["formations"]
	var fox: Dictionary = formations["reedmarch_fox"]
	formations.erase("reedmarch_fox")
	_game._begin_battle("random", "mire_fox")
	_check.call("D01 missing formation resumes exploration at the exact location",
		_game._battle == null and _game._state.pending_battle().is_empty() and _player.position == location
		and _game.get_node("UI/HUD/Region/Notice").text == "The encounter could not start.")
	_check.call("D01 start failure leaves party and exploration progress intact",
		_game._party == initial_party and _game._state.progress() == initial_progress)
	formations["reedmarch_fox"] = fox
	var party: Dictionary = initial_party.duplicate(true)
	party["active_slots"] = ["p_rowan", null, null, null]
	party["party"][0]["hp"] = 0
	var fallback := Party.battle_start(party, "reedmarch_fox", "fallback-test")
	_check.call("D01 a living reserve takes over when every preferred slot is KO",
		fallback["active_slots"] == ["p_mira", null, null, null] and fallback["party"][0]["hp"] == 0)

	_game._begin_battle("random", "mire_fox")
	var current: RefCounted = _game._battle
	var rolls := _rolls
	Input.action_press("move_right")
	_game._input(_interaction_key())
	_game._input(_interaction_key())
	_game._travel("hollow_mine", "landing")
	_game._begin_battle("fixed", "gate_warden")
	for frame in 8:
		await _tree.physics_frame
	_check.call("D01 battle stops movement, event input and further encounters",
		_game._battle == current and _player.position == location and _game._state.map_id == "reedmarch"
		and _rolls == rolls and current.scene.is_inside_tree())
	Input.action_release("move_right")
	await _tree.physics_frame


func _d02() -> void:
	var party: Dictionary = _game._party.duplicate(true)
	var progress: Dictionary = _game._state.progress()
	var location: Dictionary = _game._state.pending_battle()
	var completed: RefCounted = _game._battle
	var tonic_used := [false]
	var fight := Driver.finish(completed, func(options: Array) -> Dictionary:
		if not tonic_used[0]:
			for option: Dictionary in options:
				if option["option_id"] == "item/tonic" and option["enabled"]:
					tonic_used[0] = true
					return option
		return Driver.prefer(options, ["art", "attack"]))
	var result: Dictionary = fight.get("result", {})
	_check.call("D02 real victory spends inventory and AP and awards both members",
		result.get("outcome") == "victory" and result["inventory"]["tonic"] == 2
		and result["rewards"]["character_exp"] == {"p_rowan": 8, "p_mira": 8}
		and result["party_vitals"]["p_rowan"]["ap"] < 10)
	if result.is_empty():
		return
	# Corrupt only the return destination and verify that the result remains selectable.
	_game._state._battle["map_id"] = "unavailable"
	var source: Control = completed.scene
	source._view.exit_selected.emit("return")
	_check.call("D02 invalid return destination rejects the entire result and enables reselection",
		"could not be applied" in source._view._result_message.text and source.is_inside_tree()
		and _game._party == party and _game._state.progress() == progress and _game._battle == completed
		and completed.last_exit_request == 1)
	_game._state._battle = location.duplicate()
	var bad_result: Dictionary = result.duplicate(true)
	bad_result["party_vitals"]["p_mira"]["ap"] = 100
	_check.call("D02 out-of-range vitals cannot partially apply an earlier member or reward",
		Party.apply_result(party, _game._catalog, bad_result).is_empty() and _game._party == party)
	Input.action_press("move_right")
	source._view.exit_selected.emit("return")
	var reply_received: bool = source._exit_succeeded and source.is_inside_tree()
	_game._exit_battle(_exit_request(completed, 2, "return"), source)
	_game._exit_battle(_exit_request(completed, 3, "return"), source)
	await _tree.process_frame
	_check.call("D02 return acknowledges on the original scene and commits exactly once",
		reply_received and completed.last_exit_request == 2 and _game._battle == null
		and _game._state.pending_battle().is_empty()
		and _game._party["exp"] == result["rewards"]["character_exp"])
	var saved: Dictionary = _game._party.duplicate(true)
	var rolls := _rolls
	for frame in 10:
		await _tree.physics_frame
	_check.call("D02 exact site and held-key suppression survive battle return",
		_player.position == location["position"] and _rolls == rolls and _game._await_release)
	Input.action_release("move_right")
	await _tree.physics_frame
	_check.call("D02 return preserves unlocked regions, the opened chest and 144 px grace",
		_game._state.progress() == progress and _game._meter._grace == 144.0)
	_game._begin_battle("random", "mire_fox")
	var next: RefCounted = _game._battle
	var snapshot: Dictionary = next.session.get_snapshot()
	_check.call("D02 next battle receives the latest HP, AP and inventory without recovery",
		next.start["inventory"] == result["inventory"] and _same_vitals(snapshot, result["party_vitals"]))
	var escape := Driver.finish(next, Driver.prefer.bind(["escape"]))
	var escape_result: Dictionary = escape.get("result", {})
	_game._state._battle["position"] = Vector2(INF, 0)
	next.scene._view.exit_selected.emit("return")
	_check.call("D02 escape also rejects a bad destination without updating party state",
		escape_result.get("outcome") == "escaped" and _game._party == saved
		and "could not be applied" in next.scene._view._result_message.text)
	_game._state._battle["position"] = location["position"]
	next.scene._view.exit_selected.emit("return")
	await _tree.process_frame
	_check.call("D02 escape applies its vitals and inventory without awarding EXP",
		_game._battle == null and _game._party["exp"] == saved["exp"]
		and _game._party["inventory"] == escape_result.get("inventory") and _player.position == location["position"]
		and _party_vitals() == escape_result.get("party_vitals"))


func _d03() -> void:
	_game._travel("hollow_mine", "landing")
	_player.position = Vector2(304, 368)
	_game._interact()
	var first: RefCounted = _game._battle
	if first == null:
		_check.call("D03 starts the real Lantern seal battle", false)
		return
	var initial: Dictionary = first.session.get_snapshot()
	var first_seed: int = first.seed
	var first_source: Control = first.scene
	var location: Dictionary = _game._state.pending_battle()
	var progress: Dictionary = _game._state.progress()
	var party: Dictionary = _game._party.duplicate(true)
	var checkpoint: Dictionary = _game._checkpoint.duplicate(true)
	var defeat := Driver.finish(first, Driver.prefer.bind(["guard"]))
	_check.call("D03 real fixed battle ends in defeat with retry and checkpoint actions",
		defeat.get("result", {}).get("available_actions") == ["retry", "load_checkpoint"]
		and first.start["formation_id"] == "mine_warden" and initial["enemy_order"].size() == 2)
	var old_attempt: int = first.start["attempt"]
	var formation: Dictionary = _game._catalog["formations"]["mine_warden"]
	_game._catalog["formations"].erase("mine_warden")
	first_source._view.exit_selected.emit("retry")
	_game._exit_battle(_exit_request(first, 1, "retry"), first_source)
	_game._catalog["formations"]["mine_warden"] = formation
	_check.call("D03 retry failure and repeated request keep the original defeat screen and attempt",
		"could not be prepared" in first_source._view._result_message.text and first.last_exit_request == 1
		and _game._battle == first and first.start["attempt"] == old_attempt)
	_game._checkpoint = {}
	first_source._view.exit_selected.emit("load_checkpoint")
	_check.call("D03 missing checkpoint permits another selection",
		"No checkpoint" in first_source._view._result_message.text and first.last_exit_request == 2)
	_game._checkpoint = checkpoint.duplicate(true)
	_game._checkpoint["spawn"] = "unavailable"
	first_source._view.exit_selected.emit("load_checkpoint")
	_check.call("D03 invalid checkpoint preserves party, world progress, return lock and defeat",
		"could not be restored" in first_source._view._result_message.text and first.last_exit_request == 3
		and _game._state.pending_battle() == location and _game._state.progress() == progress
		and _game._party == party and first.scene._result == defeat.get("result"))
	_game._checkpoint = checkpoint
	var stale := _exit_request(first, 4, "retry")
	first_source._view.exit_selected.emit("retry")
	var acknowledged: bool = first_source._exit_succeeded and first_source.is_inside_tree()
	_game._exit_battle(_exit_request(first, 5, "load_checkpoint"), first_source)
	await _tree.process_frame
	var second: RefCounted = _game._battle
	_check.call("D03 retry acknowledges before swap, retains battle ID and increments attempt once",
		acknowledged and first.last_exit_request == 4 and second != first
		and second.start["battle_id"] == first.start["battle_id"]
		and second.start["attempt"] == old_attempt + 1 and second.seed == first_seed
		and _game._state.pending_battle() == location and _game._party == party)
	var restarted: Dictionary = second.session.get_snapshot()
	initial["attempt"] = old_attempt + 1
	_check.call("D03 retry restores party, enemies, slots, inventory and initial round",
		restarted == initial and second.start["inventory"] == first.start["inventory"])
	var replay := Driver.finish(second, Driver.prefer.bind(["guard"]))
	# The only result difference is the new attempt number.
	var previous: Dictionary = defeat["result"].duplicate(true)
	previous["attempt"] = old_attempt + 1
	_check.call("D03 retry reproduces the seeded battle event sequence and result",
		replay.get("trace") == defeat.get("trace") and replay.get("result") == previous)
	var current: Control = second.scene
	_game._exit_battle(stale, current)
	_game._exit_battle(_exit_request(second, 1, "load_checkpoint"), null)
	stale["ok"] = true
	stale["error"] = null
	current.receive_exit_reply(stale)
	_check.call("D03 rejects stale requests, stale sources and delayed old replies",
		second.last_exit_request == 0 and not current._exit_succeeded and not is_instance_valid(first_source))
	current._view.exit_selected.emit("load_checkpoint")
	acknowledged = current._exit_succeeded and current.is_inside_tree()
	await _tree.process_frame
	_check.call("D03 checkpoint commits once and restores initial party, region, spawn and entry grace",
		acknowledged and _game._battle == null and _game._state.pending_battle().is_empty()
		and _game._party == checkpoint["party"] and _game._state.progress() == checkpoint["progress"]
		and _player.position == Vector2(336, 400) and _game._meter._grace == 144.0)
	_game._travel("reedmarch", "road")
	_player.position = Vector2(272, 368)
	_game._interact()
	_check.call("D03 restored chest can be acquired again and route unlocks on revisit",
		_game.get_node("UI/HUD/Region/Notice").text == "Found  ·  Copper token"
		and _game._state.is_unlocked("hollow_mine"))


func _exit_request(attempt: RefCounted, number: int, action: String) -> Dictionary:
	return {"battle_id": attempt.start["battle_id"], "attempt": attempt.start["attempt"],
		"request_id": number, "action": action}


func _same_vitals(snapshot: Dictionary, vitals: Dictionary) -> bool:
	for id: String in vitals:
		if snapshot["units"][id]["hp"] != vitals[id]["hp"] or snapshot["units"][id]["ap"] != vitals[id]["ap"]:
			return false
	return true


func _party_vitals() -> Dictionary:
	var vitals := {}
	for member: Dictionary in _game._party["party"]:
		vitals[member["unit_id"]] = {"hp": member["hp"], "ap": member["ap"]}
	return vitals


func _interaction_key() -> InputEventKey:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	return key
