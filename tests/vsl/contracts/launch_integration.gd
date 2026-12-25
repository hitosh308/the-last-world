extends "res://tests/vsl/battle/run.gd"

const SaveService := preload("res://src/data/vsl/save_service.gd")
const Surface := preload("res://src/view/vsl/status_view.gd")
const Scene := preload("res://scenes/vsl/exploration.tscn")


class VariantLaunch extends Launch:
	var variant_bundle: Dictionary

	func _load_content(_path: String) -> Dictionary:
		return {"bundle": variant_bundle, "error": null}


# Keep the real codec, service tokens and filesystem. Drop a reply after publication,
# then suspend the readback to exercise the scene's concurrent operation guard.
class LostReply extends SaveService:
	signal resume_readback

	var lose_commit := false
	var waiting := false

	func _request(action: String, slot: String, op: Dictionary,
			expected: Dictionary = {}, replacement: Dictionary = {}) -> Dictionary:
		if action == "commit" and lose_commit:
			lose_commit = false
			var reply := _store.commit(slot, expected, replacement)
			if reply["status"] != "ok":
				return reply
			waiting = true
			return Codec.failure("unconfirmed", "test_dropped_reply")
		if action == "read" and waiting:
			await resume_readback
			waiting = false
		return await super._request(action, slot, op, expected, replacement)


func _run() -> void:
	if DirAccess.dir_exists_absolute("user://vsl") or FileAccess.file_exists("user://vsl"):
		printerr("Run with an empty, dedicated user data profile.")
		quit(2)
		return
	var variant := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--variant="):
			variant = arg.get_slice("=", 1)
	match variant:
		"reinforcement": await _reinforcement()
		"defeat": await _defeat_and_restore()
		"random": await _normal_return()
		_: await _through_play()
	await process_frame
	print("VSL LAUNCH%s: %d passed, %d failed" % [" " + variant if not variant.is_empty() else "", _passed, _failed])
	quit(1 if _failed else 0)


func _through_play() -> void:
	var game := await _open()
	_check(game.host.snapshot().is_empty() and game.get_node("%New").visible, "Title awaits a player choice")
	_press(game, "LoadAuto")
	_check(game.host.snapshot().is_empty() and game.get_node("%Status").text.contains("empty"), "Empty auto stays at title")
	_press(game, "New")
	var host := game.host
	var surface: Surface = game.get_node("PresentationLayer/Presentation")
	var initial := host.snapshot()
	_check(not initial.is_empty() and initial["location"]["map_id"] == "glade", "New starts at the initial checkpoint")
	if initial.is_empty():
		return
	var service := LostReply.new(game._bundle, host)
	game._storage.service = service
	game._runner._save = service
	game._configure_auto(await service.load("auto"), false)
	service.lose_commit = true
	_press(game, "Manual")
	_check(service.waiting and host.locked(), "Manual write with a lost reply locks through exact readback")
	_press(game, "Manual")
	_press(game, "LoadAuto")
	_tick(game, Vector2i.RIGHT, 1.0, true)
	_check(host.snapshot() == initial and not surface.visible, "Second save, load and exploration cannot act during readback")
	service.resume_readback.emit()
	_check(not host.locked() and game.get_node("%Status").text.contains("saved · generation 1"),
		"Exact manual readback confirms the original generation")
	_press(game, "Manual")
	_check(host.locked() and game._manual_action == "confirm_overwrite", "Existing manual save requires confirmation")
	_press(game, "Cancel")
	_check(not host.locked() and (await service.load("manual"))["generation"] == 1, "Cancel preserves the existing manual generation")

	_press(game, "Manual")
	var expected := await service.load("manual")
	var encoded := service._codec.encode(expected["candidate"], 2)
	var replacement := {"primary": encoded["text"], "backup": expected["expected"]["primary"]}
	var external := service._store.commit("manual",
		{"primary": expected["expected"]["primary"], "backup": expected["expected"]["backup"]}, replacement)
	_press(game, "Manual")
	_check(external["status"] == "ok" and game.get_node("%Status").text.contains("concurrent_write")
		and (await service.load("manual"))["generation"] == 2, "Overwrite confirmation keeps its original CAS receipt")

	_interact(game)
	_check(surface.dialogue.visible and host.locked(), "Explore into the real dialogue and lock the host")
	_tap(KEY_ENTER)
	_check(surface.dialogue.portrait.texture != null, "Dialogue advances to the companion portrait")
	_tap(KEY_ENTER)
	_check(surface.cg.visible and surface.cg.picture.texture != null, "Dialogue opens the real CG")
	_tap(KEY_ESCAPE)
	_check(not surface.visible and not host.locked() and host.snapshot() == initial, "Cancel CG discards progress and staged state")
	surface.claim(-1)
	_interact(game)
	var retired := game._presentation
	var retired_token: String = game._runner._operation["run_token"]
	surface.release(-1)
	_press(game, "LoadManual")
	var from_manual := host.snapshot()
	retired.finished.emit({"status": "done", "step_index": 0, "run_token": retired_token})
	_check(not host.locked() and not surface.visible and from_manual == host.snapshot()
		and from_manual["revision"] > initial["revision"] and from_manual["growth"] == initial["growth"],
		"Manual load retires a failed event and rejects its late completion")
	_interact(game)
	for advance in range(3):
		_tap(KEY_ENTER)
	_check(host.snapshot()["growth"]["roster"] == ["nagi", "ito"] and host.snapshot()["flags"]["met_guide"],
		"Confirming dialogue and CG applies joining and flag once")
	_interact(game)
	_check(not host.locked() and host.snapshot()["growth"]["roster"].size() == 2, "Guide cannot join twice")

	# This slot was checked at New game. Block its real publish path after that read.
	var auto_path := "user://vsl/auto.json.stage"
	DirAccess.make_dir_absolute(auto_path)
	if not _lookout(game):
		return
	var screen := game._battle_scene
	var before := host.snapshot()
	var won := _resolve(screen, "attack")
	if not _check_outcome(won, "victory", "Fixed battle"):
		return
	# Occupy the real surface for the cue immediately following victory.
	surface.claim(-1)
	screen._request_exit("return")
	_check(game._step_failed and host.locked() and host.snapshot() == before,
		"Failed post-battle cue retains ownership and the uncommitted battle candidate")
	surface.release(-1)
	var old := game._presentation
	var token: String = game._runner._operation["run_token"]
	_press(game, "RetryStep")
	_check(surface.effect.visible and game._presentation != old, "Retry shows the targeted cue from a fresh port")
	old.finished.emit({"status": "done", "step_index": 1, "run_token": token})
	_check(surface.effect.visible and host.snapshot() == before, "Late completion cannot advance the replacement cue")
	await create_timer(0.35).timeout
	var goal := host.snapshot()
	_check(not host.locked() and goal["checkpoint_id"] == "goal" and goal["scenario_node_id"] == "goal",
		"Fixed victory commits the return and checkpoint")
	_check(goal["claimed_reward_ids"].has_all(["fixed:lookout_guard", "lookout_reward"])
		and not host.projection()["placements"]["guard"]["enabled"] and not host.projection()["collision"][1][3],
		"Rewards, placement and collision change in the same projection")
	_check(game.get_node("%AutoStatus").text.contains("save_unavailable")
		and game._runner._recovery["checkpoint_id"] == "start", "Failed autosave preserves the last confirmed recovery point")
	DirAccess.remove_absolute(auto_path)
	# A delayed success is checked by the real autosave path using the original token.
	service.lose_commit = true
	_press(game, "RetryAuto")
	if service.waiting:
		_check(host.locked(), "Autosave keeps the host locked while reconciling")
		service.resume_readback.emit()
	var auto := await service.load("auto")
	_check(auto.get("generation") == 1 and auto.get("candidate") == goal and host.snapshot() == goal,
		"Autosave retries the committed image without applying battle or rewards again")
	_check(game._runner._recovery == goal, "Only confirmed autosave becomes the recovery point")

	game.queue_free()
	await process_frame
	var fresh := await _open()
	_press(fresh, "LoadAuto")
	var restored := fresh.host.snapshot()
	_check(restored.get("growth") == goal["growth"] and restored.get("location") == goal["location"]
		and restored.get("claimed_reward_ids") == goal["claimed_reward_ids"], "Fresh root reload restores location, growth and ledgers")
	_tick(fresh, Vector2i.LEFT, 1.0)
	_tick(fresh, Vector2i.UP, 1.0)
	_interact(fresh)
	_check(not is_instance_valid(fresh._battle_scene) and fresh.host.snapshot()["growth"] == goal["growth"],
		"Revisiting the fixed placement cannot trigger battle or rewards again")
	fresh.queue_free()
	await process_frame
	var new_game := await _open()
	_press(new_game, "New")
	var existing_auto := await new_game._storage.service.load("auto")
	var existing_manual := await new_game._storage.service.load("manual")
	_check(not new_game._auto_enabled and existing_auto.get("generation") == 1
		and existing_manual.get("generation") == 2, "New game protects both existing slots")
	new_game.queue_free()


func _reinforcement() -> void:
	var loaded := Fixture.load_bundle("five")
	var variant := _reinforcement_bundle(loaded["bundle"])
	var game := await _open(_play_variant(variant))
	_press(game, "New")
	_check(_commit_growth(game.host, _reinforcement_growth(game.host)), "Prepare approved front-line refill case")
	# Start the fixed placement on the real exploration controller.
	_check(_enter_lookout(game.host), "Set the variant's fixed encounter map")
	_tick(game, Vector2i.RIGHT, 1.0)
	_interact(game)
	var screen := game._battle_scene
	var won := _resolve(screen, "art/flash", ["guard"])
	if not _check_outcome(won, "victory", "Reinforcement battle"):
		return
	screen._request_exit("return")
	await create_timer(0.35).timeout
	var growth: Dictionary = game.host.snapshot()["growth"]
	_check(growth["members"]["nagi"]["hp"] == 0 and growth["active_slots"][1] in ["sora", "mio"],
		"BD-BATTLE-RETURN-01 fills the lowest KO slot with the first surviving reserve")
	var before := game.host.snapshot()
	_press(game, "LoadAuto")
	var after := game.host.snapshot()
	_check(after["growth"] == growth and after["location"] == before["location"] and after["revision"] > before["revision"],
		"Real autosave and load restore the promoted roster and checkpoint")
	game.queue_free()


func _defeat_and_restore() -> void:
	var losing := Fixture.load_bundle("initial", true)
	var game := await _open(_play_variant(losing["bundle"]))
	_press(game, "New")
	_press(game, "Manual")
	var saved := game.host.snapshot()
	_check(game._runner.start_random("wild_wisp"), "Start the losing normal encounter")
	var first := game._battle_scene
	var defeated := _resolve(first, "guard")
	if not _check_outcome(defeated, "defeat", "Normal battle"):
		return
	first._request_exit("retry")
	var latest := game._battle_scene
	_check(latest != first and first.is_queued_for_deletion() and game.host.locked(), "Retry mounts a fresh screen under the same lock")
	var repeated := _resolve(latest, "guard")
	_check(repeated.get("battle_id") == defeated["battle_id"] and repeated.get("attempt") == 2,
		"Retry keeps the encounter and advances its attempt")
	var late := defeated.duplicate()
	late.merge({"request_id": 2, "action": "load_checkpoint"})
	_check(game._runner.battle_exit(late, first)["error"] != null and game.host.locked(),
		"Previous battle screen cannot recover the retried encounter")
	latest._request_exit("load_checkpoint")
	var recovered := game.host.snapshot()
	_check(not game.host.locked() and game._battle_scene == null and recovered["growth"] == saved["growth"]
		and recovered["location"] == saved["location"] and recovered["revision"] > saved["revision"],
		"Defeat recovers the last confirmed checkpoint without applying combat losses")
	game.queue_free()


func _normal_return() -> void:
	var duo := Fixture.load_bundle("duo")
	var game := await _open(_play_variant(duo["bundle"]))
	_press(game, "New")
	var controller := game.get_node("ExplorationController")
	controller._roll = func() -> float: return 0.0
	_tick(game, Vector2i.RIGHT, 2.1)
	_tick(game, Vector2i.UP, 1.0)
	_tick(game, Vector2i.LEFT, 2.1)
	var screen := game._battle_scene
	var escaped := _resolve(screen, "escape")
	if not _check_outcome(escaped, "escaped", "Walking-triggered normal battle"):
		return
	var before := game.host.snapshot()
	screen._request_exit("return")
	var walked := game.host.snapshot()
	_check(walked["location"] == before["location"] and walked["growth"]["members"]["nagi"]["exp"] == 0
		and not game.host.locked(), "Escape returns without experience or relocation")
	_check(game._runner.start_random("wild_wisp"), "Start a second real normal battle")
	screen = game._battle_scene
	var won := _resolve(screen, "attack")
	if not _check_outcome(won, "victory", "Second normal battle"):
		return
	screen._request_exit("return")
	_check(not game.host.locked() and game.host.snapshot()["growth"]["members"]["nagi"]["exp"] > 0
		and game.host.snapshot()["encounter_serial"] == 2, "Normal victory applies growth and the next encounter serial once")
	game.queue_free()


func _play_variant(variant: Dictionary) -> Dictionary:
	var playable: Dictionary = Launch.Loader.load(Launch.PLAY_MANIFEST)["bundle"].duplicate(true)
	for table in ["characters", "arts", "party_presets"]:
		playable["tables"][table] = variant["tables"][table]
	playable["catalogs"] = variant["catalogs"]
	playable["initial_party_preset_id"] = variant["initial_party_preset_id"]
	Data.freeze(playable)
	return playable


func _open(variant := {}) -> Launch:
	var game: Launch = Scene.instantiate()
	if not variant.is_empty():
		game.set_script(VariantLaunch)
		game.set("variant_bundle", variant)
	root.add_child(game)
	await process_frame
	_check(game.startup_error == null, "Root loads content and constructs its real ports")
	game._runner._rng.seed = 17
	return game


func _lookout(game: Launch) -> bool:
	_tick(game, Vector2i.RIGHT, 1.65)
	_interact(game)
	_check(game.host.snapshot()["location"]["map_id"] == "lookout", "Gate event changes the active map")
	_tick(game, Vector2i.RIGHT, 1.0)
	_interact(game)
	var screen := game._battle_scene
	var mounted := is_instance_valid(screen) and screen.get_parent() == game.get_node("BattleLayer")
	_check(mounted, "Fixed trigger mounts the real battle screen")
	return mounted


func _resolve(screen: Control, fallback: String, opening := []) -> Dictionary:
	if not is_instance_valid(screen):
		return {}
	var session: RefCounted = screen.get("_session")
	screen.get_node("PlaybackTimer").stop()
	var result := _play(session, opening, fallback)
	screen.set("_snapshot", session.get_snapshot())
	screen._settle()
	return result


func _check_outcome(result: Dictionary, want: String, label: String) -> bool:
	var ok: bool = result.get("outcome") == want
	_check(ok, label + " produced " + want)
	return ok


func _press(game: Launch, id: String) -> void:
	game.get_node("%" + id).pressed.emit()


func _tick(game: Launch, direction: Vector2i, distance: float, enter := false) -> void:
	var controller := game.get_node("ExplorationController")
	controller.automatic_input = false
	controller.tick(direction, distance, enter)


func _interact(game: Launch) -> void:
	_tick(game, Vector2i.ZERO, 0.0)
	_tick(game, Vector2i.ZERO, 0.0, true)
	_tick(game, Vector2i.ZERO, 0.0)


func _tap(key: Key) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = key
		event.pressed = down
		root.push_input(event, true)
