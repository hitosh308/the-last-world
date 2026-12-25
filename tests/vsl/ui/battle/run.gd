extends "res://tests/vsl/battle/runner_contract.gd"

const Binding := preload("res://src/game/vsl/ui/battle/horizon_battle_binding.gd")
const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")


func _run() -> void:
	_runner_script = load(RUNNER_PATH)
	var duo := Fixture.load_bundle("duo")
	var five := Fixture.load_bundle("five")
	var losing := Fixture.load_bundle("initial", true)
	_check(duo["error"] == null and five["error"] == null and losing["error"] == null, "Load battle UI fixtures")
	if _failed == 0:
		await _play_ui(_projection_bundle(five["bundle"]))
		_random_return(duo["bundle"], "escaped")
		_fixed_continuation(duo["bundle"])
		_fixed_continuation(five["bundle"], true)
		_retry_and_restore(losing["bundle"])
		_defeat_buttons(losing["bundle"])
		_cancellation(duo["bundle"], false)
		_cancellation(duo["bundle"], true)
	await process_frame
	print("HORIZON BATTLE UI: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _integration_rig(bundle: Dictionary, world: Mocks.World = null) -> Dictionary:
	var rig := super._integration_rig(bundle, world)
	rig["runner"].battle_started.connect(func(request: Dictionary, attempt: Dictionary) -> void:
		var sender: Control = attempt["scene"]
		_check(Binding.install(request, attempt, bundle["catalogs"]) and attempt["scene"] == sender,
			"Install HORIZON before mount on the original registered sender")
		_check(not Binding.install(request, attempt, bundle["catalogs"]), "Do not install twice")
	)
	return rig


func _mount_result(battle: RefCounted) -> Control:
	var screen := super._mount_result(battle)
	var view: View = screen.get_node("View")
	var panel: Control = view.get_node_or_null("BattleResult")
	_check(is_instance_valid(panel), "HORIZON renders the terminal snapshot on the owner screen")
	if panel != null:
		var outcome: String = battle.session.get_result()["outcome"]
		var projection: Dictionary = panel.get("_projection")
		_check((not projection.is_empty()) == (outcome == "victory"), "Only victory renders an immutable candidate")
	return screen


func _play_ui(original: Dictionary) -> void:
	var bundle := original.duplicate(true)
	for character: Dictionary in bundle["catalogs"]["battle"]["characters"].values():
		character["attack"]["effect"]["hit_rate"] = 1.0
	Data.freeze(bundle)
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	var before := host.snapshot()
	_check(runner.start_random("wild_wisp"), "Start real battle through EventRunner")
	var start: Dictionary = rig["started"][0]
	var screen: Control = start["attempt"]["scene"]
	var battle: RefCounted = start["attempt"]["battle"]
	root.add_child(screen)
	var view: View = screen.get_node("View")
	_drain(screen)
	await process_frame
	var roster: HBoxContainer = view.find_child("ActiveStatus", true, false)
	_check(roster.get_child_count() == 4, "Show exactly four active status cards, excluding the standby")
	var stage: Control = view.find_child("Combatants", true, false)
	var palette: Control = view.find_child("CommandPalette", true, false)
	_check(stage.get("_units").size() == 7 and stage.get("_art_by_party").size() == 5,
		"Place four active pairs and three enemies on the field")
	_check(view.get_global_rect().encloses(palette.get_global_rect())
		and not stage.get_global_rect().intersects(palette.get_global_rect()),
		"Keep the six commands in bounds and clear of all combatants and FX")
	var revision: int = battle.session.get_snapshot()["revision"]
	_joypad_button(JOY_BUTTON_A)
	await process_frame
	_check(view.find_child("Target_enemy_first", true, false) != null,
		"Gamepad confirm opens the focused attack's target selection")
	_joypad_button(JOY_BUTTON_B)
	await process_frame
	_check(view.get_viewport().gui_get_focus_owner().name == &"Command_attack",
		"Gamepad cancel restores focus to attack")
	_joypad_button(JOY_BUTTON_DPAD_RIGHT)
	await process_frame
	_check(view.get_viewport().gui_get_focus_owner().name == &"Command_art",
		"Gamepad direction moves focus to the adjacent command")
	_press(view, "Command_art")
	var art: Button = view.find_child("Option_art_flash", true, false)
	_check(is_instance_valid(art) and art.text.contains("AP 2") and not art.disabled, "Read art and its actual AP cost")
	art.pressed.emit()
	_check(view.cancel_selection() and view.cancel_selection() and battle.session.get_snapshot()["revision"] == revision,
		"Cancel from target to arts to origin without advancing the session")
	_check(view.get_viewport().gui_get_focus_owner().name == &"Command_art", "Restore focus to the original command")
	_press(view, "Command_item")
	var item: Button = view.find_child("Option_item_salve", true, false)
	_check(is_instance_valid(item) and item.text.contains("在庫 2"), "Read item stock from options")
	item.pressed.emit()
	_check(is_instance_valid(view.find_child("Target_nagi", true, false)), "Show legal item targets")
	_check(view.cancel_selection() and view.cancel_selection(), "Cancel item target without consuming stock")
	_press(view, "Command_swap")
	_check(is_instance_valid(view.find_child("Target_mio", true, false)), "Show standby as existing swap target")
	_press(view, "Target_mio")
	_drain(screen)
	_check("mio" in battle.session.get_snapshot()["active_slots"], "Apply the selected swap exactly through the session")
	var steps := 0
	while screen.get("_result").is_empty() and steps < 50:
		var request: Dictionary = battle.session.get_snapshot()["request"]
		var attack := _option(battle.session.get_snapshot(), "attack")
		_press(view, "Command_attack")
		_press(view, "Target_" + str(attack["target_ids"][0]))
		var once: int = battle.session.get_snapshot()["revision"]
		view.intent_selected.emit(request["request_id"], "attack", attack["target_ids"][0])
		_check(battle.session.get_snapshot()["revision"] == once, "Reject repeated input during playback")
		_drain(screen)
		steps += 1
	_check(steps < 50 and screen.get("_result").get("outcome") == "victory", "Reach victory from per-character commands")
	var panel: Control = view.get_node_or_null("BattleResult")
	if panel == null:
		runner.shutdown()
		return
	var read: Callable = start["attempt"]["get_result_view"]
	var expected: Dictionary = read.call(start["request"])
	_check(not expected.is_empty() and expected.is_read_only() and is_same(panel.get("_projection"), expected),
		"Render the exact read-only projection from UI-IMP-05-C")
	for key: String in ["battle_id", "attempt", "run_token", "base_revision"]:
		var wrong: Dictionary = start["request"].duplicate()
		wrong[key] = wrong[key] + 1 if wrong[key] is int else wrong[key] + "-old"
		_check(read.call(wrong).is_empty(), "Reject stale result " + key)
	_check(host.snapshot() == before and read.call(start["request"]) == expected, "Showing results does not commit or reroll")
	(panel.get("_skip") as Button).pressed.emit()
	_check(panel.get("_progress") == 1.0 and host.snapshot() == before and is_same(read.call(start["request"]), expected),
		"Skip only the visual counters")
	var standby: OptionButton = panel.find_child("StandbyGrowth", true, false)
	standby.select(1)
	standby.item_selected.emit(1)
	_check(panel.get("_selected")["unit_id"] == "mio", "Show original standby growth in its own detail pane after swapping in")
	var trigger: Button = panel.find_child("Exit_return", true, false)
	trigger.pressed.emit()
	trigger.pressed.emit()
	var committed := host.snapshot()
	_check(committed["revision"] == before["revision"] + 1 and host.battle_acceptances == 1,
		"Two return signals settle the result once")
	_check(_matches_committed_growth(expected, before["growth"], committed["growth"]),
		"Committed growth and equipment match the displayed candidate")
	_check(read.call(start["request"]).is_empty(), "The result reader expires with the screen")
	runner.shutdown()


func _defeat_buttons(bundle: Dictionary) -> void:
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	var host: ObservedHost = rig["host"]
	var before := host.snapshot()
	_check(runner.start_random("wild_wisp"), "Start the defeat button scenario")
	var starts: Array = rig["started"]
	var first: RefCounted = starts[0]["attempt"]["battle"]
	_play(first.session, [], "guard")
	var old := _mount_result(first)
	_press(old, "Exit_retry")
	_check(starts.size() == 2 and old.is_queued_for_deletion(), "Retry button replaces the registered screen")
	var retry: RefCounted = starts[1]["attempt"]["battle"]
	_play(retry.session, [], "guard")
	var screen := _mount_result(retry)
	_press(screen, "Exit_load_checkpoint")
	_check(host.snapshot()["revision"] == before["revision"] + 1 and screen.is_queued_for_deletion(),
		"Checkpoint button closes the screen after the host restores the save point")
	runner.shutdown()


func _drain(screen: Control) -> void:
	# Consume the existing controller's playback timer ticks without changing its frame queue.
	var timer: Timer = screen.get_node("PlaybackTimer")
	var ticks := 0
	while not timer.is_stopped() and ticks < 300:
		timer.stop()
		timer.timeout.emit()
		ticks += 1
	_check(ticks < 300, "Playback returns to a command or a terminal result")


func _joypad_button(button: JoyButton) -> void:
	var pressed := InputEventJoypadButton.new()
	pressed.button_index = button
	pressed.pressed = true
	Input.parse_input_event(pressed)
	var released: InputEventJoypadButton = pressed.duplicate()
	released.pressed = false
	Input.parse_input_event(released)


func _press(screen: Control, id: String) -> void:
	var button: Button = screen.find_child(id.validate_node_name(), true, false)
	_check(is_instance_valid(button) and not button.disabled, "Available UI control " + id)
	if button != null and not button.disabled:
		button.pressed.emit()
