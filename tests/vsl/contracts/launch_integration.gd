extends "res://tests/vsl/battle/run.gd"

const SaveService := preload("res://src/data/vsl/save_service.gd")
const Surface := preload("res://src/view/vsl/status_view.gd")
const HorizonBattle := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const HorizonDialogue := preload("res://src/view/vsl/ui/dialogue/presentation.gd")
const Scene := preload("res://scenes/vsl/exploration.tscn")


class VariantLaunch extends Launch:
	var variant_bundle: Dictionary
	var drop_save_reply := false

	func _load_content(path: String) -> Dictionary:
		return super(path) if variant_bundle.is_empty() else {"bundle": variant_bundle, "error": null}

	func _new_save_service() -> SaveService:
		return LostReply.new(_bundle, host) if drop_save_reply else super()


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
		"fixed-defeat": await _fixed_defeat_and_restore()
		"input": await _gamepad_routes()
		"random": await _normal_return()
		_: await _through_play()
	await process_frame
	print("VSL LAUNCH%s: %d passed, %d failed" % [" " + variant if not variant.is_empty() else "", _passed, _failed])
	quit(1 if _failed else 0)


func _through_play() -> void:
	var game := await _open({}, true)
	var title: Control = game._flow.navigation.top()
	_check(game.host.snapshot().is_empty() and title.new_game.is_visible_in_tree(), "T3 awaits a player choice")
	_check(game.host.snapshot().is_empty() and title.resume.disabled
		and title.status.text.contains("ありません"), "Empty slots cannot start a load")
	_start_new(game)
	var host := game.host
	var surface: Surface = game.get_node("PresentationLayer/Presentation")
	var initial := host.snapshot()
	_check(surface is HorizonDialogue and not initial.is_empty() and initial["location"]["map_id"] == "glade",
		"T3 starts H2 and D2 at the initial checkpoint")
	if initial.is_empty():
		return

	var service: LostReply = game._save
	var slots := _open_slots(game, true)
	service.lose_commit = true
	_press(slots.action)
	_check(service.waiting and not host.locked() and slots.action.text == "書き込みを照合",
		"Lost manual write is offered for exact reconciliation")
	_press(slots.action)
	_check(host.locked() and slots.back.disabled and slots.action.disabled,
		"Exact readback holds the host and the current save route")
	_press(slots.action)
	game._open_menu()
	_tick(game, Vector2i.RIGHT, 1.0, true)
	_check(host.snapshot() == initial and not surface.visible and game._flow.navigation.top() == slots,
		"Second save, load and exploration cannot act during readback")
	service.resume_readback.emit()
	_check(not host.locked() and slots.status.text.contains("保存完了")
		and (await service.load("manual")).get("generation") == 1,
		"Exact manual readback confirms the original generation")
	_press(slots.action)
	var confirmation: Control = game._flow.navigation.top()
	_check(confirmation is Launch.Confirmation and not host.locked(), "Existing manual save requires confirmation")
	_press(confirmation.cancel_button)
	_check(not host.locked() and (await service.load("manual"))["generation"] == 1,
		"Cancel preserves the existing manual generation")

	_press(slots.action)
	var expected := await service.load("manual")
	var encoded := service._codec.encode(expected["candidate"], 2)
	var replacement := {"primary": encoded["text"], "backup": expected["expected"]["primary"]}
	var external := service._store.commit("manual",
		{"primary": expected["expected"]["primary"], "backup": expected["expected"]["backup"]}, replacement)
	_press(game._flow.navigation.top().confirm_button)
	_check(external["status"] == "ok" and slots.status.text.contains("競合")
		and (await service.load("manual"))["generation"] == 2, "Overwrite confirmation keeps its original CAS receipt")
	_close_slots(game)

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
	_press(game._step_prompt.cancel_button)
	_load(game, "manual")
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
	_check(is_instance_valid(game._step_prompt) and host.locked() and host.snapshot() == before,
		"Failed post-battle cue retains ownership and the uncommitted battle candidate")
	surface.release(-1)
	var old := game._presentation
	var token: String = game._runner._operation["run_token"]
	_press(game._step_prompt.confirm_button)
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
	_check(game._save_ports.autosave_state()["reason"] == "save_unavailable"
		and game._runner._recovery["checkpoint_id"] == "start", "Failed autosave preserves the last confirmed recovery point")
	DirAccess.remove_absolute(auto_path)
	# A delayed success is checked by the real autosave path using the original token.
	service.lose_commit = true
	slots = _open_slots(game, false)
	_press(slots.auto_retry)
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
	_load(fresh, "auto", true)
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
	_start_new(new_game)
	var existing_auto := await new_game._save.load("auto")
	var existing_manual := await new_game._save.load("manual")
	_check(new_game._save_ports.autosave_state()["status"] == "protected" and existing_auto.get("generation") == 1
		and existing_manual.get("generation") == 2, "New game protects both existing slots")
	new_game.queue_free()


func _reinforcement() -> void:
	var loaded := Fixture.load_bundle("five")
	var variant := _reinforcement_bundle(loaded["bundle"])
	var game := await _open(_play_variant(variant))
	_start_new(game)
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
	_load(game, "auto")
	var after := game.host.snapshot()
	_check(after["growth"] == growth and after["location"] == before["location"] and after["revision"] > before["revision"],
		"Real autosave and load restore the promoted roster and checkpoint")
	game.queue_free()


func _defeat_and_restore() -> void:
	var losing := Fixture.load_bundle("initial", true)
	var game := await _open(_play_variant(losing["bundle"]))
	_start_new(game)
	_press(_open_slots(game, true).action)
	_close_slots(game)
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


func _fixed_defeat_and_restore() -> void:
	var losing := Fixture.load_bundle("initial", true)
	var bundle := _play_variant(losing["bundle"]).duplicate(true)
	var enemies: Dictionary = bundle["catalogs"]["battle"]["enemies"]
	enemies["sentinel"]["stats"] = enemies["wisp"]["stats"].duplicate(true)
	Data.freeze(bundle)
	var game := await _open(bundle)
	_start_new(game)
	_press(_open_slots(game, true).action)
	_close_slots(game)
	var saved := game.host.snapshot()
	_interact(game)
	for page in range(3):
		_tap(KEY_ENTER)
	if not _lookout(game):
		return
	var before := game.host.snapshot()
	var first := game._battle_scene
	var defeated := _resolve(first, "guard")
	if not _check_outcome(defeated, "defeat", "Fixed battle"):
		return
	await process_frame
	var recovery := first.find_child("RecoveryDirections", true, false) as Label
	var help := first.find_child("RecoveryInputHelp", true, false) as Label
	var retry := first.find_child("Exit_retry", true, false) as Button
	var checkpoint := first.find_child("Exit_load_checkpoint", true, false) as Button
	var recovery_ready := retry != null and checkpoint != null and retry.has_focus()
	_check(recovery_ready, "Fixed defeat focuses retry")
	if not recovery_ready:
		return
	_check(recovery != null and recovery.text.contains("戦闘開始時") and recovery.text.contains("保存地点"),
		"Fixed defeat describes only the offered recovery routes")
	_check(help != null and help.text.contains("Enter"), "Keyboard help appears after keyboard play")
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	_check(checkpoint.has_focus() and help != null and help.text.contains("A 決定"),
		"Gamepad selects checkpoint and updates the recovery help")
	await _pad(JOY_BUTTON_DPAD_LEFT)
	_check(retry.has_focus(), "Gamepad can move focus back to retry")
	await _pad(JOY_BUTTON_A)
	var second := game._battle_scene
	var retried := is_instance_valid(second) and second != first and game.host.snapshot() == before
	_check(retried, "Gamepad retries on a new BT3-R1 without changing committed state")
	if not retried:
		return
	var battle_help := second.find_child("BattleInputHelp", true, false) as Label
	_check(battle_help != null and battle_help.text.contains("A 決定"), "Retry inherits the active input device")
	var repeated := _resolve(second, "guard")
	_check(repeated.get("outcome") == "defeat" and repeated.get("attempt") == 2,
		"The second R1-R2 belongs to the retried fixed encounter")
	await process_frame
	await _pad(JOY_BUTTON_DPAD_RIGHT)
	var second_checkpoint := second.find_child("Exit_load_checkpoint", true, false) as Button
	_check(second_checkpoint != null and second_checkpoint.has_focus(), "Gamepad selects the checkpoint after retry")
	await _pad(JOY_BUTTON_A)
	var recovered := game.host.snapshot()
	_check(not game.host.locked() and game._battle_scene == null and recovered["location"] == saved["location"]
		and recovered["growth"] == saved["growth"] and recovered["claimed_reward_ids"].is_empty(),
		"R1-R2 recovers the last confirmed save without fixed battle rewards or combat losses")
	game.queue_free()


func _gamepad_routes() -> void:
	var game := await _open()
	var title: Control = game._flow.navigation.top()
	_check(title.new_game.has_focus(), "T3 has a gamepad focus target")
	await _pad(JOY_BUTTON_A)
	await physics_frame
	var initial := game.host.snapshot()
	_check(not initial.is_empty() and game._world.is_visible_in_tree(), "Gamepad A opens H2 from T3")
	if initial.is_empty():
		return
	await _pad(JOY_BUTTON_START)
	var menu: Control = game._flow.navigation.top()
	_check(menu is Launch.Flow.Menu and not game._exploration._world_has_input, "Gamepad Start opens M2")
	if menu is not Launch.Flow.Menu:
		return
	await _pad(JOY_BUTTON_DPAD_DOWN)
	_check(menu.load_game.has_focus(), "Gamepad D-pad changes focus in M2")
	await _pad(JOY_BUTTON_A)
	_check(game._flow.navigation.top() is Launch.Flow.Slots, "Gamepad A opens S1-R1")
	await _pad(JOY_BUTTON_B)
	_check(game._flow.navigation.top() == menu and menu.load_game.has_focus(),
		"Gamepad B restores M2 focus without activating the focused control")
	_pad_button(JOY_BUTTON_DPAD_RIGHT, true)
	await _pad(JOY_BUTTON_B)
	await physics_frame
	_check(game.host.snapshot()["location"] == initial["location"], "Held gamepad movement cannot leak out of M2")
	_pad_button(JOY_BUTTON_DPAD_RIGHT, false)
	await physics_frame
	await physics_frame
	await _pad(JOY_BUTTON_A)
	_check(game._surface.dialogue.visible and game.host.locked(), "Released gamepad can start D2 from H2")
	await _pad(JOY_BUTTON_A)
	_check(game._surface.dialogue.portrait.texture != null, "Gamepad A advances D2 once")
	game._runner.cancel()
	game.queue_free()


func _pad(button: JoyButton) -> void:
	_pad_button(button, true)
	await physics_frame
	await physics_frame
	_pad_button(button, false)
	await process_frame


func _pad_button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _normal_return() -> void:
	var duo := Fixture.load_bundle("duo")
	var game := await _open(_play_variant(duo["bundle"]))
	_start_new(game)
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


func _open(variant := {}, drop_save_reply := false) -> Launch:
	var game: Launch = Scene.instantiate()
	if not variant.is_empty() or drop_save_reply:
		game.set_script(VariantLaunch)
		game.set("variant_bundle", variant)
		game.set("drop_save_reply", drop_save_reply)
	root.add_child(game)
	var deadline := Time.get_ticks_msec() + 10000
	while game._publisher.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	var title := game._flow.navigation.top() as Launch.Flow.Title
	_check(not game._publisher.visible and title != null and not title.new_game.disabled,
		"Startup finishes before title input")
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
	var mounted: bool = is_instance_valid(screen) and screen.get_parent() == game.get_node("BattleLayer") \
		and screen.get_node("View") is HorizonBattle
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


func _press(button: Button) -> void:
	if not button.disabled:
		button.pressed.emit()


func _start_new(game: Launch) -> void:
	_press(game._flow.navigation.top().new_game)


func _open_slots(game: Launch, saving: bool, from_title := false) -> Control:
	var navigation := game._flow.navigation
	if from_title:
		_press(navigation.top().resume)
	else:
		game._open_menu()
		var menu := navigation.top()
		_press(menu.save if saving else menu.load_game)
	return navigation.top()


func _close_slots(game: Launch) -> void:
	for i in 2:
		_press(game._flow.navigation.top().back)


func _load(game: Launch, slot: String, from_title := false) -> void:
	var slots := _open_slots(game, false, from_title)
	_press(slots.rows[slot])
	_press(slots.action)
	if not from_title:
		_press(game._flow.navigation.top().confirm_button)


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
