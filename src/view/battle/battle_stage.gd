extends "res://src/view/battle/battle_field.gd"

const MINE := preload("res://assets/battle/design/mine.webp")
const MARSH := preload("res://assets/battle/design/marsh.webp")
const INK := Color("#101d28f8")
const LINE := Color("#49616d")

func _draw() -> void:
	draw_texture_rect(MINE if in_mine else MARSH, Rect2(0, 0, size.x, 455), false)
	draw_rect(Rect2(0, 0, size.x, 455), LINE, false)
	_surface(Rect2(0, 467, 372, 192))
	_caption("味方", Vector2(14, 490), 17, Style.MINT)
	_draw_party()
	_draw_enemies()


func _draw_party() -> void:
	var cards := _party_cards.filter(func(card: Control) -> bool: return card.visible and not card.unit.is_empty())
	if cards.is_empty():
		return
	var width := 348.0 / cards.size()
	for index in cards.size():
		var card: Control = cards[index]
		var at := Vector2(12 + index * width, 506)
		var accent := Style.MINT if card.active or card.targeted else Style.TEXT
		_surface(Rect2(at, Vector2(width - 6, 138)), accent if card.active or card.targeted else LINE)
		_caption(card.title, at + Vector2(7, 23), 16, accent, width - 20)
		var status := _status(card)
		if not status.is_empty():
			_caption(status, at + Vector2(7, 43), 12, Style.CORAL if card.unit["ko"] else Style.BLUE, width - 20)
		_gauge(at + Vector2(7, 63), width - 20, "HP", card.unit["hp"], card.unit["max_hp"], Style.MINT)
		_gauge(at + Vector2(7, 88), width - 20, "AP", card.unit["ap"], card.unit["max_ap"], Style.BLUE)
		if not card.extension.is_empty():
			_gauge(at + Vector2(7, 114), width - 20, "リンク", card.extension["link_gauge"],
				card.extension["link_gauge_max"], Style.AMBER)


func _draw_enemies() -> void:
	var cards := _enemy_cards.filter(func(card: Control) -> bool: return card.visible and not card.unit.is_empty())
	if cards.is_empty():
		return
	var width := 370.0 / cards.size()
	for index in cards.size():
		var card: Control = cards[index]
		var at := Vector2(702 + index * width, 9)
		var accent := Style.CORAL if card.active or card.targeted else LINE
		_surface(Rect2(at, Vector2(width - 6, 108)), accent)
		var title: String = card.title
		var status := _status(card)
		if not status.is_empty() and cards.size() < 3:
			title += "  ·  " + status
		_caption(title, at + Vector2(8, 22), 14, Style.TEXT, width - 22)
		_gauge(at + Vector2(8, 43), width - 22, "HP", card.unit["hp"], card.unit["max_hp"], Style.CORAL)
		if not card.extension.is_empty():
			_gauge(at + Vector2(8, 67), width - 22, "異界場", card.extension["current"],
				card.extension["maximum"], Style.MINT)
			if card.extension["state"] == "broken":
				var remaining: int = card.extension["break_rounds_remaining"]
				var line := "法則ブレイク・残り%dラウンド" % remaining
				if cards.size() > 2:
					line = "ブレイク %dR" % remaining
				_caption(line, at + Vector2(8, 94), 11, Style.MINT, width - 22)
		else:
			_gauge(at + Vector2(8, 67), width - 22, "AP", card.unit["ap"], card.unit["max_ap"], Style.BLUE)


func _status(card: Control) -> String:
	if card.unit["ko"]:
		return "戦闘不能"
	if card.unit["guarding"]:
		return "防御中"
	return "行動中" if card.active else ""


func _surface(rect: Rect2, edge := LINE) -> void:
	draw_style_box(Style.surface(INK, edge, 3), rect)


func _caption(text: String, at: Vector2, font_size: int, tint: Color, width := -1.0) -> void:
	draw_string(BattleText.FONT, at, text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, tint)


func _gauge(at: Vector2, width: float, label: String, current: int, maximum: int, tint: Color) -> void:
	_caption(label, at, 11, tint)
	var number := "%d/%d" % [current, maximum]
	var number_width := BattleText.FONT.get_string_size(number, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
	_caption(number, at + Vector2(width - number_width, 0), 11, Style.TEXT)
	draw_rect(Rect2(at + Vector2(0, 5), Vector2(width, 3)), Color("#344958"))
	if maximum > 0:
		draw_rect(Rect2(at + Vector2(0, 5), Vector2(width * float(current) / maximum, 3)), tint)
