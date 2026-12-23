extends Node2D

const EMBER := Color("#ff631f")
const GOLD := Color("#ffbd4c")
const CORE := Color("#fff2b5")
const GLASS := Color("#73bcd9")
const CRACK := Color("#b9f6ff")
const FACETS := [
	[Vector2(-26, -36), Vector2(0, -46), Vector2(3, -18), Vector2(-14, -6), Vector2(-46, -13)],
	[Vector2(0, -46), Vector2(27, -35), Vector2(46, -13), Vector2(21, -2), Vector2(3, -18)],
	[Vector2(-46, -13), Vector2(-14, -6), Vector2(-1, 10), Vector2(-18, 28), Vector2(-42, 18)],
	[Vector2(21, -2), Vector2(46, -13), Vector2(42, 18), Vector2(19, 36), Vector2(-1, 10)],
	[Vector2(-1, 10), Vector2(19, 36), Vector2(0, 43), Vector2(-18, 28)],
]

var _kind := ""
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _progress := 0.0
var _tween: Tween


func play(kind: String, source: Vector2, target: Vector2, duration: float) -> void:
	_kind = kind
	_from = source
	_to = target
	_set_progress(0.0)
	_tween = create_tween()
	_tween.tween_method(_set_progress, 0.0, 1.0, duration)


func clear() -> void:
	if _tween != null:
		_tween.kill()
		_tween = null
	_kind = ""
	queue_redraw()


func _set_progress(value: float) -> void:
	_progress = value
	queue_redraw()


func _draw() -> void:
	match _kind:
		"charge":
			_draw_charge()
		"arc":
			_draw_arc()
		"impact":
			_draw_impact()
		"law_break":
			_draw_break()


func _draw_charge() -> void:
	for index in 5:
		var offset := Vector2.from_angle(index * TAU / 5.0 + _progress * 1.35)
		draw_circle(_to + offset * lerpf(25.0, 5.0, _progress), 2.5, GOLD, true, -1.0, true)
	draw_circle(_to, lerpf(3.0, 10.0, _progress), EMBER, true, -1.0, true)
	draw_circle(_to, lerpf(1.5, 5.0, _progress), CORE, true, -1.0, true)


func _draw_arc() -> void:
	var start := maxf(0.0, _progress - 0.40)
	var previous := _arc_point(start)
	for index in range(1, 19):
		var weight := index / 18.0
		var point := _arc_point(lerpf(start, _progress, weight))
		draw_line(previous, point, Color(EMBER, 0.22 + weight * 0.6), 2.0 + weight * 14.0, true)
		draw_line(previous, point, GOLD, 1.0 + weight * 5.0, true)
		previous = point
	draw_circle(previous, 6.0, CORE, true, -1.0, true)


func _arc_point(t: float) -> Vector2:
	return _from.lerp(_to, t) - Vector2(0.0, sin(t * PI) * 53.0)


func _draw_impact() -> void:
	var fade := 1.0 - _progress
	var reach := lerpf(10.0, 42.0, sqrt(_progress))
	draw_circle(_to, 9.0 * fade, Color(CORE, fade), true, -1.0, true)
	for index in 9:
		var direction := Vector2.from_angle(index * TAU / 9.0 + 0.2)
		var offset := direction * reach * (0.7 if index % 2 == 0 else 1.0)
		draw_line(_to + offset * 0.52, _to + offset, Color(EMBER, fade), 5.0, true)
		draw_line(_to + offset * 0.68, _to + offset, Color(GOLD, fade), 2.0, true)


func _draw_break() -> void:
	# The facets meet briefly, then separate into cool-colored shards.
	var separation := clampf((_progress - 0.18) / 0.82, 0.0, 1.0)
	var fade := 1.0 - separation
	for facet: Array in FACETS:
		var center := Vector2.ZERO
		for vertex in facet:
			center += vertex
		center /= facet.size()
		var drift := center.normalized() * separation * 23.0
		var polygon := PackedVector2Array()
		for vertex in facet:
			polygon.append(_to + drift + center + (vertex - center) * (1.0 - separation * 0.25))
		draw_colored_polygon(polygon, Color(GLASS, 0.24 * fade))
		polygon.append(polygon[0])
		draw_polyline(polygon, Color(CRACK, 0.95 * fade), 2.0, true)
