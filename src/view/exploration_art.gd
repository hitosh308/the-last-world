extends RefCounted

const Ashford := preload("res://src/view/ashford_design.gd")
const CELL := Ashford.CELL
const STONE := preload("res://assets/exploration/design/cobbles.png")
const LIGHT := preload("res://assets/exploration/design/light.png")
const MARKERS := {
	"npc": Color("#f4ce8c"), "world": Color("#8fe5c5"),
	"exit": Color("#a9d7ff"), "fixed": Color("#ff9d86"),
}


static func draw_region(canvas: Node2D, map: Dictionary, atlas: Texture2D, region: String) -> void:
	var rows: Array = map["layout"]
	for y in rows.size():
		for x in rows[y].length():
			var cell := Vector2i(x, y)
			var corner := Vector2(cell * CELL)
			var tile := _at(rows, cell)
			var variation := _variation(cell)
			match region:
				"ashford": _town_cell(canvas, rows, cell, corner, tile, variation)
				"reedmarch", "hollow_mine":
					_outland_cell(canvas, map, atlas, corner, tile, variation, region == "hollow_mine")
	match region:
		"ashford": _town_details(canvas)
		"reedmarch":
			Ashford.draw_props(canvas, [Vector2i(14, 11), Vector2i(17, 11)], 5)
			_glow(canvas, Vector2(528, 368), 100, Color("#e0c99872"))
			_glow(canvas, Vector2(272, 377), 76, Color("#e3c27752"))
		"hollow_mine":
			Ashford.draw_props(canvas, [Vector2i(5, 13), Vector2i(15, 13), Vector2i(20, 13)], 5)
			_glow(canvas, Vector2(144, 384), 160, Color("#6bc3fc8e"))
			_glow(canvas, Vector2(333, 363), 168, Color("#f5aa626e"))
			_glow(canvas, Vector2(657, 370), 116, Color("#6bbecd82"))


static func _town_cell(canvas: Node2D, rows: Array, cell: Vector2i, p: Vector2,
		tile: String, variation: int) -> void:
	var north := _at(rows, cell + Vector2i.UP)
	var south := _at(rows, cell + Vector2i.DOWN)
	var west := _at(rows, cell + Vector2i.LEFT)
	var east := _at(rows, cell + Vector2i.RIGHT)
	var blue := cell.x > 20
	if _is_paved(rows, cell):
		_cell(canvas, STONE, p, variation)
		var edges := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
		for i in edges.size():
			if not _is_paved(rows, cell + edges[i]):
				_edge(canvas, p, i, Color("#dfc597"), Color("#665940"))
	else:
		match tile:
			"#":
				_cell(canvas, Ashford.TERRAIN, p, 4, Color("#a99b84"))
				if south != "#":
					_edge(canvas, p, 1, Color("#b5a487"), Color("#413f36"))
			"h":
				var shade := 1.0 if north != "h" else (0.8 if south == "w" else 0.91)
				_cell(canvas, Ashford.TERRAIN, p, 6 if blue else 5,
					Color(shade, shade, shade) * (Color("#cce1ec") if blue else Color("#edc4a2")))
				if north != "h":
					_strip(canvas, p, Vector2(0, 0), Vector2(32, 3), Color("#5b453a"))
					_strip(canvas, p, Vector2(0, 3), Vector2(32, 2), Color("#c5ab8b"))
				if south != "h":
					_strip(canvas, p, Vector2(0, 27), Vector2(32, 2), Color("#aa8567"))
					_strip(canvas, p, Vector2(0, 29), Vector2(32, 3), Color("#352c2d"))
				if west != "h":
					_strip(canvas, p, Vector2.ZERO, Vector2(3, 32), Color("#75523f"))
				if east != "h":
					_strip(canvas, p, Vector2(29, 0), Vector2(3, 32), Color("#3e322f"))
			"w":
				_cell(canvas, Ashford.TERRAIN, p, 7, Color("#e5cbb2"))
				_strip(canvas, p, Vector2.ZERO, Vector2(32, 4), Color("#392d27"))
				_strip(canvas, p, Vector2(0, 28), Vector2(32, 4), Color("#544639"))
				_cell(canvas, Ashford.PROPS, p, 4 if cell.x in [7, 13, 25, 27] else 3)
			"~":
				_cell(canvas, Ashford.TERRAIN, p, 8, Color("#acccd0"))
				for i in 4:
					if [north, south, west, east][i] != "~":
						_edge(canvas, p, i, Color("#9a9b7c"), Color("#556a5a"))
				if variation == 2:
					_strip(canvas, p, Vector2(9, 17), Vector2(12, 1), Color("#88a59579"))
					_strip(canvas, p, Vector2(15, 20), Vector2(11, 1), Color("#a4bfb469"))
			_:
				var grass_tint := Color("#acb689") if variation < 2 else Color("#bcc89c")
				_cell(canvas, Ashford.TERRAIN, p, variation % 2, grass_tint)
				match tile:
					"t": _cell(canvas, Ashford.PROPS, p, 0, Color("#c4d3a1"))
					"f": _cell(canvas, Ashford.PROPS, p, 1)
					",":
						if variation == 2:
							_cell(canvas, Ashford.PROPS, p, 2, Color("#d0c59f"))
	if north == "w":
		_strip(canvas, p, Vector2.ZERO, Vector2(32, 7), Color("#241e2b66"))
	elif north in ["#", "t", "f"] and tile in [".", ",", "="]:
		_strip(canvas, p, Vector2.ZERO, Vector2(32, 3), Color("#241e2b38"))


static func _town_details(canvas: Node2D) -> void:
	Ashford.draw_props(canvas, [Vector2i(6, 5), Vector2i(14, 6), Vector2i(25, 6), Vector2i(28, 15)], 6)
	Ashford.draw_props(canvas, [Vector2i(5, 8), Vector2i(6, 8), Vector2i(23, 10), Vector2i(24, 10)], 7)
	Ashford.draw_props(canvas, [Vector2i(5, 9), Vector2i(6, 9), Vector2i(23, 11)], 8)
	Ashford.draw_props(canvas, [Vector2i(10, 10), Vector2i(11, 10), Vector2i(15, 10), Vector2i(16, 10)], 2)
	var lamps: Array[Vector2i] = [Vector2i(8, 10), Vector2i(14, 10), Vector2i(20, 10), Vector2i(24, 13)]
	for lamp in lamps:
		_glow(canvas, Vector2(lamp * CELL) + Vector2(22, 18), 100, Color("#ffca7079"))
	Ashford.draw_props(canvas, lamps, 5)
	_glow(canvas, Vector2(559, 394), 94, Color("#a6efc374"))


static func _outland_cell(canvas: Node2D, map: Dictionary, atlas: Texture2D, p: Vector2,
		tile: String, variation: int, mine: bool) -> void:
	var tint: Color
	if mine:
		tint = Color("#c0bfd4") if tile in ["=", "p"] else Color("#8c9cc4")
	else:
		tint = Color("#f2cf9e") if tile in ["=", "p"] else Color("#a8ba9a")
	if variation == 0:
		tint = tint.darkened(0.055)
	_cell(canvas, atlas, p, int(map["tiles"][tile]["index"]), tint)
	if tile in [".", ",", "="] and variation == 3:
		if mine:
			_strip(canvas, p, Vector2(5, 5), Vector2(6, 2), Color("#68759177"))
			_strip(canvas, p, Vector2(23, 24), Vector2(3, 1), Color("#8597a570"))
		else:
			_strip(canvas, p, Vector2(6, 22), Vector2(7, 2), Color("#b2a87584"))
			_strip(canvas, p, Vector2(19, 6), Vector2(4, 2), Color("#c6b48672"))


static func draw_marker(canvas: Node2D, corner: Vector2, kind: String, nearby: bool) -> void:
	if not MARKERS.has(kind):
		return
	var accent: Color = MARKERS[kind]
	if nearby:
		var base := corner + Vector2(16, 16 if kind == "npc" else 22)
		canvas.draw_arc(base, 13, 0, TAU, 24, accent, 1.0, true)
	var p := corner + Vector2(16, -13 if kind == "npc" else -4)
	canvas.draw_colored_polygon(PackedVector2Array([
		p + Vector2(-7, -5), p + Vector2(7, -5), p + Vector2(7, 4),
		p + Vector2(0, 9), p + Vector2(-7, 4),
	]), Color("#262626ef"))
	match kind:
		"npc":
			_strip(canvas, p, Vector2(-4, -2), Vector2(8, 4), accent)
			_strip(canvas, p, Vector2(-3, 2), Vector2(2, 2), accent)
		"world", "exit":
			_strip(canvas, p, Vector2(-4, -1), Vector2(7, 2), accent)
			canvas.draw_colored_polygon(PackedVector2Array([
				p + Vector2(1, -4), p + Vector2(5, 0), p + Vector2(1, 4),
			]), accent)
		"fixed":
			_strip(canvas, p, Vector2(-1, -3), Vector2(2, 4), accent)
			_strip(canvas, p, Vector2(-1, 2), Vector2(2, 2), accent)


static func _cell(canvas: Node2D, texture: Texture2D, p: Vector2, index: int, tint := Color.WHITE) -> void:
	canvas.draw_texture_rect_region(texture, Rect2(p, Vector2(32, 32)),
		Rect2(index * CELL, 0, CELL, CELL), tint)


static func _strip(canvas: Node2D, p: Vector2, inset: Vector2, size: Vector2, color: Color) -> void:
	canvas.draw_rect(Rect2(p + inset, size), color)


static func _edge(canvas: Node2D, p: Vector2, edge: int, lip: Color, seam: Color) -> void:
	match edge:
		0:
			_strip(canvas, p, Vector2.ZERO, Vector2(32, 3), lip)
			_strip(canvas, p, Vector2(0, 3), Vector2(32, 1), seam)
		1:
			_strip(canvas, p, Vector2(0, 29), Vector2(32, 3), seam)
			_strip(canvas, p, Vector2(0, 29), Vector2(32, 1), lip)
		2:
			_strip(canvas, p, Vector2.ZERO, Vector2(3, 32), lip)
			_strip(canvas, p, Vector2(3, 0), Vector2(1, 32), seam)
		3:
			_strip(canvas, p, Vector2(29, 0), Vector2(3, 32), seam)
			_strip(canvas, p, Vector2(29, 0), Vector2(1, 32), lip)


static func _glow(canvas: Node2D, p: Vector2, diameter: float, tint: Color) -> void:
	var size := Vector2.ONE * diameter
	canvas.draw_texture_rect(LIGHT, Rect2(p - size / 2, size), false, tint)


static func _at(rows: Array, cell: Vector2i) -> String:
	if cell.y < 0 or cell.y >= rows.size() or cell.x < 0 or cell.x >= rows[cell.y].length():
		return ""
	return rows[cell.y][cell.x]


static func _is_paved(rows: Array, cell: Vector2i) -> bool:
	var tile := _at(rows, cell)
	return tile == "=" or (tile in [".", ","] and Ashford._square_apron(cell.x, cell.y))


static func _variation(cell: Vector2i) -> int:
	return ((cell.x * 73) ^ (cell.y * 43) ^ (cell.x * cell.y * 19)) % 4
