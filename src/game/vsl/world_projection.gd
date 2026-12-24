extends "res://src/game/vsl/run_host.gd".WorldProjection

const Data := preload("res://src/data/vsl/content_validation.gd")


func project(map_id: String, state: Dictionary, bundle: Dictionary) -> Dictionary:
	var tables: Dictionary = bundle["tables"]
	if not tables["maps"].has(map_id):
		return _error(map_id, "Unknown map.")
	var map: Dictionary = tables["maps"][map_id]
	var placements := {}
	for definition: Dictionary in map["placements"]:
		var placement := definition.duplicate(true)
		placement["enabled"] = true
		placement["facing"] = definition.get("facing", "south")
		if definition["kind"] == "npc":
			placement["asset_id"] = tables["npcs"][definition["npc_id"]]["sprite_asset_id"]
		placements[placement["id"]] = placement

	var collision: Array = map["collision"].duplicate(true)
	var deltas: Dictionary = state["map_deltas"].get(map_id, {})
	for target: Dictionary in map["state_targets"]:
		var selected: String = deltas.get(target["id"], target["default_variant_id"])
		for variant: Dictionary in target["variants"]:
			if variant["id"] != selected:
				continue
			for change: Dictionary in variant["placement_overrides"]:
				for field in change:
					if field != "placement_id":
						placements[change["placement_id"]][field] = change[field]
			for change: Dictionary in variant["collision_overrides"]:
				var cell := Data.cell_key(change["cell"])
				collision[cell.y][cell.x] = change["blocked"]
			break

	var targets := {}
	for event: Dictionary in tables["events"].values():
		if event["map_id"] == map_id and event["trigger"]["kind"] == "interact":
			var id: String = event["trigger"]["source_id"]
			if placements[id]["enabled"]:
				targets[id] = placements[id]

	var frame := {"map": map, "terrain_layers": map["terrain_layers"], "collision": collision,
		"spawns": map["spawns"], "placements": placements, "interaction_targets": targets, "error": null}
	var location: Dictionary = state["location"]
	if location["map_id"] == map_id:
		var pos: Array = location["position_cell"]
		if not walkable(frame, Vector2i(floori(pos[0]), floori(pos[1]))):
			return _error(map_id, "The current location is outside the walkable projection.")
	return frame


static func walkable(frame: Dictionary, cell: Vector2i) -> bool:
	return (cell.x >= 0 and cell.y >= 0 and cell.x < frame["map"]["width_cells"]
		and cell.y < frame["map"]["height_cells"] and not frame["collision"][cell.y][cell.x])


static func landing(frame: Dictionary, spawn_id: String) -> Dictionary:
	for spawn: Dictionary in frame["spawns"]:
		if spawn["id"] != spawn_id:
			continue
		var cell := Data.cell_key(spawn["cell"])
		if not walkable(frame, cell):
			break
		return {"location": {"map_id": frame["map"]["id"], "position_cell": [cell.x + 0.5, cell.y + 0.5],
			"facing": spawn["facing"]}, "error": null}
	return _error("%s.spawns.%s" % [frame["map"]["id"], spawn_id], "Spawn is missing or blocked.")


static func _error(path: String, message: String) -> Dictionary:
	return {"error": Data.error("invalid_projection", "world." + path, message)}
