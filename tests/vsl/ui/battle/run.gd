extends "res://tests/vsl/battle/runner_contract.gd"

const Binding := preload("res://src/game/vsl/ui/battle/horizon_battle_binding.gd")
const Evidence := preload("res://tests/vsl/ui/battle/evidence.tscn")
const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const GuideAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const ASTERA_FIXTURE := "res://tests/vsl/astera/fixtures/"


func _run() -> void:
	_runner_script = load(RUNNER_PATH)
	var duo := Fixture.load_bundle("duo")
	var five := Fixture.load_bundle("five")
	var solo := Fixture.load_bundle("initial")
	var losing := Fixture.load_bundle("initial", true)
	_check(duo["error"] == null and five["error"] == null and solo["error"] == null
		and losing["error"] == null, "Load battle UI fixtures")
	if _failed == 0:
		await _play_ui(_projection_bundle(five["bundle"]))
		await _solo_status(solo["bundle"])
		_astera_guide()
		_random_return(duo["bundle"], "escaped")
		_fixed_continuation(duo["bundle"])
		_fixed_continuation(five["bundle"], true)
		_retry_and_restore(losing["bundle"])
		_defeat_buttons(losing["bundle"])
		_cancellation(duo["bundle"], false)
		_cancellation(duo["bundle"], true)
		await _unavailable_victories(duo["bundle"])
		await _gamepad_scroll()
	_check_compact_enemy_hp()
	await process_frame
	print("HORIZON BATTLE UI: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _check_compact_enemy_hp() -> void:
	var stage := View.Stage.new()
	stage.size = Vector2(992, 286)
	root.add_child(stage)
	var enemies := ["beast", "two", "three", "four"]
	var units := {}
	for id: String in enemies:
		units[id] = {"side": "enemy", "name": "検証用のとても長い敵の名前", "hp": 12345, "max_hp": 67890}
	stage._snapshot = {"units": units, "enemy_order": enemies}
	var label := stage.illustrated_caption("beast", Rect2(0, 0, 72, 60))
	_check(label["text"].ends_with("12345/67890") and label["text_width"] + 8.0 <= label["width"],
		"Compact four-enemy captions keep the complete HP suffix within the caption")
	units["beast"] = {"side": "enemy", "name": "杭の打ち込み機", "hp": 146, "max_hp": 146}
	var chapter := stage.illustrated_caption("beast", Rect2(0, 0, 148.8, 60), true)
	_check(chapter["text"].ends_with("146/146") and chapter["text_width"] + 8.0 <= chapter["width"]
		and chapter["width"] < 148.8, "Compact pixel-art encounters keep the complete B01 HP within the sprite lane")
	stage.free()


func _integration_rig(bundle: Dictionary, world: Mocks.World = null) -> Dictionary:
	var rig := super._integration_rig(bundle, world)
	rig["runner"].battle_started.connect(func(request: Dictionary, attempt: Dictionary) -> void:
		var sender: Control = attempt["scene"]
		_check(Binding.install(request, attempt, bundle["catalogs"], rig["runner"].cancel) and attempt["scene"] == sender,
			"Install HORIZON before mount on the original registered sender")
		_check(not Binding.install(request, attempt, bundle["catalogs"], rig["runner"].cancel), "Do not install twice")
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
	_check(_dock_slots_fit(roster, 4), "Fit four front slots and rightmost commands in five equal columns")
	var columns := _dock_columns(roster)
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
	await process_frame
	_check(_dock_columns(roster) == columns and _dock_slots_fit(roster, 4),
		"Keep the five dock divisions fixed across swap and change of actor")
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


func _solo_status(bundle: Dictionary) -> void:
	var rig := _integration_rig(bundle)
	var runner: RefCounted = rig["runner"]
	_check(runner.start_random("wild_wisp"), "Start a solo battle")
	var screen: Control = rig["started"][0]["attempt"]["scene"]
	root.add_child(screen)
	_drain(screen)
	await process_frame
	await process_frame
	var roster: HBoxContainer = screen.find_child("ActiveStatus", true, false)
	_check(_dock_slots_fit(roster, 1), "Reserve three empty front slots and the rightmost command slot in solo battle")
	var columns := _dock_columns(roster)
	var view: View = screen.get_node("View")
	var availability: Label = view.find_child("CommandAvailability", true, false)
	_check(view.find_child("BattleGuide", true, false) == null, "Other HORIZON encounters have no Astera guide")
	_check(availability.is_visible_in_tree() and availability.text == "交代：控えなし",
		"Show the reason for disabled swap during a solo turn")
	_joypad_button(JOY_BUTTON_A)
	await process_frame
	_check(view.get_viewport().gui_get_focus_owner().name == &"Target_enemy_first"
		and availability.is_visible_in_tree() and availability.text == "交代：控えなし",
		"Keep the reason visible when a gamepad opens target selection")
	_joypad_button(JOY_BUTTON_B)
	await process_frame
	var intents := []
	view.intent_selected.connect(func(_request_id: String, option: String, target: Variant) -> void:
		intents.append([option, target]))
	_press(view, "Command_guard")
	_check(not view._palette.visible and _dock_columns(roster) == columns,
		"Keep all five slots fixed while a confirmed action plays")
	_check(not availability.visible, "Hide command reasons during playback")
	_drain(screen)
	_press(view, "Command_escape")
	_check(intents == [["guard", null], ["escape", null]],
		"Guard and escape submit their existing targetless intents from the dock")
	runner.shutdown()


func _astera_guide() -> void:
	var catalog := Fixture._read(ASTERA_FIXTURE + "battle.json")
	var rules := Fixture._read(ASTERA_FIXTURE + "lynx_rules.json")
	var character: Dictionary = catalog["characters"]["astera_kai"]
	var beast: Dictionary = catalog["enemies"]["astera_black_beast"]
	var art_id := "astera_aimed_cut"
	catalog["arts"][art_id] = character["attack"].merged({"name": "ルクス照準・工具斬り", "ap_cost": 3}, true)
	beast["stats"]["max_hp"] = 82
	rules["art_interference"][art_id] = {"channel": "impact", "power": 12}
	rules["enemy_actions"]["fixture_foreleg"] = beast["attack"].duplicate(true)
	rules["enemies"]["astera_black_beast"]["field"] = {
		"maximum": 12, "break_rounds": 2, "affinity_percent": {"impact": 100},
		"dependent_action_id": "fixture_foreleg",
	}
	var start := {
		"version": 1, "battle_id": "astera-guide-test", "attempt": 1, "formation_id": "astera_black_beast",
		"party": [{"unit_id": "astera_kai", "character_id": "astera_kai", "lynx_id": "fixture_link",
			"lynx_name": "ルクス", "hp": 44, "ap": 10}],
		"active_slots": ["astera_kai", null, null, null], "inventory": {}, "strength_overrides": {},
	}
	var context := {"version": 1, "party_by_unit": {"astera_kai": {
		"lynx_instance_id": "fixture_link", "job_id": "scout", "stats": character["stats"], "art_ids": [art_id],
		"sync": 0, "link_gauge": 0, "link_art_candidate_ids": [], "support_ids": [],
	}}}
	var created := GuideAttempt.prepare(start, catalog, 1, {"context": context, "rules": rules})
	_check(created["error"] == null, "Prepare an isolated Astera battle with a breakable field")
	if created["error"] != null:
		return
	var battle: RefCounted = created["attempt"]
	var screen: Control = battle.scene
	var request := {"battle_id": start["battle_id"], "attempt": 1, "kind": "fixed",
		"encounter_id": start["formation_id"], "run_token": "astera-guide-test", "base_revision": 0}
	var owner := {"battle": battle, "scene": screen, "get_result_view": func(_id: Dictionary) -> Dictionary: return {}}
	var installed := Binding.install(request, owner, {"battle": catalog}, func() -> void: pass)
	_check(installed, "Install the Astera guide through the real HORIZON binding")
	if not installed:
		screen.free()
		return
	root.add_child(screen)
	_drain(screen)
	var view: View = screen.get_node("View")
	var guide: Label = view.find_child("BattleGuide", true, false)
	var opening := "強攻撃には防御。『アーツ』の照準・工具斬りで異界場を崩せる。"
	_check(guide.visible and guide.text == opening, "Opening commands link guard and aimed cut to the field")
	_press(view, "Command_art")
	_check(not guide.visible, "Hide the guide while the art list is open")
	_press(view, "Option_art_astera_aimed_cut")
	_check(not guide.visible and view.find_child("Target_enemy_first", true, false) != null,
		"The target picker keeps its own prompt")
	_check(view.cancel_selection() and not guide.visible and view.cancel_selection()
		and guide.visible and guide.text == opening, "Return from target selection to the list and then the guide")
	_press(view, "Command_art")
	_press(view, "Option_art_astera_aimed_cut")
	_press(view, "Target_enemy_first")
	_check(not guide.visible, "Hide the guide during action playback")
	_drain(screen)
	_check(guide.visible and guide.text == "法則ブレイク中。黒い獣の強攻撃が止まっている。",
		"Law Break updates the guide on the next input-ready snapshot")
	var restored := view._snapshot.duplicate(true)
	var field: Dictionary = restored["lynx"]["fields"]["field/enemy_first"]
	field.merge({"state": "active", "current": field["maximum"], "break_rounds_remaining": 0}, true)
	for option: Dictionary in restored["request"]["options"]:
		if option["option_id"] == "art/astera_aimed_cut":
			option.merge({"enabled": false, "reason": "no_ap"}, true)
	view.show_snapshot(restored)
	view.show_request(restored["request"])
	_check(guide.visible and guide.text == "強攻撃には防御。照準・工具斬りにはAPが3必要。",
		"The restored field guide reflects the command's disabled reason and actual AP cost")
	view.show_notice("入力を確認してください")
	_check(not guide.visible, "An input error takes precedence over the guide")
	view.show_notice("")
	_check(guide.visible, "Clearing the input error restores the guide")
	screen.free()


func _dock_slots_fit(roster: HBoxContainer, occupied: int) -> bool:
	if roster.get_child_count() != 5:
		return false
	var gap := roster.get_theme_constant("separation")
	var share := (roster.size.x - 4 * gap) / 5.0
	if share <= 0.0:
		return false
	for index in roster.get_child_count():
		var slot: Control = roster.get_child(index)
		if (absf(slot.size.x - share) > 1.0 or absf(slot.position.x - index * (share + gap)) > 1.0
				or slot.get_child_count() != 1 or not is_equal_approx(slot.size.y, roster.size.y)):
			return false
		var panel: Control = slot.get_child(0)
		if panel.get_global_rect() != slot.get_global_rect():
			return false
		if index == 4 and panel.name != &"CommandPalette":
			return false
		if index < 4 and (str(panel.name).begins_with("Status_") != (index < occupied)):
			return false
	return true


func _dock_columns(roster: HBoxContainer) -> Array[Rect2]:
	var columns: Array[Rect2] = []
	for slot: Control in roster.get_children():
		columns.append(slot.get_global_rect())
	return columns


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



class FailingReturnPort extends Port:
	var return_preparations := 0

	func _prepare_return(_result: Dictionary) -> Dictionary:
		return_preparations += 1
		return {"error": Data.error("result_apply_failed", "result", "Injected return candidate failure")}


func _unavailable_victories(bundle: Dictionary) -> void:
	for scenario: String in ["prepare_failed", "projection_lost", "owner_lost"]:
		var world := Mocks.World.new()
		var host := ObservedHost.new(bundle, world)
		var party := Party.new(host, bundle)
		var port: Port = FailingReturnPort.new(host, bundle) if scenario == "prepare_failed" else Port.new(host, bundle)
		host.initialize(party)
		var runner: RefCounted = _runner_script.new(host, bundle, party, Mocks.Presentation.new(), port, null, world)
		var starts: Array[Dictionary] = []
		var finishes: Array[Dictionary] = []
		runner.battle_started.connect(func(request: Dictionary, attempt: Dictionary) -> void:
			_check(Binding.install(request, attempt, bundle["catalogs"], runner.cancel), "Bind cancellation to the operation owner")
			starts.append({"request": request, "attempt": attempt})
		)
		runner.finished.connect(func(reply: Dictionary) -> void: finishes.append(reply))
		var before := host.snapshot()
		_check(runner.start_random("wild_wisp"), "Start victory failure scenario " + scenario)
		var attempt: RefCounted = starts[0]["attempt"]["battle"]
		_check(_play(attempt.session, ["art/flash", "art/flash"], "attack").get("outcome") == "victory",
			"Finish a real victory for " + scenario)
		var screen: Control = super._mount_result(attempt)
		var view: View = screen.get_node("View")
		var request: Dictionary = starts[0]["request"]
		var read: Callable = starts[0]["attempt"]["get_result_view"]
		if scenario == "owner_lost":
			host.release(request["base_revision"], request["run_token"])
			_check(screen.is_queued_for_deletion() and not screen.visible and read.call(request).is_empty(),
				"An expired host operation closes the screen and invalidates the victory projection")
			_check(not host.locked() and finishes.size() == 1 and host.snapshot() == before,
				"Ownership loss hands control back without committing the candidate")
		else:
			if scenario == "projection_lost":
				view.set("_read_result", func(_identity: Dictionary) -> Dictionary: return {})
				_press(view, "Exit_return")
			else:
				_check(read.call(request).is_empty(), "A failed candidate produces no victory projection")
			var button: Button = view.find_child("CancelBattle", true, false)
			_check(button.is_visible_in_tree() and button.has_focus(),
				"The cancellation button is immediately reachable for " + scenario)
			_joypad_button(JOY_BUTTON_A)
			await process_frame
			_check(not is_instance_valid(screen) or screen.is_queued_for_deletion(),
				"Cancel closes the screen after " + scenario)
			_check(finishes.size() == 1 and finishes[0]["status"] == "cancelled" and not host.locked(),
				"EventRunner cancels and releases the host for " + scenario)
			_check(host.snapshot() == before and host.battle_acceptances == 0 and read.call(request).is_empty(),
				"Cancellation does not return or commit the victory")
			if port is FailingReturnPort:
				_check(port.return_preparations == 1, "Preparation is never retried after failure")
		runner.shutdown()
		await process_frame


func _gamepad_scroll() -> void:
	var fixture: Control = Evidence.instantiate()
	fixture.set("_mode", "both")
	root.add_child(fixture)
	await process_frame
	var panel: Control = fixture.find_child("BattleResult", true, false)
	var detail: ScrollContainer = panel.find_child("GrowthDetailScroll", true, false)
	var loot: ScrollContainer = panel.find_child("LootScroll", true, false)
	_joypad_button(JOY_BUTTON_DPAD_UP)
	await process_frame
	_check(detail.has_focus(), "Gamepad reaches growth detail from the result action")
	await _scroll_to_end(detail)
	_joypad_button(JOY_BUTTON_DPAD_LEFT)
	await process_frame
	_check(loot.has_focus(), "Gamepad crosses from growth detail to loot")
	await _scroll_to_end(loot)
	_joypad_button(JOY_BUTTON_DPAD_UP)
	await process_frame
	_check(loot.scroll_vertical < loot.get_v_scroll_bar().max_value - loot.get_v_scroll_bar().page,
		"Gamepad scrolls back from the last loot entry")
	_joypad_button(JOY_BUTTON_B)
	await process_frame
	_check(panel.find_child("Exit_return", true, false).has_focus(), "Gamepad cancel returns from the pane")
	fixture.queue_free()


func _scroll_to_end(region: ScrollContainer) -> void:
	var scrollbar := region.get_v_scroll_bar()
	var end := scrollbar.max_value - scrollbar.page
	_check(end > 0, "Overflowing test data for " + String(region.name))
	for step in ceili(end / 32.0):
		_joypad_button(JOY_BUTTON_DPAD_DOWN)
	await process_frame
	_check(region.has_focus() and absf(region.scroll_vertical - end) <= 1.0,
		"Gamepad can read the final row of " + String(region.name))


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
