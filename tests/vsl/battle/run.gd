extends SceneTree

const Port := preload("res://src/game/vsl/battle_port.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Launch := preload("res://src/game/vsl/launch.gd")
const Mocks := preload("res://tests/vsl/contracts/mock_ports.gd")
const Fixture := preload("res://tests/vsl/battle/fixture.gd")

class CountingPort extends Port:
	var return_preparations := 0

	func _prepare_return(result: Dictionary) -> Dictionary:
		return_preparations += 1
		return super._prepare_return(result)

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var shared := Loader.load(Launch.FIXTURE_MANIFEST)
	var single := Fixture.load_bundle()
	var duo := Fixture.load_bundle("duo")
	var five := Fixture.load_bundle("five")
	var losing := Fixture.load_bundle("initial", true)
	for loaded in [shared, single, duo, five, losing]:
		_check(loaded["error"] == null, "Load fixture: %s" % [loaded["error"]])
	if _failed == 0:
		_shared_contract(shared["bundle"])
		_party(single["bundle"])
		_begin_validation(duo["bundle"])
		await _victory(_projection_bundle(five["bundle"]))
		_growth_limits(_projection_bundle(five["bundle"]))
		_escape(duo["bundle"])
		_fixed(duo["bundle"])
		_fixed_escape(duo["bundle"])
		_reinforcements(five["bundle"], "victory")
		_reinforcements(five["bundle"], "escaped")
		_reinforcements(five["bundle"], "victory", true)
		_defeat(losing["bundle"])
	await process_frame
	print("VSL BATTLE: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _shared_contract(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var party: Party = rig["party"]
	var mock := Mocks.Party.new()
	var mock_state := mock.prepare_initial("initial", bundle)
	_check(host.snapshot() == State.initial(mock_state["state"], bundle)["value"], "Real initial state matches the shared mock")
	var joined := party.prepare_join(host.snapshot()["growth"], "join_ito", bundle)
	_check(joined["error"] == null and joined["state"]["roster"] == ["nagi", "ito"],
		"Unmodified shared fixture supports joining")
	_check(host.snapshot()["growth"]["roster"] == ["nagi"], "Joining only prepares a growth candidate")


func _party(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var party: Party = rig["party"]
	var host: Host = rig["host"]
	var growth: Dictionary = host.snapshot()["growth"]
	_check(growth["version"] == 2 and growth["revision"] == 0 and growth["active_slots"] == ["nagi", null, null, null]
		and growth["members"]["nagi"]["equipment_slots"]["armor"] == "trail_start"
		and growth["equipment_instances"]["trail_start"]["definition_id"] == "trail_coat",
		"Preset builds a four-slot growth v2 state with equipped instances")
	_check(growth["members"]["nagi"]["hp"] == 20 and growth["members"]["nagi"]["ap"] == 4
		and growth["members"]["nagi"]["exp"] == 0 and growth["owned_lynxes"]["nagi_spark"]["learning"] == 0
		and growth["sync"]["nagi"]["nagi_spark"] == 0 and growth["links"]["nagi"] == "nagi_spark",
		"Initial vitals, EXP, learning and linked pair use the preset and domain defaults")
	_code(party.prepare_initial("join_ito", bundle), "invalid_reference", "Join preset cannot start a run")
	_code(party.prepare_join(growth, "initial", bundle), "invalid_reference", "Initial preset cannot add a member")

	growth["members"]["nagi"]["exp"] = 7
	growth["members"]["nagi"]["learned_art_ids"] = ["flash"]
	growth["members"]["nagi"]["inherited_art_ids"] = ["flash"]
	growth["members"]["nagi"]["protocol_wins"] = {"flash": 1}
	growth["members"]["nagi"]["link_gauge"] = 3
	growth["owned_lynxes"]["nagi_spark"]["learning"] = 9
	growth["sync"]["nagi"]["nagi_spark"] = 5
	var joined := party.prepare_join(growth, "join_ito", bundle)
	_check(joined["error"] == null, "Join a member in an empty battle slot")
	if joined["error"] != null:
		return
	var added: Dictionary = joined["state"]
	_check(added["active_slots"] == ["nagi", "ito", null, null] and added["revision"] == growth["revision"] + 1
		and added["members"]["ito"]["hp"] == 20 and added["members"]["ito"]["ap"] == 4
		and added["links"]["ito"] == "ito_spark", "Join sets vitals and a dedicated Lynx")
	_check(added["members"]["nagi"] == growth["members"]["nagi"]
		and added["owned_lynxes"]["nagi_spark"] == growth["owned_lynxes"]["nagi_spark"]
		and added["links"]["nagi"] == growth["links"]["nagi"] and added["sync"]["nagi"] == growth["sync"]["nagi"],
		"Existing EXP, protocol, inheritance, gauge, link and sync survive join")
	_check(added["equipment_instances"]["trail_start"] == growth["equipment_instances"]["trail_start"]
		and added["members"]["ito"]["equipment_slots"]["armor"] == "trail_join"
		and added["inventory"]["salve"] == growth["inventory"]["salve"] + 2,
		"Joining preserves equipped instances and adds inventories")
	var reserve := party.prepare_join(added, "join_mio", bundle)
	_check(reserve["error"] == null and reserve["state"]["roster"] == ["nagi", "ito", "mio"]
		and reserve["state"]["active_slots"] == added["active_slots"], "A reserve joins without taking a slot")

	_code(party.prepare_join(added, "join_ito", bundle), "duplicate_id", "Reject a duplicate person")
	var conflict := growth.duplicate(true)
	conflict["active_slots"] = [null, "nagi", null, null]
	_code(party.prepare_join(conflict, "join_ito", bundle), "slot_occupied", "Reject an occupied slot")
	conflict = growth.duplicate(true)
	conflict["owned_lynxes"]["ito_spark"] = conflict["owned_lynxes"]["nagi_spark"].duplicate()
	_code(party.prepare_join(conflict, "join_ito", bundle), "duplicate_id", "Reject a duplicate Lynx instance")
	conflict = growth.duplicate(true)
	conflict["equipment_instances"]["trail_join"] = conflict["equipment_instances"]["trail_start"].duplicate()
	_code(party.prepare_join(conflict, "join_ito", bundle), "duplicate_id", "Reject a duplicate equipment instance")
	conflict = growth.duplicate(true)
	conflict["members"]["nagi"]["hp"] = 0
	_code(party.prepare_join(conflict, "join_mio", bundle), "invalid_state", "Reject a party with nobody alive in battle slots")
	conflict = growth.duplicate(true)
	conflict["inventory"]["salve"] = Data.MAX_INT
	_code(party.prepare_join(conflict, "join_ito", bundle), "invalid_state", "Reject overflow in the merged inventory")
	for field: String in ["hp", "ap"]:
		var bad_bundle := bundle.duplicate(true)
		bad_bundle["tables"]["party_presets"]["join_mio"]["members"][0][field] = 999
		_code(party.prepare_join(growth, "join_mio", bad_bundle), "invalid_state", "Validate join %s bounds" % field)
	var unowned := bundle.duplicate(true)
	unowned["tables"]["party_presets"]["join_mio"]["members"][0]["equipment_slots"]["armor"] = "missing"
	_code(party.prepare_join(growth, "join_mio", unowned), "invalid_state", "Validate ownership of joined equipment")
	_check(host.snapshot()["growth"]["members"]["nagi"]["exp"] == 0, "Join preparation leaves the host unchanged")
	_check(_commit_growth(host, reserve["state"]), "Event owner commits the join candidate")
	_growth_edits(rig)


func _growth_edits(rig: Dictionary) -> void:
	var party: Party = rig["party"]
	var host: Host = rig["host"]
	var view := party.get_view()
	var command := _choice(view, "set_slot", "mio")
	var positioned := party.submit(command)
	_check(positioned["ok"] and "mio" in host.snapshot()["growth"]["active_slots"], "Submit a valid formation change")
	_code(party.submit(command), "stale_revision", "Reject a command with the old growth revision")
	view = positioned["view"]
	var linked := party.submit(_choice(view, "swap_link", "nagi", "ito_spark"))
	_check(linked["ok"] and host.snapshot()["growth"]["links"]["nagi"] == "ito_spark"
		and host.snapshot()["growth"]["links"]["ito"] == "nagi_spark", "Submit an exclusive two-member link swap")
	view = linked["view"]
	var changed := party.submit(_command(view, {"action": "set_equipment", "unit_id": "ito",
		"slot_id": "armor", "instance_id": null}))
	_check(changed["ok"] and host.snapshot()["growth"]["members"]["ito"]["equipment_slots"]["armor"] == null,
		"Submit a valid equipment change through GrowthDomain")
	var inherited := party.submit(_command(changed["view"], {"action": "set_inherited", "option_id": null,
		"unit_id": "nagi", "inherited_art_ids": []}))
	_check(inherited["ok"] and host.snapshot()["growth"]["members"]["nagi"]["inherited_art_ids"].is_empty(),
		"Submit an arts management change")
	view = inherited["view"]
	command = _choice(view, "clear_slot", null)
	_code(party.submit(command.merged({"option_id": "invalid"}, true)), "invalid_growth_command", "Reject a fabricated growth option")
	var before := host.snapshot()
	var no_change := party.submit(_command(view, {"action": "set_equipment", "unit_id": "ito",
		"slot_id": "armor", "instance_id": null}))
	_check(no_change["ok"] and host.snapshot() == before, "A no-op leaves both revisions unchanged")
	party.close_view()
	_code(party.submit(command), "stale_view", "Reject a command for a closed view")
	view = party.get_view()
	command = _choice(view, "clear_slot", null)
	for owner: String in ["battle", "event", "save"]:
		var op := host.acquire(owner, before["revision"])
		_check(not party.get_view()["editable"], "Growth view is read-only during %s ownership" % owner)
		_code(party.submit(command), "operation_locked", "Reject edits during %s ownership" % owner)
		host.release(op["base_revision"], op["run_token"])
	_check(host.snapshot() == before, "Locked edits leave the live party unchanged")


func _begin_validation(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	var locked := _request(rig)
	var request: Dictionary = locked["request"]
	var growth: Dictionary = locked["state"]["growth"]

	var mismatches := [
		["encounter_id", "missing", "invalid_reference"],
		["formation_id", "gate_sentinel", "invalid_reference"],
		["base_revision", 17, "revision_mismatch"],
		["growth_revision", 9, "revision_mismatch"],
		["fixed_placement_id", "bogus", "invalid_encounter_request"],
		["kind", "boss", "invalid_encounter_request"],
		["kind", "fixed", "owner_token_mismatch"],
		["attempt", 2, "invalid_encounter_request"],
		["battle_seed", 2.5, "invalid_encounter_request"],
		["loot_seed", 4294967296, "invalid_encounter_request"],
		["battle_id", "encounter-5", "invalid_encounter_request"],
		["run_token", "vsl:battle:0:1", "owner_token_mismatch"],
		["origin", request["origin"].merged({"position_cell": [3, 1]}, true), "invalid_encounter_request"],
		["origin", request["origin"].merged({"position_cell": [1, 0]}, true), "invalid_encounter_request"],
	]
	for row: Array in mismatches:
		_code(port.begin(request.merged({row[0]: row[1]}, true), growth, bundle), row[2],
			"Reject invalid %s" % row[0])
	_code(port.begin(request, growth, bundle.duplicate(true)), "invalid_reference", "Reject a different ContentBundle")
	var tampered := growth.duplicate(true)
	tampered["members"]["nagi"]["hp"] -= 1
	_code(port.begin(request, tampered, bundle), "revision_mismatch", "Random battle rejects an edited live copy")

	var started := port.begin(request, growth, bundle)
	_check(started["error"] == null, "Start a two-member random encounter")
	if started["error"] != null:
		return
	var attempt: RefCounted = started["attempt"]["battle"]
	var scene: Control = attempt.scene
	var snap: Dictionary = attempt.session.get_snapshot()
	_check(snap["active_slots"] == ["nagi", "ito", null, null] and snap["lynx"]["version"] == 1
		and attempt.seed == request["battle_seed"] and attempt.loot_context["loot_seed"] == request["loot_seed"],
		"BattleSession receives Lynx profiles and distinct seeds")
	_code(host.commit(request["base_revision"], request["run_token"], host.snapshot()), "operation_locked",
		"An active battle notification blocks early RunState commits")
	_code(port.finish(_exit(attempt, "return", 1), scene), "invalid_battle_result", "A live session has no exit result")
	_code(port.finish(_exit(attempt, "return", 1), scene), "stale_notification", "Reject a repeated request number")
	host.release(request["base_revision"], request["run_token"])
	_code(port.finish(_exit(attempt, "return", 2), scene), "stale_notification", "Reject a screen after its owner closes")
	var next := _request(rig)
	_code(port.begin(next["request"].merged({"battle_id": request["battle_id"]}, true), growth, bundle),
		"invalid_encounter_request", "A closed operation's reservation cannot be reused")
	_release(rig, next["request"])
	var live := host.snapshot()
	var operation := host.acquire("battle", live["revision"])
	var direct := host.reserve_encounter(operation["base_revision"], operation["run_token"])
	var bypass := request.merged({"run_token": operation["run_token"], "battle_id": direct["battle_id"]}, true)
	_code(port.begin(bypass, live["growth"], bundle), "owner_token_mismatch",
		"An ID obtained by bypassing the port has no receipt for the current owner")
	host.release(operation["base_revision"], operation["run_token"])


func _victory(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var port: CountingPort = rig["port"]
	var notices := []
	port.result_ready.connect(func(view: Dictionary, source: Control) -> void: notices.append([view, source]))
	var run := _begin(rig)
	if run.is_empty():
		return
	var attempt: RefCounted = run["attempt"]
	var scene: Control = attempt.scene
	var read: Callable = run["get_result_view"]
	var identity: Dictionary = run["request"]
	var starting: Dictionary = run["state"]["growth"].duplicate(true)
	_check(read.call(identity).is_empty() and port.return_preparations == 0, "A live battle has no victory projection")
	var snap: Dictionary = attempt.session.get_snapshot()
	_check(snap["active_slots"] == ["nagi", "ito", "sora", "ren"] and snap["units"]["sora"]["ko"]
		and snap["reserve_ids"] == ["mio"], "Start with four battle slots, one KO and one reserve")
	_check(attempt.lynx["context"]["party_by_unit"]["nagi"]["art_ids"].has("flash"), "Snapshot the starting native art")
	var result := _play(attempt.session, ["item/salve", "art/flash"], "attack")
	_check(result.get("outcome") == "victory", "Play a real victory using an item and an AP-cost art")
	if result.get("outcome") != "victory":
		_release(rig, run["request"])
		return

	var view: Dictionary = read.call(identity)
	_check(port.return_preparations == 1 and is_same(view, read.call(identity)) and not view.is_empty()
		and host.snapshot() == run["state"], "The terminal advance alone prepares one view without applying the return")
	if view.is_empty():
		_release(rig, identity)
		return
	await process_frame
	_check(notices.size() == 1 and is_same(notices[0][0], view) and notices[0][1] == scene,
		"Emit the current view once for the matching screen")
	_check(view.is_read_only() and view["members"].is_read_only() and view["members"][0]["pair_id"].is_read_only()
		and view["members"][0]["stat_changes"][0].is_read_only()
		and view["lynxes"]["mio_spark"].is_read_only() and view["equipment_drops"].values()[0]["affixes"].is_read_only(),
		"Every nested display collection is read-only")
	var rows: Array = view["members"]
	var grew := rows.all(func(row: Dictionary) -> bool:
		return (row["level_before"] == 1 and row["level_after"] == 2
			and row["exp_gained"] == 36 and row["sync_gained"] == 3)
	)
	_check(rows.map(func(row: Dictionary) -> String: return row["unit_id"]) == starting["roster"]
		and grew, "Project simultaneous growth in roster order")
	_check(rows[4]["standby"] and rows[4]["character_id"] == "mio" and rows[4]["lynx_instance_id"] == "mio_spark"
		and rows[4]["pair_id"] == {"unit_id": "mio", "lynx_instance_id": "mio_spark"}
		and view["lynxes"]["mio_spark"] == {"lynx_instance_id": "mio_spark", "species_id": "spark",
			"learning_gained": 3, "version_before": 0, "version_after": 1}, "Include the standby member and its actual Lynx growth")
	_check(rows[0]["stat_changes"] == [{"stat": "max_hp", "before": 44, "after": 45},
		{"stat": "physical_defense", "before": 15, "after": 17}], "Project only changed stats from the approved battle stat list")
	for stale in [{"battle_id": "older"}, {"attempt": 2}, {"run_token": "older"}, {"base_revision": -1}, {}]:
		var wrong: Dictionary = identity.merged(stale, true) if not stale.is_empty() else stale
		_check(read.call(wrong).is_empty(), "Reject an old or missing display identity: %s" % [stale])
	var other := Control.new()
	_check(port.get_result_view(identity, other).is_empty(), "Reject display reads from another screen")
	_code(port.finish(_exit(attempt, "return", 1), other), "stale_notification", "Reject a different sender")
	other.free()
	var exit := _exit(attempt, "return", 1)
	_code(port.finish(exit.merged({"battle_id": "other"}, true), scene), "stale_notification", "Reject an old battle ID")
	_code(port.finish(exit.merged({"run_token": "other"}, true), scene), "stale_notification", "Reject an incorrect exit token")
	_code(port.finish(exit.merged({"base_revision": -1}, true), scene), "stale_notification", "Reject an incorrect exit revision")
	run["state"]["growth"]["members"]["nagi"]["exp"] = 100
	attempt.start["inventory"]["salve"] = 98
	var transition := port.finish(exit.merged({"outcome": "defeat", "rewards": {"nagi": 99999}}, true), scene)
	_check(transition["error"] == null and transition.get("status") == "victory", "Use the canonical result instead of UI rewards")
	if transition["error"] != null:
		_release(rig, run["request"])
		return
	var growth: Dictionary = transition["candidate"]["state"]
	var drops: Dictionary = transition["candidate"]["equipment_drops"]
	_check(is_same(view["equipment_drops"], drops), "Display and return share the exact generated loot instances")
	_check(host.snapshot()["growth"] == starting, "Return preparation has no live side effect")
	_check(growth["active_slots"] == starting["active_slots"], "Living front-line members keep their existing slots")
	_check(growth["inventory"]["salve"] == starting["inventory"]["salve"] - 1
		and growth["members"]["ito"]["ap"] == result["party_vitals"]["ito"]["ap"]
		and growth["members"]["nagi"]["hp"] == result["party_vitals"]["nagi"]["hp"]
		and growth["members"]["ito"]["ap"] == 2, "Preserve spent AP, consumables and result HP")
	_check(growth["members"]["mio"]["exp"] == 36 and growth["members"]["nagi"]["exp"] == 36
		and growth["members"]["sora"]["exp"] == 36, "Award roster EXP equally to active, KO and reserve members")
	_check(growth["owned_lynxes"]["mio_spark"]["learning"] > 0 and growth["sync"]["mio"]["mio_spark"] > 0
		and "flash" in growth["members"]["nagi"]["learned_art_ids"],
		"Persist Lynx learning, named pair sync and native-art protocol learning")
	var prefix: String = run["request"]["battle_id"]
	_check(drops.size() == 3 and drops.has(prefix + ":equipment:map:glade")
		and drops.has(prefix + ":equipment:enemy:wisp") and drops.has(prefix + ":equipment:enemy:sentinel"),
		"Roll once for the map and once per distinct enemy definition")
	_code(port.finish(_exit(attempt, "return", 2), scene), "operation_locked", "Reject a concurrent exit while applying the first")
	_code(port.complete_exit(exit, scene), "invalid_commit", "Reject a success acknowledgement before host commit")

	var before := host.snapshot()
	var world: Mocks.World = rig["world"]
	world.failure = Data.error("test_projection_failed", "test.world", "Fixture projection failure.")
	var candidate := before.merged({"growth": growth, "encounter_serial": transition["encounter_serial"]}, true)
	var rejected := host.commit(transition["base_revision"], transition["run_token"], candidate)
	_check(rejected["error"] != null and port.complete_exit(exit, scene, rejected["error"])["error"] == null,
		"A failed projection permits another exit")
	_check(host.snapshot() == before, "Failed return projection leaves the live state intact")
	_code(port.finish(exit, scene), "stale_notification", "A failed return cannot replay the same request ID")
	world.failure = null
	exit = _exit(attempt, "return", 2)
	var prepared := port.finish(exit, scene)
	_check(is_same(prepared.get("candidate"), transition["candidate"]) and is_same(read.call(identity), view)
		and port.return_preparations == 1, "A fresh exit reuses the original candidate and view after a commit failure")
	_check(host.commit(transition["base_revision"], transition["run_token"], candidate)["error"] == null
		and port.complete_exit(exit, scene)["error"] == null, "Commit and acknowledge victory exactly once")
	_code(port.finish(_exit(attempt, "return", 3), scene), "stale_notification", "Reject another request after adoption")
	_check(read.call(identity).is_empty(), "The display identity expires after adoption")
	var committed := host.snapshot()
	var save := Mocks.Save.new()
	save.save_reply = {"status": "save_unavailable", "error": Data.error("save_unavailable", "slot", "Fixture save failure.")}
	var op := host.acquire("save", committed["revision"])
	var failed := save.save("auto", committed, null, op["run_token"])
	host.release(op["base_revision"], op["run_token"])
	_check(failed["status"] == "save_unavailable" and host.snapshot() == committed and save.calls.size() == 1,
		"A failed save preserves the already-committed victory and does not replay rewards")

	save.save_reply = {"status": "saved", "generation": 2, "error": null}
	op = host.acquire("save", committed["revision"])
	_check(save.save("auto", committed, null, op["run_token"])["status"] == "saved"
		and save.calls[0]["captured"] == save.calls[1]["captured"] and host.snapshot() == committed,
		"Save retries persist the same captured snapshot without another victory")
	host.release(op["base_revision"], op["run_token"])
	await process_frame
	_check(not is_instance_valid(scene) and read.call(identity).is_empty(),
		"A retained reader is safe after the result screen is freed")

	var replay := _replay_victory(bundle, false, 420, 44)
	_check(replay.get("result") == result and replay.get("candidate") == transition["candidate"],
		"Same battle and loot seeds reproduce result, drops and instance IDs")
	var other_loot := _replay_victory(bundle, false, 420, 45)
	_check(other_loot.get("result") == result and other_loot.get("candidate", {}).get("equipment_drops", {}).keys() == drops.keys()
		and other_loot.get("candidate", {}).get("equipment_drops") != drops, "Loot seed changes affixes independently of battle rolls")
	var restored := _replay_victory(bundle, true, 420, 44)
	var recovered: Dictionary = restored.get("candidate", {}).get("state", {})
	_check(not recovered.is_empty() and recovered["members"]["nagi"]["hp"] == 45
		and recovered["members"]["nagi"]["ap"] == 10 and recovered["members"]["sora"]["hp"] > 0
		and recovered["inventory"] == growth["inventory"], "The recovery switch replenishes vitals and preserves item use")


func _growth_limits(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var growth: Dictionary = host.snapshot()["growth"]
	growth["members"]["ren"]["exp"] = 10
	growth["owned_lynxes"]["ren_spark"]["learning"] = 5
	growth["owned_lynxes"]["unlinked_spark"] = {"species_id": "spark", "learning": 0, "evolution_id": null}
	growth["sync"]["ren"] = {"ren_spark": 99}
	growth["revision"] += 1
	_check(_commit_growth(host, growth), "Seed max level and version, near-cap sync and an unlinked Lynx")
	var run := _begin(rig)
	if run.is_empty():
		return
	var attempt: RefCounted = run["attempt"]
	_check(_play(attempt.session, [], "attack").get("outcome") == "victory", "Win with a max-level member")
	var view: Dictionary = run["get_result_view"].call(run["request"])
	if not view.is_empty():
		var member: Dictionary = view["members"][3]
		var lynx: Dictionary = view["lynxes"]["ren_spark"]
		_check(member["unit_id"] == "ren" and member["level_before"] == 2 and member["level_after"] == 2
			and member["exp_gained"] == 36 and member["stat_changes"].is_empty() and member["sync_gained"] == 1,
			"A max-level member still gains actual EXP and only the remaining sync to the cap")
		_check(lynx["version_before"] == 1 and lynx["version_after"] == 1 and lynx["learning_gained"] == 3
			and view["lynxes"]["unlinked_spark"]["learning_gained"] == 3,
			"Max-version and unlinked Lynxes retain their actual learning increments")
	else:
		_check(false, "A victory projection exists for max-level growth")
	var request: Dictionary = run["request"]
	var port: CountingPort = rig["port"]
	_check(port.finish(_exit(attempt, "return", 1), attempt.scene).get("status") == "victory"
		and host.release(request["base_revision"], request["run_token"])["error"] == null
		and run["get_result_view"].call(request).is_empty(),
		"Closing ownership invalidates a pending display even at the same revision")
	port.cancel(request["run_token"])


static func _projection_bundle(source: Dictionary) -> Dictionary:
	var bundle := source.duplicate(true)
	var growth: Dictionary = bundle["catalogs"]["growth"]
	growth["stages"].append({"min_learning": 3, "inherit_capacity": 2})
	growth["species"]["spark"]["stage_modifiers"].append({"physical_defense": 2})
	Data.freeze(bundle)
	return bundle


func _replay_victory(bundle: Dictionary, recovery: bool, battle_seed: int, loot_seed: int) -> Dictionary:
	var rig := _rig(bundle, recovery)
	var run := _begin(rig, "random", battle_seed, loot_seed)
	if run.is_empty():
		return {}
	var attempt: RefCounted = run["attempt"]
	var result := _play(attempt.session, ["item/salve", "art/flash"], "attack")
	var transition: Dictionary = rig["port"].finish(_exit(attempt, "return", 1), attempt.scene)
	_release(rig, run["request"])
	return {"candidate": transition.get("candidate"), "result": result}


func _escape(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var run := _begin(rig)
	if run.is_empty():
		return
	var attempt: RefCounted = run["attempt"]
	var first := run["state"]["growth"] as Dictionary
	var result := _play(attempt.session, ["item/salve", "art/flash", "guard"], "escape")
	_check(result.get("outcome") == "escaped", "Play a real escape after using AP, a consumable and guard")
	_check(run["get_result_view"].call(run["request"]).is_empty() and rig["port"].return_preparations == 0,
		"Escape has no victory view or eager reward preparation")
	var escaped: Dictionary = rig["port"].finish(_exit(attempt, "return", 1), attempt.scene)
	_check(escaped.get("status") == "escaped" and escaped["candidate"]["equipment_drops"].is_empty(),
		"Escape produces no loot")
	if escaped.get("status") == "escaped":
		var growth: Dictionary = escaped["candidate"]["state"]
		_check(growth["members"]["nagi"]["exp"] == first["members"]["nagi"]["exp"]
			and growth["owned_lynxes"] == first["owned_lynxes"] and growth["sync"] == first["sync"],
			"Escape gives no EXP, learning or sync")
		_check(growth["inventory"]["salve"] == first["inventory"]["salve"] - 1
			and growth["members"]["nagi"]["hp"] == result["party_vitals"]["nagi"]["hp"]
			and growth["members"]["nagi"]["ap"] == result["party_vitals"]["nagi"]["ap"]
			and growth["members"]["nagi"]["link_gauge"] > 0, "Escape preserves HP, AP, items and earned gauge")
	_release(rig, run["request"])


func _fixed(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	_check(_enter_lookout(host), "Reach the fixed encounter map")
	var random := _request(rig)
	_code(port.begin(random["request"], random["state"]["growth"], bundle), "invalid_reference",
		"Random encounter must belong to the departure map's table")
	_release(rig, random["request"])

	var locked := _request(rig, "fixed")
	var request: Dictionary = locked["request"]
	var before: Dictionary = locked["state"]
	var growth: Dictionary = before["growth"]
	var missing := request.duplicate(true)
	missing.erase("fixed_placement_id")
	_code(port.begin(missing, growth, bundle), "invalid_reference", "Fixed encounter requires a placement ID")
	_code(port.begin(request.merged({"fixed_placement_id": "guard"}, true), growth, bundle),
		"invalid_reference", "Reject the wrong fixed placement ID")
	var frozen_growth := growth.duplicate(true)
	frozen_growth["revision"] += 1
	frozen_growth["inventory"]["salve"] += 1
	request["growth_revision"] += 1
	var started := port.begin(request, frozen_growth, bundle)
	_check(started["error"] == null, "Start a fixed battle from the event's uncommitted growth")
	if started["error"] != null:
		_release(rig, request)
		return
	var attempt: RefCounted = started["attempt"]["battle"]
	var scene: Control = attempt.scene
	var snap := _next_command(attempt.session)
	var escape: Dictionary = _option(snap, "escape")
	_check(not escape["enabled"] and escape["reason"] == "escape_forbidden", "Formation disables escape in the actual session")
	var result := _play(attempt.session, ["art/flash"], "attack")
	_check(result.get("outcome") == "victory", "Play the fixture's fixed battle through victory")
	if result.get("outcome") != "victory":
		_release(rig, request)
		return
	# Inject invalid domain outputs at the result boundary. Normal cases use a real session result.
	attempt.session._session.set("_result", result.merged({"outcome": "escaped"}, true))
	_code(port.finish(_exit(attempt, "return", 1), scene), "escape_forbidden", "Reject an escaped result in a fixed no-escape battle")
	var invalid := result.duplicate(true)
	invalid["inventory"]["salve"] += 1
	attempt.session._session.set("_result", invalid)
	_code(port.finish(_exit(attempt, "return", 2), scene), "result_apply_failed", "Reject an invalid canonical result")
	attempt.session._session.set("_result", result)
	var exit := _exit(attempt, "return", 3)
	var transition := port.finish(exit, scene)
	_check(transition.get("status") == "victory" and transition["fixed_placement_id"] == "lookout_guard",
		"Return fixed victory as an event candidate")
	if transition.get("status") != "victory":
		_release(rig, request)
		return
	_check(transition["candidate"]["state"]["inventory"]["salve"] == growth["inventory"]["salve"] + 1
		and transition["candidate"]["state"]["revision"] > frozen_growth["revision"],
		"Fixed victory starts from the event copy")
	_check(port.complete_exit(exit, scene)["error"] == null and host.snapshot() == before and host.locked(),
		"Close the fixed battle screen while leaving the live run untouched")
	_code(port.begin(request, frozen_growth, bundle), "stale_notification", "Fixed battle cannot restart on the same reservation")

	var presentation := Mocks.Presentation.new()
	var received := []
	presentation.finished.connect(func(reply: Dictionary) -> void: received.append(reply))
	var candidate := before.duplicate(true)
	candidate["growth"] = transition["candidate"]["state"]
	candidate["encounter_serial"] = transition["encounter_serial"]
	var presentation_token: String = transition["run_token"]
	var started_notice := host.expect_notification(before["revision"], presentation_token, "presentation", 1, presentation)
	presentation.play({"kind": "play_effect"}, presentation_token, 1)
	presentation.complete(presentation_token, 1, "failed", Data.error("test_fx_failed", "test.fx", "Fixture effect failure."))
	_check(started_notice["error"] == null
		and host.accept_presentation_reply(before["revision"], received[0], presentation)["error"] == null
		and host.snapshot() == before and candidate["growth"] == transition["candidate"]["state"],
		"Failed post-battle presentation preserves the staged victory rather than applying it early")
	_code(port.finish(_exit(attempt, "return", 4), scene), "stale_notification", "Post-battle failure cannot reapply the fixed result")
	var retry_presentation := Mocks.Presentation.new()
	_check(host.expect_notification(before["revision"], presentation_token, "presentation", 1, retry_presentation)["error"] == null
		and host.accept_presentation_reply(before["revision"], {"status": "done", "run_token": presentation_token,
			"step_index": 1, "error": null}, retry_presentation)["error"] == null,
		"Retry the failed presentation with a new source")
	candidate["completed_event_ids"]["clear_lookout"] = true
	candidate["claimed_reward_ids"]["fixed:lookout_guard"] = true
	candidate["claimed_reward_ids"]["lookout_reward"] = true
	_check(host.commit(before["revision"], presentation_token, candidate)["error"] == null
		and host.snapshot()["growth"] == candidate["growth"],
		"Apply the retained result with event completion and reward ledger in one commit")
	var revisit := _request(rig, "fixed")
	_code(port.begin(revisit["request"], host.snapshot()["growth"], bundle), "invalid_reference", "Reject an already-cleared fixed battle")
	_release(rig, revisit["request"])


func _fixed_escape(common: Dictionary) -> void:
	var bundle := common.duplicate(true)
	bundle["catalogs"]["battle"]["formations"]["gate_sentinel"]["escape_allowed"] = true
	Data.freeze(bundle)
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	_check(_enter_lookout(host), "Reach the escapable fixed encounter")
	var run := _begin(rig, "fixed")
	if run.is_empty():
		return
	var attempt: RefCounted = run["attempt"]
	var scene: Control = attempt.scene
	var result := _play(attempt.session, ["item/salve"], "escape")
	_check(result.get("outcome") == "escaped", "A fixed formation can explicitly permit escape")
	var exit := _exit(attempt, "return", 1)
	var transition := port.finish(exit, scene)
	_check(transition.get("status") == "escaped" and transition["outcome"] == "escaped",
		"Fixed escape returns a separate event candidate")
	_code(port.complete_exit(exit, scene), "invalid_commit", "Fixed escape must commit before the screen is acknowledged")
	if transition.get("status") == "escaped":
		var state := host.snapshot()
		state["growth"] = transition["candidate"]["state"]
		_check(host.commit(transition["base_revision"], transition["run_token"], state)["error"] == null
			and port.complete_exit(exit, scene)["error"] == null
			and host.snapshot()["growth"]["inventory"]["salve"] == run["state"]["growth"]["inventory"]["salve"] - 1
			and host.snapshot()["claimed_reward_ids"].is_empty() and host.snapshot()["completed_event_ids"].is_empty(),
			"Commit fixed escape from the event's original copy without completing the event")
	else:
		_release(rig, run["request"])


func _reinforcements(common: Dictionary, outcome: String, recover := false) -> void:
	var bundle := _reinforcement_bundle(common)
	Data.freeze(bundle)
	var rig := _rig(bundle, recover)
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	_check(_commit_growth(host, _reinforcement_growth(host)), "Prepare two occupied front slots, two empty slots and several reserves")
	var run := _begin(rig)
	if run.is_empty():
		return
	var attempt: RefCounted = run["attempt"]
	var before: Dictionary = run["state"]
	var growth: Dictionary = before["growth"]
	var opening := ["guard", "item/salve"] if outcome == "escaped" else ["guard"]
	var result := _play(attempt.session, opening, "escape" if outcome == "escaped" else "art/flash")
	_check(result.get("outcome") == outcome and result["party_vitals"]["nagi"]["hp"] == 0
		and result["party_vitals"]["ren"]["hp"] == 0 and result["party_vitals"]["ito"]["hp"] == 0
		and result["party_vitals"]["sora"]["hp"] > 0 and result["party_vitals"]["mio"]["hp"] > 0,
		"Real %s after the last starting front-line unit is KO and both living reserves reinforce" % outcome)
	if result.get("outcome") != outcome:
		_release(rig, run["request"])
		return
	_check(attempt.session.get_snapshot()["active_slots"] == ["sora", "mio", null, null]
		and not result.has("active_slots"), "The session exposes temporary reinforcements separately from BattleResult")

	var catalogs: Dictionary = bundle["catalogs"]
	var party := Port.LynxParty.prepare_start(growth, catalogs["growth"], catalogs["battle"], Port.Growth,
		attempt.start["formation_id"], attempt.start["battle_id"])
	var raw := Port.Growth.prepare_battle_return(growth, catalogs["growth"], catalogs["battle"],
		attempt.start, party["context"], party["recipients"], result, attempt.loot_context, recover)
	_check(raw["error"] == null and raw["state"]["active_slots"] == growth["active_slots"],
		"The existing GrowthDomain return retains the starting slots")
	if not recover:
		var unreinforced := State.validate(before.merged({"growth": raw["state"]}, true), bundle)
		var invalid_slots: Variant = unreinforced["error"]
		_check(invalid_slots != null and invalid_slots["path"] == "state.growth.active_slots",
			"RunState still rejects a return with no living front-line member before reinforcement")

	var exit := _exit(attempt, "return", 1)
	var retry_commit := outcome == "victory" and not recover
	if retry_commit:
		var invalid := result.duplicate(true)
		for id: String in growth["roster"]:
			invalid["party_vitals"][id]["hp"] = 0
		attempt.session._session.set("_result", invalid)
		_code(port.finish(exit, attempt.scene), "result_apply_failed", "Reject an all-KO return despite a nominal victory")
		_check(host.snapshot() == before, "The rejected all-KO return leaves the live run intact")
		attempt.session._session.set("_result", result)
		exit["request_id"] += 1

	var transition := port.finish(exit, attempt.scene)
	_check(transition["error"] == null and transition.get("status") == outcome, "Prepare reinforcement return: " + outcome)
	if transition["error"] != null:
		_release(rig, run["request"])
		return
	var returned: Dictionary = transition["candidate"]["state"]
	var expected: Dictionary = raw["state"].duplicate(true)
	if recover:
		_check(returned["members"]["nagi"]["hp"] > 0 and returned["active_slots"] == growth["active_slots"],
			"Victory recovery revives the existing front line before the reinforcement decision")
	else:
		expected["active_slots"] = [null, "sora", null, "ren"]
		_check(returned["active_slots"] == expected["active_slots"],
			"Skip the KO reserve, pick the first living reserve by roster order, and replace only the earliest KO slot")
	_check(returned == expected and transition["candidate"]["equipment_drops"] == raw["equipment_drops"]
		and returned["revision"] == growth["revision"] + 1,
		"Reinforcement changes only formation and preserves GrowthDomain vitals, rewards, inventory, equipment and revision")
	_check(host.snapshot() == before, "Leave the live run unchanged until the host commits the reinforced candidate")
	if outcome == "escaped":
		_check(result["rewards"]["character_exp"].is_empty() and returned["members"]["sora"]["exp"] == growth["members"]["sora"]["exp"]
			and returned["equipment_instances"] == growth["equipment_instances"] and raw["equipment_drops"].is_empty(),
			"Reinforced escape preserves equipment and grants no EXP or loot")

	var candidate := before.merged({"growth": returned}, true)
	var base_revision: int = transition["base_revision"]
	var token: String = transition["run_token"]
	if retry_commit:
		var world: Mocks.World = rig["world"]
		world.failure = Data.error("test_projection_failed", "test.world", "Fixture projection failure.")
		var rejected := host.commit(base_revision, token, candidate)
		_check(rejected["error"] != null and host.snapshot() == before
			and port.complete_exit(exit, attempt.scene, rejected["error"])["error"] == null,
			"A failed reinforced return commit preserves the live run and allows retry")
		_code(port.finish(exit, attempt.scene), "stale_notification", "Reject replay of the failed commit's exit request")
		world.failure = null
		exit["request_id"] += 1
		var retried := port.finish(exit, attempt.scene)
		_check(is_same(retried.get("candidate"), transition["candidate"]), "A fresh exit reuses the replacement, EXP and loot")

	_check(host.commit(base_revision, token, candidate)["error"] == null
		and port.complete_exit(exit, attempt.scene)["error"] == null
		and host.snapshot()["growth"] == expected and host.snapshot()["revision"] == before["revision"] + 1,
		"Commit the return and the formation together exactly once")
	_code(port.finish(exit, attempt.scene), "stale_notification", "Reject replay after the reinforced return committed")
	if retry_commit:
		var saved_growth: Variant = JSON.parse_string(JSON.stringify(host.snapshot()["growth"]))
		var decoded := Port.Growth.validate_state(saved_growth, catalogs["growth"], catalogs["battle"])
		_check(decoded["error"] == null and decoded["state"] == expected,
			"The reinforced formation round-trips in the existing growth v2 JSON format")
		var next := _begin(rig)
		if not next.is_empty():
			var snapshot: Dictionary = next["attempt"].session.get_snapshot()
			_check(snapshot["active_slots"] == expected["active_slots"] and "nagi" in snapshot["reserve_ids"],
				"The next real battle uses the reinforced formation and the displaced KO unit is a reserve")
			_release(rig, next["request"])


static func _reinforcement_bundle(common: Dictionary) -> Dictionary:
	var bundle := common.duplicate(true)
	var battle: Dictionary = bundle["catalogs"]["battle"]
	battle["formations"]["glade_wisp"]["enemy_slots"].resize(1)
	battle["enemies"]["wisp"]["stats"]["physical_attack"] = 28
	battle["enemies"]["sentinel"]["stats"]["physical_attack"] = 28
	return bundle


static func _reinforcement_growth(host: Host) -> Dictionary:
	var growth: Dictionary = host.snapshot()["growth"]
	growth["members"]["nagi"]["hp"] = 1
	growth["members"]["ito"]["hp"] = 0
	growth["members"]["sora"]["hp"] = 20
	growth["members"]["ren"]["hp"] = 0
	growth["equipment_instances"]["old_coat"] = {"definition_id": "trail_coat", "affixes": []}
	growth["members"]["sora"]["equipment_slots"]["armor"] = "old_coat"
	growth["active_slots"] = [null, "nagi", null, "ren"]
	return growth


func _enter_lookout(host: Host) -> bool:
	var moved := host.snapshot()
	var op := host.acquire("event", moved["revision"])
	moved["location"] = {"map_id": "lookout", "position_cell": [0.5, 1.5], "facing": "south"}
	return host.commit(op["base_revision"], op["run_token"], moved)["error"] == null


func _defeat(bundle: Dictionary) -> void:
	var rig := _rig(bundle)
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	var world: Mocks.World = rig["world"]
	var run := _begin(rig)
	if run.is_empty():
		return
	var battle: RefCounted = run["attempt"]
	var old_scene: Control = battle.scene
	var starting: Dictionary = run["state"]
	var first := _play(battle.session, [], "guard")
	_check(first.get("outcome") == "defeat", "Play a real defeat")
	_check(run["get_result_view"].call(run["request"]).is_empty() and port.return_preparations == 0,
		"Defeat has no victory view or return candidate")
	_code(port.finish(_exit(battle, "return", 1), old_scene), "invalid_exit_action", "A defeat cannot return growth")
	var retried := port.finish(_exit(battle, "retry", 2), old_scene)
	_check(retried.get("status") == "retry", "A defeat can restart the same encounter")
	if retried.get("status") != "retry":
		_release(rig, run["request"])
		return
	var next: RefCounted = retried["attempt"]["battle"]
	var scene: Control = next.scene
	_check(next.start == battle.start.merged({"attempt": 2}, true)
		and next.seed == battle.seed and next.loot_context == battle.loot_context and next.session != battle.session
		and scene != old_scene and host.snapshot() == starting, "Retry freezes the start, ID and both seeds and changes only attempt")
	_code(port.finish(_exit(battle, "retry", 3), old_scene), "stale_notification", "Reject an exit from the old scene")
	_code(port.finish(_exit(battle, "retry", 1), scene), "stale_notification", "Reject an old attempt on the current scene")
	var second := _play(next.session, [], "guard")
	_check(second == first.merged({"attempt": 2}, true), "Same battle seed reproduces the defeat on retry")
	var second_identity: Dictionary = run["request"].merged({"attempt": 2}, true)
	_check(retried["attempt"]["get_result_view"].call(second_identity).is_empty()
		and run["get_result_view"].call(second_identity).is_empty(), "Retry exposes no prior view on either screen")

	# Use the real scene's exit control and pending request/reply contract.
	scene.set("_snapshot", next.session.get_snapshot())
	root.add_child(scene)
	var notices := []
	scene.exit_requested.connect(func(exit: Dictionary) -> void:
		var transition := port.finish(exit, scene)
		notices.append([transition.merged({"exit_request": exit}), scene]))
	scene._request_exit("load_checkpoint")
	_check(notices.size() == 1 and notices[0][0]["status"] == "restore_requested" and notices[0][1] == scene,
		"Battle scene exit dispatch stages a checkpoint restore request")
	if notices.is_empty():
		_release(rig, run["request"])
		return
	var exit: Dictionary = notices[0][0]["exit_request"]
	scene._request_exit("retry")
	_check(notices.size() == 1 and not scene.get("_exit_pending").is_empty(), "UI prevents concurrent requests")
	_code(port.complete_exit(exit, scene), "invalid_restore", "Restore acknowledgement requires a host commit")
	var revision: int = starting["revision"]
	var token: String = run["request"]["run_token"]
	host.release(revision, token)
	var recovery := host.acquire("recovery", revision)
	world.failure = Data.error("test_restore_failed", "test.world", "Fixture restore projection failure.")
	var failed := host.commit(revision, recovery["run_token"], starting)
	host.release(revision, recovery["run_token"])
	var resumed := host.acquire("battle", revision)
	_code(port.complete_exit(exit, scene, failed["error"]), "owner_token_mismatch",
		"The pending request survives a reply with expired ownership")
	_check(port.complete_exit(exit, scene, failed["error"], resumed["run_token"])["error"] == null
		and scene.get("_exit_pending").is_empty() and not scene.get("_exit_succeeded")
		and host.snapshot() == starting, "Failed restore re-enables the defeat screen under replacement ownership")
	var old_token_exit := _exit(next, "load_checkpoint", 2).merged({"run_token": token}, true)
	_code(port.finish(old_token_exit, scene), "stale_notification", "Recovery failure rejects callbacks with the old token")
	scene._request_exit("load_checkpoint")
	_check(notices.size() == 2 and notices[1][0]["exit_request"]["request_id"] == 2,
		"Recovery can be requested again from the same defeat screen")
	if notices.size() != 2:
		host.release(revision, resumed["run_token"])
		return
	world.failure = null
	host.release(revision, resumed["run_token"])
	recovery = host.acquire("recovery", revision)
	var restored := host.commit(revision, recovery["run_token"], starting)
	_check(restored["error"] == null and port.complete_exit(notices[1][0]["exit_request"], scene)["error"] == null
		and host.snapshot()["growth"] == starting["growth"] and scene.get("_exit_succeeded"),
		"Restore acknowledges the exact pending screen request without adopting defeat results")
	_code(port.finish(_exit(next, "load_checkpoint", 3), scene), "stale_notification", "Notifications from before restore are expired")


func _rig(bundle: Dictionary, recovery := false) -> Dictionary:
	var world := Mocks.World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var initialized := host.initialize(party)
	_check(initialized["error"] == null, "Initialize host: %s" % [initialized["error"]])
	return {"bundle": bundle, "host": host, "party": party, "port": CountingPort.new(host, bundle, recovery), "world": world}


func _request(rig: Dictionary, kind := "random", seed_value := 420, loot_seed := 44) -> Dictionary:
	var host: Host = rig["host"]
	var port: Port = rig["port"]
	var state := host.snapshot()
	var fixed := kind == "fixed"
	var op := host.acquire("event" if fixed else "battle", state["revision"])
	var issued := port.reserve_encounter(op["base_revision"], op["run_token"])
	var request := {"run_token": op["run_token"], "base_revision": op["base_revision"],
		"growth_revision": state["growth"]["revision"], "kind": kind,
		"encounter_id": "stone_guard" if fixed else "wild_wisp",
		"formation_id": "gate_sentinel" if fixed else "glade_wisp",
		"battle_id": issued["battle_id"], "attempt": 1, "origin": state["location"].duplicate(true),
		"battle_seed": seed_value, "loot_seed": loot_seed}
	if fixed:
		request["fixed_placement_id"] = "lookout_guard"
	return {"request": request, "state": state}


func _begin(rig: Dictionary, kind := "random", seed_value := 420, loot_seed := 44) -> Dictionary:
	var run := _request(rig, kind, seed_value, loot_seed)
	var started: Dictionary = rig["port"].begin(run["request"], run["state"]["growth"], rig["bundle"])
	_check(started["error"] == null, "Begin %s encounter: %s" % [kind, started["error"]])
	if started["error"] != null:
		_release(rig, run["request"])
		return {}
	run["attempt"] = started["attempt"]["battle"]
	run["get_result_view"] = started["attempt"]["get_result_view"]
	return run


func _release(rig: Dictionary, request: Dictionary) -> void:
	rig["port"].cancel(request["run_token"])
	rig["host"].release(request["base_revision"], request["run_token"])


func _commit_growth(host: Host, growth: Dictionary) -> bool:
	var state := host.snapshot()
	var op := host.acquire("event", state["revision"])
	state["growth"] = growth
	return host.commit(op["base_revision"], op["run_token"], state)["error"] == null


static func _choice(view: Dictionary, kind: String, unit: Variant, lynx: Variant = null) -> Dictionary:
	for choice: Dictionary in view.get("choices", []):
		if choice["kind"] == kind and choice["unit_id"] == unit and choice["lynx_instance_id"] == lynx and choice["enabled"]:
			return _command(view, {"action": "choose", "option_id": choice["option_id"],
				"unit_id": null, "inherited_art_ids": []})
	return {}


static func _command(view: Dictionary, fields: Dictionary) -> Dictionary:
	return fields.merged({"view_id": view["view_id"], "revision": view["revision"]})


static func _exit(attempt: RefCounted, action: String, request_id: int) -> Dictionary:
	return {"battle_id": attempt.start["battle_id"], "attempt": attempt.start["attempt"],
		"request_id": request_id, "action": action}


static func _next_command(session: RefCounted) -> Dictionary:
	for step in range(60):
		var snap: Dictionary = session.get_snapshot()
		if snap["phase"] in ["awaiting_command", "finished"]:
			return snap
		if not session.advance()["ok"]:
			break
	return {}


static func _option(snap: Dictionary, id: String) -> Dictionary:
	for option: Dictionary in snap["request"]["options"]:
		if option["option_id"] == id:
			return option
	return {}


func _play(session: RefCounted, opening: Array, fallback: String) -> Dictionary:
	var plan := opening.duplicate()
	for turn in range(40):
		var snap := _next_command(session)
		if snap.is_empty():
			break
		if snap["phase"] == "finished":
			return session.get_result()
		var id: String = plan.pop_front() if not plan.is_empty() else fallback
		var option := _option(snap, id)
		if option.is_empty() or not option["enabled"]:
			printerr("Disabled option %s for %s: %s" % [id, snap["actor_id"], option])
			return {}
		var target: Variant = null
		if option["target_mode"] == "choose_one":
			target = snap["actor_id"] if id.begins_with("item/") else option["target_ids"][0]
		var intent := {"battle_id": snap["battle_id"], "attempt": snap["attempt"],
			"request_id": snap["request"]["request_id"], "actor_id": snap["actor_id"],
			"option_id": option["option_id"], "selected_target_id": target}
		var reply: Dictionary = session.submit(intent)
		if not reply["ok"]:
			printerr(reply["error"])
			return {}
	return {}


func _check(passed: bool, label: String) -> void:
	if passed:
		_passed += 1
		print("PASS: " + label)
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _code(result: Dictionary, expected: String, label: String) -> void:
	var error: Variant = result.get("error")
	_check(error is Dictionary and error["code"] == expected, "%s (%s)" % [label, error])
