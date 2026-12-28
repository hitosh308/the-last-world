extends Control
## Draw Astera floors below the authoritative H2 objects, actors and interaction targets.

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")

const ALLEY := "astera_backstreet"
const LAB := "astera_lab"
const CLINIC := "astera_clinic"
const PAVEMENT := {ALLEY: "pavement_moss", LAB: "pavement_gray", CLINIC: "pavement_gray"}
const FLOOR_TEXTURE := {ALLEY: "alley_floor", LAB: "lab_floor", CLINIC: "clinic_floor"}
const WALL := "wall_limestone"
const ATLAS_TILE := 96
const BACKDROP := Color("#14232a")
const WALL_RIMS := {
	Vector2i.UP: Rect2(0, 0, 24, 2),
	Vector2i.LEFT: Rect2(0, 0, 2, 24),
	Vector2i.RIGHT: Rect2(22, 0, 2, 24),
}
const TINTS := {
	ALLEY: {
		"wall": Color("#68636a"), "face": Color("#c7b6a3"), "rim": Color("#938378"),
		"floor": Color("#c6bba0"), "landing": Color("#f2e1c6"),
	},
	LAB: {
		"wall": Color("#737c8c"), "face": Color("#9ba4ad"), "rim": Color("#8b98a2"),
		"floor": Color("#b1bec4"), "landing": Color("#e2dac6"),
	},
	CLINIC: {
		"wall": Color("#786f70"), "face": Color("#c5ac96"), "rim": Color("#a89682"),
		"floor": Color("#e4cdb5"), "landing": Color("#ffebc6"),
	},
}
const TEXTURES := {
	"alley_floor": "terrain/macro_moss_stone.png",
	"lab_floor": "terrain/macro_large_slab.png",
	"clinic_floor": "terrain/macro_terrace.png",
	"shadow": "r003/shadow/contact_shadow.png",
	WALL: "terrain/macro_ivory.png",
	"landing": "terrain/macro_stone_landing.png",
	"face": "r003/structure/wall_front.png",
}
const LAB_WINDOW_TINT := Color("#bdc9cf")
const LAB_RECEIVER_TINT := Color("#96a3ae")

var _rows: Array
var _landings: Dictionary
var _clinic_furniture: Dictionary
var _map_id := ""
var _window := Vector2i(-1, -1)
var _receiver := Vector2i(-1, -1)
var _location_id := ""
var _origin := Vector2.ZERO
var _textures: Dictionary
var _checked_textures := false


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	clip_contents = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	hide()
	resized.connect(queue_redraw)


func show_world(frame: Dictionary) -> void:
	_rows = []
	_landings.clear()
	_clinic_furniture.clear()
	_window = Vector2i(-1, -1)
	_receiver = Vector2i(-1, -1)
	_map_id = frame["map"]["id"]
	if not PAVEMENT.has(_map_id):
		return
	var layers: Array = frame["terrain_layers"]
	if layers.size() != 1:
		return
	var rows: Array = layers[0]["tiles"]
	for y in range(rows.size()):
		for x in range(rows[y].size()):
			var tile: Variant = rows[y][x]
			if tile != PAVEMENT[_map_id] and (tile != WALL or World.walkable(frame, Vector2i(x, y))):
				return
	if _map_id == ALLEY and (not _mark_landing(frame, "west_entry", "west_exit")
			or not _mark_landing(frame, "east_entry", "east_exit")):
		return
	if _map_id == LAB and not _mark_lab(frame):
		return
	if _map_id == CLINIC and not _mark_clinic(frame):
		return
	_rows = rows
	queue_redraw()


func _mark_lab(frame: Dictionary) -> bool:
	var placements: Dictionary = frame["placements"]
	for id: String in ["fogged_window", "receiver", "lab_door"]:
		if not placements.has(id):
			return false
	_window = _cell(placements["fogged_window"])
	_receiver = _cell(placements["receiver"])
	var door: Dictionary = placements["lab_door"]
	var threshold := _cell(door)
	var opened := World.walkable(frame, threshold)
	var expected := "astera_opening_lab_door_open" if opened else "astera_opening_lab_door_closed"
	if not door.enabled or door.asset_id != expected:
		return false
	if opened:
		_landings[threshold] = true
		var approach := threshold + Vector2i.DOWN
		if World.walkable(frame, approach):
			_landings[approach] = true
	return true


func _mark_clinic(frame: Dictionary) -> bool:
	var landing := World.landing(frame, "entry")
	var placements: Dictionary = frame["placements"]
	if landing.error != null or not placements.has("yui"):
		return false
	var feet: Array = landing.location.position_cell
	var entry := Vector2i(floori(feet[0]), floori(feet[1]))
	_landings[entry] = true
	for id: String in ["bed", "table"]:
		var furniture: Dictionary = placements.get(id, {})
		if furniture.get("enabled", false):
			_clinic_furniture[id] = _cell(furniture)
	return true


static func _cell(placement: Dictionary) -> Vector2i:
	return Vector2i(int(placement.cell[0]), int(placement.cell[1]))


func _mark_landing(frame: Dictionary, spawn_id: String, exit_id: String) -> bool:
	var landing := World.landing(frame, spawn_id)
	var gate: Dictionary = frame["placements"].get(exit_id, {})
	if landing.error != null or gate.is_empty():
		return false
	var spawn: Array = landing.location.position_cell
	var from := Vector2i(floori(spawn[0]), floori(spawn[1]))
	var to := _cell(gate)
	var delta := to - from
	if delta.x != 0 and delta.y != 0:
		return false
	var step := delta.sign()
	for i in range(maxi(absi(delta.x), absi(delta.y)) + 1):
		var cell := from + step * i
		if not World.walkable(frame, cell):
			return false
		_landings[cell] = true
	return true


func show_position(location: Dictionary) -> void:
	_location_id = location.get("map_id", "")


func present(coordinates: Coordinates, suspended: bool) -> bool:
	visible = (not suspended and _location_id == _map_id and not _rows.is_empty()
		and coordinates.fitted_rect.has_area() and _load_textures())
	if visible:
		position = coordinates.fitted_rect.position
		size = coordinates.fitted_rect.size
		if _origin != coordinates.camera_origin:
			_origin = coordinates.camera_origin
			queue_redraw()
	return visible


func _load_textures() -> bool:
	if not _checked_textures:
		_checked_textures = true
		var catalog := Catalog.release() as Catalog
		if catalog != null:
			for key: String in TEXTURES:
				var texture := catalog.texture(TEXTURES[key])
				if texture != null:
					_textures[key] = texture
	return _textures.size() == TEXTURES.size()


func _draw() -> void:
	if _rows.is_empty() or _textures.size() != TEXTURES.size():
		return
	var factor := size / Vector2(Coordinates.SIZE)
	draw_rect(Rect2(Vector2.ZERO, size), BACKDROP)
	draw_set_transform(-_origin * factor, 0.0, factor)
	var colors: Dictionary = TINTS[_map_id]
	for y in range(_rows.size()):
		for x in range(_rows[y].size()):
			var cell := Vector2i(x, y)
			var is_wall: bool = _rows[y][x] == WALL
			var landing := _landings.has(cell)
			var key: String = WALL if is_wall else ("landing" if landing else FLOOR_TEXTURE[_map_id])
			var tint: Color = colors["wall"] if is_wall else (colors["landing"] if landing else colors["floor"])
			if cell == _window:
				tint = LAB_WINDOW_TINT
			elif cell == _receiver:
				tint = LAB_RECEIVER_TINT
			var rect := Rect2(Vector2(cell) * Coordinates.TILE, Vector2.ONE * Coordinates.TILE)
			var source := Rect2(posmod(x, 2) * ATLAS_TILE, posmod(y, 2) * ATLAS_TILE, ATLAS_TILE, ATLAS_TILE)
			draw_texture_rect_region(_textures[key], rect, source, tint)
			if is_wall:
				_draw_wall_edges(cell, rect.position, colors)
	for id: String in _clinic_furniture:
		var feet := (Vector2(_clinic_furniture[id]) + Coordinates.CENTER) * Coordinates.TILE
		var shadow_size := Vector2(56, 34) if id == "bed" else Vector2(74, 32)
		draw_texture_rect(_textures["shadow"], Rect2(feet - shadow_size / 2.0, shadow_size),
			false, Color(1.0, 1.0, 1.0, 0.65))


func _draw_wall_edges(cell: Vector2i, top_left: Vector2, colors: Dictionary) -> void:
	if _is_pavement(cell + Vector2i.DOWN):
		var tint: Color = LAB_WINDOW_TINT if cell == _window else colors["face"]
		draw_texture_rect_region(_textures["face"], Rect2(top_left + Vector2(0, 8), Vector2(24, 16)),
			Rect2(0, 25, ATLAS_TILE, 64), tint)
	for direction: Vector2i in WALL_RIMS:
		if _is_pavement(cell + direction):
			var rim: Rect2 = WALL_RIMS[direction]
			draw_rect(Rect2(top_left + rim.position, rim.size), colors["rim"])


func _is_pavement(cell: Vector2i) -> bool:
	return (cell.y >= 0 and cell.y < _rows.size() and cell.x >= 0 and cell.x < _rows[cell.y].size()
		and _rows[cell.y][cell.x] == PAVEMENT[_map_id])
