extends "res://tests/vsl/battle/run.gd"

const Presentation := preload("res://src/game/vsl/presentation_port.gd")
const Surface := preload("res://scenes/vsl/presentation/presentation.tscn")
const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const Opening := preload("res://src/view/vsl/ui/dialogue/opening_narration.gd")
const HorizonSurface := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const AsteraPresentation := preload("res://src/game/vsl/ui/exploration/astera_presentation.gd")
const MANIFEST := "res://tests/vsl/presentation/fixtures/manifest.json"
const DIALOGUE := {"kind": "dialogue", "dialogue_id": "hello"}
const CG := {"kind": "show_cg", "asset_id": "memory"}
const VISUAL := {"kind": "play_effect", "cue_id": "signal"}
const AUDIO := {"kind": "play_effect", "cue_id": "sound"}
const COMBINED := {"kind": "play_effect", "cue_id": "pulse"}


class ExplorationInput extends Node:
	var notices := 0

	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action("ui_accept") or event.is_action("ui_cancel"):
			notices += 1


func _run() -> void:
	await _opening_narration()
	var loaded := Fixture.Loader.load(MANIFEST)
	_check(loaded["error"] == null, "Load the fictional bundle using the real ContentLoader")
	if loaded["error"] == null:
		var bundle: Dictionary = loaded["bundle"]
		_assets(bundle)
		_dialogue_and_cg(bundle)
		_portrait_pages(bundle)
		await _mouse_actions(bundle)
		await _cue_lifecycle(bundle)
		_runner_dialogue(bundle)
		_astera_cg_playback(bundle)
		await _runner_battle(bundle)
	await process_frame
	print("VSL PRESENTATION: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _opening_narration() -> void:
	var surface := HorizonSurface.instantiate()
	root.add_child(surface)
	var opening := Opening.new()
	root.add_child(opening)
	var released := [false]
	var completed := []
	opening.finished.connect(func() -> void: completed.append(true))
	_check(opening.start(surface, null, func() -> bool: return released[0]),
		"N01 takes modal ownership of the actual HORIZON dialogue")
	opening.set_process(false)
	await process_frame
	_tap(KEY_ENTER)
	_check(opening._page == 0 and surface.dialogue.advance.disabled,
		"N01 ignores confirmation until the new game input is released")
	released[0] = true
	opening._process(6.99)
	_check(opening._page == 0 and surface.dialogue.body.text.begins_with("地球から、月へ。"),
		"N01 keeps its first subtitle until seven seconds")
	_key(KEY_ENTER, true)
	released[0] = false
	opening._process(0.01)
	_key(KEY_ENTER, false)
	_check(opening._page == 1 and opening._backdrop.projection_visible and surface.audio.stream == null,
		"N01 switches to the silent Lux beat without carrying over a held confirmation")
	released[0] = true
	opening._process(3.0)
	_check(opening._page == 1 and not opening._backdrop.projection_visible,
		"N01 retains the subtitle after the short projection")
	opening._process(7.0)
	opening._process(9.0)
	await process_frame
	_check(opening._page == 2 and completed.is_empty() and surface.visible,
		"N01 retains the final subtitle past 24 seconds until a fresh confirmation")
	_tap(KEY_ESCAPE)
	await process_frame
	_tap(KEY_ENTER)
	_check(opening._closing and completed.is_empty() and surface.visible,
		"N01 accepts a fresh confirmation and keeps the surface through the fade")
	opening._process(Opening.FADE_SECONDS)
	_check(completed.size() == 1 and not surface.visible and surface.claim(1),
		"N01 finishes once and returns the shared presentation surface")
	surface.release(1)
	opening.free()
	surface.free()


func _assets(bundle: Dictionary) -> void:
	var resolver := Resolver.new(bundle)
	var omitted := resolver.resolve(null, "se")
	_check(omitted["error"] == null and omitted["resource"] == null, "Omitted optional material is a successful absence")
	_check(resolver.resolve("", "se")["error"] != null, "An empty supplied ID fails")
	_check(resolver.resolve("absent", "se")["error"]["code"] == "invalid_reference", "Specified unknown material fails")
	_check(resolver.resolve("memory", "portrait")["error"] != null, "Reject mismatched asset kind")
	var cg := resolver.resolve("memory", "cg")
	_check(cg["resource"] is Texture2D and cg["resource"].get_size() == Vector2(480, 270)
		and cg["definition"]["spec_version"] == 1 and cg["definition"]["revision"] == 1
		and not cg["definition"]["rights_ref"].is_empty(), "Resolve physical resource and versioned metadata")

	var copy := bundle.duplicate(true)
	resolver = Resolver.new(copy)
	var entry: Dictionary = copy["tables"]["assets"]["memory"]
	var original: String = entry["res_path"]
	entry["res_path"] = original.replace("memory.tres", "absent.tres")
	_check(resolver.resolve("memory", "cg")["error"]["code"] == "invalid_resource", "Detect missing resource")
	entry["res_path"] = original.replace("memory.tres", "Memory.tres")
	_check(resolver.resolve("memory", "cg")["error"] != null, "Detect path case mismatch")
	entry["res_path"] = copy["tables"]["assets"]["silent"]["res_path"]
	_check(resolver.resolve("memory", "cg")["error"] != null, "Reject a Resource with the wrong engine type")
	entry["res_path"] = original
	entry["size_px"] = [480, 271]
	_check(resolver.resolve("memory", "cg")["error"]["path"] == "assets.memory.size_px", "Detect dimensions changed since validation")

	# The editor ignores build/.gdignore. A malformed cached .tres must still fail a fresh load.
	var file_path := "res://build/vsl-presentation-corrupt-%d.tres" % OS.get_process_id()
	DirAccess.make_dir_recursive_absolute("res://build")
	entry["res_path"] = file_path
	entry["size_px"] = [480, 270]
	var file := FileAccess.open(file_path, FileAccess.WRITE)
	file.store_string(FileAccess.get_file_as_string(original))
	file.close()
	var cached := ResourceLoader.load(file_path)
	file = FileAccess.open(file_path, FileAccess.WRITE)
	file.store_string("[gd_resource type=\"GradientTexture2D\" format=3]\n[resource]\nwidth = [")
	file.close()
	print("Expect Godot resource parser diagnostics for the corrupt test file.")
	_check(cached != null and resolver.resolve("memory", "cg")["error"] != null, "Detect corruption even with a cached resource")
	DirAccess.remove_absolute(file_path)


func _dialogue_and_cg(bundle: Dictionary) -> void:
	var listener := ExplorationInput.new()
	root.add_child(listener)
	var view := _surface()
	var presentation := Presentation.new(bundle, view)
	var replies: Array = []
	presentation.finished.connect(_collect.bind(replies))
	_key(KEY_ENTER, true)
	var before := listener.notices
	presentation.play(DIALOGUE, "dialogue", 2)
	_check(view.visible and view.dialogue.visible and view.dialogue.speaker.text == "案内人"
		and view.dialogue.portrait.texture == null, "An NPC linked to a CharacterDef still has no portrait")
	_check(view.dialogue.body.text == "見張り台を確認してください。"
		and view.dialogue.body.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART
		and view.audio.stream == null, "Show Japanese text with wrapping and no unassigned page SE")
	_key(KEY_ENTER, true, true)
	_key(KEY_ENTER, false)
	_check(view.dialogue.speaker.text == "案内人", "A confirmation held from exploration does not advance a page")
	_key(KEY_ESCAPE, true)
	_key(KEY_ESCAPE, false)
	_check(view.visible and replies.is_empty(), "A dialogue without allow_cancel ignores Escape")
	_key(KEY_ENTER, true)
	for i in range(5):
		_key(KEY_ENTER, true, true)
	_check(view.dialogue.speaker.text == "案内人", "Holding a key with repeat events does not advance")
	_key(KEY_ENTER, false)
	_check(view.dialogue.speaker.text == "ナギ" and view.dialogue.portrait.visible
		and view.dialogue.portrait.texture != null and view.dialogue.body.text == "行こう。", "One release shows the companion page and portrait")
	_check(replies.is_empty(), "Showing the last page still waits for confirmation")
	_key(KEY_ENTER, false)
	_check(replies.is_empty(), "A duplicate release cannot confirm the final page")
	_tap(KEY_ENTER)
	_check(replies == [{"status": "done", "run_token": "dialogue", "step_index": 2}]
		and not view.visible, "The last page emits exactly one correlated completion")
	_check(listener.notices == before, "Presentation key events do not reach exploration's unhandled input")

	presentation.play(CG, "cg", 3)
	var stale: Callable = presentation.get("_action_callback")
	_check(view.cg.visible and view.cg.picture.texture.get_width() == 480 and view.cg.caption.text == "見張り台の記録"
		and view.cg.picture.stretch_mode == TextureRect.STRETCH_KEEP_ASPECT_CENTERED, "CG preserves aspect ratio and displays its caption")
	_tap(KEY_ESCAPE)
	presentation.cancel("dialogue")
	_check(view.cg.visible and replies.size() == 1, "CG with cancellation disabled ignores Escape and a stale host token")
	_tap(KEY_ENTER)
	_check(replies.size() == 2 and replies.back()["status"] == "done", "CG confirms after input")
	presentation.play(CG.merged({"allow_cancel": true}), "cg", 4)
	stale.call("ui_accept")
	presentation._on_action("ui_accept", "old", 4, presentation.get("_epoch"))
	presentation._on_action("ui_accept", "cg", 9, presentation.get("_epoch"))
	_check(view.cg.visible and replies.size() == 2, "Old action callback, wrong token and wrong index cannot finish the new CG")
	_tap(KEY_ESCAPE)
	_check(replies.size() == 3 and replies.back()["status"] == "cancelled", "CG with allow_cancel accepts Escape")
	presentation.play(DIALOGUE.merged({"allow_cancel": true}), "cancel_dialogue", 0)
	_tap(KEY_ESCAPE)
	_check(replies.size() == 4 and replies.back()["status"] == "cancelled", "Cancellable dialogue also accepts Escape")
	presentation.play(CG, "force", 0)
	presentation.cancel("force")
	_check(replies.size() == 4 and not view.visible and view.cg.picture.texture == null,
		"Host force-stop clears a non-cancellable CG after its expectation is withdrawn")

	var copy := bundle.duplicate(true)
	copy["tables"]["assets"]["memory"].erase("caption")
	copy["tables"]["dialogues"]["hello"]["pages"][0]["se_asset_id"] = "absent"
	presentation = Presentation.new(copy, view)
	presentation.set_audio_available(false)
	presentation.finished.connect(_collect.bind(replies))
	presentation.play(CG, "uncaptioned", 0)
	_check(view.cg.visible and not view.cg.caption.visible, "CG without a caption hides its caption label")
	presentation.cancel("uncaptioned")
	presentation.play(DIALOGUE, "bad_se", 0)
	_check(replies.size() == 5 and replies.back()["status"] == "failed" and not view.visible,
		"An assigned missing page SE fails even when audio is disabled")
	view.free()
	listener.free()



func _portrait_pages(bundle: Dictionary) -> void:
	var view := _surface()
	var port := Presentation.new(bundle, view)
	var replies: Array = []
	port.finished.connect(_collect.bind(replies))
	var step := {"kind": "dialogue", "dialogue_id": "expressions"}
	port.play(step, "expressions", 0)
	_check(view.dialogue.portrait.texture is Texture2D and view.dialogue.portrait.texture.get_size() == Vector2(144, 200),
		"A companion page without an override resolves the legacy default")
	var stale: Callable = port.get("_action_callback")
	_tap(KEY_ENTER)
	_check(view.dialogue.speaker.text == "ナギ" and view.dialogue.portrait.texture is Texture2D
		and view.dialogue.portrait.texture.get_size() == Vector2(120, 180), "An explicit same-character portrait replaces the default")
	port.cancel("expressions")
	_check(view.dialogue.portrait.texture == null and replies.is_empty(), "A host cancellation clears the expression silently")
	port.play(step, "expressions", 0)
	stale.call("ui_accept")
	_check(view.dialogue.body.text == "出発しよう。" and replies.is_empty(),
		"A retired page callback cannot advance a dialogue replayed with the same token and index")
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(view.dialogue.portrait.texture is Texture2D and view.dialogue.portrait.texture.get_size() == Vector2(144, 200),
		"Omitting the override after an expression restores the default")
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(view.dialogue.speaker.text == "案内人" and view.dialogue.portrait.texture == null
		and not view.dialogue.portrait.visible, "An NPC clears the preceding companion expression")
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(not view.dialogue.speaker.visible and view.dialogue.portrait.texture == null
		and not view.dialogue.portrait.visible, "Narration clears the preceding companion expression")
	_tap(KEY_ENTER)
	_check(replies == [{"status": "done", "run_token": "expressions", "step_index": 0}],
		"Completing the expression dialogue produces one correlated notification")

	var copy := bundle.duplicate(true)
	copy["tables"]["assets"]["fixture_relief"]["portrait_character_id"] = "ito"
	port = Presentation.new(copy, view)
	port.finished.connect(_collect.bind(replies))
	port.play(step, "bad_expression", 1)
	_tap(KEY_ENTER)
	var failure: Dictionary = replies.back()
	_check(replies.size() == 2 and failure["status"] == "failed" and failure["run_token"] == "bad_expression"
		and failure["step_index"] == 1 and failure["error"]["path"] == "dialogue.pages[1].portrait_asset_id"
		and not view.visible and view.dialogue.portrait.texture == null,
		"An invalid override at playback fails the step and clears the prior page")
	view.free()


func _mouse_actions(bundle: Dictionary) -> void:
	var view := _surface()
	var port := Presentation.new(bundle, view)
	var replies: Array = []
	port.finished.connect(_collect.bind(replies))
	port.play(DIALOGUE, "mouse", 0)
	await process_frame
	var advance: Button = view.dialogue.advance
	_click(advance)
	_check(view.dialogue.speaker.text == "ナギ", "Clicking the dialogue button advances exactly one page")
	_click(advance, true)
	_check(replies.is_empty(), "A double-click cannot close the newly opened page")
	_click(advance)
	_check(replies.size() == 1 and replies.back()["status"] == "done", "A fresh click closes the last page")
	port.play(CG.merged({"allow_cancel": true}), "mouse", 1)
	await process_frame
	_click(view.cg.back)
	_check(replies.size() == 2 and replies.back()["status"] == "cancelled", "The visible CG cancel button uses the same cancellation contract")
	view.free()


func _click(button: Button, double := false) -> void:
	for down in [true, false]:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = MOUSE_BUTTON_LEFT
		mouse.position = button.get_global_rect().get_center()
		mouse.pressed = down
		mouse.double_click = double and down
		root.push_input(mouse, true)


func _cue_lifecycle(bundle: Dictionary) -> void:
	var view := _surface()
	var port := Presentation.new(bundle, view)
	var replies: Array = []
	port.finished.connect(_collect.bind(replies))
	port.play(VISUAL, "cue", 0)
	_check(view.effect.visible and view.effect.texture is Texture2D and view.audio.stream == null, "Visual-only cue shows a texture without SE")
	var old_timeout: Callable = port.get("_cue_callback")
	port.cancel("cue")
	port.set_audio_available(true)
	port.play(AUDIO, "cue", 1)
	old_timeout.call()
	_check(replies.is_empty() and not view.timer.is_stopped(), "A retired timeout cannot end a newer cue")
	_check(not view.effect.visible and view.audio.stream is AudioStream, "Audio-only cue receives the registered stream without a visual")
	await create_timer(0.14).timeout
	_check(replies.size() == 1 and replies.back()["step_index"] == 1 and view.audio.stream == null,
		"Cue timer completes and clears audio independently of stream length")
	port.set_audio_available(false)
	port.play(COMBINED, "cue", 2)
	_check(view.effect.texture is AtlasTexture and view.effect.texture.region.position == Vector2.ZERO
		and view.audio.stream == null, "Combined cue starts its registered clip with the audio gate closed")
	view._update_effect(65)
	_check(view.effect.texture is AtlasTexture and view.effect.texture.region.position == Vector2(48, 0),
		"The registered second frame appears at its duration boundary")
	view._update_effect(130)
	_check(view.effect.texture.region.position == Vector2.ZERO, "Looped clip returns to its first frame")
	await create_timer(0.33).timeout
	_check(replies.size() == 2 and replies.back()["status"] == "done" and not view.visible, "Muted combined cue completes normally")
	port.set_audio_available(true)
	port.play(COMBINED, "cue", 3)
	_check(view.effect.visible and view.audio.stream != null, "Combined cue receives both visual and audio when enabled")
	var removed_timeout: Callable = port.get("_cue_callback")
	root.remove_child(view)
	_check(replies.size() == 3 and replies.back()["error"]["code"] == "presentation_view_lost"
		and view.timer.is_stopped() and not view.effect.visible and view.audio.stream == null,
		"Removing the view fails the active cue once and stops its timer, art and SE")
	removed_timeout.call()
	view.free()
	await create_timer(0.3).timeout
	_check(replies.size() == 3, "Removal and delayed timeout cannot emit a second notice")


func _runner_dialogue(bundle: Dictionary) -> void:
	var view := _surface()
	var world := World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	_check(host.initialize(party)["error"] == null, "Initialize the real RunHost for the encounter with the guide")
	var presentation := Presentation.new(bundle, view, host)
	var runner := Runner.new(host, bundle, party, presentation, null, null, world)
	var controller := Controller.new()
	controller.automatic_input = false
	root.add_child(controller)
	controller.configure(host, runner, bundle)
	var before := host.snapshot()
	var replies: Array = []
	runner.finished.connect(_collect.bind(replies))
	controller.tick(Vector2i.ZERO, 0, true)
	_check(view.dialogue.visible and host.locked(), "Exploration interaction opens real EventRunner dialogue")
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(view.cg.visible and host.snapshot() == before, "EventRunner moves to the CG while the candidate remains unpublished")
	controller.tick(Vector2i.RIGHT, 1, true)
	_check(host.snapshot() == before, "Exploration polling cannot move or fire while the CG owns input")
	_tap(KEY_ESCAPE)
	_check(replies.size() == 1 and replies.back()["status"] == "cancelled" and host.snapshot() == before,
		"Player cancellation discards the event candidate")
	controller.tick(Vector2i.ZERO, 0, true)
	_check(not view.visible and not host.locked(), "The still-held interaction cannot reopen the event")
	controller.tick(Vector2i.ZERO, 0, false)
	controller.tick(Vector2i.ZERO, 0, true)
	_check(view.dialogue.visible, "A fresh interaction starts the event again")
	var old_input: Callable = presentation.get("_action_callback")
	runner.cancel()
	var load_op := host.acquire("load", before["revision"])
	_check(host.commit(before["revision"], load_op["run_token"], before)["error"] == null, "Host accepts a restored state after closing the old operation")
	old_input.call("ui_accept")
	_check(not view.visible and replies.size() == 2 and not host.locked(), "Load cannot be affected by the retired input callback")
	controller.tick(Vector2i.ZERO, 0, false)
	controller.tick(Vector2i.ZERO, 0, false)
	controller.tick(Vector2i.ZERO, 0, true)
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(replies.size() == 3 and replies.back()["status"] == "completed"
		and host.snapshot()["flags"]["met_guide"] and host.snapshot()["growth"]["members"].has("ito"),
		"Only successful presentation completion lets EventRunner commit the event effects")
	controller.free()
	view.free()


func _astera_cg_playback(fixture_bundle: Dictionary) -> void:
	var bundle := fixture_bundle.duplicate(true)
	var ids := AsteraPresentation.PROTECTED_CGS
	for id: String in ids:
		bundle["tables"]["assets"][id] = bundle["tables"]["assets"]["memory"].merged({"id": id}, true)
	bundle["tables"]["events"]["meet_guide"]["steps"][1]["asset_id"] = ids[0]
	var view := HorizonSurface.instantiate()
	root.add_child(view)
	var cg: AsteraPresentation.CgView = view.cg
	var world := World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var field := AsteraPresentation.H2.new()
	var presentation := AsteraPresentation.new(bundle, view, host, field, {})
	var runner := Runner.new(host, bundle, party, presentation, null, null, world)
	var replies := []
	runner.finished.connect(_collect.bind(replies))
	_check(host.initialize(party)["error"] == null, "Initialize the real host and protected-CG event")
	var before := host.snapshot()
	var trigger := {"kind": "interact", "map_id": "glade", "map_entry_token": host.map_entry_token(), "source_id": "guide"}
	_check(runner.start(trigger), "Start the authored CG through the real runner")
	_tap(KEY_ENTER)
	_tap(KEY_ENTER)
	_check(cg.playback_active and cg.picture.texture != null and not cg.advance.visible,
		"Astera CG01 opens the original with protected input")
	runner.poll(runner._deadline + 1)
	_check(host.locked() and host.snapshot() == before and replies.is_empty()
		and not presentation.awaits_player("stale", 1), "A live matching CG may wait without timing out")
	cg.advance_playback(0.79, 0, true)
	cg.consume_playback_input(_skip_key(true), 0)
	cg.advance_playback(0.01, 1600, false)
	cg.consume_playback_input(_skip_key(false), 1600)
	_check(not cg.advance.visible, "A hold begun during the initial lockout does not carry through it")
	cg.advance_playback(0.01, 1600, true)
	for i in 100:
		_tap(KEY_ENTER)
		_tap(KEY_S)
	cg.advance_playback(0, 1600, true)
	cg.consume_playback_input(_skip_key(true), 2000)
	cg.consume_playback_input(_skip_key(false), 3499)
	_check(not cg.advance.visible and replies.is_empty(), "Short presses and a 1499 ms hold never advance CG01")
	cg.advance_playback(0, 3500, true)
	cg.consume_playback_input(_skip_key(true), 3500)
	cg.advance_playback(0.5, 4000, false)
	cg.notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	cg.advance_playback(9.0, 5500, false)
	cg.notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	cg.consume_playback_input(_skip_key(false), 5500)
	_check(not cg.advance.visible and cg.playback_elapsed < 2.0, "Focus loss pauses playback and discards a hold")
	cg.advance_playback(0, 5500, true)
	cg.consume_playback_input(_skip_pad(true, 1), 5500)
	cg.consume_playback_input(_skip_pad(false, 2), 6900)
	_check(cg._skip_input != null and cg._skip_input.device == 1, "Only the same gamepad can release the held skip")
	cg._joy_connection_changed(1, false)
	cg.advance_playback(0, 7000, true)
	_check(cg._skip_input == null and not cg.advance.visible, "Disconnecting the gamepad drops an incomplete hold")
	cg.consume_playback_input(_skip_key(true), 7000)
	cg.advance_playback(1.5, 8500, false)
	_tap(KEY_ENTER)
	_check(cg.playback_elapsed == cg.PLAYBACK_SECONDS and not cg.advance.visible and replies.is_empty(),
		"A 1500 ms hold reaches the final CG without confirming it")
	cg.consume_playback_input(_skip_key(false), 8500)
	_check(cg.advance.visible and cg.advance.disabled and host.snapshot() == before,
		"The skip release does not publish pending event changes")
	cg.advance_playback(0, 8500, true)
	var old_action: Callable = presentation.get("_action_callback")
	_tap(KEY_ENTER)
	old_action.call("ui_accept")
	_check(replies.size() == 1 and replies[0]["status"] == "completed" and not host.locked()
		and host.snapshot()["flags"]["met_guide"] and not cg.playback_active,
		"Fresh confirmation commits once and retires the old presentation callback")

	var results := []
	presentation.finished.connect(_collect.bind(results))
	presentation.play(CG.merged({"asset_id": ids[1]}, true), "storm", 1)
	cg.advance_playback(9.99, 9000, true)
	_key(KEY_ENTER, true)
	cg.advance_playback(0.01, 9100, false)
	_key(KEY_ENTER, false)
	_check(results.is_empty() and cg.advance.visible and cg.advance.disabled,
		"A confirm key held across the natural end of CG02 does not carry over")
	cg.advance_playback(0, 9100, true)
	_tap(KEY_ENTER)
	_check(results.size() == 1 and results[0]["status"] == "done" and not cg.visible,
		"CG02 naturally reaches its confirmation and releases the surface")
	presentation.play(CG, "ordinary", 1)
	_tap(KEY_ENTER)
	_check(results.size() == 2 and not cg.visible, "Other CGs keep the ordinary D2 confirmation")
	bundle["tables"]["assets"].erase(ids[1])
	presentation.play(CG.merged({"asset_id": ids[1]}, true), "missing", 1)
	_check(results.size() == 3 and results.back()["status"] == "failed" and not cg.playback_active,
		"A missing registered CG takes the existing failure path without leaving input owned")
	runner.shutdown()
	field.free()
	view.free()


func _skip_key(pressed: bool) -> InputEventKey:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_S
	event.pressed = pressed
	return event


func _skip_pad(pressed: bool, device: int) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_Y
	event.device = device
	event.pressed = pressed
	return event


func _runner_battle(presentation_bundle: Dictionary) -> void:
	var loaded := Fixture.load_bundle("duo")
	_check(loaded["error"] == null, "Load the real battle integration fixture")
	if loaded["error"] != null:
		return
	var bundle: Dictionary = loaded["bundle"].duplicate(true)
	for table in ["events", "assets", "cues"]:
		bundle["tables"][table] = presentation_bundle["tables"][table]
	Data.freeze(bundle)
	var world := World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var battle_port := Port.new(host, bundle)
	var view := _surface()
	var broken := Presentation.new(bundle, view, host, func(_cell: Vector2) -> Variant: return null)
	var runner := Runner.new(host, bundle, party, broken, battle_port, null, world)
	_check(host.initialize(party)["error"] == null and _enter_lookout(host), "Enter the fixed encounter map with real ports")
	var location := {"map_id": "lookout", "position_cell": [1.5, 1.5], "facing": "east"}
	_check(host.move(location, host.map_entry_token())["error"] == null, "Approach the fixed encounter trigger")
	var before := host.snapshot()
	var starts: Array = []
	var replies: Array = []
	var failures: Array = []
	var presentation_replies: Array = []
	broken.finished.connect(_collect.bind(presentation_replies))
	runner.battle_started.connect(func(request: Dictionary, attempt: Dictionary) -> void:
		starts.append({"request": request, "attempt": attempt}))
	runner.finished.connect(_collect.bind(replies))
	runner.step_failed.connect(_collect.bind(failures))
	var trigger := {"kind": "interact", "map_id": "lookout", "map_entry_token": host.map_entry_token(), "source_id": "guard"}
	_check(runner.start(trigger) and starts.size() == 1, "EventRunner starts one real fixed battle")
	if starts.is_empty():
		runner.shutdown()
		view.free()
		return
	var battle: RefCounted = starts[0]["attempt"]["battle"]
	var result := _play(battle.session, ["art/flash"], "attack")
	_check(result.get("outcome") == "victory", "Win the real fixed battle")
	var scene: Control = battle.scene
	scene.set("_snapshot", battle.session.get_snapshot())
	root.add_child(scene)
	scene._request_exit("return")
	_check(failures.size() == 1 and failures.back()["code"] == "invalid_projection"
		and replies.is_empty() and host.snapshot() == before and host.locked(),
		"Post-battle presentation failure preserves live state and holds the staged outcome")
	_check(not runner.retry_step(broken), "EventRunner requires a fresh port for the same step")
	var cells: Array = []
	var retry := Presentation.new(bundle, view, host, func(cell: Vector2) -> Vector2:
		cells.append(cell)
		return cell * 60.0)
	_check(runner.retry_step(retry) and view.effect.visible, "Retry with a new port opens the targeted cue")
	var placement: Array = host.projection()["placements"]["guard"]["cell"]
	var center := Vector2(placement[0] + 0.5, placement[1] + 0.5)
	_check(not cells.is_empty() and cells[0] == center
		and view.effect.position == center * 60.0 - Vector2(48, 24), "Target uses projected placement cell center and renderer conversion")
	if not presentation_replies.is_empty():
		var reply: Dictionary = presentation_replies[0].duplicate()
		reply.erase("error")
		reply["status"] = "done"
		broken.finished.emit(reply)
		retry.finished.emit(reply.merged({"run_token": "stale"}, true))
		retry.finished.emit(reply.merged({"step_index": 7}, true))
	_check(replies.is_empty() and host.snapshot() == before and view.effect.visible,
		"Old port, wrong token and wrong index cannot consume the new expectation")
	await create_timer(0.34).timeout
	var live := host.snapshot()
	var exp_awarded: int = result.get("rewards", {}).get("character_exp", {}).get("nagi", 0)
	_check(replies.size() == 1 and replies.back()["status"] == "completed" and not host.locked()
		and live["revision"] == before["revision"] + 1 and live["encounter_serial"] == 1
		and live["completed_event_ids"].has("clear_lookout")
		and live["claimed_reward_ids"].has("fixed:lookout_guard") and live["claimed_reward_ids"].has("lookout_reward"),
		"Retry commits one fixed victory and one event reward together")
	_check(starts.size() == 1 and exp_awarded > 0 and live["growth"]["members"]["nagi"]["exp"] ==
		before["growth"]["members"]["nagi"]["exp"] + exp_awarded
		and live["growth"]["equipment_instances"].has(battle.start["battle_id"] + ":equipment:enemy:sentinel"),
		"Presentation retry does not replay battle or duplicate EXP or loot")
	runner.shutdown()
	view.free()


func _surface() -> Control:
	var view := Surface.instantiate()
	root.add_child(view)
	return view


func _collect(reply: Dictionary, output: Array) -> void:
	output.append(reply)


func _tap(key: Key) -> void:
	_key(key, true)
	_key(key, false)


func _key(key: Key, down: bool, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = down
	event.echo = echo
	root.push_input(event)
