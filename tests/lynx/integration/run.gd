extends SceneTree

const BattleScene := preload("res://scenes/battle/battle.tscn")
const Exploration := preload("res://scenes/exploration.tscn")
const Party := preload("res://src/game/battle_integration/party.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const BattleRules := preload("res://src/data/battle/lynx_battle_data.gd")
const Session := preload("res://src/domain/battle/battle_session.gd")
const Driver := preload("res://tests/battle/integration/battle_driver.gd")

class ReplyProbe extends "res://src/game/battle/battle.gd":
	var is_locked: Callable
	var on_success: Callable
	var error_locks: Array[bool] = []

	func receive_exit_reply(reply: Dictionary) -> void:
		if not reply["ok"]:
			error_locks.append(is_locked.call())
		super.receive_exit_reply(reply)
		if reply["ok"] and on_success.is_valid():
			var notify := on_success
			on_success = Callable()
			notify.call(reply)


var _game: Node
var _player: CharacterBody2D
var _encounter_rolls := 0
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_mount()
	_initialization()
	await _growth_and_return()
	await _retry_and_restore()
	await _four_slots()
	_dismount()
	_escape_boundary()
	await _warden_paths()
	await _exit_request_lock_lifetime()
	print("LYNX INTEGRATION: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _mount() -> void:
	_game = Exploration.instantiate()
	_game.prototype_override = "004"
	_game._battle_seeds.seed = 420
	_game.encounter_roll = func() -> float:
		_encounter_rolls += 1
		return 0.0
	root.add_child(_game)
	_player = _game.get_node("Board/Viewport/World/Player")


func _dismount() -> void:
	Input.action_release("move_right")
	_game.free()


func _initialization() -> void:
	var state: Dictionary = _game._growth
	var v1 := Party.initial(_game._catalog)
	var roster := ["p_rowan", "p_mira"]
	_check("E05 production migration preserves roster, slots and inventory",
		state["roster"] == roster and state["active_slots"] == v1["active_slots"]
		and state["inventory"] == v1["inventory"] and state["revision"] == 0)
	_check("E05 production migration keeps vitals and supplies explicit species and unlinked stock",
		state["members"]["p_rowan"]["hp"] == 44 and state["members"]["p_rowan"]["ap"] == 10
		and state["members"]["p_mira"]["hp"] == 32 and state["members"]["p_mira"]["ap"] == 16
		and state["links"] == {"p_rowan": "lynx_rowan", "p_mira": "lynx_mira"}
		and state["owned_lynxes"]["lynx_rowan"]["species_id"] == "cinder"
		and state["owned_lynxes"]["lynx_mira"]["species_id"] == "dew"
		and state["owned_lynxes"]["lynx_cinder_spare"]["learning"] == 0
		and state["owned_lynxes"]["lynx_flint"]["species_id"] == "flint"
		and state["materials"] == {"warden_core": 1})
	var zeroed: bool = state["sync"].is_empty()
	for member: Dictionary in state["members"].values():
		zeroed = (zeroed and member["exp"] == 0 and member["link_gauge"] == 0
			and member["learned_art_ids"].is_empty() and member["inherited_art_ids"].is_empty()
			and member["protocol_wins"].is_empty())
	_check("E05 starts with zero EXP, gauge, sync and protocol history", zeroed)
	v1["exp"]["p_rowan"] = 21
	var migrated := LynxParty.load_trial(v1, _game._catalog, _game.growth_domain)
	_check("E05 migration preserves preexisting EXP", migrated["error"] == null
		and migrated["state"]["members"]["p_rowan"]["exp"] == 21)
	v1["party"][1]["lynx_id"] = "unmapped"
	var invalid := LynxParty.load_trial(v1, _game._catalog, _game.growth_domain)
	_check("E05 invalid migration produces no partial state", invalid["error"] != null
		and invalid.get("state") == null and _game._growth == _game._checkpoint["growth"])

	var four: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/battle/start_four.json"))
	var created := Session.create(four, _game._catalog, func(_tag: String) -> float: return 0.0)
	var snapshot: Dictionary = created["session"].get_snapshot()
	_check("E05 v1 four-slot fixture keeps two reserves and both sides' strength overrides",
		snapshot["reserve_ids"].size() == 2 and snapshot["active_slots"] == four["active_slots"]
		and created["session"]._units["p_rowan"]["strength"] == 14
		and created["session"]._units["e1"]["strength"] == 32
		and not snapshot.has("lynx"))


func _growth_and_return() -> void:
	_game._travel("reedmarch", "road")
	_player.position = Vector2(248, 368)
	_game._interact()
	_player.position = Vector2(208, 368)
	_open_growth_by_key()
	var port: RefCounted = _game._growth_port
	var scene: Control = _game._growth_scene
	var start_view: Dictionary = port.get_view()
	var domain_view: Dictionary = _game.growth_domain.build_growth_view(_game._growth,
		_game._growth_catalog, _game._catalog, start_view["view_id"], true)["view"]
	_check("E02 real growth scene renders the B view", start_view == domain_view and scene._shown == domain_view)
	var first_position := _player.position
	var first_rolls := _encounter_rolls
	var first_meter: float = _game._meter._grace
	Input.action_press("move_right")
	_game._begin_battle("random", "mire_fox")
	_game._travel("hollow_mine", "landing")
	await physics_frame
	await physics_frame
	_check("E02 growth blocks movement, meter and battle entry", _player.position == first_position
		and _encounter_rolls == first_rolls and _game._battle == null and _game._meter._grace == first_meter
		and _game._state.map_id == "reedmarch")
	var clear := _choice_command(port, "clear_slot", {"slot_index": 1})
	_check("E02 formation edit commits through the real scene", _scene_choose(scene, clear)
		and _game._growth["active_slots"] == ["p_rowan", null, null, null])
	_check("E02 repeat of a committed edit is stale", port.submit(clear)["error"]["code"] == "stale_view")
	scene.close_requested.emit()
	await physics_frame
	_check("E02 closing growth waits for the held movement key", _player.position == first_position
		and _game._await_release and not port.get_view()["editable"])
	Input.action_release("move_right")
	await physics_frame
	await physics_frame
	_check("E02 closed growth screen cannot edit", port.submit(clear)["error"]["code"] == "stale_view")

	# Keep the real UI and observe the host lock when it delivers an error.
	_game.battle_scene_factory = _make_reply_probe
	# Use real movement and collision to enter the first random encounter.
	_player.position = Vector2(208, 400)
	Input.action_press("move_right")
	for tick in 150:
		if _game._battle != null:
			break
		await physics_frame
	Input.action_release("move_right")
	var first: RefCounted = _game._battle
	_game.battle_scene_factory = Callable()
	_check("E01 walking into a random encounter opens the real Lynx battle", first != null
		and first.start["formation_id"] == "reedmarch_fox" and first.session.get_snapshot().has("lynx"))
	if first == null:
		return
	var before: Dictionary = _game._growth.duplicate(true)
	var progress: Dictionary = _game._state.progress()
	var location: Dictionary = _game._state.pending_battle()
	_check("E02 active battle locks growth and freezes recipients",
		port.submit(clear)["error"]["code"] == "battle_active" and _game._growth == before
		and first.lynx["recipients"]["revision"] == before["revision"]
		and first.lynx["recipients"]["owned_ids"] == ["lynx_cinder_spare", "lynx_flint", "lynx_mira", "lynx_rowan"]
		and first.lynx["recipients"]["native_art_ids_by_unit"]["p_mira"] == ["mend", "focus"])
	var used_tonic := [false]
	var fight := Driver.finish(first, func(options: Array) -> Dictionary:
		if not used_tonic[0]:
			used_tonic[0] = true
			return _option(options, "item/tonic")
		return Driver.prefer(options, ["art", "attack"]))
	var result: Dictionary = fight.get("result", {})
	_check("E01 victory includes the reserve and records only experienced units",
		result.get("outcome") == "victory" and result["rewards"]["character_exp"] == {"p_rowan": 8, "p_mira": 8}
		and result["lynx"]["experienced_unit_ids"] == ["p_rowan"] and result["inventory"]["tonic"] == 2)
	if result.get("outcome") != "victory":
		return

	var source: Control = first.scene
	first.lynx["recipients"]["revision"] += 1
	source._view.exit_selected.emit("return")
	_check("E01 rejected growth candidate leaves return and applied IDs untouched", _game._growth == before
		and _game._state.pending_battle() == location and _game._applied_attempts.is_empty()
		and not source._exit_succeeded and source._exit_pending.is_empty())
	first.lynx["recipients"]["revision"] -= 1
	_game._state._battle["position"] = Vector2(INF, 0)
	source._view.exit_selected.emit("return")
	_check("E01 invalid destination also leaves the complete state untouched", _game._growth == before
		and _game._state.progress() == progress and _game._applied_attempts.is_empty()
		and "could not be applied" in source._view._result_message.text)
	_check("E01 failures unlock the host before it replies to the original scene",
		source.error_locks == [false, false])
	_game._state._battle["position"] = location["position"]
	Input.action_press("move_right")
	source._view.exit_selected.emit("return")
	_check("E01 success is acknowledged while the original scene is still attached",
		source._exit_succeeded and source.is_inside_tree())
	_game._exit_battle(_exit(first, 3, "return"), source)
	_game._exit_battle(_exit(first, 4, "return"), source)
	await process_frame
	var state: Dictionary = _game._growth
	_check("E01 returns once to the exact site with the existing grace and held-key lock",
		_game._battle == null and _game._applied_attempts == {first.start["battle_id"]: 1}
		and _game._state.progress() == progress and _game._state.pending_battle().is_empty()
		and _player.position == location["position"] and _game._await_release and _game._meter._grace == 144.0)
	Input.action_release("move_right")
	await physics_frame
	await physics_frame
	_check("E01 commits all four learning recipients, both EXP and sync recipients and native protocol progress",
		state["owned_lynxes"].values().all(func(lynx: Dictionary) -> bool: return lynx["learning"] == 4)
		and state["members"]["p_rowan"]["exp"] == 8 and state["members"]["p_mira"]["exp"] == 8
		and state["sync"] == {"p_rowan": {"lynx_rowan": 2}, "p_mira": {"lynx_mira": 2}}
		and state["members"]["p_rowan"]["protocol_wins"] == {"ember": 1}
		and state["members"]["p_mira"]["protocol_wins"].is_empty() and state["revision"] == before["revision"] + 1)
	_check("E01 commits exact returned HP/AP, gauge and inventory", _remaining_matches(state, result))

	_open_growth_by_key()
	var new_port: RefCounted = _game._growth_port
	scene = _game._growth_scene
	_check("E02 reopened screen uses a new view ID", new_port.view_id != port.view_id
		and not new_port.submit(clear)["ok"])
	var swapped := _scene_choose(scene, _choice_command(new_port, "swap_link",
		{"unit_id": "p_rowan", "lynx_instance_id": "lynx_mira"}))
	_check("E02 confirmed exchange preserves previous pair sync and the person's gauge", swapped
		and _game._growth["links"] == {"p_rowan": "lynx_mira", "p_mira": "lynx_rowan"}
		and _game._growth["sync"] == state["sync"]
		and _game._growth["members"]["p_rowan"]["link_gauge"] == state["members"]["p_rowan"]["link_gauge"])
	_scene_choose(scene, _choice_command(new_port, "set_slot", {"slot_index": 1, "unit_id": "p_mira"}))
	scene.close_requested.emit()
	var current_state: Dictionary = _game._growth.duplicate(true)
	_game._begin_battle("random", "mire_fox")
	var next: RefCounted = _game._battle
	if next == null:
		_check("E02 starts the next encounter", false)
		return
	var profile: Dictionary = next.lynx["context"]["party_by_unit"]["p_rowan"]
	var incoming: Dictionary = next.session.get_snapshot()
	_check("E02 next encounter uses the updated slots, job, arts, stats, strength and carried gauge",
		next.start["active_slots"] == ["p_rowan", "p_mira", null, null]
		and next.start["strength_overrides"] == {"p_rowan": 12, "p_mira": 10}
		and profile["job_id"] == "mender" and profile["art_ids"] == ["mend", "focus"]
		and profile["stats"]["max_ap"] == 12 and profile["stats"]["physical_attack"] == 30
		and incoming["lynx"]["party"]["p_rowan"]["link_gauge"] == current_state["members"]["p_rowan"]["link_gauge"])
	var escaped := Driver.finish(next, func(options: Array) -> Dictionary:
			if next.session.get_snapshot()["round"] == 1 and not _option(options, "guard").is_empty():
				return _option(options, "guard")
			return Driver.prefer(options, ["escape"]))
	var escaped_result: Dictionary = escaped.get("result", {})
	_check("E01 escape has no growth rewards", escaped_result.get("outcome") == "escaped"
		and escaped_result["rewards"]["character_exp"].is_empty() and escaped_result["lynx"]["learning_per_owned"] == 0
		and escaped_result["lynx"]["sync_per_pair"] == 0 and escaped_result["lynx"]["experienced_unit_ids"].is_empty())
	if escaped_result.get("outcome") != "escaped":
		return
	next.scene._view.exit_selected.emit("return")
	await process_frame
	var after: Dictionary = _game._growth
	_check("E01 escape carries resources without changing progression", _remaining_matches(after, escaped_result)
		and after["owned_lynxes"] == current_state["owned_lynxes"] and after["sync"] == current_state["sync"]
		and after["members"]["p_rowan"]["exp"] == current_state["members"]["p_rowan"]["exp"]
		and after["members"]["p_rowan"]["protocol_wins"] == current_state["members"]["p_rowan"]["protocol_wins"])


func _retry_and_restore() -> void:
	var state: Dictionary = _game._growth.duplicate(true)
	# Test-only progression that permits spending gauge and materials in a short scenario.
	state["links"] = {"p_rowan": "lynx_rowan", "p_mira": "lynx_mira"}
	state["members"]["p_rowan"]["exp"] = 20
	state["members"]["p_rowan"]["link_gauge"] = 52
	state["members"]["p_rowan"]["hp"] = 44
	state["members"]["p_rowan"]["ap"] = 10
	state["members"]["p_rowan"]["learned_art_ids"] = ["pulse", "mend"]
	state["members"]["p_rowan"]["protocol_wins"] = {"pulse": 2, "mend": 2}
	state["members"]["p_rowan"]["equipment_ids"] = ["heat_band"]
	state["members"]["p_mira"]["hp"] = 0
	state["sync"]["p_rowan"] = {"lynx_rowan": 42, "lynx_mira": 19}
	state["owned_lynxes"]["lynx_cinder_spare"]["learning"] = 45
	_game._growth = state
	_open_growth_by_key()
	var port: RefCounted = _game._growth_port
	var scene: Control = _game._growth_scene
	var inherited := {"view_id": port.view_id, "revision": port.get_view()["revision"], "action": "set_inherited",
		"option_id": null, "unit_id": "p_rowan", "inherited_art_ids": ["pulse", "mend"]}
	scene._inherit("p_rowan", ["pulse", "mend"])
	_check("E02 real inheritance and material-confirmed evolution use the domain",
		_game._growth["members"]["p_rowan"]["inherited_art_ids"] == ["pulse", "mend"]
		and _scene_choose(scene, _choice_command(port, "evolve",
			{"lynx_instance_id": "lynx_cinder_spare", "evolution_id": "evolve_flare_guard"}))
		and _game._growth["materials"]["warden_core"] == 0
		and _game._growth["owned_lynxes"]["lynx_cinder_spare"]["evolution_id"] == "evolve_flare_guard")
	var exchanged := _scene_choose(scene, _choice_command(port, "swap_link",
		{"unit_id": "p_rowan", "lynx_instance_id": "lynx_mira"}))
	var view: Dictionary = port.get_view()
	var shown: Dictionary = view["members"].filter(func(member: Dictionary) -> bool:
		return member["unit_id"] == "p_rowan")[0]
	var configured: Array = shown["arts"].filter(func(art: Dictionary) -> bool: return art["configured"])
	_check("E02 configured native arts preserve domain wish order through an actual exchange", exchanged
		and configured.map(func(art: Dictionary) -> String: return art["art_id"]) == ["pulse", "mend"]
		and not shown["equipment"][0]["enabled"])
	_scene_choose(scene, _choice_command(port, "swap_link", {"unit_id": "p_rowan", "lynx_instance_id": "lynx_rowan"}))
	_scene_choose(scene, _choice_command(port, "clear_slot", {"slot_index": 1}))
	scene.close_requested.emit()
	var saved: Dictionary = _game._growth.duplicate(true)
	var checkpoint: Dictionary = _game._checkpoint.duplicate(true)

	_enter_warden()
	var first: RefCounted = _game._battle
	_check("E03 fixed encounter binds the boss scene and uses leveled strength", first != null
		and first.start["formation_id"] == "mine_warden" and first.start["strength_overrides"]["p_rowan"] == 14)
	if first == null:
		return
	var initial: Dictionary = first.session.get_snapshot()
	var location: Dictionary = _game._state.pending_battle()
	var progress: Dictionary = _game._state.progress()
	var defeated := _spend_then_lose(first)
	var result: Dictionary = defeated.get("result", {})
	_check("E03 real defeat spends an item and gauge and breaks the field during the attempt",
		result.get("outcome") == "defeat" and result["inventory"]["tonic"] == saved["inventory"]["tonic"] - 1
		and _has_event(defeated, "link_gauge_changed", "cause", "cost") and _has_event(defeated, "law_break_started")
		and initial["lynx"]["fields"]["field/e1"]["current"] == 30
		and saved == _game._growth)
	if result.get("outcome") != "defeat":
		return

	var source: Control = first.scene
	_game.lynx_session_factory = func(_start: Dictionary, _catalog: Dictionary, _context: Dictionary,
			_rules: Dictionary, _roll: Callable) -> Dictionary:
		return {"error": {"code": "invalid_start", "message": "Injected session startup failure.", "path": null}}
	source._view.exit_selected.emit("retry")
	_check("E03 failed retry leaves the old attempt and result available",
		_game._battle == first and first.start["attempt"] == 1 and first.last_exit_request == 1
		and "could not be prepared" in source._view._result_message.text and _game._state.pending_battle() == location)
	_game.lynx_session_factory = Callable()
	_game.battle_scene_factory = func() -> Control: return null
	source._view.exit_selected.emit("retry")
	_check("E03 failure to create the replacement scene also leaves attempt 1 available",
		_game._battle == first and first.start["attempt"] == 1 and first.last_exit_request == 2 and saved == _game._growth)
	_game.battle_scene_factory = Callable()
	_game._checkpoint["growth"]["materials"]["warden_core"] = -1
	source._view.exit_selected.emit("load_checkpoint")
	_check("E03 invalid checkpoint changes neither exploration nor growth",
		_game._state.progress() == progress and _game._state.pending_battle() == location and _game._growth == saved
		and source._exit_pending.is_empty() and "could not be restored" in source._view._result_message.text)
	_game._checkpoint = checkpoint

	# The retry uses the frozen rules and catalog even if the host's definitions have since changed.
	var warden: Dictionary = _game._lynx_rules["enemies"]["warden"]
	_game._lynx_rules["enemies"].erase("warden")
	var enemy: Dictionary = _game._catalog["enemies"]["warden"]
	_game._catalog["enemies"].erase("warden")
	source._view.exit_selected.emit("retry")
	_check("E03 retry success responds before swapping scenes", source._exit_succeeded and source.is_inside_tree())
	_game._exit_battle(_exit(first, 5, "load_checkpoint"), source)
	_game._lynx_rules["enemies"]["warden"] = warden
	_game._catalog["enemies"]["warden"] = enemy
	await process_frame
	var retry: RefCounted = _game._battle
	if retry == first or retry == null:
		_check("E03 retry replaces the old attempt", false)
		return
	initial["attempt"] = 2
	_check("E03 retry resets start resources, field and exact context with a new attempt and the same seed",
		retry.start["attempt"] == 2 and retry.session.get_snapshot() == initial and retry.seed == first.seed
		and retry.lynx == first.lynx and retry.start["inventory"] == saved["inventory"]
		and _game._state.pending_battle() == location)
	var replay := _spend_then_lose(retry)
	result["attempt"] = 2
	_check("E03 identical input reproduces result and event sequence", replay.get("result") == result
		and replay.get("trace") == defeated.get("trace"))
	var current: Control = retry.scene
	var late := _exit(first, 4, "retry")
	_game._exit_battle(late, current)
	_game._exit_battle(_exit(retry, 1, "load_checkpoint"), null)
	late.merge({"ok": true, "error": null})
	current.receive_exit_reply(late)
	_check("E03 stale request/source and delayed reply cannot resolve or unlock the new attempt",
		retry.last_exit_request == 0 and not current._exit_succeeded)
	if replay.get("result", {}).get("outcome") != "defeat":
		return
	current._view.exit_selected.emit("load_checkpoint")
	_check("E03 restore acknowledges before switching screens", current._exit_succeeded and current.is_inside_tree())
	await process_frame
	_check("E03 restores the complete checkpoint including chest, region, position and all growth data",
		_game._battle == null and _game._growth == checkpoint["growth"] and _game._state.progress() == checkpoint["progress"]
		and _player.position == Vector2(336, 400) and not _game._state.is_chest_open("roadside_chest")
		and not _game._state.is_unlocked("hollow_mine") and _game._meter._grace == 144.0)
	_open_growth_by_key()
	_check("E03 restored state rejects old growth IDs even when revisions recur",
		port.submit(inherited)["error"]["code"] == "stale_view" and _game._growth_port.view_id != port.view_id)
	_game._growth_scene.close_requested.emit()
	var number: int = _game._battle_number
	_game._travel("reedmarch", "road")
	_game._begin_battle("random", "mire_fox")
	_check("E03 encounter IDs continue increasing after restore", _game._battle_number == number + 1
		and _game._battle.start["battle_id"] != first.start["battle_id"])


func _four_slots() -> void:
	_dismount()
	_mount()
	var state: Dictionary = _game._growth
	for index in 4:
		var id := "guest-%d" % index
		var instance := "guest-lynx-%d" % index
		state["members"][id] = state["members"]["p_rowan"].duplicate(true)
		state["owned_lynxes"][instance] = state["owned_lynxes"]["lynx_rowan"].duplicate(true)
		state["links"][id] = instance
		state["roster"].append(id)
	state["active_slots"] = ["p_rowan", "p_mira", "guest-0", "guest-1"]
	state["members"]["p_rowan"]["hp"] = 0
	state["members"]["p_mira"]["hp"] = 0
	_game._travel("reedmarch", "road")
	_game._begin_battle("random", "mire_fox")
	var battle: RefCounted = _game._battle
	_check("E02 extension accepts six explicit profiles with four preferred slots and two reserves",
		battle != null and battle.session.get_snapshot()["reserve_ids"] == ["guest-2", "guest-3"]
		and battle.start["active_slots"] == state["active_slots"]
		and battle.lynx["context"]["party_by_unit"].size() == 6)
	if battle != null:
		var fight := Driver.finish(battle, Driver.prefer.bind(["attack"]))
		var result: Dictionary = fight.get("result", {})
		_check("E01 KO members and living reserves are included in the victory result",
			result.get("outcome") == "victory" and result["rewards"]["character_exp"].size() == 6
			and "p_rowan" not in result["lynx"]["experienced_unit_ids"]
			and "guest-3" not in result["lynx"]["experienced_unit_ids"])
		battle.scene._view.exit_selected.emit("return")
		await process_frame
		_check("E01 KO and reserve rewards reach the authoritative state",
			_game._battle == null and _game._growth["members"]["p_rowan"]["hp"] == 0
			and _game._growth["members"]["p_rowan"]["exp"] == 8 and _game._growth["members"]["guest-3"]["exp"] == 8
			and _game._growth["sync"]["guest-3"]["guest-lynx-3"] == 2)
	state = _game._growth
	state["active_slots"] = ["p_rowan", "p_mira", null, null]
	_game._begin_battle("random", "mire_fox")
	var fallback: RefCounted = _game._battle
	_check("E02 all-KO preferred slots fill from living roster order and leave wishes intact",
		fallback != null and fallback.start["active_slots"] == ["guest-0", "guest-1", "guest-2", "guest-3"]
		and state["active_slots"] == ["p_rowan", "p_mira", null, null])

	_dismount()
	_mount()
	_game._travel("reedmarch", "road")
	for member: Dictionary in _game._growth["members"].values():
		member["hp"] = 0
	var location := _player.position
	_game._begin_battle("random", "mire_fox")
	_check("E02 no living companions rejects entry and restores location and grace",
		_game._battle == null and _game._state.pending_battle().is_empty() and _player.position == location
		and _game._meter._grace == 144.0)


func _escape_boundary() -> void:
	for encounter in ["mire_fox", "reed_wisp"]:
		_mount()
		_game._travel("reedmarch", "road")
		_game._growth["active_slots"] = ["p_rowan", null, null, null]
		var escape_rolls := []
		_game.lynx_session_factory = func(start: Dictionary, catalog: Dictionary, context: Dictionary,
				rules: Dictionary, roll: Callable) -> Dictionary:
			return Session.create_lynx(start, catalog, context, rules, func(tag: String) -> float:
				if tag != "escape":
					return roll.call(tag)
				var value := 0.5 if escape_rolls.is_empty() else 0.49
				escape_rolls.append(value)
				return value)
		_game._begin_battle("random", encounter)
		var battle: RefCounted = _game._battle
		var fight := Driver.finish(battle, Driver.prefer.bind(["escape"]))
		var expected := [] if encounter == "mire_fox" else [0.5, 0.49]
		_check("E02 v1 escape threshold and tagged probability hold for " + encounter,
			fight.get("result", {}).get("outcome") == "escaped" and escape_rolls == expected)
		_dismount()

	_mount()
	var rng_state: int = _game._battle_seeds.state
	var location := _player.position
	var growth: Dictionary = _game._growth.duplicate(true)
	_game.battle_scene_factory = func() -> Control: return null
	_game._begin_battle("random", "mire_fox")
	_check("E02 failed initial binding preserves resources, seed stream, location and exploration",
		_game._battle == null and _game._growth == growth and _game._battle_seeds.state == rng_state
		and _game._state.pending_battle().is_empty() and _player.position == location)
	var rules: Dictionary = _game._lynx_rules.duplicate(true)
	rules["mandatory_break_formations"] = ["mine_warden"]
	_check("E04 the trial rejects a mandatory break formation", BattleRules.validate_rules(rules, _game._catalog)["error"] != null)
	_dismount()


func _warden_paths() -> void:
	for break_field in [false, true]:
		_mount()
		_game._battle_seeds.seed = 64
		var tags := []
		_game.lynx_session_factory = func(start: Dictionary, catalog: Dictionary, context: Dictionary,
				rules: Dictionary, roll: Callable) -> Dictionary:
			return Session.create_lynx(start, catalog, context, rules, func(tag: String) -> float:
				tags.append(tag)
				return roll.call(tag))
		_enter_warden()
		var battle: RefCounted = _game._battle
		var fight := Driver.finish(battle, _warden_option.bind(battle, break_field))
		var result: Dictionary = fight.get("result", {})
		_check("E04 stock Gate Warden victory (break=%s, outcome=%s)" % [break_field, result.get("outcome")],
			result.get("outcome") == "victory" and _has_event(fight, "law_break_started") == break_field)
		_check("E02 tagged battle rolls and fixed escape prohibition (break=%s)" % break_field,
			"hit" in tags and "variance" in tags and "escape" not in tags
			and _has_event(fight, "action_resolved") and battle.catalog["formations"]["mine_warden"]["escape_allowed"] == false)
		if result.get("outcome") == "victory":
			battle.scene._view.exit_selected.emit("return")
			await process_frame
			_check("E04 boss victory returns with stock rewards (break=%s)" % break_field,
				_game._battle == null and _game._growth["members"]["p_rowan"]["exp"] == 28
				and _game._growth["owned_lynxes"]["lynx_flint"]["learning"] == 12)
		_dismount()


func _exit_request_lock_lifetime() -> void:
	for action: String in ["return", "retry", "load_checkpoint"]:
		_mount()
		_game.battle_scene_factory = _make_reply_probe
		var expected_outcome := "defeat"
		var tactic := "guard"
		if action == "return":
			_game._travel("reedmarch", "road")
			_game._begin_battle("random", "mire_fox")
			expected_outcome = "victory"
			tactic = "attack"
		else:
			_enter_warden()
		var attempt: RefCounted = _game._battle
		if attempt == null:
			_check("Exit lock %s has a real encounter" % action, false)
			_dismount()
			continue
		var fight := Driver.finish(attempt, Driver.prefer.bind([tactic]))
		var result: Dictionary = fight.get("result", {})
		if result.get("outcome") != expected_outcome:
			_check("Exit lock %s has a valid battle result" % action, false)
			_dismount()
			continue

		var source: ReplyProbe = attempt.scene
		var connection: Callable = _game._exit_battle.bind(source)
		var during_reply: Array[bool] = []
		source.on_success = func(reply: Dictionary) -> void:
			during_reply.append(_game._exit_busy and source.is_inside_tree()
				and source.exit_requested.is_connected(connection))
			source.exit_requested.emit(_exit(attempt, reply["request_id"] + 1, action))
			during_reply.append(attempt.last_exit_request == reply["request_id"])
		var during_switch: Array[bool] = []
		if action == "retry":
			_game._battle_layer.child_entered_tree.connect(func(_node: Node) -> void:
				during_switch.append(_game._exit_busy))
		else:
			_game._hud.visibility_changed.connect(func() -> void:
				during_switch.append(_game._exit_busy))

		source._view.exit_selected.emit(action)
		_check("Exit lock %s rejects a newer request during the connected success reply" % action,
			during_reply == [true, true])
		var committed_state: RefCounted = _game._state
		_game._exit_battle(_exit(attempt, 1, action), source)
		var competing_action: String = {"return": "return", "retry": "load_checkpoint", "load_checkpoint": "retry"}[action]
		_game._exit_battle(_exit(attempt, 3, competing_action), source)
		_check("Exit lock %s rejects duplicate and newer requests before the deferred switch" % action,
			_game._exit_busy and _game._battle == attempt and attempt.last_exit_request == 1
			and source._exit_succeeded and source.is_inside_tree()
			and not source.exit_requested.is_connected(connection) and is_same(_game._state, committed_state))
		await process_frame
		_check("Exit lock %s stays held while the destination appears, then releases" % action,
			during_switch == [true] and not _game._exit_busy and not is_instance_valid(source))
		match action:
			"return":
				var experience: Dictionary = result["rewards"]["character_exp"]
				_check("Exit lock commits one set of victory rewards", _game._battle == null
					and _game._growth["members"]["p_rowan"]["exp"] == experience["p_rowan"]
					and _game._applied_attempts == {attempt.start["battle_id"]: 1})
			"retry":
				var retry: RefCounted = _game._battle
				_check("Exit lock starts exactly one replacement attempt", retry != null and retry != attempt
					and retry.start["battle_id"] == attempt.start["battle_id"] and retry.start["attempt"] == 2
					and _game._battle_layer.get_child_count() == 1)
			"load_checkpoint":
				_check("Exit lock restores the valid checkpoint once", _game._battle == null
					and is_same(_game._state, committed_state) and _game._state.progress() == _game._checkpoint["progress"]
					and _game._growth == _game._checkpoint["growth"] and _player.position == Vector2(336, 400))
		_dismount()


func _make_reply_probe() -> Control:
	var battle_scene := BattleScene.instantiate() as Control
	battle_scene.set_script(ReplyProbe)
	battle_scene.is_locked = func() -> bool: return _game._exit_busy
	return battle_scene


func _warden_option(options: Array, battle: RefCounted, break_field: bool) -> Dictionary:
	var snapshot: Dictionary = battle.session.get_snapshot()
	var units: Dictionary = snapshot["units"]
	var actor: String = snapshot["request"]["actor_id"]
	if units["p_rowan"]["hp"] == 0:
		var salts := _option(options, "item/salts")
		if not salts.is_empty():
			return _target(salts, "p_rowan")
	if units["p_rowan"]["hp"] in range(1, 20):
		var healing := _option(options, "art/mend")
		if healing.is_empty() and (actor != "p_rowan" or units["p_rowan"]["hp"] < 12):
			healing = _option(options, "item/tonic")
		if not healing.is_empty():
			return _target(healing, "p_rowan")
	var ember := _option(options, "art/ember")
	if break_field and not ember.is_empty() and units["e2"]["hp"] == 0 \
			and snapshot["lynx"]["fields"]["field/e1"]["current"] > 0:
		return _target(ember, "e1")
	var target := "e2" if units["e2"]["hp"] > 0 else "e1"
	return _target(_option(options, "attack"), target)


func _spend_then_lose(battle: RefCounted) -> Dictionary:
	var spent := {"item": false, "link": false}
	return Driver.finish(battle, func(options: Array) -> Dictionary:
		if not spent["link"]:
			var art := _option(options, "link_art/cinder_arc")
			if not art.is_empty():
				spent["link"] = true
				return _target(art, "e1")
		if not spent["item"]:
			var item := _option(options, "item/tonic")
			if not item.is_empty():
				spent["item"] = true
				return item
		return _option(options, "guard"))


func _has_event(fight: Dictionary, type: String, key: String = "", value: Variant = null) -> bool:
	for batch: Array in fight.get("trace", []):
		for event: Dictionary in batch:
			if event["type"] == type and (key.is_empty() or event["data"].get(key) == value):
				return true
	return false


func _remaining_matches(state: Dictionary, result: Dictionary) -> bool:
	for id: String in state["roster"]:
		var member: Dictionary = state["members"][id]
		var vitals: Dictionary = result["party_vitals"][id]
		if (member["hp"] != vitals["hp"] or member["ap"] != vitals["ap"]
				or member["link_gauge"] != result["lynx"]["link_gauge_by_unit"][id]):
			return false
	return state["inventory"] == result["inventory"]


func _enter_warden() -> void:
	_game._travel("reedmarch", "road")
	_game._travel("hollow_mine", "landing")
	_player.position = Vector2(304, 368)
	_game._interact()


func _open_growth_by_key() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_G
	event.pressed = true
	_game._input(event)


func _choice_command(port: RefCounted, kind: String, fields: Dictionary) -> Dictionary:
	var view: Dictionary = port.get_view()
	for choice: Dictionary in view["choices"]:
		if choice["kind"] == kind and fields.keys().all(func(key: String) -> bool: return choice[key] == fields[key]):
			return {"view_id": view["view_id"], "revision": view["revision"], "action": "choose",
				"option_id": choice["option_id"], "unit_id": null, "inherited_art_ids": []}
	return {}


func _scene_choose(scene: Control, command: Dictionary) -> bool:
	for choice: Dictionary in scene._shown["choices"]:
		if choice["option_id"] == command.get("option_id"):
			var old_revision: int = scene._shown["revision"]
			scene._choose(choice)
			if not scene._pending_confirmation.is_empty():
				scene._confirm_choice()
			return scene._shown["revision"] > old_revision
	return false


func _option(options: Array, id: String) -> Dictionary:
	for option: Dictionary in options:
		if option["option_id"] == id and option["enabled"]:
			return option
	return {}


func _target(option: Dictionary, id: String) -> Dictionary:
	if id in option.get("target_ids", []):
		return option.merged({"target_ids": [id]}, true)
	return option


func _exit(battle: RefCounted, request: int, action: String) -> Dictionary:
	return {"battle_id": battle.start["battle_id"], "attempt": battle.start["attempt"],
		"request_id": request, "action": action}


func _check(label: String, passed: bool) -> void:
	_checks += 1
	if passed:
		print("PASS: ", label)
	else:
		_failures += 1
		printerr("FAIL: ", label)
