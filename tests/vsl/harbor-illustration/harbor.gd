extends "res://src/view/vsl/ui/exploration/illustrated/harbor_state.gd"

const Rules := preload("res://src/domain/vsl/event_rules.gd")

const MAP_SOURCE := "res://data/vsl/astera-maps.json"
const INTERACTION_RADIUS := 1.25
const DIRECTIONS := {Vector2i.DOWN: "south", Vector2i.RIGHT: "east",
	Vector2i.UP: "north", Vector2i.LEFT: "west"}

var _projection := World.new()
var _bundle: Dictionary
var _state := {"map_deltas": {}, "location": {}}


func load_map() -> bool:
	trial = true
	var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_SOURCE))
	if not source is Dictionary:
		return false
	for map: Dictionary in source.get("records", []):
		if map["id"] != MAP_ID:
			continue
		# Decorative NPCs are outside the trial. Keep their original blocked cells.
		map["placements"] = map["placements"].filter(func(p: Dictionary) -> bool: return p["kind"] != "npc")
		map["state_targets"] = map["state_targets"].filter(
			func(target: Dictionary) -> bool: return target["id"] in ["upper_access", "guidance"])
		var events := {}
		for target: String in TARGETS:
			events[target] = {"map_id": MAP_ID, "trigger": {"kind": "interact", "source_id": target}}
		_bundle = {"tables": {"maps": {MAP_ID: map}, "events": events}}
		reset()
		return frame.get("error") == null
	return false


func reset() -> void:
	feet = START
	facing = "north"
	guidance = false
	closed = false
	_state["map_deltas"] = {}
	_refresh()


func _refresh() -> void:
	_state["location"] = {"map_id": MAP_ID, "position_cell": [feet.x, feet.y], "facing": facing}
	frame = _projection.project(MAP_ID, _state, _bundle)



func walk(direction: Vector2i, delta: float) -> float:
	if direction not in DIRECTIONS:
		return 0.0
	facing = DIRECTIONS[direction]
	var before := feet
	var distance := SPEED * delta
	var axis := 0 if direction.x != 0 else 1
	# Match the exploration controller's cardinal sweep and cell-edge clearance.
	while distance > 0.0:
		var stride := minf(distance, 0.25)
		var next := feet + Vector2(direction) * stride
		if not walkable(Vector2i(next.floor())):
			feet[axis] = floorf(feet[axis]) + (0.99999 if direction[axis] > 0 else 0.00001)
			break
		feet = next
		distance -= stride
	return before.distance_to(feet)


func nearby() -> String:
	return Rules.nearest_target(frame, [feet.x, feet.y], INTERACTION_RADIUS)


func interact() -> String:
	match nearby():
		"white_lever":
			guidance = not guidance
			Rules.set_map_state(_state, {"map_id": MAP_ID, "target_id": "guidance",
				"variant_id": "lit" if guidance else "off"}, _bundle)
			_refresh()
			return "誘導灯を点灯した" if guidance else "誘導灯を消灯した"
		"keeper_terminal":
			if not guidance:
				return "端末は待機中。白いレバーで誘導灯を点灯"
			closed = not closed
			Rules.set_map_state(_state, {"map_id": MAP_ID, "target_id": "upper_access",
				"variant_id": "closed" if closed else "open"}, _bundle)
			_refresh()
			return "階段を封鎖した" if closed else "階段を開放した"
	return ""
