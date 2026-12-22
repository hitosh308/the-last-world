extends Node2D

const Movement := preload("res://src/domain/movement.gd")

@onready var _marker: Node2D = $Marker


func show_position(position: Vector2) -> void:
	_marker.position = position
	_marker.show()


func _draw() -> void:
	var size := Movement.FIELD_SIZE
	var bounds := Rect2(Vector2.ZERO, size)
	draw_rect(bounds, Color("#101d20"))
	for x in range(23, int(size.x), 28):
		draw_line(Vector2(x, 1), Vector2(x, size.y - 1), Color("#1b3034"))
	for y in range(10, int(size.y), 28):
		draw_line(Vector2(1, y), Vector2(size.x - 1, y), Color("#1b3034"))

	var center := size / 2.0
	draw_line(Vector2(center.x, 1), Vector2(center.x, size.y - 1), Color("#294246"))
	draw_line(Vector2(1, center.y), Vector2(size.x - 1, center.y), Color("#294246"))
	draw_arc(center, 82.0, 0.0, TAU, 80, Color("#345053"), 1.0, true)
	draw_arc(center, 110.0, 0.0, TAU, 96, Color("#233b3e"), 1.0, true)
	draw_rect(bounds, Color("#375255"), false, 1.0)

	var corners := PackedVector2Array([Vector2.ZERO, Vector2(size.x, 0), Vector2(0, size.y), size])
	for corner: Vector2 in corners:
		var inward := (center - corner).sign()
		draw_line(corner, corner + Vector2(inward.x * 16, 0), Color("#7b9b94"), 2.0)
		draw_line(corner, corner + Vector2(0, inward.y * 16), Color("#7b9b94"), 2.0)
