extends RefCounted
## Drawing instructions for the representative harbor. Harbor remains the source of walkability.

const Harbor := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_state.gd")
const SPEC := "res://src/view/vsl/ui/exploration/illustrated/harbor_finish.json"
const R3_SPEC := "res://src/view/vsl/ui/exploration/illustrated/harbor_r3.json"
const QUAY_EDGE := 25.0
const SOUTH_EDGE := 16.0

var spec: Dictionary
var features: Array
var r3_features: Array
var _painted: Dictionary
var _live_r3 := false


func prepare(model: Harbor, tiles: Array, catalog: Dictionary, r3 := false) -> Array:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SPEC))
	if not parsed is Dictionary:
		push_error("Could not read the private harbor finish layout.")
		return []
	spec = parsed
	features = spec.features
	var patches: Array = spec.ground
	if r3:
		var finish: Variant = JSON.parse_string(FileAccess.get_file_as_string(R3_SPEC))
		if not finish is Dictionary:
			push_error("Could not read the R3 harbor draw specification.")
			return []
		_live_r3 = not model.trial
		r3_features = finish.features
		features = features.filter(_retained_feature)
		patches = patches + finish.ground
		if _live_r3:
			patches += finish.west_ground
	var by_cell: Dictionary
	for tile: Dictionary in tiles:
		by_cell[Vector2i(int(tile.x), int(tile.y))] = tile
	for patch: Dictionary in patches:
		var bounds: Array = patch.rect
		for y in range(int(bounds[1]), int(bounds[1] + bounds[3])):
			for x in range(int(bounds[0]), int(bounds[0] + bounds[2])):
				var water: bool = patch.surface == "water"
				var asset: String = "terrain/ocean_wide.png" if water else "terrain/macro_%s.png" % patch.asset
				var size := 8 if water else 2
				if not catalog.has(asset):
					push_error("Unknown harbor finish terrain: " + asset)
					return []
				var cell := Vector2i(x, y)
				by_cell[cell] = {"x": x, "y": y, "asset": asset, "surface": patch.surface,
					"region_px": [posmod(x, size) * 96, posmod(y, size) * 96, 96, 96]}
	_painted.clear()
	for cell: Vector2i in by_cell:
		_painted[cell] = by_cell[cell].surface
	for row: Dictionary in r3_features:
		var name: String = row.asset if row.get("base", false) else "r003/" + row.asset
		if not catalog.has(name):
			push_error("Unknown R3 harbor feature texture: " + row.asset)
			return []
	for row: Dictionary in features:
		if not catalog.has(row.asset):
			push_error("Unknown harbor finish feature texture: " + row.asset)
			return []
	if not verify(model, model.closed):
		return []
	return by_cell.values()


func _retained_feature(row: Dictionary) -> bool:
	return (row.asset != "structure/quay_turn.png" and row.asset != "decoration/bush.png"
		and not (row.asset == "structure/retaining_wall.png" and row.layer == "wall")
		and not (row.asset == "structure/cliff_rocks.png" and row.feet[0] > 28.0))


func verify(model: Harbor, stairs_closed: bool) -> bool:
	for position: Array in spec.required_walkable:
		var cell := Vector2i(point(position))
		var stair := cell.y == 5 and cell.x in [16, 17]
		if model.walkable(cell) != (not (stair and stairs_closed)):
			push_error("Harbor walkable visual fixture disagrees with projection at %s." % cell)
			return false
	for position: Array in spec.required_blocked:
		var cell := Vector2i(point(position))
		var deck_cell := cell in Harbor.BRIDGE_APPROACH
		if model.walkable(cell) != (deck_cell and model.bridge_deck_visible()):
			push_error("Harbor barrier visual fixture disagrees with projection at %s." % cell)
			return false
	if _live_r3:
		for y in range(Harbor.LIVE_EXTENT.size.y):
			for x in range(Harbor.LIVE_EXTENT.size.x):
				if not _painted.has(Vector2i(x, y)):
					push_error("Live harbor terrain is missing at %s." % Vector2i(x, y))
					return false
	for cell: Vector2i in _painted:
		if model.bridge_deck_visible() and cell in Harbor.BRIDGE_APPROACH:
			continue # The stateful deck is drawn above the water tiles.
		if _painted[cell] == "water" and model.walkable(cell):
			push_error("A walkable cell is painted as water at %s." % cell)
			return false
	for id: String in spec.equipment:
		var row: Dictionary = spec.equipment[id]
		var placement: Dictionary = model.frame["placements"].get(id, {})
		if placement.is_empty() or point(placement.cell) != point(row.anchor):
			push_error("Harbor equipment visual fixture has a stale logical anchor: " + id)
			return false
		var support := Vector2i(point(row.solid))
		if Vector2i(point(row.draw_feet).floor()) != support or model.walkable(support):
			push_error("Equipment support intersects a passage at %s." % support)
			return false
	return true


func skip_preview(row: Dictionary) -> bool:
	var at := point(row.anchor_cell)
	var path: String = row.asset
	if row.role in ["R1_lighthouse_20_2", "R1_lever_19_3", "R1_terminal_21_4"]:
		return true
	if _live_r3 and path == "structure/quay_face_white.png" and at.x < 10.0 and at.y >= 14.0:
		return true
	if path in ["structure/quay_side_vertical.png", "structure/quay_turn.png"] or row.layer == "water_fx":
		return true
	if row.layer == "rail" and (at.x >= 24.0 or at.y > 15.0 or (at.x > 19.5 and at.y < 6.0)):
		return true
	if path == "structure/quay_face_white.png" and at.x >= 10.0:
		return true
	if row.role in ["context_architecture", "context_door_art"] and (at.x >= 10.0 or (at.x > 9.2 and at.y > 6.0)):
		return true
	if row.role == "decorative_mooring" or (path == "equipment/solar.png" and at.x >= 10.0):
		return true
	if at.x >= 10.0 and (at.y < 2.0 or (at.x > 18.0 and at.y < 4.0)):
		return path.begins_with("decoration/") or row.layer == "back"
	return false


static func point(values: Array) -> Vector2:
	return Vector2(values[0], values[1])
