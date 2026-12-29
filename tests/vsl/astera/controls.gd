extends SceneTree
## Exercise the production launch and input ownership with synthetic gamepad events.

const Launch := preload("res://src/game/vsl/launch.gd")
const Details := preload("res://src/view/vsl/ui/exploration/details.gd")
const ENTRY := Vector2i(4, 7)

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DirAccess.dir_exists_absolute("user://vsl") or FileAccess.file_exists("user://vsl"):
		printerr("Run the Astera controls test with an empty user profile.")
		quit(2)
		return
	if _check(change_scene_to_file("res://scenes/exploration.tscn") == OK, "Open the public entry scene"):
		await _verify_route()
	print("ASTERA CONTROLS: %d passed, %d failed" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _verify_route() -> void:
	if not _check(await _until(func() -> bool: return current_scene is Launch), "Enter the production VSL launch"):
		return
	var game := current_scene as Launch
	if not _check(game.startup_error == null and game._astera and await _until(
		func() -> bool: return game._flow.navigation.top() is Launch.Flow.Title and not game._publisher.visible),
		"The Astera title waits for input after the publisher logo"):
		return
	var title := game._flow.navigation.top() as Launch.Flow.Title
	_check(title.new_game.has_focus() and title.resume.disabled, "New Game has focus on a clean profile")
	title.settings.grab_focus()
	await _tap(JOY_BUTTON_A)
	var audio := game._flow.navigation.top() as Launch.AudioSettings
	if not _check(audio != null and audio.initial_focus.has_focus(), "A opens title sound settings"):
		return
	await _tap(JOY_BUTTON_A)
	var preferences := Launch.VolumePreferences.new()
	preferences.read()
	_check(is_equal_approx(game._music.volume_linear, 0.9) and preferences.levels["music"] == 90
		and is_equal_approx(game._surface.audio.volume_linear, 1.0), "BGM changes immediately and persists independently")
	await _tap(JOY_BUTTON_B)
	_check(game._flow.navigation.top() == title and title.settings.has_focus(), "B returns to the title settings entry")
	title.new_game.grab_focus()
	await _tap(JOY_BUTTON_A)
	if not _check(is_instance_valid(game._opening) and _cell(game) == ENTRY, "Gamepad A starts the opening at the lab"):
		return
	await _tap(JOY_BUTTON_START)
	_check(game._flow.navigation.depth() == 0 and not game._exploration._world_has_input,
		"Start cannot open the menu over the opening")
	for index in range(3):
		if not _check(await _until(func() -> bool:
			return is_instance_valid(game._opening) and not game._surface.dialogue.advance.disabled),
			"Opening page %d accepts a fresh input" % (index + 1)):
			return
		await _tap(JOY_BUTTON_A)
	if not _check(await _until(func() -> bool: return _ready_for_movement(game)), "The opening returns input to the lab"):
		return
	_check(_cell(game) == ENTRY and game._world._context.text == "十字キー　移動", "The first-move hint names the D-pad")
	await _tap(JOY_BUTTON_BACK)
	var details := game._flow.navigation.top() as Details
	if not _check(details != null and details._controls.text.contains("Startでメニュー"), "View opens the gamepad instructions"):
		return
	await _tap(JOY_BUTTON_B)
	if not _check(await _until(func() -> bool: return _ready_for_movement(game)), "B closes the details and restores movement"):
		return
	await _tap(JOY_BUTTON_START)
	var menu := game._flow.navigation.top() as Launch.Flow.Menu
	if not _check(menu != null and menu.save.disabled and menu.load_game.has_focus(),
		"Start opens the menu with saving disabled at the lab entry"):
		return
	menu.settings.grab_focus()
	await _tap(JOY_BUTTON_A)
	audio = game._flow.navigation.top() as Launch.AudioSettings
	if not _check(audio != null, "The exploration menu also opens sound settings"):
		return
	var effects: Button = audio.find_child("EffectsDown", true, false)
	var before := game.host.snapshot()
	effects.grab_focus()
	for _i in 10:
		effects.pressed.emit()
	preferences.read()
	_check(is_zero_approx(game._surface.audio.volume_linear) and preferences.levels["effects"] == 0
		and _cell(game) == ENTRY and game.host.snapshot() == before,
		"Effects can be silenced without moving or changing the saved run")
	await _tap(JOY_BUTTON_B)
	_check(menu.settings.has_focus() and game._flow.navigation.top() == menu, "B restores the menu's Settings focus")
	menu.load_game.grab_focus()
	await _tap(JOY_BUTTON_A)
	var slots := game._flow.navigation.top() as Launch.Flow.Slots
	if not _check(slots != null and slots.action.disabled, "The empty load slots cannot restore a run"):
		return
	await _tap(JOY_BUTTON_B)
	_check(game._flow.navigation.top() == menu and menu.load_game.has_focus(), "B restores the original menu focus")
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	await _tap(JOY_BUTTON_B)
	await physics_frame
	_check(_cell(game) == ENTRY and not _ready_for_movement(game),
		"Holding a direction through menu close does not move Kai")
	_button(JOY_BUTTON_DPAD_RIGHT, false)
	if not _check(await _until(func() -> bool: return _ready_for_movement(game)), "Releasing the direction restores movement"):
		return
	if not _check(await _walk_until(JOY_BUTTON_DPAD_LEFT, func() -> bool: return _cell(game).x == 3),
		"The D-pad moves Kai toward the window"):
		return
	if not _check(await _walk_until(JOY_BUTTON_DPAD_UP, func() -> bool:
		return game._exploration._target == "fogged_window"), "The real window becomes the selected interaction"):
		return
	_check(game._world._context.text.begins_with("[A]"), "The window prompt shows the gamepad button")
	await _tap(JOY_BUTTON_A)
	await _verify_window(game)


func _verify_window(game: Launch) -> void:
	var cg := game._surface.cg as Launch.AsteraPresentation.CgView
	for page in range(8):
		if cg.playback_active:
			break
		if not game._surface.dialogue.is_visible_in_tree():
			break
		await _tap(JOY_BUTTON_A)
	if not _check(cg.playback_active and game.host.locked(), "A starts the official protected window CG"):
		return
	if not _check(await _until(func() -> bool: return not cg._skip.disabled), "The skip control becomes available"):
		return
	await _tap(JOY_BUTTON_A)
	await _tap(JOY_BUTTON_Y)
	_check(cg.playback_active and not cg.accepts_confirmation(), "A and a short Y press leave the CG playing")
	if not _check(await _until(func() -> bool: return not cg._skip.disabled), "A neutral frame rearms the skip control"):
		return
	_button(JOY_BUTTON_Y, true)
	var skipped := await _until(func() -> bool: return cg.playback_elapsed >= cg.PLAYBACK_SECONDS, 3500)
	_check(skipped and not cg.accepts_confirmation() and game.host.locked(), "Y held for the full interval waits for release")
	_button(JOY_BUTTON_Y, false)
	if not _check(await _until(cg.accepts_confirmation) and game.host.locked(), "Releasing Y leaves the confirmation pending"):
		return
	await _tap(JOY_BUTTON_A)
	for page in range(8):
		if not game.host.locked() or not game._surface.dialogue.is_visible_in_tree():
			break
		await _tap(JOY_BUTTON_A)
	_check(await _until(func() -> bool: return _ready_for_movement(game))
		and game.host.snapshot()["scenario_node_id"] == "vs_s00_window_seen",
		"A confirms once and returns control after the window event")


func _cell(game: Launch) -> Vector2i:
	return Launch.RunHost.State.location_cell(game.host.snapshot()["location"])


func _ready_for_movement(game: Launch) -> bool:
	return game._exploration._world_has_input and not game._exploration._release_required


func _walk_until(button: JoyButton, predicate: Callable) -> bool:
	_button(button, true)
	var reached := await _until(predicate, 3000)
	_button(button, false)
	await physics_frame
	return reached


func _tap(button: JoyButton) -> void:
	_button(button, true)
	await physics_frame
	await physics_frame
	_button(button, false)
	await process_frame


func _button(button: JoyButton, pressed: bool) -> void:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _until(predicate: Callable, timeout_ms := 6000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not predicate.call():
		if Time.get_ticks_msec() >= deadline:
			return false
		await process_frame
	return true


func _check(ok: bool, label: String) -> bool:
	if ok:
		_passed += 1
		print("PASS: " + label)
	else:
		_failed += 1
		printerr("FAIL: " + label)
	return ok
