extends Control
## Draw the bakery alley under the authoritative H2 objects, actor and interaction targets.

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")

const MAP_ID := "astera_backstreet"
const PAVEMENT := "pavement_moss"
const WALL := "wall_limestone"
const ATLAS_TILE := 96
const BACKDROP := Color("#14232a")
const WALL_TOP := Color("#68636a")
const WALL_FRONT := Color("#c7b6a3")
const WALL_RIM := Color("#938378")
const WALL_RIMS := {
	Vector2i.UP: Rect2(0, 0, 24, 2),
	Vector2i.LEFT: Rect2(0, 0, 2, 24),
	Vector2i.RIGHT: Rect2(22, 0, 2, 24),
}
const PATH_SHADE := Color("#c6bba0")
const DOOR_STONE := Color("#f2e1c6")
const TEXTURES := {
	PAVEMENT: "terrain/macro_moss_stone.png",
	WALL: "terrain/macro_ivory.png",
	"landing": "terrain/macro_stone_landing.png",
	"face": "r003/structure/wall_front.png",
}

var _rows: Array
var _landings: Dictionary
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
	if frame["map"]["id"] != MAP_ID:
		return
	var layers: Array = frame["terrain_layers"]
	if layers.size() != 1:
		return
	var rows: Array = layers[0]["tiles"]
	for y in range(rows.size()):
		for x in range(rows[y].size()):
			var tile: Variant = rows[y][x]
			if tile != PAVEMENT and (tile != WALL or World.walkable(frame, Vector2i(x, y))):
				return
	if not _mark_landing(frame, "west_entry", "west_exit") or not _mark_landing(frame, "east_entry", "east_exit"):
		return
	_rows = rows
	queue_redraw()


func _mark_landing(frame: Dictionary, spawn_id: String, exit_id: String) -> bool:
	var landing := World.landing(frame, spawn_id)
	var gate: Dictionary = frame["placements"].get(exit_id, {})
	if landing.error != null or gate.is_empty():
		return false
	var spawn: Array = landing.location.position_cell
	var exit_cell: Array = gate.cell
	var from := Vector2i(floori(spawn[0]), floori(spawn[1]))
	var to := Vector2i(int(exit_cell[0]), int(exit_cell[1]))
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
	visible = (not suspended and _location_id == MAP_ID and not _rows.is_empty()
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
	for y in range(_rows.size()):
		for x in range(_rows[y].size()):
			var cell := Vector2i(x, y)
			var is_wall: bool = _rows[y][x] == WALL
			var landing := _landings.has(cell)
			var key: String = "landing" if landing else _rows[y][x]
			var tint := WALL_TOP if is_wall else (DOOR_STONE if landing else PATH_SHADE)
			var rect := Rect2(Vector2(cell) * Coordinates.TILE, Vector2.ONE * Coordinates.TILE)
			var source := Rect2(posmod(x, 2) * ATLAS_TILE, posmod(y, 2) * ATLAS_TILE, ATLAS_TILE, ATLAS_TILE)
			draw_texture_rect_region(_textures[key], rect, source, tint)
			if is_wall:
				_draw_wall_edges(cell, rect.position)


func _draw_wall_edges(cell: Vector2i, top_left: Vector2) -> void:
	if _is_pavement(cell + Vector2i.DOWN):
		draw_texture_rect_region(_textures["face"], Rect2(top_left + Vector2(0, 8), Vector2(24, 16)),
			Rect2(0, 25, ATLAS_TILE, 64), WALL_FRONT)
	for direction: Vector2i in WALL_RIMS:
		if _is_pavement(cell + direction):
			var rim: Rect2 = WALL_RIMS[direction]
			draw_rect(Rect2(top_left + rim.position, rim.size), WALL_RIM)


func _is_pavement(cell: Vector2i) -> bool:
	return cell.y >= 0 and cell.y < _rows.size() and cell.x >= 0 and cell.x < _rows[cell.y].size() \
		and _rows[cell.y][cell.x] == PAVEMENT
