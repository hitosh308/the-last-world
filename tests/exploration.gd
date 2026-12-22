extends RefCounted

const Driver := preload("res://tests/battle/integration/battle_driver.gd")

const Data := preload("res://src/data/exploration_loader.gd")
const State := preload("res://src/domain/exploration_state.gd")
const EncounterMeter := preload("res://src/domain/encounter_meter.gd")
const SCENE_PATH := "res://scenes/exploration.tscn"
const MODAL_CONTENT := "Overlay/Center/Card/Margin/Content/"

var _check: Callable
var _rolls := 0


func run(tree: SceneTree, check: Callable) -> void:
	_check = check
	var result := Data.load_world()
	_check.call("loads world data and the three regions", result.get("data", {}).get("maps", {}).size() == 3)
	if result.has("error"):
		return
	var world: Dictionary = result["data"]
	_test_validation(world)
	_test_state(world)
	_test_meter()
	await _test_scene(tree)


func _test_validation(world: Dictionary) -> void:
	_check.call("reports missing world data", Data.load_world("res://tests/missing-world.json").has("error"))
	_check.call("rejects malformed world JSON", Data.parse("{bad").has("error"))
	_check.call("rejects a non-object world", Data.parse("[]").has("error"))

	var bad := world.duplicate(true)
	bad["maps"]["ashford"]["layout"][0] = ".###################################"
	_reject("walkable perimeter", bad, "perimeter")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["layout"][1] = "#."
	_reject("non-rectangular layout", bad, "rectangular")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["layout"][0] = "?###################################"
	_reject("unknown tile", bad, "Unknown tile")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["atlas"] = "res://assets/exploration/missing.png"
	_reject("missing tile atlas", bad, "atlas")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["spawns"]["square"] = [0, 0]
	_reject("blocked spawn", bad, "walkable")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["spawns"]["square"] = [10.2, 12]
	_reject("non-integer cell", bad, "walkable")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["events"][0]["lines"] = [""]
	_reject("blank dialogue", bad, "Dialogue")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["events"][1]["id"] = "ashford_guide"
	_reject("duplicate event ID", bad, "Duplicate event")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["events"][1]["at"] = [4, 11]
	_reject("overlapping events", bad, "separate cells")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["events"][2]["spawn"] = "missing"
	_reject("invalid direct exit spawn", bad, "Invalid exit")
	bad = world.duplicate(true)
	bad["destinations"][2]["spawn"] = "missing"
	_reject("invalid world destination spawn", bad, "Invalid world destination")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["unlock_on_visit"] = ["missing"]
	_reject("unknown unlock target", bad, "unlock_on_visit")
	bad = world.duplicate(true)
	bad["start_map"] = "hollow_mine"
	_reject("locked starting map", bad, "Starting map")
	bad = world.duplicate(true)
	bad["maps"]["ashford"]["random"] = world["maps"]["reedmarch"]["random"]
	_reject("random encounters in town", bad, "Towns")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["random"]["chance"] = 1.5
	_reject("out-of-range probability", bad, "probability")
	bad = world.duplicate(true)
	bad["maps"]["reedmarch"]["random"]["ids"] = ["gate_warden"]
	_reject("fixed ID in random table", bad, "references a fixed")
	bad = world.duplicate(true)
	bad["maps"]["hollow_mine"]["events"][2]["encounter"] = "shale_bat"
	_reject("random ID in fixed event", bad, "Fixed event")


func _reject(label: String, document: Dictionary, reason: String) -> void:
	var error: String = Data.parse(JSON.stringify(document)).get("error", "")
	_check.call("rejects %s" % label, reason in error)


func _test_state(world: Dictionary) -> void:
	var state := State.new(world)
	_check.call("blocked map and invalid spawn leave the active map intact",
		not state.visit("hollow_mine", "landing") and not state.visit("reedmarch", "bad")
		and state.map_id == "ashford")
	_check.call("visiting the field unlocks the dungeon",
		state.visit("reedmarch", "road") and state.is_unlocked("hollow_mine"))
	_check.call("chest is acquired once", state.open_chest("roadside_chest")
		and not state.open_chest("roadside_chest"))
	_check.call("acquisition survives revisiting the field",
		state.visit("hollow_mine", "landing") and state.visit("reedmarch", "mine_trail")
		and state.is_chest_open("roadside_chest"))
	_check.call("fresh session starts unopened", not State.new(world).is_chest_open("roadside_chest"))
	_check.call("bad battle ID or mismatched type is rejected",
		state.begin_battle("fixed", "missing", Vector2.ZERO).is_empty()
		and state.begin_battle("fixed", "mire_fox", Vector2.ZERO).is_empty())
	var position := Vector2(417.5, 368.25)
	var battle := state.begin_battle("random", "mire_fox", position)
	_check.call("battle payload identifies the type, encounter and return point", battle == {
		"kind": "random", "encounter_id": "mire_fox", "map_id": "reedmarch", "position": position,
	})
	_check.call("pending battle rejects a second battle and travel",
		state.begin_battle("fixed", "gate_warden", Vector2.ONE).is_empty()
		and not state.visit("ashford", "square"))
	_check.call("battle return is consumed once and travel resumes",
		state.finish_battle() == battle and state.finish_battle().is_empty()
		and state.visit("ashford", "square"))


func _test_meter() -> void:
	var sequence := [0.5, 0.49, 0.999, 0.0, 0.0]
	var meter := EncounterMeter.new(func() -> float: return sequence.pop_front())
	var table := {"interval": 64.0, "chance": 0.5, "ids": ["first", "second"]}
	meter.reset({}, 0.0)
	_check.call("town and stillness consume no random numbers", meter.advance(1000.0).is_empty()
		and sequence.size() == 5)
	meter.reset(table, 144.0)
	_check.call("stationary attempts and entry grace consume no random numbers",
		meter.advance(0.0).is_empty() and meter.advance(143.0).is_empty() and sequence.size() == 5)
	_check.call("fractional distance accumulates to the next check",
		meter.advance(64.0).is_empty() and sequence.size() == 5)
	_check.call("roll at the probability boundary is a miss", meter.advance(1.0).is_empty()
		and sequence.size() == 4)
	_check.call("successful roll selects an encounter with the injected RNG",
		meter.advance(64.0) == "second" and sequence.size() == 2)
	meter.reset(table, 144.0)
	_check.call("battle return clears progress and requires grace plus a full interval",
		meter.advance(207.0).is_empty() and sequence.size() == 2 and meter.advance(1.0) == "first")
	var certain := EncounterMeter.new(func() -> float: return 1.0)
	certain.reset({"interval": 64.0, "chance": 1.0, "ids": ["first", "second"]}, 0.0)
	_check.call("a 100 percent chance also accepts the RNG's upper endpoint", certain.advance(64.0) == "second")


func _test_scene(tree: SceneTree) -> void:
	var scene_path: String = ProjectSettings.get_setting("application/run/main_scene")
	var packed := load(scene_path) as PackedScene
	_check.call("exploration is the project entry point", scene_path == SCENE_PATH and packed != null)
	if scene_path != SCENE_PATH or packed == null:
		return
	var scene := packed.instantiate()
	scene.encounter_roll = func() -> float:
		_rolls += 1
		return 0.0
	scene._battle_seeds.seed = 420
	tree.root.add_child(scene)
	var player := scene.get_node("Board/Viewport/World/Player") as CharacterBody2D
	var camera := player.get_node("Camera") as Camera2D
	var hud := scene.get_node("UI/HUD") as Control
	var overlay := hud.get_node("Overlay") as Control
	var tag := hud.get_node(MODAL_CONTENT + "Tag") as Label
	var body := hud.get_node(MODAL_CONTENT + "Body") as Label
	var choices := hud.get_node(MODAL_CONTENT + "Choices") as VBoxContainer
	var notice := hud.get_node("Region/Notice") as Label
	var name_label := hud.get_node("Region/Name") as Label
	await _frames(tree, 2)
	_check.call("town initializes at its data spawn with a following camera",
		player.position == Vector2(336, 400) and name_label.text == "Ashford" and camera.is_current())

	await _move(tree, ["move_down"], 18)
	_check.call("character collides with the town fence rather than crossing it",
		player.position.y > 400.0 and player.position.y <= 406.1 and _rolls == 0)
	await _move(tree, ["move_up"], 2)
	var start := player.position
	await _move(tree, ["move_right", "move_up"], 10)
	_check.call("scene applies normalized diagonal movement",
		is_equal_approx(start.distance_to(player.position), 184.0 / 60.0 * 10.0))
	await _move(tree, ["move_right"], 8)
	await _interact(tree)
	_check.call("NPC interaction opens its first dialogue line",
		overlay.visible and tag.text == "DIALOGUE" and "waystone" in body.text)
	var paused_at := player.position
	Input.action_press("move_right")
	await _frames(tree, 18)
	await _interact(tree)
	_check.call("second dialogue line advances with movement paused",
		player.position == paused_at and "Reedmarch" in body.text)
	await _interact(tree)
	await _frames(tree, 12)
	_check.call("held movement cannot leak out of a closed dialogue",
		not overlay.visible and player.position == paused_at)
	Input.action_release("move_right")
	await _frames(tree, 2)

	await _move(tree, ["move_right"], 46)
	_check.call("camera scrolls as the player moves east", camera.get_screen_center_position().x > 416.0)
	await _interact(tree)
	_check.call("world map shows locked regions before the field visit",
		overlay.visible and tag.text == "WORLD MAP" and choices.get_child_count() == 4
		and (choices.get_child(2) as Button).disabled)
	if tag.text != "WORLD MAP":
		scene.free()
		return
	(choices.get_child(1) as Button).pressed.emit()
	await _frames(tree, 2)
	_check.call("world selection starts Reedmarch at its road spawn",
		not overlay.visible and player.position == Vector2(208, 368) and name_label.text == "Reedmarch")

	await _move(tree, ["move_right"], 14)
	await _interact(tree)
	_check.call("opening the chest reports the item", notice.text == "Found  ·  Copper token")
	await _interact(tree)
	_check.call("opening the chest again reports it empty", notice.text == "The chest is empty.")
	await _move(tree, ["move_right"], 78)
	var battle_position := player.position
	_check.call("accepted field movement opens exactly one random battle",
		scene._battle != null and scene._battle.start["formation_id"] == "reedmarch_fox"
		and not hud.visible and _rolls == 2)
	var escaped := await _finish_battle(tree, scene, Driver.prefer.bind(["escape"]))
	_check.call("battle return restores the exact location",
		escaped == "escaped" and hud.visible and scene._battle == null and player.position == battle_position)
	await _move(tree, ["move_right"], 120)
	_check.call("holding against a field obstacle after return cannot trigger a random battle",
		scene._battle == null and absf(player.position.x - 438.0) < 0.2 and _rolls == 2)

	# Stage the next approach next to an exit so this check is independent of further rolls.
	player.position = Vector2(528, 400)
	await _interact(tree)
	await _frames(tree, 2)
	_check.call("the direct mine entrance selects the landing spawn",
		name_label.text == "Hollow Mine" and player.position == Vector2(208, 368))
	await _move(tree, ["move_right"], 31)
	await _interact(tree)
	var fixed_position := player.position
	_check.call("the lantern seal opens the fixed encounter independently of movement RNG",
		scene._battle != null and scene._battle.start["formation_id"] == "mine_warden"
		and not hud.visible and _rolls == 2)
	var won := await _finish_battle(tree, scene, Driver.fight_warden)
	_check.call("fixed battle return also keeps the player in place",
		won == "victory" and hud.visible and scene._battle == null and player.position == fixed_position)
	player.position = Vector2(144, 432)
	await _interact(tree)
	_check.call("the dungeon stairs return to the field's trail spawn",
		name_label.text == "Reedmarch" and player.position == Vector2(528, 400))
	player.position = Vector2(272, 368)
	await _interact(tree)
	_check.call("the chest stays empty after returning to Reedmarch", notice.text == "The chest is empty.")
	scene.free()


func _finish_battle(tree: SceneTree, scene: Node, choose: Callable) -> String:
	if scene._battle == null:
		return ""
	var fight := Driver.finish(scene._battle, choose)
	var result: Dictionary = fight.get("result", {})
	if result.get("available_actions", []) == ["return"]:
		scene._battle.scene._view.exit_selected.emit("return")
		await tree.process_frame
	return result.get("outcome", "")


func _frames(tree: SceneTree, count: int) -> void:
	for _frame in count:
		await tree.physics_frame


func _move(tree: SceneTree, actions: Array, frames: int) -> void:
	for action in actions:
		Input.action_press(action)
	await _frames(tree, frames)
	for action in actions:
		Input.action_release(action)
	await _frames(tree, 2)


func _interact(tree: SceneTree) -> void:
	var key := InputEventKey.new()
	key.physical_keycode = KEY_E
	key.pressed = true
	Input.parse_input_event(key)
	await tree.process_frame
	key = InputEventKey.new()
	key.physical_keycode = KEY_E
	Input.parse_input_event(key)
	await tree.process_frame
