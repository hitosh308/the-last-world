extends RefCounted
## Read-only projection for disclosed interactions on the current map.

const Rules := preload("res://src/domain/vsl/event_rules.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const DIRECTIONS := [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]
const NO_CELL := Vector2i(-1, -1)


static func project(scope: Dictionary, position_sequence: int, frame: Dictionary, snapshot: Dictionary,
		bundle: Dictionary, objective: Dictionary, disclosed_exits: Array, interaction_radius: float,
		revealed := Rect2i(), local_target := "") -> Dictionary:
	var result := {
		"scope": scope.duplicate(true), "positionSequence": position_sequence,
		"objective": {"id": objective["id"], "summaryKey": objective["summaryKey"]},
		"exits": [], "guidance": {"status": "none"},
	}
	if objective.has("detailKey"):
		result["objective"]["detailKey"] = objective["detailKey"]
	if disclosed_exits.is_empty() and local_target.is_empty():
		return result
	var location: Dictionary = snapshot.get("location", {})
	if (frame.get("error") != null or frame.get("map", {}).get("id") != scope.get("mapId")
			or location.get("map_id") != scope.get("mapId") or snapshot.get("revision") != scope.get("worldRevision")):
		result["guidance"] = {"status": "unavailable"}
		return result

	var events: Dictionary = bundle["tables"]["events"]
	var ordered := disclosed_exits.duplicate()
	ordered.sort_custom(_precedes)
	for exit: Dictionary in ordered:
		var id: String = exit["id"]
		var selected: Variant = _selected(id, frame, snapshot, events)
		var available := selected != null and _permits_travel(events[selected], snapshot, bundle)
		var candidate := {"id": id, "anchorId": exit["anchorId"], "direction": exit["direction"],
			"state": "open" if available else "closed"}
		if exit.has("nameKey"):
			candidate["nameKey"] = exit["nameKey"]
		result["exits"].append(candidate)
		if exit["direction"] == "in" or result["guidance"]["status"] == "viaExit":
			continue
		var route: Array = _route(frame, location["position_cell"], id, interaction_radius, revealed) if available else []
		result["guidance"] = {"status": "blocked"} if route.is_empty() else {
			"status": "viaExit", "exitId": id, "routeRef": route, "instructionKey": exit["instructionKey"]}

	if not local_target.is_empty():
		var local_route := _local_route(frame, snapshot, bundle, events, local_target, interaction_radius, revealed)
		result["guidance"] = {"status": "blocked"} if local_route.is_empty() else {
			"status": "local", "anchorId": local_target, "routeRef": local_route}
	return result


static func _local_route(frame: Dictionary, snapshot: Dictionary, bundle: Dictionary, events: Dictionary,
		target: String, radius: float, revealed: Rect2i) -> Array[Vector2i]:
	var placement: Dictionary = frame["placements"].get(target, {})
	if not placement.get("enabled", false):
		return []
	var position: Array = snapshot["location"]["position_cell"]
	if _selected(target, frame, snapshot, events) != null:
		return _route(frame, position, target, radius, revealed)
	var cell: Array = placement["cell"]
	var selected: Variant = Rules.select({"kind": "enter_cell", "cell": cell, "map_id": frame["map"]["id"]}, snapshot, events)
	if selected == null or not _permits_travel(events[selected], snapshot, bundle):
		return []
	return _route(frame, position, target, radius, revealed, Data.cell_key(cell))


static func _precedes(left: Dictionary, right: Dictionary) -> bool:
	var left_priority: int = left.get("priority", 0)
	var right_priority: int = right.get("priority", 0)
	if left_priority != right_priority:
		return left_priority > right_priority
	return left["id"] < right["id"]


static func _selected(id: String, frame: Dictionary, snapshot: Dictionary, events: Dictionary) -> Variant:
	if not frame["interaction_targets"].has(id):
		return null
	return Rules.select({"kind": "interact", "source_id": id, "map_id": frame["map"]["id"]}, snapshot, events)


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


static func _route(frame: Dictionary, position: Array, target: String, radius: float,
		revealed: Rect2i, enter_cell := NO_CELL) -> Array[Vector2i]:
	var start := Vector2i(floori(position[0]), floori(position[1]))
	if not World.walkable(frame, start):
		return []
	if start == enter_cell or (enter_cell == NO_CELL and Rules.nearest_target(frame, position, radius) == target):
		return [start]

	var queue: Array[Vector2i] = [start]
	var predecessor := {start: start}
	var cursor := 0
	while cursor < queue.size():
		var cell := queue[cursor]
		cursor += 1
		# The initial cell was tested at the player's actual fractional location.
		if cell == enter_cell or (enter_cell == NO_CELL and cell != start
				and Rules.nearest_target(frame, [cell.x + 0.5, cell.y + 0.5], radius) == target):
			return _rebuild(predecessor, start, cell)
		for direction: Vector2i in DIRECTIONS:
			var next := cell + direction
			if ((not revealed.has_area() or revealed.has_point(next))
					and not predecessor.has(next) and World.walkable(frame, next)):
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
