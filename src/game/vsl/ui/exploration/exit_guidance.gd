extends RefCounted
## Read-only projection for a disclosed, interact-triggered exit on the current map.

const Rules := preload("res://src/domain/vsl/event_rules.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const DIRECTIONS := [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]


static func project(scope: Dictionary, position_sequence: int, frame: Dictionary, snapshot: Dictionary,
		bundle: Dictionary, objective: Dictionary, disclosed_exit: Dictionary, interaction_radius: float) -> Dictionary:
	var result := {
		"scope": scope.duplicate(true), "positionSequence": position_sequence,
		"objective": {"id": objective["id"], "summaryKey": objective["summaryKey"]},
		"exits": [], "guidance": {"status": "none"},
	}
	if objective.has("detailKey"):
		result["objective"]["detailKey"] = objective["detailKey"]
	if disclosed_exit.is_empty():
		return result
	var location: Dictionary = snapshot.get("location", {})
	if (frame.get("error") != null or frame.get("map", {}).get("id") != scope.get("mapId")
			or location.get("map_id") != scope.get("mapId") or snapshot.get("revision") != scope.get("worldRevision")):
		result["guidance"] = {"status": "unavailable"}
		return result

	var exit_id: String = disclosed_exit["id"]
	var trigger := {"kind": "interact", "source_id": exit_id, "map_id": scope["mapId"]}
	var events: Dictionary = bundle["tables"]["events"]
	var selected: Variant = Rules.select(trigger, snapshot, events)
	var candidate := {"id": exit_id, "anchorId": disclosed_exit["anchorId"], "direction": disclosed_exit["direction"]}
	if disclosed_exit.has("nameKey"):
		candidate["nameKey"] = disclosed_exit["nameKey"]
	var available: bool = (selected != null and _permits_travel(events[selected], snapshot, bundle)
		and frame["interaction_targets"].has(exit_id))
	candidate["state"] = "open" if available else "closed"
	result["exits"] = [candidate]
	if not available:
		result["guidance"] = {"status": "blocked"}
		return result

	var route := _route(frame, location["position_cell"], exit_id, interaction_radius)
	if route.is_empty():
		result["guidance"] = {"status": "blocked"}
	else:
		result["guidance"] = {"status": "viaExit", "exitId": exit_id, "routeRef": route,
			"instructionKey": disclosed_exit["instructionKey"]}
	return result


static func is_current(result: Dictionary, scope: Dictionary, objective_id: String, position_sequence: int) -> bool:
	return (result.get("scope") == scope and result.get("positionSequence") == position_sequence
		and result.get("objective", {}).get("id") == objective_id)


static func _permits_travel(event: Dictionary, snapshot: Dictionary, bundle: Dictionary) -> bool:
	var candidate := snapshot.duplicate(true)
	for step: Dictionary in event["steps"]:
		match step["kind"]:
			"dialogue", "play_effect", "show_cg", "set_node", "set_flag":
				continue
			"set_map_state":
				Rules.set_map_state(candidate, step, bundle)
			"travel":
				if step["map_id"] == snapshot["location"]["map_id"]:
					return false
				var destination := World.new().project(step["map_id"], candidate, bundle)
				return (destination["error"] == null
					and World.landing(destination, step["spawn_id"])["error"] == null)
			_:
				return false
	return false


static func _route(frame: Dictionary, position: Array, exit_id: String, radius: float) -> Array[Vector2i]:
	var start := Vector2i(floori(position[0]), floori(position[1]))
	if not World.walkable(frame, start):
		return []
	if Rules.nearest_target(frame, position, radius) == exit_id:
		return [start]

	var queue: Array[Vector2i] = [start]
	var predecessor := {start: start}
	var cursor := 0
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		# The initial cell was tested at the player's actual fractional location.
		if cell != start and Rules.nearest_target(frame, [cell.x + 0.5, cell.y + 0.5], radius) == exit_id:
			return _rebuild(predecessor, start, cell)
		for direction: Vector2i in DIRECTIONS:
			var next := cell + direction
			if not predecessor.has(next) and World.walkable(frame, next):
				predecessor[next] = cell
				queue.append(next)
	return []


static func _rebuild(predecessor: Dictionary, start: Vector2i, cell: Vector2i) -> Array[Vector2i]:
	var route: Array[Vector2i] = [cell]
	while cell != start:
		cell = predecessor[cell]
		route.append(cell)
	route.reverse()
	return route
