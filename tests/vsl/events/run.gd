extends SceneTree

const Fixture := preload("res://tests/vsl/events/fixture.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const PORT_ERROR := {"code": "test_error", "path": "fixture.port", "message": "Injected failure."}


class SaveResponse extends RefCounted:
	signal received(reply: Dictionary)


class AsyncSave extends Host.SavePort:
	var pair := {"primary": "previous primary", "backup": "previous backup"}
	var writes := []
	var reads := []
	var hold_reads := false

	func save(slot: String, snapshot: Dictionary, expected: Variant, token: String) -> Dictionary:
		var response := SaveResponse.new()
		var replacement := {"primary": "goal revision %d" % snapshot["revision"], "backup": expected["primary"]}
		writes.append({"slot": slot, "snapshot": snapshot, "expected": expected, "token": token,
			"replacement": replacement, "response": response})
		return await response.received

	func load(_slot: String) -> Dictionary:
		return {"status": "empty", "error": null}

	func reconcile(slot: String, token: String) -> Dictionary:
		var response := SaveResponse.new()
		reads.append({"slot": slot, "token": token, "response": response})
		var read: Dictionary = await response.received if hold_reads else {"pair": pair.duplicate(true)}
		if not read.has("pair"):
			return {"status": "unconfirmed", "error": PORT_ERROR}
		for write: Dictionary in writes:
			if write["token"] != token or write["slot"] != slot:
				continue
			if read["pair"] == write["replacement"]:
				return {"status": "saved", "generation": 8, "expected": read["pair"], "error": null}
			if read["pair"] == write["expected"]:
				return {"status": "retryable", "error": null}
			return {"status": "concurrent_write", "error": PORT_ERROR}
		return {"status": "unconfirmed", "error": PORT_ERROR}

	func publish(index: int) -> void:
		var write: Dictionary = writes[index]
		assert(pair == write["expected"])
		pair = write["replacement"].duplicate(true)

	func respond_to_write(index: int, reply: Dictionary) -> void:
		writes[index]["response"].received.emit(reply)

	func respond_to_read(index: int, readable := true) -> void:
		reads[index]["response"].received.emit({"pair": pair.duplicate(true)} if readable else {})


class ClosingBattle extends Host.BattlePort:
	var close := Callable()
	var screen := Fixture.Screen.new()
	var close_on_begin := false

	func begin(_request: Dictionary, _growth: Dictionary, _bundle: Dictionary) -> Dictionary:
		if close_on_begin:
			close.call()
		return {"attempt": screen, "error": null}

	func finish(_request: Dictionary, _source: Object) -> Dictionary:
		close.call()
		return {"outcome": "victory", "error": null}


var _passed := 0
var _failed := 0
var _bundle: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var loaded := Fixture.Loader.load(Fixture.MANIFEST)
	_check(loaded["error"] == null, "Extended manifest validates with the common fixture %s" % [loaded["error"]])
	if loaded["error"] == null:
		_bundle = loaded["bundle"]
		_projection()
		_common_fixture()
		_progression()
		_selection()
		_input_and_movement()
		_trigger_order()
		_auto_cycle_and_restore()
		_invalid_checkpoints()
		_battle_paths()
		_battle_presentation_retry()
		_async_failures()
		_reentrant_battle_cancellation()
		_autosave()
		_autosave_without_readback()
		_autosave_lost_success()
		_autosave_confirmed_retry()
		_autosave_conflict()
		_autosave_readback_failure()
	print("VSL EVENTS: %d passed, %d failed" % [_passed, _failed])
	quit(int(_failed > 0))


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _controller(session: Fixture.Session, restored := false, encounter_roll := Callable()) -> Controller:
	var controller := Controller.new()
	controller.automatic_input = false
	root.add_child(controller)
	controller.configure(session.host, session.runner, session.bundle, restored, encounter_roll)
	return controller


func _event(id: String, map_id: String, trigger: Dictionary, priority := 0, steps: Array = []) -> Dictionary:
	if steps.is_empty():
		steps = [{"kind": "dialogue", "dialogue_id": "hello"}]
	return {"id": id, "map_id": map_id, "trigger": trigger, "priority": priority,
		"conditions": [], "repeat": "repeatable", "steps": steps}


func _add(bundle: Dictionary, event: Dictionary) -> void:
	bundle["tables"]["events"][event["id"]] = event


func _projection() -> void:
	var session := Fixture.Session.new(_bundle)
	var state := session.host.snapshot()
	var original := state.duplicate(true)
	var frame := session.host.projection()
	_check(frame["map"]["id"] == "glade" and frame["terrain_layers"].size() == 1, "Map and terrain projected")
	_check(frame["placements"]["guide"]["asset_id"] == "actor" and frame["placements"]["guide"]["enabled"],
		"NPC asset and enabled placement projected")
	_check(World.walkable(frame, Vector2i(2, 1)) and not World.walkable(frame, Vector2i(3, 1))
		and not World.walkable(frame, Vector2i(-1, 1)), "Collision and boundaries come from projection")
	_check(World.landing(frame, "start")["location"] == original["location"], "Spawn center and facing")
	_check(World.landing(frame, "unknown")["error"]["code"] == "invalid_projection", "Unknown spawn rejected")
	frame["spawns"][0]["cell"] = [3, 1]
	_check(World.landing(frame, "start")["error"] != null, "Blocked spawn rejected")
	var lookout := World.new().project("lookout", state, _bundle)
	_check(lookout["interaction_targets"].has("guard") and not World.walkable(lookout, Vector2i(3, 1)),
		"Default variant is applied")
	var change := {"map_id": "lookout", "target_id": "guard_state", "variant_id": "cleared"}
	Rules.set_map_state(state, change, _bundle)
	var cleared := World.new().project("lookout", state, _bundle)
	_check(not cleared["placements"]["guard"]["enabled"] and not cleared["interaction_targets"].has("guard")
		and World.walkable(cleared, Vector2i(3, 1)), "Variant applies collision and disables same interaction")
	Rules.set_map_state(state, change.merged({"variant_id": "waiting"}, true), _bundle)
	_check(state == original and session.host.snapshot() == original, "Default variant removes delta and projection preserves live state")
	session.runner.shutdown()


func _common_fixture() -> void:
	var loaded := Fixture.Loader.load(Fixture.COMMON_MANIFEST)
	_check(loaded["error"] == null, "Original common manifest can be reused unchanged")
	if loaded["error"] != null:
		return
	var session := Fixture.Session.new(loaded["bundle"])
	session.runner.start(session.trigger("interact", {"source_id": "guide"}))
	session.accept_presentation()
	_check(session.host.snapshot()["completed_event_ids"].has("meet_guide")
		and session.presentation.calls.size() == 1, "Original NPC event runs through the shared presentation mock")
	var candidate := session.host.snapshot()
	var token := session.host.map_entry_token()
	var op := session.host.acquire("exploration", candidate["revision"])
	session.host.commit(op["base_revision"], op["run_token"], candidate, true)
	_check(session.host.map_entry_token() != token
		and not session.runner.start(session.trigger("interact", {"source_id": "guide"})), "Once ledger survives a fresh map entry")
	session.runner.shutdown()


func _progression() -> void:
	var session := Fixture.Session.new(_bundle)
	var host := session.host
	var trigger := session.trigger("interact", {"source_id": "guide"})
	_check(session.runner.start(trigger) and host.locked(), "NPC dialogue takes ownership")
	var call: Dictionary = session.presentation.calls.back()
	_check(call["step"]["kind"] == "dialogue" and host.snapshot()["revision"] == 0, "Dialogue is pending before commit")
	session.accept_presentation()
	_check(session.presentation.calls.back()["step"]["kind"] == "show_cg", "CG delegates to presentation port")
	_check(not host.snapshot()["growth"]["members"].has("ito"), "Join remains pending before CG completes")
	session.accept_presentation()
	var joined := host.snapshot()
	_check(joined["growth"]["roster"] == ["nagi", "ito"] and joined["growth"]["active_slots"][1] == "ito",
		"PartyService join commits and preserves initial member")
	_check(joined["flags"]["met_guide"] and joined["completed_event_ids"].has("meet_guide") and not host.locked(),
		"Flag and once ledger commit together")
	_check(not session.runner.start(trigger), "Completed once event cannot rerun")
	_check(session.move_to(2.5, 1.5)["error"] == null, "Move to gate")
	_check(session.runner.start(session.trigger("interact", {"source_id": "gate"})), "Gate event begins after conditions")
	var start_token: String = trigger["map_entry_token"]
	_check(host.snapshot()["location"]["map_id"] == "lookout" and host.map_entry_token() != start_token,
		"Travel publishes new map and token")
	_check(not session.runner.start(trigger), "Stale map entry token rejected")
	session.move_to(1.5, 1.5)
	_check(session.runner.start(session.trigger("interact", {"source_id": "guard"})), "Fixed battle starts")
	var request := session.request()
	_check(request["kind"] == "fixed" and request["battle_id"] == "encounter-1"
		and request["formation_id"] == "gate_sentinel" and request["attempt"] == 1
		and request["origin"] == host.snapshot()["location"] and request["base_revision"] == host.snapshot()["revision"],
		"Fixed BattleRequest uses host ID, origin and revisions")
	_check(session.battle_reply("victory")["error"] == null and host.locked(), "Victory proceeds to later presentation")
	_check(session.presentation.calls.back()["step"]["kind"] == "play_effect", "Effect delegates to presentation port")
	_check(host.snapshot()["claimed_reward_ids"].is_empty() and host.projection()["placements"]["guard"]["enabled"],
		"Victory and map mutation stay uncommitted while effect is pending")
	session.accept_presentation()
	var goal := host.snapshot()
	_check(goal["revision"] == 3 and goal["scenario_node_id"] == "goal" and goal["checkpoint_id"] == "goal",
		"Node, same-map travel, and checkpoint commit once")
	_check(State.at_checkpoint(goal, _bundle) and goal["location"]["facing"] == "south"
		and host.projection()["map"]["id"] == "lookout", "Committed state and map agree at goal")
	_check(goal["completed_event_ids"].has("clear_lookout") and goal["claimed_reward_ids"].has_all(["lookout_reward", "fixed:lookout_guard"]),
		"Fixed victory, reward and once ledgers committed atomically")
	_check(goal["growth"]["inventory"]["salve"] == 2 and goal["growth"]["equipment_instances"].has("lookout_coat")
		and goal["growth"]["members"]["nagi"]["hp"] == 19, "Battle candidate, item and equipment are applied once")
	_check(not host.projection()["interaction_targets"].has("guard") and World.walkable(host.projection(), Vector2i(3, 1)),
		"State, placement and collision changed together")
	_check(session.save.calls.size() == 1 and session.save.calls[0]["captured"] == goal
		and session.save.calls[0]["slot"] == "auto" and not host.locked(), "Autosave sees only the committed snapshot")
	_check(not session.runner.start(session.trigger("interact", {"source_id": "guard"})), "Disabled fixed placement cannot retrigger")
	_check(Rules.grant_reward(goal, "lookout_reward", _bundle) == null and goal["growth"]["inventory"]["salve"] == 2,
		"Reward grant is idempotent on the ledger")
	session.runner.shutdown()


func _selection() -> void:
	var bundle := _bundle.duplicate(true)
	var definition := {"kind": "interact", "source_id": "guide"}
	for id in ["z_late", "a_first", "b_later"]:
		_add(bundle, _event(id, "glade", definition, 5))
	var gated := _event("must_match_all", "glade", definition, 10)
	gated["conditions"] = [{"kind": "scenario_node_is", "scenario_node_id": "start"},
		{"kind": "flag_is", "flag_id": "met_guide", "value": true}]
	_add(bundle, gated)
	var session := Fixture.Session.new(bundle)
	var trigger := session.trigger("interact", {"source_id": "guide"})
	var state := session.host.snapshot()
	_check(session.runner.select(trigger, state, bundle) == "a_first",
		"All conditions must match, then priority descending and ASCII ID ascending")
	var wrong := trigger.merged({"map_entry_token": "old"}, true)
	_check(session.runner.select(wrong, state, bundle) == null, "Selection rejects unrelated tokens")
	session.move_to(2.5, 1.5)
	_check(not session.runner.start(trigger), "Start re-evaluates proximity and the selected placement")
	_check(not session.runner.start(session.trigger("interact", {"source_id": "gate"})), "False flag blocks gate")
	var frame := session.host.projection()
	_check(Rules.nearest_target(frame, [2.0, 1.5], 1.25) == "gate", "Equal distance picks ascending placement ID")
	session.runner.shutdown()


func _input_and_movement() -> void:
	var bundle := _bundle.duplicate(true)
	_add(bundle, _event("greet_again", "glade", {"kind": "interact", "source_id": "guide"}, 10))
	var session := Fixture.Session.new(bundle)
	var controller := _controller(session)
	controller.tick(Vector2i.ZERO, 0.0, true)
	_check(session.presentation.calls.size() == 1, "First key press starts interaction")
	controller.tick(Vector2i.RIGHT, 1.0, true)
	_check(session.host.snapshot()["location"]["position_cell"] == [0.5, 1.5], "Movement stops while locked")
	session.accept_presentation()
	controller.tick(Vector2i.ZERO, 0.0, true)
	_check(session.presentation.calls.size() == 1, "Held key does not restart repeatable event")
	controller.tick(Vector2i.ZERO, 0.0, false)
	controller.tick(Vector2i.ZERO, 0.0, true)
	_check(session.presentation.calls.size() == 2, "Key release re-arms interaction")
	session.accept_presentation()
	controller.tick(Vector2i.RIGHT, 8.0, false)
	var loc: Dictionary = session.host.snapshot()["location"]
	_check(State.location_cell(loc) == Vector2i(2, 1) and loc["position_cell"][0] < 3.0
		and loc["facing"] == "east", "Continuous movement stops before a blocked cell without tunneling")
	controller.tick(Vector2i.UP, 8.0, false)
	_check(State.location_cell(session.host.snapshot()["location"]) == Vector2i(2, 0),
		"Continuous movement stays inside the map")
	_check(session.host.snapshot()["revision"] == 2, "Movement leaves semantic revision unchanged")
	controller.free()


func _trigger_order() -> void:
	var bundle := _bundle.duplicate(true)
	var table: Dictionary = bundle["tables"]["encounter_tables"]["glade_walk"]
	table.merge({"chance": 1.0, "entry_grace_cells": 0.2, "interval_cells": 0.35}, true)
	var entry := _event("arrival", "glade", {"kind": "map_entered", "source_id": "start"},
		0, [{"kind": "dialogue", "dialogue_id": "hello"}])
	var contact := _event("touch", "glade", {"kind": "enter_cell", "cell": [1, 1]},
		30, [{"kind": "play_effect", "cue_id": "signal"}])
	_add(bundle, entry)
	_add(bundle, contact)
	_add(bundle, _event("touch_spawn", "glade", {"kind": "enter_cell", "cell": [0, 1]}, 50,
		[{"kind": "show_cg", "asset_id": "memory"}]))
	var session := Fixture.Session.new(bundle)
	var controller := _controller(session, false, func() -> float: return 0.0)
	controller.tick(Vector2i.RIGHT, 0.8, true)
	_check(session.presentation.calls.back()["step"]["kind"] == "dialogue" and session.battle.calls.is_empty(),
		"Entry beats spawn contact, interact and encounter on the frame")
	session.accept_presentation()
	controller.tick(Vector2i.ZERO, 0.0, false)
	controller.tick(Vector2i.RIGHT, 0.8, true)
	_check(session.presentation.calls.back()["step"]["kind"] == "play_effect" and session.battle.calls.is_empty(),
		"Contact beats interact and random and stops the sweep at entry")
	session.accept_presentation()
	controller.tick(Vector2i.ZERO, 0.0, false)
	bundle["tables"]["events"].erase("touch")
	controller.tick(Vector2i.RIGHT, 0.6, true)
	_check(session.presentation.calls.back()["step"]["kind"] == "dialogue" and session.battle.calls.is_empty(),
		"Interaction beats a simultaneous random encounter")
	session.runner.cancel()
	controller.tick(Vector2i.ZERO, 1.0, false)
	controller.tick(Vector2i.LEFT, 0.19, false)
	_check(session.battle.calls.is_empty(), "Waiting and movement within entry grace do not count toward encounter interval")
	controller.tick(Vector2i.UP, 0.5, false)
	_check(session.request().get("kind") == "random", "Actual travel beyond grace creates a random candidate")
	session.battle_reply("victory")
	_check(not session.host.locked() and session.host.snapshot()["revision"] == 3, "Random victory commits the battle candidate")
	controller.free()
	table["interval_cells"] = 0.000000000001
	table["chance"] = 0.000000000001
	table["entry_grace_cells"] = 0.0
	session = Fixture.Session.new(bundle)
	controller = _controller(session, true, func() -> float: return 0.5)
	controller.tick(Vector2i.RIGHT, 0.5, false)
	_check(session.battle.calls.is_empty() and not session.host.locked(),
		"Sub-cell encounter intervals are sampled without per-interval iteration")
	controller.free()


func _auto_cycle_and_restore() -> void:
	var bundle := _bundle.duplicate(true)
	for route in [["go", "glade", "start", "lookout", "arrival"],
			["returning", "lookout", "arrival", "glade", "start"]]:
		var event := _event(route[0], route[1], {"kind": "map_entered", "source_id": route[2]}, 0,
			[{"kind": "travel", "map_id": route[3], "spawn_id": route[4]}])
		event["repeat"] = "once"
		_add(bundle, event)
	_add(bundle, _event("after_return", "glade", {"kind": "map_entered", "source_id": "start"}, -1))
	var session := Fixture.Session.new(bundle)
	var controller := _controller(session)
	for i in range(4):
		controller.tick(Vector2i.ZERO, 0.0, false)
	_check(session.host.snapshot()["revision"] == 2 and session.host.snapshot()["location"]["map_id"] == "glade"
		and session.presentation.calls.is_empty(), "Automatic travel chain stops on a revisited arrival without user movement")
	controller.free()
	var restored := _bundle.duplicate(true)
	_add(restored, _event("on_enter", "glade", {"kind": "map_entered", "source_id": "start"}))
	_add(restored, _event("on_touch", "glade", {"kind": "enter_cell", "cell": [0, 1]}))
	_add(restored, _event("on_step", "glade", {"kind": "enter_cell", "cell": [1, 1]}))
	session = Fixture.Session.new(restored)
	controller = _controller(session, true)
	controller.tick(Vector2i.ZERO, 0.0, true)
	controller.tick(Vector2i.ZERO, 0.0, false)
	_check(session.presentation.calls.is_empty(), "Load suppresses entrance, arrival contact and held interaction")
	controller.tick(Vector2i.RIGHT, 0.6, false)
	_check(session.presentation.calls.size() == 1, "Contact resumes on entering a new cell after load")
	session.runner.cancel()
	var op := session.host.acquire("load", 0)
	var saved := session.host.snapshot()
	saved["location"] = State.checkpoint_location("start", restored)
	_check(session.host.commit(0, op["run_token"], saved)["error"] == null, "External load commits using RunHost")
	controller.tick(Vector2i.ZERO, 0.0, false)
	_check(session.presentation.calls.size() == 2, "A changed load token adds no arrival notifications")
	controller.free()


func _invalid_checkpoints() -> void:
	var bundle := _bundle.duplicate(true)
	var event := _event("bad_point", "glade", {"kind": "interact", "source_id": "guide"}, 10,
		[{"kind": "travel", "map_id": "lookout", "spawn_id": "goal"},
			{"kind": "set_checkpoint", "checkpoint_id": "goal"}])
	event["repeat"] = "once"
	_add(bundle, event)
	var session := Fixture.Session.new(bundle)
	session.runner.start(session.trigger("interact", {"source_id": "guide"}))
	_check(session.failures.size() == 1 and session.failures[0]["code"] == "invalid_checkpoint"
		and session.host.snapshot()["revision"] == 0, "Checkpoint conditions validate against candidate")
	session.runner.cancel()
	bundle["tables"]["events"]["bad_point"]["steps"] = [{"kind": "set_checkpoint", "checkpoint_id": "goal"}]
	session.runner.start(session.trigger("interact", {"source_id": "guide"}))
	_check(session.failures.size() == 2 and session.host.snapshot()["checkpoint_id"] == "start",
		"Remote checkpoint cannot be adopted without matching arrival")
	session.runner.shutdown()


func _open_fixed(session: Fixture.Session) -> void:
	var state := session.host.snapshot()
	var op := session.host.acquire("exploration", state["revision"])
	state["location"] = {"map_id": "lookout", "position_cell": [1.5, 1.5], "facing": "east"}
	_check(session.host.commit(op["base_revision"], op["run_token"], state)["error"] == null, "Stage fixed battle on lookout")
	_check(session.runner.start(session.trigger("interact", {"source_id": "guard"})), "Open fixed battle fixture")


func _battle_paths() -> void:
	var bundle := _bundle.duplicate(true)
	bundle["catalogs"]["battle"]["formations"]["gate_sentinel"]["escape_allowed"] = true
	var session := Fixture.Session.new(bundle)
	_open_fixed(session)
	var before := session.host.snapshot()
	var first := session.request()
	var old := session.screen
	session.new_screen()
	session.battle.finish_reply = {"outcome": "defeat", "error": null}
	_check(session.runner.battle_exit(_exit(first, 1, "retry"), old)["error"] == null, "Defeat permits retry from current battle sender")
	var retry := session.request()
	_check(retry["attempt"] == 2 and retry["battle_id"] == first["battle_id"]
		and retry["battle_seed"] == first["battle_seed"] and retry["loot_seed"] == first["loot_seed"],
		"Retry preserves ID and seeds and increments attempt")
	_check(session.runner.battle_exit(_exit(first, 2), old)["error"] != null
		and session.runner.battle_exit(_exit(first, 2), session.screen)["error"] != null,
		"Old sender and old attempt are both rejected")
	session.battle.finish_reply = {"error": PORT_ERROR}
	_check(session.runner.battle_exit(_exit(retry, 1), session.screen)["error"] == PORT_ERROR
		and session.runner.battle_exit(_exit(retry, 1), session.screen)["error"]["code"] == "stale_battle_exit",
		"An exit request number is accepted only once, including on candidate failure")
	_check(session.battle_reply("escaped", "return", 2)["error"] == null, "Fixed battle escape accepted when permitted")
	var escaped := session.host.snapshot()
	_check(escaped["location"] == before["location"] and escaped["claimed_reward_ids"].is_empty()
		and escaped["completed_event_ids"].is_empty() and escaped["growth"]["members"]["nagi"]["hp"] == 19
		and not session.host.locked(), "Escape restores origin and applies consumption only")
	_check(session.runner.start(session.trigger("interact", {"source_id": "guard"})), "Escaped fixed event remains available")
	_check(session.request()["battle_id"] == "encounter-2", "New encounter receives a fresh ID after escape")
	_check(session.battle_reply("defeat", "load_checkpoint")["error"] == null, "Defeat requests checkpoint restoration")
	var recovered := session.host.snapshot()
	_check(recovered["location"] == State.checkpoint_location("start", bundle)
		and recovered["growth"]["members"]["nagi"]["hp"] == 20 and recovered["encounter_serial"] == 2
		and session.terminal.back()["status"] == "restore_requested", "Recovery restores the last confirmed checkpoint and high water")
	session.runner.shutdown()
	var failing_world := Fixture.Ports.World.new()
	session = Fixture.Session.new(_bundle, failing_world)
	_open_fixed(session)
	failing_world.failure = PORT_ERROR
	_check(session.battle_reply("defeat", "load_checkpoint")["error"] == PORT_ERROR
		and session.host.locked() and session.terminal.is_empty(), "Preflight failure leaves the defeat screen eligible to retry")
	failing_world.failure = null
	_check(session.battle_reply("defeat", "load_checkpoint", 2)["error"] == null and not session.host.locked(),
		"A fresh defeat request restores successfully after fixing projection")
	session.runner.shutdown()


func _exit(request: Dictionary, number: int, action := "return") -> Dictionary:
	return {"battle_id": request["battle_id"], "attempt": request["attempt"], "request_id": number, "action": action}


func _battle_presentation_retry() -> void:
	var session := Fixture.Session.new(_bundle)
	_open_fixed(session)
	var before := session.host.snapshot()
	var request := session.request()
	session.battle_reply("victory")
	var port := session.presentation
	var call: Dictionary = port.calls.back()
	session.accept_presentation("failed", PORT_ERROR)
	_check(session.host.snapshot() == before and session.host.locked(), "Failure after victory exposes no partial state")
	_check(not session.runner.retry_step(port), "Ambiguous presentation retry sender rejected")
	var replacement := Fixture.Ports.Presentation.new()
	_check(session.runner.retry_step(replacement), "Retry uses a fresh presentation sender")
	port.complete(call["run_token"], call["step_index"])
	_check(session.host.snapshot() == before and session.runner.battle_exit(_exit(request, 2), session.screen)["error"] != null,
		"Late presentation and repeated victory cannot advance the retry")
	replacement.complete(call["run_token"], call["step_index"])
	replacement.complete(call["run_token"], call["step_index"])
	_check(session.host.snapshot()["growth"]["inventory"]["salve"] == 2 and session.battle.calls.size() == 2
		and session.save.calls.size() == 1, "Victory and rewards apply once after retrying only the effect")
	session.runner.shutdown()


func _async_failures() -> void:
	var session := Fixture.Session.new(_bundle)
	var trigger := session.trigger("interact", {"source_id": "guide"})
	session.runner.start(trigger)
	var call: Dictionary = session.presentation.calls.back()
	session.presentation.complete("stale", call["step_index"])
	session.presentation.complete(call["run_token"], call["step_index"] + 1)
	_check(session.presentation.calls.size() == 1 and session.host.locked(), "Wrong token and step are ignored")
	session.accept_presentation()
	session.presentation.complete(call["run_token"], call["step_index"])
	_check(session.presentation.calls.size() == 2 and session.host.locked(), "Duplicate completion cannot skip CG")
	session.accept_presentation("cancelled")
	_check(not session.host.locked() and session.host.snapshot()["revision"] == 0
		and session.terminal.back()["status"] == "cancelled", "CG cancellation discards the candidate")
	session.runner.start(trigger)
	session.runner.poll(Time.get_ticks_msec() + session.runner.presentation_timeout_ms + 1)
	_check(not session.host.locked() and session.terminal.back()["error"]["code"] == "event_timeout",
		"Presentation timeout cancels the port, discards candidate and releases ownership")
	_check(session.presentation.calls.back().has("cancelled"), "Timed-out presentation receives cancel")
	session.runner.start(trigger)
	var controller := _controller(session)
	controller.free()
	_check(not session.host.locked() and session.host.snapshot()["revision"] == 0,
		"Destroying the exploration owner cancels pending work")
	var mock_world := Fixture.Ports.World.new()
	session = Fixture.Session.new(_bundle, mock_world)
	_open_fixed(session)
	var before := session.host.snapshot()
	session.battle_reply("victory")
	mock_world.failure = PORT_ERROR
	session.accept_presentation()
	_check(session.host.snapshot() == before and session.terminal.back()["error"] == PORT_ERROR
		and not session.host.locked() and session.save.calls.is_empty(), "Failed destination preparation leaves prior state and projection")
	session.runner.shutdown()
	session = Fixture.Session.new(_bundle)
	_open_fixed(session)
	session.battle.begin_reply["attempt"] = null
	session.screen = null
	session.runner.poll()
	_check(not session.host.locked() and session.terminal.back()["error"]["code"] == "battle_source_lost",
		"Destroyed battle sender invalidates the operation")
	session.runner.shutdown()


func _reentrant_battle_cancellation() -> void:
	var session := Fixture.Session.new(_bundle)
	var host := session.host
	session.runner.shutdown()
	var port := ClosingBattle.new()
	var runner := Runner.new(host, _bundle, session.party, session.presentation, port)
	port.close = runner.cancel
	var requests := []
	runner.battle_started.connect(func(request: Dictionary, _attempt: Variant) -> void: requests.append(request))
	var before := host.snapshot()
	port.close_on_begin = true
	_check(runner.start_random("wild_wisp") and not host.locked() and requests.is_empty(),
		"Cancellation from BattlePort.begin cannot arm an exit on a closed operation")
	port.close_on_begin = false
	_check(runner.start_random("wild_wisp") and host.locked(),
		"Another battle is available after reentrant cancellation")
	var reply := runner.battle_exit(_exit(requests.back(), 1), port.screen)
	_check(reply["error"]["code"] == "stale_battle_exit" and not host.locked() and host.snapshot() == before,
		"Cancellation from BattlePort.finish discards its late candidate")
	port.close = Callable()
	runner.shutdown()


func _autosave() -> void:
	var session := Fixture.Session.new(_bundle)
	session.save.save_reply = {"status": "save_unavailable", "error": PORT_ERROR}
	_open_fixed(session)
	session.battle_reply("victory")
	session.accept_presentation()
	var saved_state := session.host.snapshot()
	_check(saved_state["checkpoint_id"] == "goal" and not session.host.locked()
		and session.saves.back()["status"] == "save_unavailable", "Autosave failure retains the committed game")
	session.move_to(3.2, 2.2)
	session.save.save_reply = {"status": "saved", "generation": 1, "error": null}
	session.runner.retry_autosave()
	_check(session.save.calls.size() == 2 and session.save.calls.back()["captured"] == saved_state
		and session.host.snapshot()["growth"]["inventory"]["salve"] == 2, "Save retry reuses the same image and never reapplies rewards")
	session.runner.shutdown()


func _start_pending_autosave(port: AsyncSave, use_readback := true) -> Fixture.Session:
	var session := Fixture.Session.new(_bundle, null, port)
	session.runner.configure_autosave("auto", port.pair, port.reconcile if use_readback else Callable())
	_open_fixed(session)
	session.battle_reply("victory")
	session.accept_presentation()
	return session


func _save_timeout(session: Fixture.Session) -> void:
	session.runner.poll(Time.get_ticks_msec() + session.runner.save_timeout_ms + 1)


func _defeat_checkpoint(session: Fixture.Session) -> String:
	var state := session.host.snapshot()
	var op := session.host.acquire("exploration", state["revision"])
	state["location"] = State.checkpoint_location("start", _bundle)
	session.host.commit(op["base_revision"], op["run_token"], state)
	session.new_screen()
	session.runner.start_random("wild_wisp")
	session.battle_reply("defeat", "load_checkpoint")
	return session.host.snapshot()["checkpoint_id"]


func _autosave_without_readback() -> void:
	var port := AsyncSave.new()
	var session := _start_pending_autosave(port, false)
	_check(session.host.locked() and port.writes[0]["snapshot"] == session.host.snapshot(),
		"Asynchronous save owns the host and captures live commit")
	_save_timeout(session)
	port.respond_to_write(0, {"status": "saved", "generation": 8, "error": null})
	_check(not session.host.locked() and session.saves.size() == 1 and session.saves[0]["status"] == "unconfirmed",
		"Save timeout releases the lock and rejects late completion")
	session.runner.retry_autosave()
	session.runner.retry_autosave()
	_check(port.writes.size() == 1 and port.reads.is_empty() and session.saves.back()["status"] == "unconfirmed",
		"Without a readback adapter, unconfirmed writes are never resent")
	session.runner.shutdown()


func _autosave_lost_success() -> void:
	var port := AsyncSave.new()
	var session := _start_pending_autosave(port)
	var committed := session.host.snapshot()
	port.publish(0)
	_save_timeout(session)
	_check(session.saves.size() == 1 and session.saves[0]["status"] == "saved"
		and session.saves[0]["generation"] == 8 and not session.host.locked(),
		"Readback confirms a successful write whose response was lost")
	_check(port.reads.size() == 1 and port.reads[0]["token"] == port.writes[0]["token"]
		and port.reads[0]["slot"] == port.writes[0]["slot"], "Readback identifies the original slot and write token")
	port.respond_to_write(0, {"status": "saved", "generation": 8, "error": null})
	port.respond_to_write(0, {"status": "saved", "generation": 8, "error": null})
	session.runner.retry_autosave()
	_check(port.writes.size() == 1 and session.saves.size() == 1 and session.host.snapshot() == committed,
		"Confirmed write ignores late and duplicate completion without applying progress again")
	_check(_defeat_checkpoint(session) == "goal", "Confirmed readback advances the actual defeat recovery target")
	session.runner.shutdown()


func _autosave_confirmed_retry() -> void:
	var port := AsyncSave.new()
	port.hold_reads = true
	var session := _start_pending_autosave(port)
	var committed := session.host.snapshot()
	_save_timeout(session)
	session.runner.retry_autosave()
	session.runner.retry_autosave()
	_check(port.writes.size() == 1 and port.reads.size() == 1 and session.host.locked(),
		"Concurrent retry requests cannot write or start another readback")
	port.respond_to_read(0)
	_check(session.saves.size() == 1 and session.saves[0]["status"] == "retryable"
		and port.writes.size() == 1 and not session.host.locked(), "An unchanged pair permits an explicit retry only")
	session.move_to(3.2, 2.2)
	session.runner.retry_autosave()
	session.runner.retry_autosave()
	var before_reply := session.host.snapshot()
	_check(port.writes.size() == 2 and port.writes[1]["snapshot"] == committed
		and port.writes[1]["expected"] == port.writes[0]["expected"]
		and port.writes[1]["token"] != port.writes[0]["token"],
		"Explicit retry writes the same image with the original CAS expectation and a fresh token")
	port.respond_to_write(0, {"status": "saved", "generation": 8, "error": null})
	_check(session.host.locked() and session.saves.size() == 1, "Late original reply cannot complete the retry")
	port.publish(1)
	port.respond_to_write(1, {"status": "saved", "generation": 8, "error": null})
	port.respond_to_write(1, {"status": "saved", "generation": 8, "error": null})
	_check(session.saves.size() == 2 and session.saves.back()["status"] == "saved"
		and session.host.snapshot() == before_reply and before_reply["growth"]["inventory"]["salve"] == 2
		and before_reply["completed_event_ids"].has("clear_lookout") and not session.host.locked(),
		"Save retry leaves committed event, reward, revision and position applied once")
	session.runner.shutdown()


func _autosave_conflict() -> void:
	var port := AsyncSave.new()
	var session := _start_pending_autosave(port)
	var committed := session.host.snapshot()
	port.pair["backup"] = "other writer's backup"
	_save_timeout(session)
	session.runner.retry_autosave()
	port.respond_to_write(0, {"status": "saved", "generation": 8, "error": null})
	_check(port.writes.size() == 1 and port.reads.size() == 1 and session.saves.size() == 1
		and session.saves[0]["status"] == "concurrent_write" and session.host.snapshot() == committed,
		"A changed backup alone is a conflict and closes the pending retry")
	_check(_defeat_checkpoint(session) == "start", "A competing write does not advance the defeat recovery target")
	session.runner.shutdown()


func _autosave_readback_failure() -> void:
	var port := AsyncSave.new()
	port.hold_reads = true
	var session := _start_pending_autosave(port)
	var committed := session.host.snapshot()
	port.respond_to_write(0, {"status": "unconfirmed", "error": PORT_ERROR})
	_check(session.host.locked() and port.reads.size() == 1,
		"An unconfirmed result from SavePort also triggers readback")
	_save_timeout(session)
	_check(not session.host.locked() and session.saves[0]["status"] == "unconfirmed",
		"Readback timeout releases the lock with the write still unconfirmed")
	session.runner.retry_autosave()
	port.publish(0)
	port.respond_to_read(0)
	_check(session.host.locked() and session.saves.size() == 1 and port.reads.size() == 2,
		"Late successful readback cannot settle a newer read")
	port.respond_to_read(1, false)
	_check(not session.host.locked() and session.saves.size() == 2
		and session.saves[1]["status"] == "unconfirmed" and session.host.snapshot() == committed,
		"Readback failure preserves both unknown status and committed play")
	session.runner.retry_autosave()
	port.respond_to_read(2, false)
	_check(port.writes.size() == 1 and port.reads.size() == 3 and session.saves.size() == 3,
		"Repeated unconfirmed results allow read-only retries")
	_check(_defeat_checkpoint(session) == "start", "Unconfirmed readback preserves the last successful recovery point")
	session.runner.shutdown()
