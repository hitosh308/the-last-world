extends "res://tests/vsl/presentation/run.gd"

const D2 := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const Motion := preload("res://src/view/vsl/ui/dialogue/astera_cg_motion.gd")
const Layers := preload("res://src/view/vsl/ui/dialogue/astera_cg_layers.gd")
const LONG_TEXT := "「見張り台へ行こう。」風が強くなった。案内人の言葉を思い出しながら、崖沿いの細い道を進んだ。"


func _run() -> void:
	var loaded := Fixture.Loader.load(MANIFEST)
	_check(loaded["error"] == null, "Load UI-IMP-04-C fixtures through ContentLoader")
	if loaded["error"] == null:
		var bundle: Dictionary = loaded["bundle"]
		_dialogue_and_cg(bundle)
		_astera_cg_motion()
		_layered_motion()
		_skip_releases_with_changed_modifiers()
		_portrait_pages(bundle)
		await _mouse_actions(bundle)
		await _cue_lifecycle(bundle)
		_runner_dialogue(bundle)
		await _runner_battle(bundle)
		await _long_page_and_joypad(bundle)
	await process_frame
	print("VSL UI-IMP-04: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _astera_cg_motion() -> void:
	var view := _surface()
	var cg = view.cg
	var plate := GradientTexture2D.new()
	var receiver := GradientTexture2D.new()
	view.show()
	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WINDOW, receiver, receiver)
	_check(cg.motion.phase == "window" and not cg.motion.visible, "CG01 starts on the approved window plate")
	cg.advance_playback(4.2, 4200, true)
	_check(cg.motion.phase == "shutter" and cg.motion.visible, "CG01 closes its shutter before the receiver cut")
	for peak: float in Motion.STRIKES:
		cg.advance_playback(peak - cg.playback_elapsed, roundi(peak * 1000.0), true)
		_check(cg.motion.phase == "receiver" and is_equal_approx(cg.motion.receiver_light, 1.0),
			"CG01 reaches the receiver strike at %.1f seconds" % peak)
		cg.advance_playback(0.4, roundi((peak + 0.4) * 1000.0), true)
		_check(cg.motion.receiver_light == 0.0, "CG01 fully extinguishes between strikes")
	cg.advance_playback(4.0, 12000, true)
	_check(cg.motion.phase == "dark" and cg.accepts_confirmation(), "CG01 ends dark and waits for confirmation")
	cg.clear()
	_check(cg.motion.phase.is_empty() and not cg.motion.visible and cg.picture.texture == null,
		"Clearing CG01 drops its artwork and never carries light into the next scene")

	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WINDOW, receiver)
	cg.advance_playback(5.5, 5500, true)
	_check(cg.motion.phase == "receiver" and cg.motion.receiver_light == 0.0,
		"An incomplete receiver pair keeps the cut dark")
	cg.clear()
	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WIND)
	_check(cg.motion.phase == "port" and Motion._wind_region(0.0).position.y >= 0.4,
		"CG02 uses a lower port crop before revealing the ship")
	cg.advance_playback(3.5, 3500, true)
	_check(cg.motion.phase == "reveal" and Motion._wind_region(3.5).size.x > Motion.WIND_START.size.x,
		"CG02 widens the view as playback advances")
	cg.advance_playback(2.0, 5500, true)
	_check(cg.motion.phase == "plate" and not cg.motion.visible and cg.picture.texture == plate,
		"CG02 returns to the original plate after the reveal")
	cg.clear()
	cg.show_picture(plate, "", false)
	_check(cg.motion.phase.is_empty() and cg.accepts_confirmation(),
		"An ordinary CG still allows immediate confirmation")
	view.free()


func _layered_motion() -> void:
	var view := _surface()
	var cg = view.cg
	var plate := GradientTexture2D.new()
	var layers := {}
	for name: String in Layers.WINDOW_LAYERS:
		layers[name] = GradientTexture2D.new()
	view.show()
	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WINDOW, null, null, layers)
	_check(cg.motion.phase == "window" and cg.motion.visible,
		"The registered window layers cover the bare original during the opening")
	cg.advance_playback(5.5, 5500, true)
	_check(cg.motion._glow.texture == layers["cg01_receiver_hd_emission_r002"]
		and cg.motion._glow.visible and cg.motion.receiver_light > 0.99,
		"The layered receiver uses the registered emission texture at each strike")
	cg.clear()
	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WIND)
	_check(cg.motion._layers.is_empty() and cg.motion._glow.texture == null,
		"A subsequent CG cannot use the previous layer collection")
	for name: String in Layers.WIND_LAYERS:
		layers[name] = GradientTexture2D.new()
	cg.clear()
	cg.show_picture(plate, "", false)
	cg.start_playback(Motion.WIND, null, null, layers)
	cg.advance_playback(6.7, 6700, true)
	_check(cg.motion.visible and cg.motion.phase == "plate", "The ship layers continue after the reveal")
	cg.advance_playback(1.8, 8500, true)
	_check(not cg.motion.visible and cg.picture.texture == plate and not cg.accepts_confirmation(),
		"The original ship plate returns at 8.5 seconds with confirmation still gated")
	view.free()


func _skip_releases_with_changed_modifiers() -> void:
	var view := _surface()
	var cg = view.cg
	view.show()
	cg.show_picture(GradientTexture2D.new(), "", false)
	cg.start_playback(Motion.WINDOW)
	cg.advance_playback(1.0, 1000, true)

	var key_down := InputEventKey.new()
	key_down.device = 4
	key_down.physical_keycode = KEY_S
	key_down.shift_pressed = true
	key_down.pressed = true
	var key_up := InputEventKey.new()
	key_up.device = 4
	key_up.physical_keycode = KEY_S
	cg.consume_playback_input(key_down, 1000)
	cg.consume_playback_input(key_up, 1300)
	cg.advance_playback(1.0, 2300, true)
	_check(cg._skip_input == null and cg.playback_elapsed < cg.PLAYBACK_SECONDS,
		"Releasing a changed modifier cannot turn a short skip key press into a full hold")

	cg.clear()
	cg.show_picture(GradientTexture2D.new(), "", false)
	cg.start_playback(Motion.WIND)
	cg.advance_playback(1.0, 2300, true)
	var point: Vector2 = cg._skip.get_global_rect().get_center()
	var mouse_down := InputEventMouseButton.new()
	mouse_down.position = point
	mouse_down.button_index = MOUSE_BUTTON_LEFT
	mouse_down.ctrl_pressed = true
	mouse_down.pressed = true
	var mouse_up := InputEventMouseButton.new()
	mouse_up.position = point
	mouse_up.button_index = MOUSE_BUTTON_LEFT
	cg.consume_playback_input(mouse_down, 2300)
	_check(cg._skip_input == mouse_down, "The skip button recognizes the held pointer")
	cg.advance_playback(0.0, 3800, false)
	_check(not cg.accepts_confirmation(), "A held skip at the final image is not confirmation")
	cg.consume_playback_input(mouse_up, 3820)
	cg.advance_playback(0.0, 3821, true)
	_check(cg._skip_input == null and cg.accepts_confirmation(),
		"A mouse release still unlocks confirmation when Ctrl was released first")
	view.free()


func _surface() -> Control:
	var view := D2.instantiate()
	root.add_child(view)
	return view


func _long_page_and_joypad(bundle: Dictionary) -> void:
	var copy := bundle.duplicate(true)
	var pages: Array = copy["tables"]["dialogues"]["hello"]["pages"]
	pages[0]["text"] = LONG_TEXT.repeat(36)
	var view := _surface()
	var port := Presentation.new(copy, view)
	var replies: Array = []
	port.finished.connect(_collect.bind(replies))
	port.play(DIALOGUE, "long", 0)
	await process_frame
	await process_frame
	_check(view.dialogue._has_more_body() and view.dialogue.scroll.scroll_vertical == 0,
		"Japanese text overflows vertically and starts at the first line")
	_joypad(JOY_BUTTON_A, false)
	_check(view.dialogue.scroll.scroll_vertical == 0, "An unarmed gamepad release has no effect")
	_joypad(JOY_BUTTON_A, true)
	_check(view.dialogue.scroll.scroll_vertical == 0, "Gamepad waits for the matching release")
	_joypad(JOY_BUTTON_A, false)
	_check(view.dialogue.scroll.scroll_vertical > 0 and view.dialogue.body.text == pages[0]["text"]
		and replies.is_empty(), "Gamepad scrolls one screenful without advancing the authored page")
	var passes := 0
	while view.dialogue._has_more_body() and passes < 100:
		_tap(KEY_ENTER)
		passes += 1
	_check(passes < 100 and view.dialogue.body.text == pages[0]["text"] and replies.is_empty(),
		"The last screenful remains readable before leaving the authored page")
	_joypad(JOY_BUTTON_A, true)
	_joypad(JOY_BUTTON_A, false)
	await process_frame
	_check(view.dialogue.speaker.text == "ナギ" and view.dialogue.scroll.scroll_vertical == 0,
		"An authored page transition resets the body scroll")
	_tap(KEY_ENTER)
	_check(replies.size() == 1 and replies[0]["status"] == "done", "Finish the long dialogue exactly once")
	port.play(CG.merged({"allow_cancel": true}), "joypad", 0)
	_joypad(JOY_BUTTON_B, true)
	_joypad(JOY_BUTTON_B, false)
	_check(replies.size() == 2 and replies[1]["status"] == "cancelled", "Gamepad B cancels an allowed CG")
	view.free()


func _joypad(button: JoyButton, down: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = down
	root.push_input(event)
