extends "res://tests/vsl/presentation/run.gd"

const D2 := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const LONG_TEXT := "「見張り台へ行こう。」風が強くなった。案内人の言葉を思い出しながら、崖沿いの細い道を進んだ。"


func _run() -> void:
	var loaded := Fixture.Loader.load(MANIFEST)
	_check(loaded["error"] == null, "Load UI-IMP-04-C fixtures through ContentLoader")
	if loaded["error"] == null:
		var bundle: Dictionary = loaded["bundle"]
		_dialogue_and_cg(bundle)
		_portrait_pages(bundle)
		await _mouse_actions(bundle)
		await _cue_lifecycle(bundle)
		_runner_dialogue(bundle)
		await _runner_battle(bundle)
		await _long_page_and_joypad(bundle)
	await process_frame
	print("VSL UI-IMP-04: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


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
