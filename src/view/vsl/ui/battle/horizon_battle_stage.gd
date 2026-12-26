extends Control
## The command rail occupies its own band. Sprites, target hit regions and FX share this space.

signal target_pressed(id: String)

const AsteraArt := preload("res://src/view/vsl/ui/battle/astera_battle_art.gd")
const BattleField := preload("res://src/view/battle/battle_field.gd")
const Fx := preload("res://src/view/battle/battle_fx.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const ATLAS := preload("res://assets/battle/combatants.png")
const LYNX := preload("res://assets/battle/lynx.png")

var astera_art: AsteraArt

var _snapshot: Dictionary
var _targets: Array
var _can_pick := false
var _units: Dictionary
var _art_by_party: Dictionary
var _effect: Dictionary
var _official_fx := {}
var _result_pose := false
var _motion := 0.0
var _tween: Tween
var _fx: Fx


func _ready() -> void:
	texture_filter = TEXTURE_FILTER_NEAREST
	mouse_filter = MOUSE_FILTER_STOP
	clip_contents = true
	_fx = Fx.new()
	_fx.z_index = 1
	add_child(_fx)
	resized.connect(_layout)


func present(snapshot: Dictionary, effect: Dictionary, fx: Dictionary) -> void:
	_snapshot = snapshot
	_targets = []
	_can_pick = false
	for id: String in snapshot["units"]:
		if snapshot["units"][id]["side"] == "party" and not _art_by_party.has(id):
			_art_by_party[id] = _art_by_party.size() % 4
	_layout()
	if _effect != effect:
		_effect = effect
		if _tween:
			_tween.kill()
		_set_motion(0.0)
		if not str(effect.get("motion", "")).is_empty():
			_set_motion(1.0)
			_tween = create_tween()
			_tween.tween_method(_set_motion, 1.0, 0.0, 0.28).set_trans(Tween.TRANS_CUBIC)
	_fx.clear()
	if astera_art != null:
		_official_fx = fx
	elif not fx.is_empty() and _units.has(fx["target"]):
		var target: Vector2 = _units[fx["target"]].get_center()
		var source: Rect2 = _units.get(fx["source"], _units[fx["target"]])
		_fx.play(fx["kind"], source.get_center(), target, fx["duration"])


func highlight(targets: Array, selectable: bool) -> void:
	_targets = targets
	_can_pick = selectable
	queue_redraw()


func party_art(id: String) -> int:
	return _art_by_party.get(id, 0)


func art_for_unit(id: String, info: Dictionary) -> int:
	return party_art(id) if info["side"] == "party" else (4 if info["max_hp"] < 50 else 5)


func unit_icon(id: String, index: int, extent: Vector2) -> TextureRect:
	if astera_art == null:
		return portrait(index, extent)
	var picture := _picture(extent)
	picture.texture = astera_art.icon(id)
	return picture


func lynx_icon(id: String) -> Texture2D:
	return LYNX if astera_art == null else astera_art.lynx_pose(id, {}).get("texture")


static func portrait(index: int, extent: Vector2) -> TextureRect:
	var texture := AtlasTexture.new()
	texture.atlas = ATLAS
	texture.region = Rect2(index * 64, 0, 64, 72)
	var picture := _picture(extent)
	picture.texture = texture
	return picture


static func _picture(extent: Vector2) -> TextureRect:
	var picture := TextureRect.new()
	picture.texture_filter = TEXTURE_FILTER_NEAREST
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	picture.size_flags_vertical = SIZE_SHRINK_CENTER
	picture.custom_minimum_size = extent
	return picture


func show_result_party() -> void:
	_result_pose = true
	_official_fx = {}
	_effect = {}
	_fx.clear()
	highlight([], false)
	_layout()


func actor_x(id: String) -> float:
	return _units[id].get_center().x if _units.has(id) else size.x * 0.75


func _layout() -> void:
	if _snapshot.is_empty():
		return
	_units.clear()
	var party: Array = _snapshot["active_slots"].filter(func(id: Variant) -> bool: return id != null)
	if _result_pose:
		_place_side(party, 0.0, 0.25 if size.x >= 1368.0 else 0.075)
	else:
		_place_side(_snapshot["enemy_order"], 0.035, 0.41)
		_place_side(party, 0.535, 0.44)
	queue_redraw()


func _place_side(ids: Array, offset: float, width: float) -> void:
	if ids.is_empty():
		return
	var stride := minf(size.x * width / ids.size(), size.x * 0.15)
	var left := size.x * (offset + width * 0.5) - stride * ids.size() * 0.5
	var height := minf(196.0, size.y * 0.74)
	for index in ids.size():
		var bottom := size.y * (0.77 if _result_pose else 0.90)
		if astera_art != null and not _result_pose:
			bottom = minf(bottom, size.y - 26.0)
		var top := bottom - height - (index % 2) * minf(22.0, size.y * 0.09)
		_units[ids[index]] = Rect2(left + index * stride, top, stride, height)


func _gui_input(event: InputEvent) -> void:
	if not _can_pick:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.pressed:
		for id: String in _units:
			if id in _targets and _units[id].has_point(event.position):
				accept_event()
				target_pressed.emit(id)
				return


func _set_motion(progress: float) -> void:
	_motion = progress
	queue_redraw()


func _draw() -> void:
	for id: String in _units:
		_draw_unit(id, _units[id])
	if astera_art == null:
		return
	var impact_id: String = _effect.get("id", "")
	if _units.has(impact_id) and _effect.get("motion") == "damage":
		var role := "fx_metal_impact" if astera_art.is_beast(impact_id) else "fx_contact_sparks"
		_draw_art(astera_art.fx(role), _units[impact_id].get_center(), 1.4)
	elif _units.has(_official_fx.get("target")):
		var role := "fx_focus_ring" if _official_fx["kind"] == "law_break" else "fx_lux_projection"
		_draw_art(astera_art.fx(role), _units[_official_fx["target"]].get_center(), 1.5)
	for target: String in _effect.get("targets", []):
		if _units.has(target) and astera_art.is_beast(impact_id):
			_draw_art(astera_art.fx("fx_target_ring"), _units[target].get_center(), 1.6)


func _draw_art(image: Dictionary, point: Vector2, scale: float, tint := Color.WHITE) -> Rect2:
	if image.is_empty():
		return Rect2(point, Vector2.ZERO)
	var rect := Rect2((point - Vector2(image["anchor"]) * scale).round(), image["texture"].get_size() * scale)
	draw_texture_rect(image["texture"], rect, false, tint)
	return rect


func _draw_unit(id: String, bounds: Rect2) -> void:
	var unit: Dictionary = _snapshot["units"][id]
	var party: bool = unit["side"] == "party"
	var active: bool = not _result_pose and id == _snapshot["actor_id"]
	var targeted := id in _targets
	var center := Vector2(bounds.get_center().x, bounds.end.y)
	var width := minf(bounds.size.x * 0.80, bounds.size.y * 0.78)
	var art_size := Vector2(width, width * 72.0 / 64.0)
	var color := Color("#7e8694") if unit["ko"] else Color.WHITE
	var art_index := art_for_unit(id, unit)
	var effect: Dictionary = _effect if id == _effect.get("id") else {}
	var direction := -1.0 if party else 1.0
	var shift := 0.0
	match effect.get("motion", ""):
		"cast": shift = direction * _motion * 9.0
		"damage": shift = -direction * _motion * 7.0
	draw_ellipse(center + Vector2(0, 2), width * 0.45, 6, Color("#091521aa"))
	if active or targeted:
		draw_line(center - Vector2(width * 0.40, 0), center + Vector2(width * 0.40, 0),
			Color("#9ceaff") if active else Color("#f7dfa4"), 3.0, true)
	if unit["guarding"] and astera_art == null:
		draw_arc(center - Vector2(0, art_size.y * 0.45), width * 0.44,
			PI, TAU, 24, Color("#ade5f7"), 2.0, true)
	var art_rect := Rect2(center - Vector2(art_size.x * 0.5 - shift, art_size.y), art_size)
	if astera_art != null:
		var fields: Dictionary = _snapshot.get("lynx", {})
		var field: Dictionary = fields.get("fields", {}).get(fields.get("field_id_by_enemy", {}).get(id), {})
		var picture := astera_art.unit_pose(id, unit, effect, field, _result_pose, _motion)
		var scale := maxf(2.0, floorf(minf(bounds.size.x / 60.0, bounds.size.y / 89.0)))
		if astera_art.is_beast(id):
			scale = clampf(minf(bounds.size.x * 1.40 / 128.0, bounds.size.y / 86.0), 1.0, 3.0)
		art_rect = _draw_art(picture, center + Vector2(shift, 0), scale, color)
		if party and unit["guarding"] and not _result_pose:
			var cart_pos := center + Vector2(bounds.size.x * 0.23, 4)
			_draw_art(astera_art.cart(effect.get("motion") == "damage"), cart_pos, scale * 0.9)
		if active or targeted:
			_draw_art(astera_art.fx("fx_target_ring" if targeted else "fx_focus_ring"), center, 0.85)
	else:
		draw_set_transform(center, 0.0, Vector2(-1.0, 1.0))
		draw_texture_rect_region(ATLAS, Rect2(art_rect.position - center, art_size),
			Rect2(art_index * 64, 0, 64, 72), color)
		draw_set_transform(Vector2.ZERO)
	if targeted:
		var tip := art_rect.get_center() - Vector2(0, art_rect.size.y / 2.0 + 7.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, -8), tip + Vector2(7, -8)]),
			Color("#f7dfa4"))
	if party and unit["lynx_name"] != null and astera_art != null:
		var point := center + Vector2(-bounds.size.x * 0.40, -16)
		_draw_art(astera_art.lynx_pose(id, effect), point, 2.0, color)
		if effect.get("motion") == "cast":
			var option: String = effect.get("option_id", "")
			if option.begins_with("link_art/"):
				_draw_art(astera_art.fx("fx_lux_projection"), point - Vector2(0, 18), 1.0)
			elif option.begins_with("art/"):
				if option == "art/astera_aimed_cut":
					_draw_art(astera_art.fx("fx_lux_projection"), point - Vector2(0, 18), 1.0)
				_draw_art(astera_art.fx("fx_cutter_activation"), center + Vector2(-26, -22), 1.0)
	elif party and unit["lynx_name"] != null:
		var lynx_size := minf(38.0, bounds.size.x * 0.35)
		draw_texture_rect(LYNX, Rect2(center + Vector2(-bounds.size.x * 0.49, -lynx_size),
			Vector2.ONE * lynx_size), false, color)
	if not _result_pose:
		var caption := BattleField.unit_name(_snapshot, id, true)
		if not party:
			caption += "  %d/%d" % [unit["hp"], unit["max_hp"]]
		_draw_caption(caption, center + Vector2(0, 20), bounds.size.x, Color.WHITE)
	if not effect.is_empty():
		var caption: String = effect["text"]
		var tint: Color = effect["color"]
		if astera_art != null and astera_art.is_beast(id) and effect.get("motion") == "cast":
			caption = "予兆　" + caption
			tint = Color("#ffd38a")
		_draw_caption(caption, Vector2(center.x, maxf(19.0, art_rect.position.y - 7.0)),
			bounds.size.x * (1.65 if astera_art != null else 1.35), tint)


func _draw_caption(value: String, center: Vector2, width: float, color: Color) -> void:
	var font := get_theme_default_font()
	var font_size := 16
	var measured := font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var label_width := minf(width, measured + 14.0)
	var left := center - Vector2(label_width / 2.0, 0)
	draw_rect(Rect2(left - Vector2(0, 17), Vector2(label_width, 23)), Color("#12202ee8"))
	draw_string(font, left, value, HORIZONTAL_ALIGNMENT_CENTER, label_width, font_size, color)
