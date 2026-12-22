extends SceneTree
## Standalone C01–C03 checks. --capture-dir=PATH also saves frames on a display.

const Battle := preload("res://scenes/battle/battle.tscn")
const Host := preload("res://tests/battle/ui/mock_battle.tscn")
const Mock := preload("res://tests/battle/ui/mock_session.gd")

var _battle: Control
var _view: Control
var _session: RefCounted
var _capture_dir := ""
var _checks := 0
var _failures := 0


func _initialize() -> void:
	root.size = Vector2i(1120, 704)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			_capture_dir = arg.trim_prefix("--capture-dir=")
	Engine.time_scale = 5.0 if _capture_dir.is_empty() else 1.0
	_run.call_deferred()


func _run() -> void:
	await _patrol()
	await _formation()
	await _defeat()
	await _mock_host()
	_remove_battle()
	await process_frame
	print("BATTLE UI: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _patrol() -> void:
	await _start("patrol")
	var field: Control = _view.field
	_check(field.get_node("Party1").unit["lynx_name"] == "Cinder" and
		field.get_node("Party2").unit["lynx_name"] == "Dew", "C01 two character/Lynx pairs")
	_check(field.get_node("Party3").unit.is_empty() and field.get_node("Party4").unit.is_empty(),
		"C01 empty slots preserve the four-slot formation")
	_check(field.get_node("Party1").active and field.get_node("Enemy1").title == "Mire Fox",
		"C01 current actor and enemy displayed")
	await _capture("01-patrol")

	var snapshot: Dictionary = _session.get_snapshot()
	var advance_calls: int = _session.advance_calls
	await create_timer(0.14, true, false, true).timeout
	_check(_session.advance_calls == advance_calls and _session.get_snapshot() == snapshot,
		"C02 input wait has no automatic advance")
	_key(KEY_RIGHT)
	_check(root.gui_get_focus_owner() == _button("Art"), "C02 right arrow moves focus to Arts")
	_key(KEY_ENTER)
	_check(_button("Option_art/ember".validate_node_name()).visible, "C02 keyboard opens the Arts list")
	_key(KEY_ESCAPE)
	_click(_button("Item"))
	await process_frame
	var salts := _button("Option_item/salts".validate_node_name())
	_check(salts.disabled and "Out of stock" in salts.text, "C02 empty item displays its contract reason")
	_click(salts)
	_click(_button("Swap"))
	_check(_session.submit_calls == 0 and _button("Swap").disabled, "C02 disabled inputs submit nothing")
	_click(_button("Option_item/tonic".validate_node_name()))
	_check(is_instance_valid(_button("Target_rowan")) and is_instance_valid(_button("Target_mira")),
		"C02 item targets come from the current option")
	_key(KEY_ESCAPE)
	_check(is_instance_valid(_button("Option_item/tonic".validate_node_name())),
		"C02 first cancel returns from target selection to items")
	_click(_button("Back"))
	_click(_button("Attack"))
	await process_frame
	_click(field.get_node("Party1"))
	_check(_session.submit_calls == 0 and is_instance_valid(_button("Target_fox_a")),
		"C02 choosing Attack and clicking a noncandidate submits nothing")
	_key(KEY_ESCAPE)
	_check(root.gui_get_focus_owner() == _button("Attack"), "C02 cancel restores command focus")

	var request: Dictionary = snapshot["request"]
	var old := {"battle_id": snapshot["battle_id"], "attempt": snapshot["attempt"],
		"request_id": "old", "actor_id": request["actor_id"], "option_id": "attack", "selected_target_id": "fox_a"}
	_check(_session.submit(old)["error"]["code"] == "stale_request" and _session.get_snapshot() == snapshot,
		"C02 mock rejects an old request without mutation")
	var stale_calls: int = _session.submit_calls
	_session.reject_next = true
	_click(_button("Attack"))
	await process_frame
	_click(field.get_node("Enemy1"))
	_check(_session.submit_calls == stale_calls + 1 and _session.get_snapshot() == snapshot and
		"turn changed" in _view._notice.text and root.gui_get_focus_owner() == _button("Attack"),
		"C02 a stale reply redraws the request and restores input")

	_key(KEY_ENTER)
	_check(root.gui_get_focus_owner() == _button("Target_fox_a"), "C02 Enter selects Attack and focuses its target")
	_key(KEY_ENTER, true)
	_check(_session.submit_calls == stale_calls + 1, "C02 held confirm echo cannot select a target")
	_key(KEY_ENTER)
	_key(KEY_ENTER)
	_click(field.get_node("Enemy1"))
	_check(_session.submit_calls == stale_calls + 2 and _session.get_snapshot()["phase"] == "resolve",
		"C02 rapid confirmation and pointer input submit once before resolution")
	var duplicate := old.duplicate()
	duplicate["request_id"] = request["request_id"]
	_check(_session.submit(duplicate)["error"]["code"] == "stale_request", "C02 consumed request rejects a resend")
	await _until(func() -> bool: return "Crit" in _view._log.text, "critical feedback")
	_check("−24 HP" in _view._log.text and field.get_node("Enemy1").unit["ko"],
		"C03 critical damage and KO are visible during playback")
	await _capture("02-critical")
	await _until(func() -> bool: return _view._modal.visible, "victory result")
	_check(_session.get_result()["outcome"] == "victory" and is_instance_valid(_button("Return")),
		"C03 victory offers exploration return")
	await _capture("03-victory")
	await _return_round_trip("victory")

	await _start("patrol")
	_click(_button("Escape"))
	await _until(func() -> bool: return _view._modal.visible, "escape result")
	_check(_session.get_result()["outcome"] == "escaped" and is_instance_valid(_button("Return")),
		"C03 escape offers exploration return")
	await _capture("04-escaped")
	await _return_round_trip("escaped")


func _formation() -> void:
	await _start("formation")
	var field: Control = _view.field
	var expected := ["rowan", "mira", "lena", "toma"]
	var names := []
	for index in range(1, 5):
		names.append(field.get_node("Party%d" % index).unit_id)
	_check(names == expected and field.get_node("Party2").active, "C01 four active slots and current actor")
	_check(field.get_node("Enemy1").unit_id == "warden" and field.get_node("Enemy2").title == "Mire Fox 2"
		and field.get_node("Enemy3").title == "Mire Fox 3", "C01 enemy order distinguishes repeated definitions")
	_check(_button("Escape").disabled and "Forbidden" in _button("Escape").text, "C02 forbidden escape is visible")
	_click(_button("Item"))
	await process_frame
	_check("No valid target" in _button("Option_item/salts".validate_node_name()).text,
		"C02 an item without any eligible target shows its reason")
	_click(_button("Art"))
	await process_frame
	await _capture("05-formation-arts")
	_click(_button("Option_art/focus".validate_node_name()))
	_check(field.get_node("Party2").targeted and is_instance_valid(_button("Confirm")),
		"C02 automatic self target is previewed")
	var counts: int = _session.submit_calls
	_key(KEY_ENTER)
	await _until(func() -> bool: return _view.field.get_node("Party2").unit["ap"] == 6, "AP payment")
	_check(_session.get_snapshot()["units"]["mira"]["ap"] == 16 and "AP −3" in _view._log.text,
		"C03 playback shows 9 → 6 before snapshot's final AP 16")
	_click(_button("Art"))
	_key(KEY_ENTER)
	_check(_session.submit_calls == counts + 1 and _button("Art").disabled,
		"C02 keyboard and pointer are locked during event playback")
	await _capture("06-ap-payment")
	await _until(func() -> bool: return "AP +10" in _view._log.text, "AP recovery")
	_check(field.get_node("Party2").unit["ap"] == 16 and field.get_node("Party2").unit["hp"] == 26
		and _view._log.text.find("AP −3") < _view._log.text.find("AP +10"),
		"C03 final display reconciles AP and HP in event order")
	await _capture("07-ap-recovery")

	await _await_actor("rowan")
	_click(_button("Swap"))
	await process_frame
	var sera := _button("Target_sera")
	_check(is_instance_valid(sera) and is_instance_valid(_button("Target_nilo"))
		and _button("Target_mira") == null, "C01 normal swap lists only the session's reserve targets")
	await _capture("08-reserve-targets")
	_click(sera)
	await _until(func() -> bool: return field.get_node("Party1").unit_id == "sera", "normal swap")
	_check("swaps with Sera" in _view._log.text and field.get_node("Party1").unit["lynx_name"] == "Mist",
		"C03 swap replaces the unit and its Lynx")
	await _await_actor("lena")
	_click(_button("Guard"))
	await _until(func() -> bool: return field.get_node("Party3").unit["guarding"], "guard display")
	_check(field.get_node("Party3").unit["guarding"], "C01 guard state is presented")
	await _await_actor("toma")
	_click(_button("Item"))
	await process_frame
	_click(_button("Option_item/tonic".validate_node_name()))
	await process_frame
	_click(_button("Target_sera"))
	await _until(func() -> bool: return "HP +12" in _view._log.text, "item healing")
	_check("×1 used" in _view._log.text and field.get_node("Party1").unit["hp"] == 24,
		"C03 item consumption and HP recovery are presented")

	await _start("formation")
	field = _view.field
	_click(_button("Art"))
	await process_frame
	_click(_button("Option_art/pulse".validate_node_name()))
	await process_frame
	_check(field.get_node("Enemy1").targeted and field.get_node("Enemy2").targeted
		and field.get_node("Enemy3").targeted, "C02 automatic group target previews every enemy")
	_click(_button("Confirm"))
	await _until(func() -> bool: return "Mire Fox 3  Miss" in _view._log.text, "group miss")
	_check(_view._log.text.find("Gate Warden  −14") < _view._log.text.find("Mire Fox 2  −14")
		and field.get_node("Enemy3").unit["hp"] == 24, "C03 multi-target effects play in the event order with a miss")
	await _capture("09-group-miss")
	for actor: String in ["rowan", "lena", "toma"]:
		await _await_actor(actor)
		_click(_button("Guard"))
	await _await_actor("mira")
	_click(_button("Art"))
	await process_frame
	var pulse := _button("Option_art/pulse".validate_node_name())
	_check(pulse.disabled and "Not enough AP" in pulse.text,
		"C02 AP shortage is shown on the disabled art")
	var submits: int = _session.submit_calls
	_click(pulse)
	_check(_session.submit_calls == submits, "C02 an art with insufficient AP does not submit")


func _defeat() -> void:
	await _start("last_stand")
	await _until(func() -> bool: return "Emergency reinforcements" in _view._log.text, "reinforcements")
	_check(_view.field.get_node("Party1").unit_id == "sera" and "Rowan is down" in _view._log.text
		and "Mira is down" in _view._log.text, "C03 KO and emergency reinforcement replace the active slots")
	await _capture("10-reinforcements")
	await _until(func() -> bool: return _view._modal.visible, "defeat result")
	var retries := []
	_battle.exit_requested.connect(func(request: Dictionary) -> void: retries.append(request))
	_check(_session.get_result()["outcome"] == "defeat" and
		is_instance_valid(_button("Retry")) and is_instance_valid(_button("LoadCheckpoint")),
		"C03 defeat offers retry and checkpoint")
	await process_frame
	await _capture("11-defeat")
	_click(_button("Retry"))
	_click(_button("LoadCheckpoint"))
	_key(KEY_ENTER)
	_check(retries.size() == 1 and _button("Retry").disabled and _button("LoadCheckpoint").disabled,
		"C03 pending exit suppresses keyboard and mouse reentry")
	if retries.is_empty():
		return
	var failing := _reply(retries[0], "retry_failed")
	_battle.receive_exit_reply(_changed(failing, "battle_id", "other"))
	_battle.receive_exit_reply(_changed(failing, "attempt", 0))
	_battle.receive_exit_reply(_changed(failing, "action", "load_checkpoint"))
	_battle.receive_exit_reply(_changed(failing, "request_id", 2))
	_check(_button("Retry").disabled and _view._result_message.text == "Processing result…",
		"C03 matching all four exit keys is required")
	_battle.receive_exit_reply(failing)
	_check(not _button("Retry").disabled and "could not be prepared" in _view._result_message.text,
		"C03 retry failure restores controls and shows its reason")
	await _capture("12-retry-failed")
	_click(_button("LoadCheckpoint"))
	_battle.receive_exit_reply(failing)
	_check(retries.size() == 2 and retries[1]["request_id"] == 2 and _button("Retry").disabled,
		"C03 a late duplicate reply cannot unlock a new request")
	_battle.receive_exit_reply(_reply(retries[1], "checkpoint_unavailable"))
	_check("No checkpoint" in _view._result_message.text and not _button("LoadCheckpoint").disabled,
		"C03 missing checkpoint can be selected again")
	_click(_button("LoadCheckpoint"))
	_battle.receive_exit_reply(_reply(retries[2], "checkpoint_restore_failed"))
	_check("could not be restored" in _view._result_message.text and retries[2]["request_id"] == 3,
		"C03 checkpoint restore errors are distinct")
	_click(_button("LoadCheckpoint"))
	_battle.receive_exit_reply(_reply(retries[3]))
	_battle.receive_exit_reply(failing)
	_check(_button("LoadCheckpoint").disabled and _view._result_message.text == "Result accepted.",
		"C03 success and delayed failures leave the result locked")


func _return_round_trip(outcome: String) -> void:
	await process_frame
	var requests := []
	_battle.exit_requested.connect(func(request: Dictionary) -> void: requests.append(request))
	_click(_button("Return"))
	_click(_button("Return"))
	_check(requests.size() == 1 and requests[0]["action"] == "return", "C03 %s return submits once" % outcome)
	if requests.is_empty():
		return
	_battle.receive_exit_reply(_reply(requests[0], "result_apply_failed"))
	_check("could not be applied" in _view._result_message.text and not _button("Return").disabled,
		"C03 %s return failure enables reselection" % outcome)
	_click(_button("Return"))
	_battle.receive_exit_reply(_reply(requests[1]))
	_check(requests[1]["request_id"] == 2 and _button("Return").disabled,
		"C03 %s return succeeds with the next request number" % outcome)


func _mock_host() -> void:
	_remove_battle()
	var host := Host.instantiate()
	root.add_child(host)
	host.start("last_stand")
	await _until(func() -> bool: return host.battle.get_node("View")._modal.visible, "host defeat")
	await process_frame
	var first: Button = host.battle.find_child("Retry", true, false)
	_click(first)
	await _until(func() -> bool: return not first.disabled, "host retry failure")
	_click(first)
	await _until(func() -> bool: return host.session.get_snapshot()["attempt"] == 2, "host replaces battle")
	_check(host.session.get_snapshot()["revision"] == 0, "C03 host retries with a new scene and attempt")
	await _until(func() -> bool: return host.battle.get_node("View")._modal.visible, "retry defeat")
	await process_frame
	var view: Control = host.battle.get_node("View")
	var picked := []
	host.battle.exit_requested.connect(func(request: Dictionary) -> void: picked.append(request))
	_click(host.battle.find_child("LoadCheckpoint", true, false))
	host.battle.receive_exit_reply({"battle_id": "mock-last_stand", "attempt": 1, "request_id": 1,
		"action": "load_checkpoint", "ok": false, "error": {"code": "checkpoint_unavailable"}})
	_check(picked.size() == 1 and picked[0]["request_id"] == 1 and picked[0]["attempt"] == 2
		and view._result_message.text == "Processing result…", "C03 new attempt resets numbering and ignores old replies")
	var checkpoint: Button = host.battle.find_child("LoadCheckpoint", true, false)
	await _until(func() -> bool: return not checkpoint.disabled, "host checkpoint unavailable")
	_click(checkpoint)
	await _until(func() -> bool: return not checkpoint.disabled, "host checkpoint restore failure")
	_click(checkpoint)
	await _until(func() -> bool: return host.battle == null, "host restores checkpoint")
	_check(host._destination.visible and host._destination_title.text == "Checkpoint restored",
		"C03 host swaps the result for the checkpoint destination")

	host.start("patrol")
	await _until(func() -> bool: return not host.battle.get_node("View")._request.is_empty(), "host patrol input")
	_click(host.battle.find_child("Escape", true, false))
	await _until(func() -> bool: return host.battle.get_node("View")._modal.visible, "host escape")
	await process_frame
	var back: Button = host.battle.find_child("Return", true, false)
	_click(back)
	await _until(func() -> bool: return not back.disabled, "host apply failure")
	_click(back)
	await _until(func() -> bool: return host.battle == null, "host returns")
	_check(host._destination.visible and host._destination_title.text == "Returned to exploration",
		"C03 host swaps the result for the exploration destination")
	host.queue_free()


func _reply(request: Dictionary, code := "") -> Dictionary:
	var reply := request.duplicate()
	reply["ok"] = code == ""
	reply["error"] = null if code == "" else {"code": code, "message": code, "path": null}
	return reply


func _changed(reply: Dictionary, key: String, value: Variant) -> Dictionary:
	var altered := reply.duplicate()
	altered[key] = value
	return altered


func _start(scenario: String) -> void:
	_remove_battle()
	_session = Mock.new(scenario)
	_battle = Battle.instantiate()
	_view = _battle.get_node("View")
	_battle.bind_session(_session)
	root.add_child(_battle)
	if scenario != "last_stand":
		await _await_actor("rowan" if scenario == "patrol" else "mira")


func _remove_battle() -> void:
	if is_instance_valid(_battle):
		root.remove_child(_battle)
		_battle.queue_free()
		_battle = null


func _await_actor(id: String) -> void:
	await _until(func() -> bool: return _view._request.get("actor_id") == id, "input for " + id)


func _until(condition: Callable, description: String) -> void:
	var end := Time.get_ticks_msec() + 8000
	while not condition.call() and Time.get_ticks_msec() < end:
		await process_frame
	_check(condition.call(), "Reached " + description)
	if not condition.call():
		quit(1)


func _button(node_name: String) -> Button:
	return _view.find_child(node_name, true, false)


func _click(control: Control) -> void:
	if not is_instance_valid(control):
		_check(false, "Pointer target is present")
		return
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = control.get_global_rect().get_center()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)


func _key(code: Key, echo := false) -> void:
	for pressed: bool in [true, false]:
		if echo and not pressed:
			break
		var event := InputEventKey.new()
		event.keycode = code
		event.pressed = pressed
		event.echo = echo
		root.push_input(event)


func _capture(filename: String) -> void:
	if _capture_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var error := root.get_texture().get_image().save_png(_capture_dir.path_join(filename + ".png"))
	_check(error == OK, "Saved PNG " + filename)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if condition:
		print("PASS: " + description)
	else:
		_failures += 1
		printerr("FAIL: " + description)
