extends SceneTree

const Surface := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const Opening := preload("res://tests/vsl/g1-event-int-prep-01/opening_surface.gd")
const OpeningPort := preload("res://tests/vsl/g1-event-int-prep-01/opening_port.gd")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const FlowScene := preload("res://scenes/vsl/ui/start_save/flow.tscn")
const MANIFEST := "res://tests/vsl/presentation/fixtures/manifest.json"
const CG1 := "astera_cg01_opening_r1"
const CG2 := "astera_cg02_wind_r1"

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var loaded := Loader.load(MANIFEST)
	_check(loaded["error"] == null, "Resolve the existing test-only presentation bundle")
	if loaded["error"] == null:
		var bundle: Dictionary = loaded["bundle"].duplicate(true)
		for id in [CG1, CG2]:
			bundle["tables"]["assets"][id] = bundle["tables"]["assets"]["memory"].merged({"id": id}, true)
		_intro()
		await _cg_inputs(bundle)
		_event_lifecycle(bundle)
	print("G1 EVENT INT PREP: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _intro() -> void:
	var view := _surface()
	var flow := FlowScene.instantiate()
	root.add_child(flow)
	var done := []
	var entries := []
	view.intro_finished.connect(func() -> void: done.append(true))
	flow.run_ready.connect(view.before_exploration.bind(func(restored: bool) -> void: entries.append(restored)))
	flow.run_ready.emit(true)
	_check(entries == [true] and not view.visible, "The real Flow restore signal bypasses the narration surface")
	flow.run_ready.emit(false)
	flow.run_ready.emit(false)
	_check(entries == [true] and view.visible, "The real Flow new-game signal gates entry and ignores a duplicate")
	view.tick_opening(1.0, false)
	_key(KEY_ENTER, false)
	_check(view.dialogue.body.text == Opening.INTRO_PAGES[0], "A release inherited from the title cannot skip the first subtitle")
	view.tick_opening(6.0, true)
	_check(view.dialogue.body.text == Opening.INTRO_PAGES[1], "The second subtitle appears at seven seconds")
	_key(KEY_ENTER, true)
	view.tick_opening(10.0, false)
	_key(KEY_ENTER, false)
	_check(view.dialogue.body.text == Opening.INTRO_PAGES[2] and done.is_empty(),
		"A key held across a timed page change cannot close narration")
	view.tick_opening(7.0, true)
	_check(done.is_empty() and view.dialogue.visible and view.elapsed == 24.0,
		"At 24 seconds the last subtitle waits for a fresh confirmation")
	_tap(KEY_ENTER)
	_check(done.size() == 1 and entries == [true, false] and not view.visible,
		"A fresh confirmation enters exploration once with the new-game flag")
	_check(view.start_intro(false), "The released surface can be claimed again")
	view.tick_opening(0.0, true)
	_tap(KEY_ENTER)
	_check(view.dialogue.body.text == Opening.INTRO_PAGES[1], "One fresh press can advance a read subtitle")
	view.free()
	flow.free()


func _cg_inputs(bundle: Dictionary) -> void:
	var view := _surface()
	var port := OpeningPort.new(bundle, view)
	var replies: Array[Dictionary] = []
	var track: Array = []
	var closed: Array[String] = []
	port.finished.connect(func(reply: Dictionary) -> void: replies.append(reply))
	view.cg_time_changed.connect(func(id: String, seconds: float) -> void: track.append([id, seconds]))
	view.cg_closed.connect(func(id: String) -> void: closed.append(id))
	port.play(_cg(CG1), "opening", 1)
	_check(view.cg.visible and not view.cg.advance.visible and track == [[CG1, 0.0]],
		"The existing surface renders CG01 and the renderer receives its initial timeline position")
	view.tick_opening(0.8, false)
	_tap(KEY_S)
	_check(replies.is_empty(), "Entry still requires neutral controls after the initial lockout")
	view.tick_opening(0.0, true)
	for i in range(100):
		_tap(KEY_ENTER)
		_tap(KEY_S)
	_check(replies.is_empty() and not view.cg.advance.visible, "One hundred taps cannot skip or advance early")
	_key(KEY_S, true)
	view.tick_opening(1.49, false)
	_key(KEY_S, false)
	_check(replies.is_empty(), "A short hold is discarded")
	_key(KEY_S, true)
	view.tick_opening(1.5, false)
	_check(view._progress.value == Opening.SKIP_HOLD and replies.is_empty(), "A full hold still waits for the matching release")
	_key(KEY_S, false)
	_check(replies == [{"status": "done", "run_token": "opening", "step_index": 1}] and not view.visible,
		"A 1.5-second hold and release emits one normal, correlated completion")
	_check(closed == [CG1], "CG01 closes its renderer once")

	port.play(_cg(CG2), "storm", 2)
	view.tick_opening(0.2, true)
	_key(KEY_S, true)
	view.tick_opening(1.6, false)
	_key(KEY_S, false)
	_check(replies.size() == 1, "A hold begun in the first 0.8 seconds cannot carry into the allowed interval")
	_key(KEY_S, true)
	view.tick_opening(1.1, false)
	view.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	view.tick_opening(4.0, false)
	view.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	_key(KEY_S, false)
	_check(replies.size() == 1 and is_equal_approx(view.elapsed, 2.9), "Losing focus cancels a hold and suspends the clock")
	view.tick_opening(0.0, true)
	_pad(JOY_BUTTON_Y, true, 1)
	view.tick_opening(1.5, false)
	_pad(JOY_BUTTON_Y, false, 2)
	_check(replies.size() == 1, "A release from another gamepad cannot finish a hold")
	view._joy_connection_changed(1, false)
	_pad(JOY_BUTTON_Y, false, 1)
	_check(replies.size() == 1, "Controller disconnection cancels the hold")
	view.tick_opening(0.0, true)
	await process_frame
	await process_frame
	var skip_center := view._skip.get_global_rect().get_center()
	_mouse(skip_center, true)
	view.tick_opening(1.5, false)
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2.ZERO
	root.push_input(motion, true)
	_mouse(Vector2.ZERO, false)
	_check(replies.size() == 1, "Dragging off the dedicated skip button cancels the mouse hold")
	view.tick_opening(0.0, true)
	_mouse(skip_center, true)
	view.tick_opening(1.5, false)
	_mouse(Vector2.ZERO, false)
	_check(replies.size() == 1, "Release outside cancels even without an intervening mouse-motion event")
	_key(KEY_S, true)
	view.hide()
	view.tick_opening(10.0, false)
	view.show()
	_key(KEY_S, false)
	_check(replies.size() == 1 and not view.cg.advance.visible, "Hiding the surface cancels the hold and freezes playback")
	view.tick_opening(0.0, true)
	_key(KEY_ENTER, true)
	view.tick_opening(10.0, false)
	_key(KEY_ENTER, false)
	_check(replies.size() == 1 and view.cg.advance.visible,
		"A confirmation pressed before the hold point cannot advance the CG")
	_tap(KEY_ENTER)
	_check(replies.size() == 2 and replies.back()["run_token"] == "storm" and not view.visible,
		"After the final beat a new short confirmation advances without skipping")
	_check(track.back() == [CG2, Opening.CG_END] and closed == [CG1, CG2],
		"The renderer holds the final frame without advancing its clock past the timeline")

	port.play(_cg("memory"), "generic", 3)
	_tap(KEY_ENTER)
	_check(replies.size() == 3 and replies.back()["run_token"] == "generic", "Other CGs preserve the existing confirmation behavior")

	var missing := bundle.duplicate(true)
	missing["tables"]["assets"].erase(CG2)
	var missing_port := OpeningPort.new(missing, view)
	missing_port.finished.connect(func(reply: Dictionary) -> void: replies.append(reply))
	missing_port.play(_cg(CG2), "missing", 4)
	_check(replies.size() == 4 and replies.back().get("status") == "failed" and not view.visible,
		"A missing required original CG takes the existing failure path and releases the surface")
	view.free()


func _event_lifecycle(source: Dictionary) -> void:
	var bundle := source.duplicate(true)
	for event: Dictionary in bundle["tables"]["events"].values():
		for step: Dictionary in event["steps"]:
			if step.get("kind") == "show_cg" and step.get("asset_id") == "memory":
				step["asset_id"] = CG1
	var view := _surface()
	var world := World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var initialized := host.initialize(party)
	_check(initialized["error"] == null, "Initialize the existing RunHost without production assets")
	var port := OpeningPort.new(bundle, view, host)
	var runner := Runner.new(host, bundle, party, port, null, null, world)
	var controller := Controller.new()
	controller.automatic_input = false
	root.add_child(controller)
	controller.configure(host, runner, bundle)
	var before := host.snapshot()
	var replies: Array[Dictionary] = []
	runner.finished.connect(func(reply: Dictionary) -> void: replies.append(reply))
	_open_event_cg(controller)
	_check(host.locked() and view.cg.visible and host.snapshot() == before,
		"The real EventRunner delegates the protected step without publishing the event candidate")
	var stale: Callable = port.get("_action_callback")
	runner.cancel()
	_check(not host.locked() and not view.visible and host.snapshot() == before,
		"Host cancellation clears the gate and discards the candidate")
	_open_event_cg(controller)
	stale.call("ui_accept")
	var current_reply_count := replies.size()
	_check(host.locked() and view.cg.visible and host.snapshot() == before and current_reply_count == 1,
		"A retired step callback cannot consume the new host expectation")
	view.tick_opening(0.8, true)
	_key(KEY_S, true)
	view.tick_opening(1.5, false)
	_key(KEY_S, false)
	_check(replies.size() == 2 and replies.back()["status"] == "completed" and not host.locked(),
		"A valid skip uses the normal EventRunner completion route exactly once")
	_check(host.snapshot()["flags"]["met_guide"] and host.snapshot()["growth"]["members"].has("ito"),
		"The normal event effects publish only after completion")
	controller.free()
	view.free()


func _open_event_cg(controller: Controller) -> void:
	controller.tick(Vector2i.ZERO, 0, false)
	controller.tick(Vector2i.ZERO, 0, true)
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)


func _surface() -> Opening:
	var view := Surface.instantiate()
	view.set_script(Opening)
	view.automatic_clock = false
	root.add_child(view)
	return view


func _cg(asset_id: String) -> Dictionary:
	return {"kind": "show_cg", "asset_id": asset_id}


func _key(code: Key, down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = down
	root.push_input(event, true)


func _tap(code: Key) -> void:
	_key(code, true)
	_key(code, false)


func _pad(button: JoyButton, down: bool, device: int) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.device = device
	event.pressed = down
	root.push_input(event, true)


func _mouse(at: Vector2, down: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.pressed = down
	root.push_input(event, true)


func _check(ok: bool, description: String) -> void:
	if ok:
		_passed += 1
		print("PASS: ", description)
	else:
		_failed += 1
		printerr("FAIL: ", description)
