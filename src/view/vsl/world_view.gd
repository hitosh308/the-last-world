extends Node2D

@export_range(16.0, 160.0) var pixels_per_cell := 80.0

const FACING := {"north": Vector2.UP, "east": Vector2.RIGHT, "south": Vector2.DOWN, "west": Vector2.LEFT}
const TERRAIN := [Color("#29454a"), Color("#305157"), Color("#3b6262")]

var _frame := {}
var _location := {}
var _nearby := ""

@onready var _camera: Camera2D = $Camera2D


func _ready() -> void:
	get_viewport().size_changed.connect(_follow_player)


func show_world(frame: Dictionary) -> void:
	_frame = frame
	_follow_player()
	queue_redraw()


func show_position(location: Dictionary, nearby_id: String) -> void:
	_location = location
	_nearby = nearby_id
	_follow_player()
	queue_redraw()


func _follow_player() -> void:
	if _frame.is_empty() or _location.is_empty() or _camera == null:
		return
	var map: Dictionary = _frame["map"]
	var size := Vector2(map["width_cells"], map["height_cells"]) * pixels_per_cell
	var margin := get_viewport_rect().size / 2.0
	var center := _position_px(_location["position_cell"])
	for axis in range(2):
		if size[axis] <= margin[axis] * 2.0:
			center[axis] = size[axis] / 2.0
		else:
			center[axis] = clampf(center[axis], margin[axis], size[axis] - margin[axis])
	_camera.position = center


func _draw() -> void:
	if _frame.is_empty():
		return
	var map: Dictionary = _frame["map"]
	for y in range(map["height_cells"]):
		for x in range(map["width_cells"]):
			var origin := Vector2(x, y) * pixels_per_cell
			var rect := Rect2(origin, Vector2.ONE * pixels_per_cell)
			for layer: Dictionary in _frame["terrain_layers"]:
				var tile: Variant = layer["tiles"][y][x]
				if tile != null:
					draw_rect(rect, TERRAIN[posmod(hash(tile) + x + y, TERRAIN.size())])
			if _frame["collision"][y][x]:
				draw_rect(rect.grow(-3.0), Color("#734b50"))
				draw_line(origin + Vector2.ONE * 6.0, rect.end - Vector2.ONE * 6.0, Color("#ab7072"), 2.0)
			draw_rect(rect, Color("#162930"), false, 1.0)
	for placement: Dictionary in _frame["placements"].values():
		if not placement["enabled"]:
			continue
		var cell: Array = placement["cell"]
		var center := (Vector2(cell[0], cell[1]) + Vector2(0.5, 0.5)) * pixels_per_cell
		var radius := pixels_per_cell * 0.22
		match placement["kind"]:
			"npc":
				draw_circle(center, radius, Color("#ecc385"), true, -1.0, true)
			"object":
				draw_rect(Rect2(center - Vector2.ONE * radius, Vector2.ONE * radius * 2.0), Color("#8fb7c8"))
			"activation":
				draw_arc(center, radius, 0.0, TAU, 28, Color("#8bbfa9"), 2.0, true)
		if placement["id"] == _nearby:
			draw_arc(center, pixels_per_cell * 0.31, 0.0, TAU, 32, Color("#f5e7ae"), 2.0, true)
	if _location.get("map_id") == map["id"]:
		var player := _position_px(_location["position_cell"])
		var direction: Vector2 = FACING[_location["facing"]]
		draw_circle(player, pixels_per_cell * 0.14, Color("#e4f3f0"), true, -1.0, true)
		draw_line(player, player + direction * pixels_per_cell * 0.19, Color("#25786d"), 3.0, true)


func _position_px(cells: Array) -> Vector2:
	return Vector2(cells[0], cells[1]) * pixels_per_cell
