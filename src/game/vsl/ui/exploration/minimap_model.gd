extends RefCounted
## Converts the published part of one logical projection into display data.

const Guidance := preload("res://src/game/vsl/ui/exploration/exit_guidance.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")


static func project(navigation: Dictionary, scope: Dictionary, sequence: int, objective_id: String,
		frame: Dictionary, location: Dictionary, revealed: Rect2i,
		public_closures: Array[Vector2i], public_goal: Variant = null) -> Dictionary:
	var output := {"scope": scope.duplicate(true), "sequence": sequence, "objective_id": objective_id,
		"status": "unavailable", "cells": {}, "markers": [], "summary": "", "instruction": ""}
	if not Guidance.is_current(navigation, scope, objective_id, sequence):
		return output
	output["summary"] = navigation["objective"]["summaryKey"]
	var map: Dictionary = frame.get("map", {})
	if (frame.get("error") != null or map.get("id") != scope.get("mapId")
			or location.get("map_id") != scope.get("mapId") or not frame.has("collision")):
		return output
	var bounds := Rect2i(0, 0, map["width_cells"], map["height_cells"]).intersection(revealed)
	var position: Array = location["position_cell"]
	var feet := Vector2(position[0], position[1])
	if not bounds.has_point(Vector2i(feet.floor())):
		return output
	output["status"] = "ready"
	output["feet"] = feet
	output["facing"] = location.get("facing", "")
	for y in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var cell := Vector2i(x, y)
			output["cells"][cell] = not frame["collision"][y][x]
	for cell in public_closures:
		if bounds.has_point(cell) and not output["cells"][cell]:
			output["markers"].append({"kind": "blocked", "cell": cell})
	var guidance: Dictionary = navigation["guidance"]
	var route: Array = guidance.get("routeRef", [])
	var public_route := not route.is_empty() and route.all(func(cell: Vector2i) -> bool:
		return output["cells"].get(cell, false))
	var goal: Variant = public_goal if public_goal is Vector2i and output["cells"].get(public_goal, false) else null
	if public_route and guidance["status"] == "local":
		var target: Dictionary = frame["placements"].get(guidance["anchorId"], {})
		if not target.is_empty():
			goal = Data.cell_key(target["cell"])
	var goal_shown: bool = goal is Vector2i and bounds.has_point(goal)
	if goal_shown:
		output["markers"].append({"kind": "goal", "cell": goal, "guide": true})

	for exit: Dictionary in navigation["exits"]:
		var anchor: Dictionary = frame["placements"].get(exit["anchorId"], {})
		if anchor.is_empty():
			continue
		var cell := Data.cell_key(anchor["cell"])
		if not bounds.has_point(cell):
			continue
		var guide: bool = (not goal_shown and public_route and guidance.get("exitId") == exit["id"]
			and exit["state"] == "open" and exit["direction"] != "in")
		output["markers"].append({"kind": "exit", "cell": cell, "state": exit["state"],
			"direction": exit["direction"], "guide": guide})
		if guide:
			output["instruction"] = guidance["instructionKey"]
	return output
