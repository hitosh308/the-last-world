extends Control

signal target_pressed(unit_id: String)

const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const Style := preload("res://src/view/battle/battle_style.gd")
const ATLAS := preload("res://assets/battle/combatants.png")
const LYNX := preload("res://assets/battle/lynx.png")

var design_enabled := false
var unit_id := ""
var unit: Dictionary
var extension: Dictionary
var title := ""
var party := true
var active := false
var targeted := false
var feedback := ""
var feedback_color := Color.WHITE
var motion := ""
var art_index := 0
var _impact := 0.0
var _motion_tween: Tween
var _hit_area: Button


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_PASS
	texture_filter = TEXTURE_FILTER_NEAREST
	_hit_area = Button.new()
	_hit_area.flat = true
	_hit_area.focus_mode = FOCUS_NONE
	_hit_area.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_hit_area.pressed.connect(func() -> void: target_pressed.emit(unit_id))
	add_child(_hit_area)
	_hit_area.hide()


func show_unit(id: String, info: Dictionary, display_name: String, is_party: bool,
		is_active: bool, target_preview: bool, clickable: bool, sprite_index: int, extra: Dictionary = {}) -> void:
	unit_id = id
	unit = info
	extension = extra
	title = display_name
	party = is_party
	active = is_active
	targeted = target_preview
	art_index = sprite_index
	_hit_area.visible = clickable
	_hit_area.tooltip_text = display_name
	_hit_area.mouse_default_cursor_shape = CURSOR_POINTING_HAND
	tooltip_text = ""
	if not info.is_empty():
		var lynx_name: Variant = info["lynx_name"]
		var pairing := "" if lynx_name == null else "  /  Lynx " + str(lynx_name)
		if design_enabled and lynx_name != null:
			pairing = "  /  " + str(BattleText.NAMES.get(lynx_name, lynx_name))
		tooltip_text = "%s%s\nHP %d/%d   AP %d/%d" % [
			display_name, pairing, info["hp"], info["max_hp"], info["ap"], info["max_ap"]]
		if party and not extension.is_empty():
			tooltip_text += ("\nリンク %d/%d   シンクロ %d" if design_enabled else "\nLink gauge %d/%d   Sync %d") % [
				extension["link_gauge"], extension["link_gauge_max"], extension["sync"]]
		elif not extension.is_empty():
			tooltip_text += ("\n異界場 %d/%d  ·  %s" if design_enabled else "\nOtherworld field %d/%d  ·  %s") % [
				extension["current"], extension["maximum"], _field_status()]
	_hit_area.tooltip_text = tooltip_text
	queue_redraw()


func show_feedback(text: String, tint: Color, kind: String) -> void:
	if text == feedback and kind == motion:
		return
	feedback = text
	feedback_color = tint
	motion = kind
	if _motion_tween:
		_motion_tween.kill()
	_set_impact(1.0 if kind != "" else 0.0)
	if kind != "":
		_motion_tween = create_tween()
		_motion_tween.tween_method(_set_impact, 1.0, 0.0, 0.28).set_trans(Tween.TRANS_CUBIC)


func _set_impact(value: float) -> void:
	_impact = value
	queue_redraw()


func _draw() -> void:
	var width := size.x
	var center := width / 2.0
	if unit.is_empty():
		draw_style_box(Style.surface(Color("#14232bd9"), Style.EDGE), Rect2(0, 168, width, 75))
		_draw_text("Empty slot %s" % title, 197, 13, Style.MUTED)
		return

	var accent := Style.MINT if party else Style.CORAL
	var ko: bool = unit["ko"]
	var art_shift := 0.0
	if motion == "cast":
		art_shift = (1.0 if party else -1.0) * _impact * 10.0
	elif motion == "damage":
		art_shift = (-1.0 if party else 1.0) * _impact * 7.0
	var shadow := Rect2(center - 39, 147, 78, 5)
	draw_rect(shadow, Color("#101d267a"))
	if active or targeted:
		draw_line(Vector2(center - 25, 155), Vector2(center + 25, 155), accent, 2.0)
	if targeted:
		draw_colored_polygon(PackedVector2Array([
			Vector2(center - 5, 29), Vector2(center + 5, 29), Vector2(center, 35)
		]), accent)
	if unit["guarding"]:
		draw_arc(Vector2(center, 107), 37, -2.53, 0.74, 28, Style.BLUE, 2.0, true)
	var art_tint := Color("#777d89") if ko else Color.WHITE
	var drop := 10.0 if ko else 0.0
	draw_texture_rect_region(ATLAS, Rect2(center - 57.5 + art_shift, 20 + drop, 115, 130),
		Rect2(art_index * 64, 0, 64, 72), art_tint)
	if party and unit["lynx_name"] != null:
		draw_texture_rect(LYNX, Rect2(center - 52, 110 + drop, 44, 44), false, art_tint)
	if feedback != "":
		var offset := 8.0 * (1.0 - _impact) if motion != "" else 0.0
		draw_style_box(Style.surface(Color("#13232cf2"), feedback_color),
			Rect2(1, 2 - offset, width - 2, 28))
		_draw_text(feedback, 22 - offset, 14, feedback_color)

	var border := accent if active or targeted else Style.EDGE
	draw_style_box(Style.surface(Color("#12212af5"), border), Rect2(0, 164, width, 81 if extension.is_empty() else 105))
	_draw_text(title, 184, 16, Style.TEXT)
	var state := ""
	var state_tint := Style.MUTED
	if ko:
		state = "KO"
		state_tint = Style.CORAL
	elif unit["guarding"]:
		state = "GUARD"
		state_tint = Style.BLUE
	elif active:
		state = "TURN"
		state_tint = accent
	var companion := "Lynx " + str(unit["lynx_name"]) if unit["lynx_name"] != null else ""
	if state != "" and companion != "":
		draw_string(Style.FONT, Vector2(7, 203), companion, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - 48, 11, Style.MUTED)
		draw_string(Style.FONT, Vector2(size.x - 41, 203), state, HORIZONTAL_ALIGNMENT_RIGHT,
			34, 10 if unit["guarding"] else 11, state_tint)
	else:
		_draw_text(companion + state, 203, 11, state_tint)
	_draw_gauge(221, "HP", unit["hp"], unit["max_hp"], accent)
	_draw_gauge(237, "AP", unit["ap"], unit["max_ap"], Style.BLUE)
	if extension.is_empty():
		return
	if party:
		_draw_gauge(256, "Link", extension["link_gauge"], extension["link_gauge_max"], Style.AMBER)
	else:
		_draw_gauge(254, "Field", extension["current"], extension["maximum"], Style.MINT)
		_draw_text(_field_status(), 267, 10, Style.TEXT)


func _field_status() -> String:
	if design_enabled:
		return ("法則ブレイク・残り%dラウンド" % extension["break_rounds_remaining"]
			if extension["state"] == "broken" else "異界場展開中")
	if extension["state"] == "broken":
		return "Law Break  ·  %dR left" % extension["break_rounds_remaining"]
	return "Field active"


func _draw_text(value: String, y: float, font_size: int, color: Color) -> void:
	var width := size.x - 12.0
	draw_string(Style.FONT, Vector2(6, y), value,
		HORIZONTAL_ALIGNMENT_CENTER, width, font_size, color)


func _draw_gauge(y: int, kind: String, value: int, maximum: int, tint: Color) -> void:
	draw_string(Style.FONT, Vector2(7, y), kind, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, tint)
	draw_string(Style.FONT, Vector2(22, y), "%s/%s" % [value, maximum],
		HORIZONTAL_ALIGNMENT_RIGHT, size.x - 30, 12, Style.TEXT)
	var gauge_width := size.x - 16
	draw_rect(Rect2(8, y + 2, gauge_width, 2), Color("#374b54"))
	if maximum > 0:
		draw_rect(Rect2(8, y + 2, gauge_width * float(value) / maximum, 2), tint)
