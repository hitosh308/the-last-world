extends SceneTree

const BattleIntegration := preload("res://tests/battle/integration/suite.gd")

const FieldLoader := preload("res://src/data/field_loader.gd")
const Movement := preload("res://src/domain/movement.gd")
const ExplorationSuite := preload("res://tests/exploration.gd")
const LEGACY_SCENE := "res://scenes/prototype.tscn"

var _total := 0
var _failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_data()
	_test_movement()
	_test_input_map()
	await _test_legacy_scene()
	await ExplorationSuite.new().run(self, _check)
	print("PROTO-001/002: %d passed, %d failed, %d total" % [_total - _failed, _failed, _total])
	await BattleIntegration.new().run(self, _check)
	print("RESULT: %d passed, %d failed, %d total" % [_total - _failed, _failed, _total])
	quit(1 if _failed > 0 else 0)


func _test_data() -> void:
	var result := FieldLoader.load_field()
	var data: Dictionary = result.get("data", {})
	_check("loads the external JSON", data.get("field_name") == "Prototype Field"
		and data.get("field_description") == "Free movement inside\nthe test area."
		and data.get("spawn") == Vector2(359, 206) and data.get("movement_speed") == 220.0)
	_check("reports missing data file", FieldLoader.load_field("res://tests/missing.json").has("error"))
	_check("rejects malformed JSON", FieldLoader.parse("{ broken").has("error"))
	_check("rejects non-object JSON", FieldLoader.parse("[]").has("error"))
	_check("rejects missing field name", FieldLoader.parse("{}").has("error"))
	_check("rejects blank description", FieldLoader.parse(_field_json(" ", "[359, 206]", "220")).has("error"))
	_check("rejects invalid coordinate type", FieldLoader.parse(_field_json("Test", '["359", 206]', "220")).has("error"))
	_check("rejects an out-of-bounds spawn", FieldLoader.parse(_field_json("Test", "[0, 0]", "220")).has("error"))
	_check("rejects zero speed", FieldLoader.parse(_field_json("Test", "[359, 206]", "0")).has("error"))
	_check("accepts the lower-right boundary", FieldLoader.parse(_field_json("Test", "[694, 388]", "220")).has("data"))


func _field_json(description: String, spawn: String, speed: String) -> String:
	return '{"field_name":"Test","field_description":"%s","spawn":%s,"movement_speed":%s}' % [description, spawn, speed]


func _test_movement() -> void:
	var start := Vector2(359, 206)
	var movement := Movement.new(start, 220.0)
	movement.advance(Vector2.ZERO, 0.5)
	_check("stays still without input", movement.position == start)
	movement.advance(Vector2.RIGHT, 0.25)
	_check("moves by speed times delta", movement.position == Vector2(414, 206))
	movement.position = start
	movement.advance(Vector2.ONE, 0.25)
	_check("limits diagonal speed", is_equal_approx(movement.position.distance_to(start), 55.0))
	movement.advance(Vector2.ONE, 10.0)
	_check("clamps at lower-right boundary", movement.position == Movement.PLAYABLE_AREA.end)
	movement.advance(-Vector2.ONE, 10.0)
	_check("clamps at upper-left boundary", movement.position == Movement.PLAYABLE_AREA.position)
	movement.advance(Vector2.RIGHT, -1.0)
	_check("ignores negative time", movement.position == Movement.PLAYABLE_AREA.position)
	var fast_movement := Movement.new(start, 1.0e300)
	fast_movement.advance(Vector2.RIGHT, 0.25)
	_check("clamps a very high finite speed without affecting the other axis",
		fast_movement.position == Vector2(Movement.PLAYABLE_AREA.end.x, start.y))


func _test_input_map() -> void:
	var mappings := {
		"move_left": [KEY_LEFT, KEY_A],
		"move_right": [KEY_RIGHT, KEY_D],
		"move_up": [KEY_UP, KEY_W],
		"move_down": [KEY_DOWN, KEY_S],
	}
	for action in mappings:
		var arrow := InputEventKey.new()
		arrow.keycode = mappings[action][0]
		var wasd := InputEventKey.new()
		wasd.physical_keycode = mappings[action][1]
		_check("%s accepts arrow and WASD input" % action,
			InputMap.event_is_action(arrow, action) and InputMap.event_is_action(wasd, action))


func _test_legacy_scene() -> void:
	var packed := load(LEGACY_SCENE) as PackedScene
	_check("loads the original PROTO-001 scene", packed != null)
	if packed == null:
		return

	var scene := packed.instantiate()
	root.add_child(scene)
	var name_label := scene.get_node("UI/HUD/FieldName") as Label
	var description := scene.get_node("UI/HUD/FieldDescription") as Label
	var coordinates := scene.get_node("UI/HUD/Coordinates") as Label
	var status := scene.get_node("UI/HUD/MovementStatus") as Label
	var marker := scene.get_node("Field/Marker") as Node2D
	_check("initializes the marker and HUD from JSON", marker.visible
		and marker.position == Vector2(359, 206)
		and name_label.text == "Prototype Field"
		and description.text == "Free movement inside\nthe test area."
		and coordinates.text == "X 359  /  Y 206" and status.text == "Idle")

	Input.action_press("move_right")
	await physics_frame
	await physics_frame
	Input.action_release("move_right")
	_check("updates marker, coordinates and status from input",
		marker.position.x > 359 and coordinates.text != "X 359  /  Y 206" and status.text == "Moving")
	await physics_frame
	await physics_frame
	_check("shows idle on release", status.text == "Idle")
	scene.free()


func _check(label: String, passed: bool) -> void:
	_total += 1
	if passed:
		print("PASS: ", label)
	else:
		_failed += 1
		printerr("FAIL: ", label)
