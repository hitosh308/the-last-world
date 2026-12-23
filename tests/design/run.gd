extends SceneTree

const Exploration := preload("res://scenes/exploration.tscn")
const FontJA := preload("res://assets/exploration/design/NotoSansJP-Exploration.ttf")
const Story := preload("res://src/domain/story/mine_investigation.gd")
const TextJA := preload("res://src/data/exploration_text_ja.gd")

var _directory := "user://proto-006/design-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _route()
	for name in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(_directory.path_join(name))
	DirAccess.remove_absolute(_directory)
	print("PROTO-007C integration: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _route() -> void:
	var legacy := _mount()
	_check(legacy._trial != null and not legacy._design_enabled, "006 retains the legacy entry")
	legacy._open_save_menu()
	_choose(legacy, "Save to manual slot")
	_check(_slot("manual").get("generation") == 1, "produced a save through the legacy entry")
	legacy.free()

	var game := _mount(true)
	var hud: Control = game._hud
	_check(game._design_enabled and game._ground.use_ashford_art, "design entry draws Ashford")
	_check(game._player.position == Vector2(336, 400) and game._camera.limit_right == 1152
		and game._camera.limit_bottom == 768 and game.get_node("Board/Viewport").size == Vector2i(832, 576),
		"spawn, camera bounds and view size match 006")
	game._open_save_menu()
	await process_frame
	_check(_choices_fit(hud), "save menu text and choices fit the card")
	_choose(game, "手動保存を読み込む")
	_check(game._mode == game.Mode.EXPLORE and "読み込みました" in hud._save_status.text
		and game._trial.stage == Story.NOT_STARTED, "loads legacy save using the Japanese UI")

	_interact_at(game, "ashford_guide")
	await process_frame
	var position: Vector2 = game._player.position
	var camera: Vector2 = game._camera.get_screen_center_position()
	var progress: Dictionary = game._trial.committed.duplicate(true)
	_check(hud._dialogue_card.visible and not hud._modal.visible and hud._speaker.text == "マラ"
		and hud._advance.text == "[E] 依頼を受ける", "conversation opens over exploration in Japanese")
	_check(hud._line.get_line_count() == hud._line.get_visible_line_count()
		and hud._dialogue_card.get_rect().end.y < game.get_node("Board").get_rect().end.y,
		"dialogue lines and actions fit inside the map")
	Input.action_press("move_right")
	var grace: float = game._meter._grace
	await physics_frame
	await physics_frame
	_check(game._player.position == position and game._camera.get_screen_center_position() == camera
		and game._player.velocity == Vector2.ZERO and game._meter._grace == grace,
		"holding movement during dialogue freezes player, camera and encounter meter")
	_key(game, KEY_ESCAPE)
	await physics_frame
	await physics_frame
	_check(not hud._dialogue_card.visible and game._player.position == position and game._await_release,
		"Esc closes and held movement is gated")
	_check(game._trial.committed == progress and _slot("auto").is_empty(), "Esc changes no progress or save")
	Input.action_release("move_right")
	await physics_frame
	await physics_frame
	_check(not game._await_release, "new movement is allowed after releasing the key")

	_key(game, KEY_E)
	_key(game, KEY_E, true)
	_check(hud._dialogue_card.visible and _slot("auto").is_empty(), "key echo cannot confirm the request")
	hud._advance.pressed.emit()
	hud._advance.pressed.emit()
	_check(_slot("auto").get("quest_stage") == Story.INVESTIGATING and _slot("auto").get("generation") == 1,
		"repeated accept has one commit and one autosave")
	_check(game._player.position == position, "accept returns to the same location")
	_interact_at(game, "ashford_chart")
	await process_frame
	_check(_choices_fit(hud), "Japanese region destinations fit the card")
	_choose(game, "リードマーシュ")
	_check(game._state.map_id == "reedmarch" and not game._ground.use_ashford_art,
		"the waystone leads to Reedmarch")
	_interact_at(game, "mine_entrance")
	_check(game._state.map_id == Story.MINE and _slot("auto").get("generation") == 2,
		"the mine entrance commits arrival")
	game._return_to_town()
	# The battle integration suite validates how this stage is earned.
	game._trial.stage = Story.DEFEATED
	_interact_at(game, "ashford_guide")
	_key(game, KEY_ESCAPE)
	_check(game._trial.stage == Story.DEFEATED and _slot("auto").get("generation") == 2,
		"Esc on the report prompt keeps the victory unreported")
	_interact_at(game, "ashford_guide")
	_check(hud._advance.text == "[E] 討伐を報告する", "Mara shows the report action")
	_key(game, KEY_E)
	hud._advance.pressed.emit()
	_check(game._trial.stage == Story.COMPLETE and _slot("auto").get("generation") == 3,
		"repeated report has one commit and one autosave")
	_interact_at(game, "ashford_guide")
	_check(not hud._advance.visible and hud._close.visible, "ordinary dialogue offers close only")
	_key(game, KEY_E)
	_check(_slot("auto").get("generation") == 3, "ordinary dialogue does not autosave")

	var missing := ""
	for path in [TextJA.STORY_PATH, "res://src/data/exploration_text_ja.gd",
			"res://src/view/exploration_hud.gd", "res://scenes/exploration.tscn", "res://src/game/exploration.gd"]:
		for character in FileAccess.get_file_as_string(path):
			var code: int = character.unicode_at(0)
			if code > 127 and not FontJA.has_char(code) and character not in missing:
				missing += character
	_check(missing.is_empty(), "Japanese display font covers source strings (%s)" % missing)
	game.free()


func _mount(design: bool = false) -> Node:
	var game := Exploration.instantiate()
	game.prototype_override = "006"
	game.design_override = design
	game.save_directory = _directory
	game.encounter_roll = func() -> float: return 0.99
	root.add_child(game)
	return game


func _interact_at(game: Node, id: String) -> void:
	for event: Dictionary in game._active_events:
		if event["id"] == id:
			game._place_player(game._cell_center(event["at"]))
			_key(game, KEY_E)
			return
	_check(false, "map has event " + id)


func _key(game: Node, physical: Key, echo: bool = false) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = physical
	key.keycode = physical
	key.pressed = true
	key.echo = echo
	game._input(key)


func _choose(game: Node, text: String) -> void:
	for button: Button in game._hud._choices.get_children():
		if button.text == text:
			button.pressed.emit()
			return
	_check(false, "menu contains " + text)


func _choices_fit(hud: Control) -> bool:
	for button: Button in hud._choices.get_children():
		if not hud._modal.get_global_rect().encloses(button.get_global_rect()) \
				or button.get_minimum_size().x > button.size.x:
			return false
	return hud._modal_body.get_line_count() == hud._modal_body.get_visible_line_count()


func _slot(name: String) -> Dictionary:
	var path := _directory.path_join(name + ".json")
	return JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}


func _check(passed: bool, description: String) -> void:
	_checks += 1
	if not passed:
		_failures += 1
		printerr("FAIL: " + description)
