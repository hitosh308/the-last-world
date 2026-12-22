extends SceneTree
## D01–D04 acceptance checks through the instantiated scenes.

const Growth := preload("res://scenes/lynx/growth.tscn")
const GrowthMock := preload("res://tests/lynx/ui/mock_growth_port.gd")
const Battle := preload("res://scenes/battle/battle.tscn")
const BattleMock := preload("res://tests/lynx/ui/mock_battle_session.gd")
const Legacy := preload("res://tests/battle/ui/mock_session.gd")

class UnsupportedSession extends BattleMock:
	func get_snapshot() -> Dictionary:
		var value := super.get_snapshot()
		value["lynx"]["version"] = 2
		return value

var _screen: Control
var _view: Control
var _capture_dir := ""
var _checks := 0
var _failures := 0
var _exits: Array[Dictionary] = []


func _initialize() -> void:
	root.size = Vector2i(1120, 704)
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-dir="):
			_capture_dir = arg.trim_prefix("--capture-dir=")
	Engine.time_scale = 6.0
	_run.call_deferred()


func _run() -> void:
	await _growth()
	await _legacy_and_versions()
	await _reserve_swap()
	await _battle()
	_screen.queue_free()
	await process_frame
	print("LYNX UI: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _growth() -> void:
	var port := GrowthMock.new()
	var screen := Growth.instantiate()
	screen.bind_growth_port(port)
	_mount(screen)
	await process_frame
	_check(_has_text("Level 2") and _has_text("HP 44/48") and _has_text("AP 10/10")
		and _has_text("Physical attack 33"), "D01 character growth and vitals")
	_check(_has_text("Cinder (spare)  ·  Unlinked") and _has_text("Mira  ·  Reserve")
		and _has_text("Learning data 12 / 20"), "D01 owned, unlinked and reserve entries")
	_check(_has_text("Link gauge 52/100") and _has_text("Pair sync 42")
		and _has_text("Inheritance capacity 2/2"), "D01 separate gauges and capacity")
	_check(_has_text("耐熱バンド（試作）  ·  Compatible"), "D04 initial compatible equipment")
	await _capture("01-growth-overview")

	_key(KEY_RIGHT)
	_key(KEY_ENTER)
	await process_frame
	_check(_has_text("Link choices for Rowan"), "D01 keyboard opens Link & evolve")
	var swap := "Choice_link_p_rowan_lynx_mira"
	_click(_button(swap))
	await process_frame
	var confirmation: ConfirmationDialog = _view.find_child("ConfirmChange", true, false)
	_check(confirmation.visible and "Rowan and Mira" in confirmation.dialog_text
		and port.submit_calls == 0, "D01 pointer opens explicit exchange confirmation")
	await _capture("02-link-exchange")
	confirmation.get_cancel_button().pressed.emit()
	_check(not confirmation.visible and port.submit_calls == 0, "D01 cancelling exchange sends nothing")
	await _press(_button(swap))
	confirmation.get_ok_button().pressed.emit()
	await process_frame
	_check(port.calls.back()["action"] == "choose" and port.calls.back()["revision"] == 5
		and port.calls.back()["view_id"] == "mock-growth" and port.calls.back()["unit_id"] == null,
		"D01 exchange uses the displayed view ID, revision and choice")
	await _press(_button("Tab0"))
	_check(_has_text("Incompatible equipment") and _has_text("耐熱バンド（試作）"),
		"D04 incompatible equipment remains visible")
	await _capture("03-equipment-incompatible")
	await _press(_button("Tab1"))
	await _press(_button("Choice_link_p_rowan_lynx_rowan"))
	confirmation.get_ok_button().pressed.emit()
	await _press(_button("Tab0"))
	_check(_has_text("耐熱バンド（試作）  ·  Compatible") and _has_text("Pair sync 42"),
		"D04 original pair restores equipment and sync")

	await _press(_button("Tab2"))
	_check(_has_text("Not enough inheritance capacity") and _has_text("Kept in settings")
		and _has_text("Progress 1/2"), "D01 capacity failure retains desired art and progress")
	await _capture("04-inheritance")
	await _press(_button("Later_mend"))
	var inheritance: Dictionary = port.calls.back()
	_check(inheritance["action"] == "set_inherited" and inheritance["option_id"] == null
		and inheritance["unit_id"] == "p_rowan" and inheritance["inherited_art_ids"] == ["pulse", "mend"],
		"D01 reordering includes the disabled configured art")
	await _press(_button("Remove_mend"))
	await _press(_button("Add_mend"))
	_check(port.calls.back()["inherited_art_ids"] == ["pulse", "mend"], "D01 remove and re-add inheritance")

	await _press(_button("Tab1"))
	await _press(_button("Choice_link_p_rowan_lynx_cinder_spare"))
	await _press(_button("Tab0"))
	_check(_has_text("Pair sync 19") and _has_text("Inheritance capacity 4/4"),
		"D01 unlinked replacement uses the refreshed pairing and capacity")
	await _press(_button("Tab1"))
	await _press(_button("Lynx_lynx_cinder_spare"))
	_check(_has_text("warden_core ×1"), "D01 evolution lists required materials")
	await _press(_button("Choice_evolve_lynx_cinder_spare"))
	confirmation.get_ok_button().pressed.emit()
	await process_frame
	_check(_has_text("Stage 2") and _has_text("evolve_flare_guard"), "D01 successful evolution shows returned stage")
	await _press(_button("Lynx_lynx_rowan"))
	var evolve := _button("Choice_evolve_lynx_rowan")
	_check(evolve.disabled and "Not enough materials" in evolve.text, "D01 disabled evolution shows material shortage")
	await _capture("05-evolution")
	await _press(_button("Tab3"))
	port.revision += 1
	await _press(_button("Choice_slot_p_mira_1"))
	_check(_has_text("The formation changed") and _has_text("Slot 2  ·  Empty"),
		"D01 stale revision shows failure and retains the current formation")
	port.view_id = "restored-growth"
	await _press(_button("Choice_slot_p_mira_1"))
	_check(_has_text("This growth session changed"), "D01 stale view ID shows failure")
	await _press(_button("Choice_slot_p_mira_1"))
	_check(_has_text("Slot 2  ·  Mira"), "D01 formation applies only on authoritative success")
	await _capture("06-formation")
	await _press(_button("Choice_clear_1"))
	_check(_has_text("Mira  ·  Reserve"), "D01 clearing a slot puts its member in reserves")
	port.editable = false
	screen.refresh_growth_view()
	var before := port.submit_calls
	_click(_button("Choice_slot_p_mira_1"))
	_check(_has_text("Read only") and port.submit_calls == before, "D01 edit lock prevents submission")


func _legacy_and_versions() -> void:
	var screen := Battle.instantiate()
	screen.bind_session(Legacy.new("patrol"))
	_mount(screen)
	if not await _until(func() -> bool: return not _view._request.is_empty(), "v1 command"):
		return
	_check(not _button("LinkArt").visible and _view.field.get_node("Party1").extension.is_empty()
		and _has_text("Attack"), "D02 v1 keeps the original commands and HP/AP cards")
	screen = Battle.instantiate()
	var error: Variant = screen.bind_session(UnsupportedSession.new())
	_mount(screen)
	_check(error is Dictionary and error["code"] == "unsupported_version"
		and _has_text("Unsupported Lynx battle extension"), "D03 unsupported version rejects binding and displays reason")


func _reserve_swap() -> void:
	var mock := BattleMock.new()
	var screen := Battle.instantiate()
	screen.bind_session(mock)
	_mount(screen)
	if not await _until(func() -> bool: return _view._request.get("actor_id") == "p_rowan", "reserve scenario"):
		return
	await _press(_button("Swap"))
	await _press(_button("Target_p_sera"))
	if not await _until(func() -> bool: return _view._request.get("actor_id") == "p_sera", "incoming reserve turn"):
		return
	_check(_view.field.get_node("Party1").unit_id == "p_sera"
		and _view.snapshot["reserve_ids"].has("p_rowan"), "D03 reserve swap updates active slot and reserves")


func _battle() -> void:
	var session := BattleMock.new()
	var screen := Battle.instantiate()
	screen.bind_session(session)
	screen.exit_requested.connect(func(request: Dictionary) -> void: _exits.append(request))
	_mount(screen)
	if not await _until(func() -> bool: return not _view._request.is_empty(), "004 command"):
		return
	var field: Control = _view.field
	var id: String = _view._request["request_id"]
	_check(field.get_node("Party4").unit_id == "p_toma" and field.get_node("Party1").unit["ap"] == 10
		and field.get_node("Party1").extension["link_gauge"] == 52, "D02 AP and Link gauge use separate values")
	_check(field.get_node("Enemy1").extension.is_empty(), "D03 regular enemies have no field gauge")
	await _press(_button("Reserves"))
	_check(field.get_node("Party1").unit_id == "p_sera" and field.get_node("Party2").unit_id == "p_nilo",
		"D03 six-person fixture pages to both reserves")
	await _press(_button("Reserves"))
	await _press(_button("Swap"))
	_check(_button("Target_p_sera") != null and _button("Target_p_nilo") != null, "D03 swap uses supplied reserves")
	_key(KEY_ESCAPE)
	await _press(_button("LinkArt"))
	var art := _button("Option_link_art_cinder_arc")
	var disabled := _button("Option_link_art_flare_bond")
	_check("45 Link" in art.text and disabled.disabled and "Sync too low" in disabled.text,
		"D02 displays supplied Link cost and disabled reason")
	await _capture("07-link-arts")
	await _press(art)
	_check(_button("Target_e2") != null and _button("Target_e1") != null and _button("Target_e3") == null,
		"D02 link selection uses only supplied target IDs")
	_key(KEY_ESCAPE)
	_key(KEY_ESCAPE)
	_check(session.submit_calls == 0, "D02 keyboard cancellation submits nothing")
	await _press(_button("LinkArt"))
	await _press(_button("Option_link_art_cinder_arc"))
	await _press(_button("NextEnemies"))
	var boss: Control = field.get_node("Enemy1")
	_check(boss.unit_id == "e1" and boss.targeted and boss.extension["current"] == 30,
		"D03 enemy paging preserves selectable target and initial field")
	await _capture("08-link-target")
	session.reject_next = true
	_click(boss._hit_area)
	await process_frame
	_check(_has_text("The turn changed") and session.submit_calls == 1, "D02 stale request prompts reselection")

	await _press(_button("LinkArt"))
	await _press(_button("Option_link_art_cinder_arc"))
	_click(boss._hit_area)
	_click(boss._hit_area)
	_key(KEY_ENTER, true)
	_check(session.submit_calls == 2 and session.last_intent["option_id"] == "link_art/cinder_arc"
		and session.last_intent["selected_target_id"] == "e1", "D02 target click and repeat submit a single Link Art")
	if not await _new_request(id):
		return
	var current: Dictionary = session.get_snapshot()
	_check(current["units"]["p_rowan"]["ap"] == 10 and field.get_node("Party1").extension["link_gauge"] == 7
		and "Link gauge −45" in _view._log.text and "Link Art" in _view._log.text, "D02 Link Art pays no AP")
	_check(boss.extension["current"] == 0 and boss.extension["break_rounds_remaining"] == 2
		and "Law Break" in boss.tooltip_text, "D03 broken field shows remaining rounds and label")
	_check(_view._log.text.count("takes the turn.") == 2 and "future_notice" not in _view._log.text
		and _view.snapshot == current, "D03 duplicate and unknown events converge to the current snapshot")
	await _capture("09-law-break")
	await _press(_button("LinkArt"))
	_check(_button("Option_link_art_cinder_arc").disabled
		and "Not enough link gauge" in _button("Option_link_art_cinder_arc").text, "D02 depleted link gauge reason")
	_key(KEY_ESCAPE)

	id = _view._request["request_id"]
	await _press(_button("Guard"))
	if not await _new_request(id):
		return
	_check("Lynx support" in _view._log.text and session.last_intent["option_id"] == "guard"
		and boss.extension["break_rounds_remaining"] == 1, "D02 support notification preserves the Guard command")
	id = _view._request["request_id"]
	await _press(_button("Guard"))
	if not await _new_request(id):
		return
	_check(boss.extension["state"] == "active" and boss.extension["current"] == 30
		and "Field restored" in _view._log.text, "D03 restore updates the field gauge and log")
	await _capture("10-field-restored")
	id = _view._request["request_id"]
	session.inject_late_reply = true
	await _press(_button("Guard"))
	if not await _new_request(id):
		return
	_check(_view.snapshot == session.get_snapshot(), "D03 delayed reply resyncs to the authoritative snapshot")

	await _press(_button("Attack"))
	await _press(_button("Target_e1"))
	if not await _until(func() -> bool: return _view._modal.visible, "victory result"):
		return
	var reward_labels: Array[Node] = _view._modal.find_children("*", "Label", true, false)
	var protocol_row := reward_labels.filter(func(label: Label) -> bool:
		return label.text.begins_with("Protocol experience"))
	_check(not protocol_row.is_empty() and protocol_row[0].size.y > 0,
		"D02 protocol experience occupies a visible result row")
	_check(_has_text("Lynx learning  +12 per owned Lynx") and _has_text("Sync  +6 per linked pair")
		and _has_text("Protocol experience  ·  Rowan") and _has_text("Mira     HP 32   /   AP 16     +28 EXP"),
		"D02 victory displays host-supplied rewards including reserves")
	await _capture("11-victory")
	_click(_button("Return"))
	_click(_button("Return"))
	_check(_exits.size() == 1 and _button("Return").disabled, "D02 pending result suppresses repeat exit")
	var reply := _exits[0].duplicate()
	reply["attempt"] = 0
	reply["ok"] = true
	reply["error"] = null
	screen.receive_exit_reply(reply)
	_check(_button("Return").disabled and _has_text("Processing result"), "D02 old attempt cannot unlock result")
	reply["attempt"] = 1
	screen.receive_exit_reply(reply)
	_click(_button("Return"))
	_check(_exits.size() == 1 and _has_text("Result accepted"), "D02 accepted exit remains locked")


func _mount(screen: Control) -> void:
	if is_instance_valid(_screen):
		root.remove_child(_screen)
		_screen.queue_free()
	_screen = screen
	_view = _screen.get_node("View")
	root.add_child(_screen)


func _has_text(fragment: String, node: Node = _view) -> bool:
	if (node is Label or node is Button) and node.is_visible_in_tree() and fragment in node.text:
		return true
	for child in node.get_children():
		if _has_text(fragment, child):
			return true
	return false


func _button(id: String) -> Button:
	return _view.find_child(id, true, false)


func _press(button: Button) -> void:
	await process_frame
	_click(button)
	await process_frame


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


func _new_request(old_id: String) -> bool:
	return await _until(func() -> bool: return _view._request.get("request_id", old_id) != old_id,
		"a new request after playback")


func _until(predicate: Callable, description: String) -> bool:
	var deadline := Time.get_ticks_msec() + 8000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	var reached: bool = predicate.call()
	_check(reached, "Reached " + description)
	return reached


func _capture(filename: String) -> void:
	if _capture_dir.is_empty():
		return
	await RenderingServer.frame_post_draw
	var error := root.get_texture().get_image().save_png(_capture_dir.path_join(filename + ".png"))
	if error != OK:
		printerr("Could not save " + filename)


func _check(passed: bool, description: String) -> void:
	_checks += 1
	if passed:
		print("PASS: " + description)
	else:
		_failures += 1
		printerr("FAIL: " + description)
