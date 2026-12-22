extends Node2D


func _draw() -> void:
	draw_circle(Vector2.ZERO, 16.0, Color("#8c7042"), false, 1.0, true)
	var diamond := PackedVector2Array([
		Vector2(0, -9), Vector2(9, 0), Vector2(0, 9), Vector2(-9, 0)
	])
	draw_colored_polygon(diamond, Color("#f7d38b"))
	draw_circle(Vector2.ZERO, 2.0, Color("#382b19"), true, -1.0, true)
