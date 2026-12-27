extends Node2D
## Small display-only fittings, drawn in logical units so the trial can reuse its r002 textures.

const CELL := 24.0
const EDGE := Color("#514641")
const METAL := Color("#897967")
const GOLD := Color("#c7aa76")

enum Kind { SERVICES, HATCH, QUAY, CART, STAIR_SIGNAL }

var kind: Kind


func _draw() -> void:
	match kind:
		Kind.SERVICES: _services()
		Kind.HATCH: _hatch()
		Kind.QUAY: _quay()
		Kind.CART: _cart()
		Kind.STAIR_SIGNAL: _stair_signal()


func _services() -> void:
	_floor_plate(Rect2(18.05, 2.08, 1.91, 1.78), Color("#b19978"))
	_floor_plate(Rect2(20.13, 2.17, 0.75, 0.66), Color("#baa17b"))
	_floor_plate(Rect2(21.10, 4.12, 0.90, 0.85), Color("#c9b496"))
	var route := PackedVector2Array([
		Vector2(19.92, 2.59), Vector2(20.9, 2.59), Vector2(21.04, 2.75),
		Vector2(21.04, 3.87), Vector2(21.19, 4.05), Vector2(21.54, 4.05), Vector2(21.54, 4.83),
	])
	for i in route.size():
		route[i] *= CELL
	draw_polyline(route, Color("#574b42"), 2.9, true)
	draw_polyline(route, Color("#b8996c"), 1.25, true)
	for joint: Vector2 in [Vector2(20.42, 2.59), Vector2(21.04, 3.42), Vector2(21.54, 4.51)]:
		draw_circle(joint * CELL, 1.65, EDGE, true, -1, true)
		draw_circle(joint * CELL, 0.92, GOLD, true, -1, true)


func _floor_plate(area: Rect2, tone: Color) -> void:
	var rect := Rect2(area.position * CELL, area.size * CELL)
	draw_rect(Rect2(rect.position + Vector2(1, 1.4), rect.size), Color(0.23, 0.2, 0.16, 0.28))
	draw_rect(rect, Color(tone, 0.36))
	draw_rect(rect.grow(-1.3), Color("#cdbc9a"), false, 0.65)
	draw_line(Vector2(rect.position.x, rect.end.y), rect.end, Color(0.34, 0.27, 0.21, 0.58), 0.7, true)
	for point: Vector2 in [rect.position, Vector2(rect.end.x, rect.position.y),
			rect.end, Vector2(rect.position.x, rect.end.y)]:
		draw_circle(point.move_toward(rect.get_center(), 2.6), 0.62, EDGE, true, -1, true)


func _hatch() -> void:
	# The closed lid is flush with the plate. Its painted hinges and latch are decorative.
	var lip := PackedVector2Array([Vector2(-9,-8), Vector2(8,-8),
		Vector2(10,0), Vector2(-10,0)])
	draw_colored_polygon(lip, EDGE)
	draw_colored_polygon(PackedVector2Array([Vector2(-8.2,-7.2), Vector2(7.3,-7.2),
		Vector2(8.7,-1.1), Vector2(-8.9,-1.1)]), METAL)
	draw_line(Vector2(-8,-6.7), Vector2(7.4,-6.7), GOLD, 0.65, true)
	for x: float in [-6.0, 5.9]:
		draw_rect(Rect2(x - 1.2, -8.8, 2.4, 2.6), EDGE)
		draw_line(Vector2(x - 0.8,-7.1), Vector2(x + 0.8,-7.1), GOLD, 0.55, true)
	draw_arc(Vector2(0,-3.6), 1.7, PI, TAU, 12, Color("#dfc9a0"), 0.8, true)


func _quay() -> void:
	# Seams and rings stay flat against the paving. They leave the loading route clear.
	for at: Vector2 in [Vector2(20.35, 15.58), Vector2(22.33, 15.69), Vector2(24.3, 15.61)]:
		var p := at * CELL
		draw_arc(p, 4.6, 0, TAU, 18, Color("#5b4937"), 1.7, true)
		draw_arc(p + Vector2(-0.4, -0.35), 4.35, 0, TAU, 18, Color("#ab8758"), 0.66, true)
		draw_line(p + Vector2(2, 3), p + Vector2(5, 4.5), METAL, 1.4, true)
	for x: int in range(15, 24):
		var p := Vector2(x + 0.25, 12.08) * CELL
		draw_line(p, p + Vector2(11, 0), Color(0.28, 0.21, 0.16, 0.36), 0.9, true)
		draw_line(p + Vector2(0, -0.8), p + Vector2(11, -0.8), Color(0.91, 0.76, 0.50, 0.52), 0.5, true)


func _cart() -> void:
	draw_line(Vector2(-10, -10), Vector2(12, -10), EDGE, 3, true)
	draw_line(Vector2(5, -11), Vector2(13, -16), GOLD, 1.5, true)
	for x: float in [-6.0, 5.5]:
		draw_circle(Vector2(x, -5), 3.2, EDGE, true, -1, true)
		draw_arc(Vector2(x, -5), 2.2, 0, TAU, 14, GOLD, 0.8, true)
		draw_circle(Vector2(x, -5), 0.8, METAL, true, -1, true)


func _stair_signal() -> void:
	draw_style_box(_sign_style(), Rect2(-7.0, -14.0, 14.0, 6.4))
	for x: float in [-4.6, 0.0, 4.6]:
		draw_line(Vector2(x - 1.0, -9.2), Vector2(x + 0.9, -12.5), Color("#9d4b32"), 1.4, true)


func _sign_style() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color("#e0c497")
	box.border_color = EDGE
	box.set_border_width_all(1)
	box.set_corner_radius_all(1)
	return box
