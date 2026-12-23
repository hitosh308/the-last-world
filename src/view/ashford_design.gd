extends RefCounted

const TERRAIN := preload("res://assets/exploration/design/terrain.png")
const PROPS := preload("res://assets/exploration/design/props.png")
const ACTORS := preload("res://assets/exploration/design/actors.png")
const CELL := 32


static func draw_ground(canvas: Node2D, rows: Array) -> void:
	for y in rows.size():
		var row: String = rows[y]
		for x in row.length():
			var corner := Vector2(x, y) * CELL
			var variation := (x * 7 + y * 13 + x * y) % 2
			if row[x] in [".", ",", "="] and (row[x] == "=" or _square_apron(x, y)):
				draw_cell(canvas, TERRAIN, corner, 2 + variation)
				continue
			match row[x]:
				"#": draw_cell(canvas, TERRAIN, corner, 4)
				"h":
					var blue := x > 20
					draw_cell(canvas, TERRAIN, corner, 6 if blue else 5)
					if row[x - 1] != "h" or row[x + 1] != "h":
						canvas.draw_rect(Rect2(corner + Vector2(0 if row[x - 1] != "h" else 30, 0),
							Vector2(2, CELL)), Color("#3f3533"))
					if rows[y - 1][x] != "h":
						canvas.draw_rect(Rect2(corner, Vector2(CELL, 3)), Color("#b09077"))
					if rows[y + 1][x] != "h":
						canvas.draw_rect(Rect2(corner + Vector2(0, 29), Vector2(CELL, 3)), Color("#433433"))
				"w":
					draw_cell(canvas, TERRAIN, corner, 7)
					draw_cell(canvas, PROPS, corner, 4 if x in [7, 13, 25, 27] else 3)
				"~":
					draw_cell(canvas, TERRAIN, corner, 8)
					var edge := Color("#7e8361")
					if row[x - 1] != "~":
						canvas.draw_rect(Rect2(corner, Vector2(3, CELL)), edge)
					if row[x + 1] != "~":
						canvas.draw_rect(Rect2(corner + Vector2(29, 0), Vector2(3, CELL)), edge)
					if rows[y - 1][x] != "~":
						canvas.draw_rect(Rect2(corner, Vector2(CELL, 3)), edge)
					if rows[y + 1][x] != "~":
						canvas.draw_rect(Rect2(corner + Vector2(0, 29), Vector2(CELL, 3)), edge)
				_:
					draw_cell(canvas, TERRAIN, corner, variation)
					match row[x]:
						"t": draw_cell(canvas, PROPS, corner, 0)
						"f": draw_cell(canvas, PROPS, corner, 1)
						",":
							if (x * 3 + y) % 5 == 0:
								draw_cell(canvas, PROPS, corner, 2)
	draw_props(canvas, [Vector2i(8, 10), Vector2i(14, 10), Vector2i(20, 10), Vector2i(24, 13)], 5)
	draw_props(canvas, [Vector2i(6, 5), Vector2i(14, 6), Vector2i(25, 6), Vector2i(28, 15)], 6)
	draw_props(canvas, [Vector2i(5, 8), Vector2i(6, 8), Vector2i(23, 10), Vector2i(24, 10)], 7)
	draw_props(canvas, [Vector2i(5, 9), Vector2i(6, 9), Vector2i(23, 11)], 8)
	draw_props(canvas, [Vector2i(10, 10), Vector2i(11, 10), Vector2i(15, 10), Vector2i(16, 10)], 2)


static func draw_props(canvas: Node2D, cells: Array[Vector2i], index: int) -> void:
	for cell in cells:
		draw_cell(canvas, PROPS, Vector2(cell) * CELL, index)


static func _square_apron(x: int, y: int) -> bool:
	return (y >= 9 and y <= 10 and x >= 5 and x <= 24) \
		or (y >= 13 and y <= 14 and x >= 12 and x <= 20)


static func draw_cell(canvas: Node2D, texture: Texture2D, corner: Vector2, index: int) -> void:
	var size := Vector2(CELL, CELL)
	canvas.draw_texture_rect_region(texture, Rect2(corner, size),
		Rect2(Vector2(index * CELL, 0), size))
