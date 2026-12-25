extends "res://tests/vsl/battle/run.gd"

const RUNNER_PATH := "res://src/game/vsl/event_runner.gd"
const SaveCodec := preload("res://src/data/vsl/save_codec.gd")

var _runner_script: Script


class ObservedHost extends Host:
	var reservations := 0
	var battle_registrations := 0
	var battle_acceptances := 0

	func reserve_encounter(base_revision: int, run_token: String) -> Dictionary:
		reservations += 1
		return super.reserve_encounter(base_revision, run_token)

	func expect_notification(base_revision: int, run_token: String, channel: String, index: int, source: Object) -> Dictionary:
		if channel == "battle":
			battle_registrations += 1
		return super.expect_notification(base_revision, run_token, channel, index, source)

	func accept_notification(base_revision: int, run_token: String, channel: String, index: int, source: Object) -> Dictionary:
		if channel == "battle":
			battle_acceptances += 1
		return super.accept_notification(base_revision, run_token, channel, index, source)


class RecoveryWorld extends Mocks.World:
	var fail_restore_commit := false
	var restore_projections := 0

	func project(map_id: String, state: Dictionary, bundle: Dictionary) -> Dictionary:
		if fail_restore_commit:
			restore_projections += 1
			if restore_projections == 2:
				return {"error": Data.error("test_restore_failed", "test.world", "Inject restore commit projection failure.")}
		return super.project(map_id, state, bundle)


func _run() -> void:
	if not ResourceLoader.exists(RUNNER_PATH):
		printerr("Run in the temporary PR #35 project described in docs/vsl/vsl-002b-03/README.md.")
		quit(2)
		return
	_runner_script = load(RUNNER_PATH)
	var duo := Fixture.load_bundle("duo")
	var losing := Fixture.load_bundle("initial", true)
	var five := Fixture.load_bundle("five")
	_check(duo["error"] == null and losing["error"] == null and five["error"] == null, "Load the real battle catalogs")
	if _failed == 0:
		_random_return(duo["bundle"], "victory")
		_random_return(duo["bundle"], "escaped")
		_fixed_continuation(duo["bundle"])
		_fixed_continuation(five["bundle"], true)
		_retry_and_restore(losing["bundle"])
		_cancellation(duo["bundle"], false)
		_cancellation(duo["bundle"], true)
	await process_frame
	print("VSL EVENT RUNNER BATTLE CONTRACT: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _random_return(bundle: Dictionary, outcome: String) -> void:
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	var before := host.snapshot()
	_check(runner.start_random("wild_wisp"), "EventRunner starts a random encounter")
	var starts: Array = rig["started"]
	if not _check_started(host, starts, 1):
		runner.shutdown()
		return
	var battle: RefCounted = starts[0]["attempt"]["battle"]
	var opening := ["item/salve"] if outcome == "escaped" else ["art/flash", "art/flash"]
	var ending := _play(battle.session, opening, "escape" if outcome == "escaped" else "attack")
	_check(ending.get("outcome") == outcome, "Real random battle reached " + outcome)
	var scene := _mount_result(battle)
	var read: Callable = starts[0]["attempt"]["get_result_view"]
	var view: Dictionary = read.call(starts[0]["request"])
	_check(view.is_empty() == (outcome == "escaped") and host.snapshot() == before,
		"The battle_started reader exposes only the pending victory during result playback")
	var ack_at_commit := []
	host.committed.connect(func(_revision: int, _token: String) -> void: ack_at_commit.append(scene.get("_exit_succeeded")))
	scene._request_exit("return")
	var expected_terminal := "escaped" if outcome == "escaped" else "completed"
	_check(rig["finished"].size() == 1 and rig["finished"][0]["status"] == expected_terminal
		and host.snapshot()["revision"] == before["revision"] + 1 and host.snapshot()["encounter_serial"] == 1,
		"EventRunner commits one random return with the reserved serial")
	_check(ack_at_commit == [false] and scene.get("_exit_succeeded") and scene.is_queued_for_deletion()
		and host.battle_acceptances == 1 and not host.locked(), "Acknowledge and close the random screen after commit")
	_check(runner.battle_exit(_exit(battle, "return", 1), scene)["error"] != null and host.battle_acceptances == 1,
		"Reject replay from a closed random screen")
	runner.shutdown()


func _fixed_continuation(original: Dictionary, reinforce := false) -> void:
	var bundle := _reinforcement_bundle(original) if reinforce else original.duplicate(true)
	bundle["tables"]["events"]["clear_lookout"]["steps"].insert(1, {"kind": "dialogue", "dialogue_id": "hello"})
	Data.freeze(bundle)
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	if reinforce:
		_check(_commit_growth(host, _reinforcement_growth(host)), "Set the fixed battle's reinforcement formation")
	_check(_enter_lookout(host), "Move to the fixed event's map")
	var location := {"map_id": "lookout", "position_cell": [1.5, 1.5], "facing": "east"}
	_check(host.move(location, host.map_entry_token())["error"] == null, "Approach the fixed event trigger")
	var before := host.snapshot()
	var trigger := {"kind": "interact", "map_id": "lookout", "map_entry_token": host.map_entry_token(), "source_id": "guard"}
	_check(runner.start(trigger), "EventRunner starts the fixed battle step")
	var starts: Array = rig["started"]
	if not _check_started(host, starts, 1):
		runner.shutdown()
		return

	var battle: RefCounted = starts[0]["attempt"]["battle"]
	var opening := ["guard"] if reinforce else ["art/flash"]
	var result := _play(battle.session, opening, "art/flash" if reinforce else "attack")
	_check(result.get("outcome") == "victory", "Real fixed battle reached victory")
	if reinforce:
		_check(result.get("party_vitals", {}).get("nagi", {}).get("hp") == 0
			and battle.session.get_snapshot()["active_slots"] == ["sora", "mio", null, null],
			"Both reserves entered the fixed battle after its front line was KO")
	var scene := _mount_result(battle)
	var identity: Dictionary = starts[0]["request"]
	var read: Callable = starts[0]["attempt"]["get_result_view"]
	var view: Dictionary = read.call(identity)
	_check(view.get("kind") == "fixed" and view.get("outcome") == "victory" and host.snapshot() == before,
		"Read the fixed victory while the event still owns its base revision")
	scene._request_exit("return")
	var presentation: Mocks.Presentation = rig["presentation"]
	var token: String = starts[0]["request"]["run_token"]
	_check(presentation.calls.size() == 1 and host.snapshot() == before
		and scene.get("_exit_succeeded") and host.locked(), "Close the fixed screen after staging growth, before the later step and commit")
	presentation.complete(token, 1, "failed", Data.error("test_dialogue_failed", "dialogue", "Inject a post-battle failure."))
	_check(rig["failures"].size() == 1 and rig["finished"].is_empty() and host.snapshot() == before,
		"A post-battle failure keeps the staged candidate and leaves the live state unchanged")
	_check(read.call(identity).is_empty(), "The closed battle screen cannot read the staged event candidate")
	_check(runner.battle_exit(_exit(battle, "return", 2), scene)["error"] != null and host.battle_acceptances == 1,
		"Reject an old fixed exit while the event is paused")
	var replacement := Mocks.Presentation.new()
	_check(runner.retry_step(replacement), "Retry the failed event step with a new presentation source")
	replacement.complete(token, 1)
	var live := host.snapshot()
	_check(rig["finished"].size() == 1 and rig["finished"][0]["status"] == "completed"
		and live["revision"] == before["revision"] + 1 and live["checkpoint_id"] == "goal"
		and live["completed_event_ids"].has("clear_lookout") and live["claimed_reward_ids"].has("fixed:lookout_guard")
		and live["growth"]["members"]["nagi"]["exp"] == 20 and host.reservations == 1 and host.battle_acceptances == 1,
		"EventRunner commits the retained battle, fixed ledger, event reward and arrival together once")
	if not view.is_empty():
		_check(_matches_committed_growth(view, before["growth"], live["growth"]),
			"After presentation retry, the committed growth and equipment still match the displayed rewards")
		_check(_reload_fixed_result(bundle, live, view, before["growth"]),
			"Save envelope and a fresh RunHost restore the displayed rewards and fixed victory ledger")
	if reinforce:
		var returned: Dictionary = live["growth"]
		var loot_id: String = battle.start["battle_id"] + ":equipment:enemy:sentinel"
		var sora: Dictionary = returned["members"]["sora"]
		var mio: Dictionary = returned["members"]["mio"]
		var vitals: Dictionary = result["party_vitals"]
		var first_living_reserve := "sora" if vitals["sora"]["hp"] > 0 else "mio"
		_check(returned["active_slots"] == [null, first_living_reserve, null, "ren"]
			and returned["roster"] == before["growth"]["roster"]
			and returned["members"]["nagi"]["hp"] == 0 and sora["ap"] + mio["ap"] == 6
			and sora["hp"] == vitals["sora"]["hp"] and mio["hp"] == vitals["mio"]["hp"]
			and sora["ap"] == vitals["sora"]["ap"] and mio["ap"] == vitals["mio"]["ap"],
			"Fixed event retries continue with the original promotion and battle vitals")
		_check(returned["equipment_instances"].has(loot_id) and returned["equipment_instances"].has("old_coat")
			and live["claimed_reward_ids"].has("lookout_reward")
			and returned["members"]["sora"]["exp"] == result["rewards"]["character_exp"]["sora"]
			and host.battle_acceptances == 1, "One fixed return grants the battle EXP and loot across a presentation retry")
	runner.shutdown()


func _reload_fixed_result(bundle: Dictionary, live: Dictionary, view: Dictionary, before: Dictionary) -> bool:
	var codec := SaveCodec.new(bundle)
	var encoded := codec.encode(live, 1)
	var loaded := codec.decode(encoded.get("text"))
	if loaded["status"] != "ok":
		return false
	var fresh := _rig(bundle)
	var host: Host = fresh["host"]
	var load_op := host.acquire("load", host.snapshot()["revision"])
	var adopted := host.commit(load_op["base_revision"], load_op["run_token"], loaded["candidate"])
	var restored := host.snapshot()
	return (adopted["error"] == null and restored["growth"] == live["growth"]
		and restored["claimed_reward_ids"] == live["claimed_reward_ids"]
		and _matches_committed_growth(view, before, restored["growth"]))


static func _matches_committed_growth(view: Dictionary, before: Dictionary, after: Dictionary) -> bool:
	for row: Dictionary in view["members"]:
		var unit_id: String = row["unit_id"]
		var instance_id: String = row["lynx_instance_id"]
		var sync_before: int = before["sync"].get(unit_id, {}).get(instance_id, 0)
		var sync_after: int = after["sync"].get(unit_id, {}).get(instance_id, 0)
		if (after["members"][unit_id]["exp"] - before["members"][unit_id]["exp"] != row["exp_gained"]
				or sync_after - sync_before != row["sync_gained"]):
			return false
	for instance_id: String in view["lynxes"]:
		if (after["owned_lynxes"][instance_id]["learning"] - before["owned_lynxes"][instance_id]["learning"]
				!= view["lynxes"][instance_id]["learning_gained"]):
			return false
	for instance_id: String in view["equipment_drops"]:
		if after["equipment_instances"].get(instance_id) != view["equipment_drops"][instance_id]:
			return false
	return true


func _retry_and_restore(bundle: Dictionary) -> void:
	var world := RecoveryWorld.new()
	var rig := _integration_rig(bundle, world)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	var before := host.snapshot()
	_check(runner.start_random("wild_wisp"), "Start a battle that the fixture party loses")
	var starts: Array = rig["started"]
	if not _check_started(host, starts, 1):
		runner.shutdown()
		return
	var first: RefCounted = starts[0]["attempt"]["battle"]
	_check(_play(first.session, [], "guard").get("outcome") == "defeat", "Initial attempt reached defeat")
	var old := _mount_result(first)
	old._request_exit("retry")
	_check(starts.size() == 2 and old.get("_exit_succeeded") and old.is_queued_for_deletion()
		and host.reservations == 1 and host.battle_registrations == 2 and host.battle_acceptances == 1,
		"Retry activates the port's replacement scene with a single new notice and no extra allocation")
	if starts.size() != 2:
		runner.shutdown()
		return
	var retry: RefCounted = starts[1]["attempt"]["battle"]
	_check(retry.start == first.start.merged({"attempt": 2}, true) and retry.seed == first.seed
		and retry.loot_context == first.loot_context and host.snapshot() == before,
		"Retry preserves both seeds, starting party and encounter ID")
	_check(runner.battle_exit(_exit(first, "retry", 2), old)["error"] != null and host.battle_acceptances == 1,
		"Retry invalidates the previous screen and request")
	_check(_play(retry.session, [], "guard").get("outcome") == "defeat", "Retried attempt reached defeat")
	var screen := _mount_result(retry)
	world.fail_restore_commit = true
	screen._request_exit("load_checkpoint")
	_check(rig["finished"].is_empty() and host.snapshot() == before and host.locked()
		and not screen.get("_exit_succeeded") and screen.get("_exit_pending").is_empty()
		and host.battle_registrations == 3 and host.battle_acceptances == 2,
		"Commit-time restore failure returns control to the same defeat screen with one new notice")
	_check(runner.battle_exit(_exit(retry, "load_checkpoint", 1), screen)["error"] != null
		and host.battle_acceptances == 2, "The failed restore request ID cannot be replayed")
	world.fail_restore_commit = false
	var ack_at_commit := []
	host.committed.connect(func(_revision: int, _token: String) -> void: ack_at_commit.append(screen.get("_exit_succeeded")))
	screen._request_exit("load_checkpoint")
	_check(rig["finished"].size() == 1 and rig["finished"][0]["status"] == "restore_requested"
		and not host.locked() and host.snapshot()["growth"] == before["growth"]
		and host.snapshot()["revision"] == before["revision"] + 1
		and ack_at_commit == [false] and screen.get("_exit_succeeded") and host.battle_acceptances == 3,
		"Successful recovery commits the checkpoint before acknowledging the defeat screen")
	runner.shutdown()


func _cancellation(bundle: Dictionary, remove_screen: bool) -> void:
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	var before := host.snapshot()
	_check(runner.start_random("wild_wisp"), "Start a cancellable battle")
	var starts: Array = rig["started"]
	if not _check_started(host, starts, 1):
		runner.shutdown()
		return
	var attempt: RefCounted = starts[0]["attempt"]["battle"]
	var scene: Control = starts[0]["attempt"]["scene"]
	root.add_child(scene)
	if remove_screen:
		root.remove_child(scene)
	else:
		runner.cancel()
	_check(rig["finished"].size() == 1 and rig["finished"][0]["status"] == ("failed" if remove_screen else "cancelled")
		and not host.locked() and host.snapshot() == before
		and rig["port"].finish(_exit(attempt, "return", 1), scene)["error"] != null,
		"Release ownership and invalidate notifications on " + ("screen removal" if remove_screen else "cancel"))
	if remove_screen:
		scene.free()
	runner.shutdown()


func _integration_rig(bundle: Dictionary, world: Mocks.World = null) -> Dictionary:
	var projector := Mocks.World.new() if world == null else world
	var host := ObservedHost.new(bundle, projector)
	var party := Party.new(host, bundle)
	var port := Port.new(host, bundle)
	var presented := Mocks.Presentation.new()
	_check(host.initialize(party)["error"] == null, "Initialize the real RunHost and PartyService")
	var runner: RefCounted = _runner_script.new(host, bundle, party, presented, port, null, projector)
	var started := []
	var finished := []
	var failures := []
	runner.remember_recovery(host.snapshot())
	runner.battle_started.connect(func(request: Dictionary, attempt: Variant) -> void:
		started.append({"request": request, "attempt": attempt}))
	runner.finished.connect(func(reply: Dictionary) -> void: finished.append(reply))
	runner.step_failed.connect(func(error: Dictionary) -> void: failures.append(error))
	return {"host": host, "port": port, "presentation": presented, "runner": runner,
		"started": started, "finished": finished, "failures": failures}


func _check_started(host: ObservedHost, starts: Array, expected: int) -> bool:
	var valid: bool = (starts.size() == expected and host.reservations == 1 and host.battle_registrations == expected
		and starts.back()["attempt"]["scene"] == starts.back()["attempt"]["battle"].scene)
	_check(valid, "EventRunner receives the screen with one allocation and one host notice per attempt")
	return valid


func _mount_result(battle: RefCounted) -> Control:
	var scene: Control = battle.scene
	scene.set("_snapshot", battle.session.get_snapshot())
	root.add_child(scene)
	return scene
