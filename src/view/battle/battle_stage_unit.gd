extends "res://src/view/battle/battle_unit.gd"

# Use canonical catalog names for the specialized silhouettes. Custom units use the existing atlas.
const CINDER := preload("res://assets/battle/design/cinder.webp")
const SPRITES := {
	"Rowan": preload("res://assets/battle/design/rowan.webp"),
	"Mira": preload("res://assets/battle/design/mira.webp"),
	"Gate Warden": preload("res://assets/battle/design/warden.webp"),
	"Mire Fox": preload("res://assets/battle/design/fox.webp"),
	"Reed Wisp": preload("res://assets/battle/design/reed-wisp.webp"),
	"Cave Wisp": preload("res://assets/battle/design/cave-wisp.webp"),
	"Shale Bat": preload("res://assets/battle/design/shale-bat.webp"),
}

func _ready() -> void:
	super()
	texture_filter = TEXTURE_FILTER_LINEAR


func _draw() -> void:
	if unit.is_empty():
		return
	var center := size.x / 2
	var floor_y := size.y - 10
	var accent := Style.MINT if party else Style.CORAL
	var ko: bool = unit["ko"]
	var direction := 1.0 if party else -1.0
	var shift := direction * _impact * (10.0 if motion == "cast" else -7.0) if motion in ["cast", "damage"] else 0.0
	var tint := Color(0.55, 0.57, 0.61, 0.64) if ko else Color.WHITE
	var sprite: Texture2D = SPRITES.get(unit["name"])
	var art_height := 182.0 if unit["name"] == "Gate Warden" else (140.0 if party else 104.0)
	draw_set_transform(Vector2(center, floor_y), 0.0, Vector2(1.0, 0.21))
	draw_circle(Vector2.ZERO, minf(62, center * 0.78), Color("#070f18aa"), true, -1, true)
	if active or targeted:
		draw_arc(Vector2.ZERO, minf(56, center * 0.72), 0, TAU, 40, accent, 2.0, true)
	draw_set_transform(Vector2.ZERO)
	if sprite != null:
		var ratio := minf(art_height / sprite.get_height(), size.x * 1.12 / sprite.get_width())
		var extent := sprite.get_size() * ratio
		draw_texture_rect(sprite, Rect2(Vector2(center - extent.x / 2 + shift, floor_y - extent.y), extent), false, tint)
	else:
		draw_texture_rect_region(ATLAS, Rect2(center - 54 + shift, floor_y - 120, 108, 120),
			Rect2(art_index * 64, 0, 64, 72), tint)
	if party and unit["lynx_name"] != null:
		var companion := CINDER if unit["lynx_name"] == "Cinder" else LYNX
		draw_texture_rect(companion, Rect2(center - 83, floor_y - 170, 60, 60), false, tint)
	if unit["guarding"]:
		draw_arc(Vector2(center, floor_y - 54), 48, -2.5, 0.74, 28, Style.BLUE, 2.0, true)
	if targeted:
		draw_colored_polygon(PackedVector2Array([
			Vector2(center - 9, floor_y + 10), Vector2(center + 9, floor_y + 10),
			Vector2(center, floor_y + 3),
		]), accent)
	if not feedback.is_empty():
		var font: Font = BattleText.FONT
		var width := minf(size.x + 10, font.get_string_size(feedback, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 24)
		var bubble := Rect2(center - width / 2, 0, width, 28)
		draw_style_box(Style.surface(Color("#101e2bf5"), feedback_color, 3), bubble)
		draw_string(font, bubble.position + Vector2(6, 19), feedback,
			HORIZONTAL_ALIGNMENT_CENTER, width - 12, 14, feedback_color)
