extends RefCounted

const BG := Color("#0b171d")
const PANEL := Color("#111f28")
const EDGE := Color("#2d444e")
const TEXT := Color("#e9eee7")
const MUTED := Color("#a2b7ba")
const MINT := Color("#a7e2ce")
const AMBER := Color("#f0c48a")
const CORAL := Color("#ffa68e")
const BLUE := Color("#90c6ed")
const FONT := preload("res://assets/battle/NotoSansJP-Battle.ttf")


static func surface(fill: Color, edge: Color, radius := 6) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	return style


static func place(control: Control, parent: Node, rect: Rect2) -> void:
	parent.add_child(control)
	control.position = rect.position
	control.size = rect.size


static func label(text: String, size: int, tint := TEXT) -> Label:
	var node := Label.new()
	node.text = text
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.add_theme_font_size_override("font_size", size)
	node.add_theme_color_override("font_color", tint)
	return node


static func button(text: String) -> Button:
	var node := Button.new()
	node.text = text
	node.alignment = HORIZONTAL_ALIGNMENT_LEFT
	node.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	node.custom_minimum_size.y = 34
	return node


static func theme() -> Theme:
	var result := Theme.new()
	result.default_font = FONT
	result.default_font_size = 15
	for state: String in ["normal", "hover", "pressed", "disabled"]:
		var fills := {
			"normal": Color("#182b35"), "hover": Color("#26424c"),
			"pressed": Color("#30554f"), "disabled": Color("#14232b"),
		}
		var style := surface(fills[state], EDGE)
		style.content_margin_left = 11
		style.content_margin_right = 9
		result.set_stylebox(state, "Button", style)
	var focus := surface(Color.TRANSPARENT, MINT)
	focus.draw_center = false
	focus.set_border_width_all(2)
	result.set_stylebox("focus", "Button", focus)
	result.set_color("font_color", "Button", TEXT)
	result.set_color("font_hover_color", "Button", TEXT)
	result.set_color("font_pressed_color", "Button", TEXT)
	result.set_color("font_focus_color", "Button", TEXT)
	result.set_color("font_disabled_color", "Button", MUTED)
	return result
