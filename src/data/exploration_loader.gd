extends RefCounted

const PATH := "res://data/exploration.json"
const TILE_SIZE := 32
const MAP_TYPES := ["town", "field", "dungeon"]
const EVENT_TYPES := ["npc", "chest", "world", "exit", "fixed"]


static func load_world(path: String = PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return _error("Cannot open %s (%s)." % [path, error_string(FileAccess.get_open_error())])
	return parse(file.get_as_text())


static func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return _error("Invalid JSON on line %d: %s" % [json.get_error_line(), json.get_error_message()])
	if not json.data is Dictionary:
		return _error("World data must be a JSON object.")
	var world: Dictionary = json.data
	for key in ["movement_speed", "entry_grace", "return_grace"]:
		if not _number_in_range(world.get(key), 1.0, 1024.0):
			return _error("%s must be a number from 1 to 1024." % key)

	var encounters: Variant = world.get("encounters")
	if not encounters is Dictionary or encounters.is_empty():
		return _error("encounters must be a non-empty object.")
	for id in encounters:
		var encounter: Variant = encounters[id]
		if not _text(id) or not encounter is Dictionary or not _text(encounter.get("name")):
			return _error("Invalid encounter %s." % id)
		if encounter.get("kind") not in ["random", "fixed"]:
			return _error("Encounter %s must have kind random or fixed." % id)

	var maps: Variant = world.get("maps")
	var destinations: Variant = world.get("destinations")
	if not maps is Dictionary or not destinations is Array or destinations.is_empty():
		return _error("maps and destinations are required.")
	var world_targets := {}
	for target in destinations:
		if not target is Dictionary or not _text(target.get("map")) or not _text(target.get("spawn")):
			return _error("Each destination needs a map and spawn ID.")
		if world_targets.has(target["map"]):
			return _error("Duplicate destination %s." % target["map"])
		world_targets[target["map"]] = target["spawn"]

	if not _known_ids(world.get("initial_unlocks"), world_targets):
		return _error("initial_unlocks must list distinct destination IDs.")
	if world.get("start_map") not in world["initial_unlocks"] or not _text(world.get("start_spawn")):
		return _error("Starting map must be unlocked and have a spawn ID.")

	var event_ids := {}
	for id in maps:
		if not _text(id) or not world_targets.has(id):
			return _error("Map %s is missing from destinations." % id)
		var issue := _validate_map(maps[id], encounters, world_targets, event_ids)
		if not issue.is_empty():
			return _error("Map %s: %s" % [id, issue])

	for id in world_targets:
		if not _valid_target(maps, id, world_targets[id]):
			return _error("Invalid world destination %s / %s." % [id, world_targets[id]])
	if not _valid_target(maps, world["start_map"], world["start_spawn"]):
		return _error("Invalid starting spawn.")
	for id in maps:
		for event in maps[id]["events"]:
			if event["kind"] == "exit" and not _valid_target(maps, event["map"], event["spawn"]):
				return _error("Invalid exit %s from %s." % [event["id"], id])
	return {"data": world}


static func _validate_map(map: Variant, encounters: Dictionary, destinations: Dictionary,
		event_ids: Dictionary) -> String:
	if not map is Dictionary or map.get("type") not in MAP_TYPES:
		return "Expected a town, field or dungeon definition."
	for key in ["name", "description", "objective"]:
		if not _text(map.get(key)):
			return "%s must be non-empty text." % key
	if not _known_ids(map.get("unlock_on_visit"), destinations):
		return "unlock_on_visit must list distinct destination IDs."

	var issue := _validate_tiles(map)
	if not issue.is_empty():
		return issue

	var spawns: Variant = map.get("spawns")
	if not spawns is Dictionary or spawns.is_empty():
		return "spawns must be a non-empty object."
	for id in spawns:
		if not _text(id) or not _walkable_cell(map, spawns[id]):
			return "Spawn %s must be on a walkable cell." % id

	var events: Variant = map.get("events")
	if not events is Array:
		return "events must be an array."
	var occupied := {}
	for event in events:
		issue = _validate_event(event, map, encounters)
		if not issue.is_empty():
			return issue
		if event_ids.has(event["id"]):
			return "Duplicate event ID %s." % event["id"]
		var cell := Vector2i(int(event["at"][0]), int(event["at"][1]))
		if occupied.has(cell):
			return "Events must occupy separate cells."
		occupied[cell] = true
		event_ids[event["id"]] = true

	var table: Variant = map.get("random")
	if not table is Dictionary:
		return "random must be an object."
	if map["type"] == "town":
		return "" if table.is_empty() else "Towns cannot have random encounters."
	if not _number_in_range(table.get("interval"), 1.0, 1024.0) \
			or not _number_in_range(table.get("chance"), 0.0, 1.0) or float(table["chance"]) == 0.0:
		return "Invalid random encounter interval or probability."
	var ids: Variant = table.get("ids")
	if not _known_ids(ids, encounters) or ids.is_empty():
		return "Invalid random encounter IDs."
	for id in ids:
		if encounters[id]["kind"] != "random":
			return "Random table references a fixed encounter."
	return ""


static func _validate_tiles(map: Dictionary) -> String:
	var atlas_path: Variant = map.get("atlas")
	var tiles: Variant = map.get("tiles")
	var rows: Variant = map.get("layout")
	if not _text(atlas_path) or not atlas_path.begins_with("res://assets/") \
			or not ResourceLoader.exists(atlas_path, "Texture2D"):
		return "atlas must refer to a texture under assets/."
	if not tiles is Dictionary or tiles.is_empty() or not rows is Array \
			or rows.size() < 3 or rows.size() > 96 or not rows[0] is String:
		return "Expected tile definitions and 3 to 96 layout rows."
	var atlas := load(atlas_path) as Texture2D
	if atlas.get_height() != TILE_SIZE or atlas.get_width() % TILE_SIZE != 0:
		return "atlas must be a single row of 32 × 32 tiles."
	for symbol in tiles:
		var tile: Variant = tiles[symbol]
		if symbol.length() != 1 or not tile is Dictionary or not tile.get("solid") is bool \
				or not _whole_number(tile.get("index"), 0, atlas.get_width() / float(TILE_SIZE) - 1):
			return "Invalid tile definition for %s." % symbol
	var width: int = rows[0].length()
	if width < 3 or width > 96:
		return "Layout must have 3 to 96 columns."
	for y in rows.size():
		if not rows[y] is String or rows[y].length() != width:
			return "Layout must be rectangular."
		for x in width:
			var symbol: String = rows[y][x]
			if not tiles.has(symbol):
				return "Unknown tile %s at (%d, %d)." % [symbol, x, y]
			if (x == 0 or y == 0 or x == width - 1 or y == rows.size() - 1) and not tiles[symbol]["solid"]:
				return "Layout perimeter must be solid."
	return ""


static func _validate_event(event: Variant, map: Dictionary, encounters: Dictionary) -> String:
	if not event is Dictionary or not _text(event.get("id")) or not _text(event.get("label")) \
			or event.get("kind") not in EVENT_TYPES or not _walkable_cell(map, event.get("at")):
		return "Each event needs an ID, label, supported kind and walkable position."
	match event["kind"]:
		"npc":
			var lines: Variant = event.get("lines")
			if not lines is Array or lines.is_empty():
				return "An NPC needs dialogue lines."
			for line in lines:
				if not _text(line):
					return "Dialogue lines must be non-empty strings."
		"chest":
			if not _text(event.get("item")):
				return "A chest needs an item label."
		"exit":
			if not _text(event.get("map")) or not _text(event.get("spawn")):
				return "An exit needs a target map and spawn."
		"fixed":
			var id: Variant = event.get("encounter")
			if not _text(id) or not encounters.has(id) or encounters[id]["kind"] != "fixed":
				return "Fixed event must reference a fixed encounter."
	return ""


static func _walkable_cell(map: Dictionary, at: Variant) -> bool:
	var rows: Array = map["layout"]
	if not at is Array or at.size() != 2:
		return false
	if not _whole_number(at[0], 0, rows[0].length() - 1) or not _whole_number(at[1], 0, rows.size() - 1):
		return false
	return not map["tiles"][rows[int(at[1])][int(at[0])]]["solid"]


static func _valid_target(maps: Dictionary, id: String, spawn: String) -> bool:
	return maps.has(id) and maps[id]["spawns"].has(spawn)


static func _known_ids(value: Variant, known: Dictionary) -> bool:
	if not value is Array:
		return false
	var unique := {}
	for id in value:
		if not _text(id) or not known.has(id) or unique.has(id):
			return false
		unique[id] = true
	return true


static func _text(value: Variant) -> bool:
	return value is String and not value.strip_edges().is_empty()


static func _number_in_range(value: Variant, minimum: float, maximum: float) -> bool:
	return (value is float or value is int) and is_finite(float(value)) and value >= minimum and value <= maximum


static func _whole_number(value: Variant, minimum: float, maximum: float) -> bool:
	return _number_in_range(value, minimum, maximum) and floorf(float(value)) == float(value)


static func _error(message: String) -> Dictionary:
	return {"error": message}
