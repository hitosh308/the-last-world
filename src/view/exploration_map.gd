extends Node2D

const Art := preload("res://src/view/exploration_art.gd")
const Ashford := preload("res://src/view/ashford_design.gd")
const Data := preload("res://src/data/exploration_loader.gd")
const ACTORS := preload("res://assets/exploration/actors.png")
const EVENT_SPRITES := {"npc": 1, "chest": 2, "world": 4, "exit": 5, "fixed": 6}
const HALF_TILE := Vector2(16, 16)

var use_ashford_art := false
var art_region := ""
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
	if not art_region.is_empty():
		Art.draw_region(self, _map, _atlas, art_region)
	elif use_ashford_art:
		Ashford.draw_ground(self, rows)
	else:
		for y in rows.size():
			for x in rows[y].length():
				var tile: Dictionary = _map["tiles"][rows[y][x]]
				_draw_tile(_atlas, Vector2(x, y) * Data.TILE_SIZE, int(tile["index"]))
	for event in _map["events"]:
		_draw_event(event)


func _draw_event(event: Dictionary) -> void:
	var corner := Vector2(float(event["at"][0]), float(event["at"][1])) * Data.TILE_SIZE
	var nearby: bool = event["id"] == _nearby_id
	if nearby and art_region.is_empty():
		draw_arc(corner + HALF_TILE, 15.0, 0.0, TAU, 20, Color("#f4d89c"), 1.0, true)
	if use_ashford_art:
		var is_npc: bool = event["kind"] == "npc"
		var actor_corner := corner - Vector2(0, 10) if is_npc and not art_region.is_empty() else corner
		Ashford.draw_cell(self, Ashford.ACTORS, actor_corner, 1 if is_npc else 2)
	else:
		var sprite: int = 3 if _opened.has(event["id"]) else EVENT_SPRITES[event["kind"]]
		_draw_tile(ACTORS, corner, sprite)
	if not art_region.is_empty():
		Art.draw_marker(self, corner, event["kind"], nearby)


func _draw_tile(atlas: Texture2D, corner: Vector2, index: int) -> void:
	var tile_size := Vector2.ONE * Data.TILE_SIZE
	draw_texture_rect_region(atlas, Rect2(corner, tile_size),
		Rect2(Vector2(index * Data.TILE_SIZE, 0), tile_size))
