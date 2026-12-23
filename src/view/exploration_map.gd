extends Node2D

const Ashford := preload("res://src/view/ashford_design.gd")
const Data := preload("res://src/data/exploration_loader.gd")
const ACTORS := preload("res://assets/exploration/actors.png")
const EVENT_SPRITES := {"npc": 1, "chest": 2, "world": 4, "exit": 5, "fixed": 6}
const HALF_TILE := Vector2(16, 16)

var use_ashford_art := false
var _map: Dictionary
var _atlas: Texture2D
var _opened := {}
var _nearby_id := ""


func show_map(map: Dictionary) -> void:
	_map = map
	_atlas = load(map["atlas"])
	_nearby_id = ""
	queue_redraw()


func set_nearby(id: String) -> void:
	if _nearby_id != id:
		_nearby_id = id
		queue_redraw()


func show_open_chest(id: String) -> void:
	_opened[id] = true
	queue_redraw()


func _draw() -> void:
	if _map.is_empty():
		return
	var rows: Array = _map["layout"]
	if use_ashford_art:
		Ashford.draw_ground(self, rows)
	else:
		for y in rows.size():
			for x in rows[y].length():
				var tile: Dictionary = _map["tiles"][rows[y][x]]
				_draw_tile(_atlas, Vector2(x, y) * Data.TILE_SIZE, int(tile["index"]))
	for event in _map["events"]:
		var corner := Vector2(float(event["at"][0]), float(event["at"][1])) * Data.TILE_SIZE
		if event["id"] == _nearby_id:
			draw_arc(corner + HALF_TILE, 15.0, 0.0, TAU, 20, Color("#f4d89c"), 1.0, true)
		if use_ashford_art:
			Ashford.draw_cell(self, Ashford.ACTORS, corner, 1 if event["kind"] == "npc" else 2)
			continue
		var sprite: int = 3 if _opened.has(event["id"]) else EVENT_SPRITES[event["kind"]]
		_draw_tile(ACTORS, corner, sprite)


func _draw_tile(atlas: Texture2D, corner: Vector2, index: int) -> void:
	var tile_size := Vector2.ONE * Data.TILE_SIZE
	draw_texture_rect_region(atlas, Rect2(corner, tile_size),
		Rect2(Vector2(index * Data.TILE_SIZE, 0), tile_size))
