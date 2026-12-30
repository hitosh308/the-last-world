extends Control
## Sprites, target hit regions and FX share the space above the bottom dock.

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
var _result_outcome := ""
var _result_space := 0.0
var _result_ground := Vector2.ZERO
var _result_art: Dictionary[String, Dictionary]
var _result_figure_rects: Dictionary[String, Rect2]
var _result_lynx_rects: Dictionary[String, Rect2]
var _motion := 0.0
var _tween: Tween
var _fx: Fx


func _ready() -> void:
	texture_filter = (TEXTURE_FILTER_LINEAR if astera_art != null and astera_art.has_illustrated_party()
		else TEXTURE_FILTER_NEAREST)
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
	if astera_art != null and astera_art.quay_presentation:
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
	var texture: Texture2D = astera_art.icon(id) if astera_art != null else null
	if texture == null:
		return portrait(index, extent)
	var picture := _picture(extent)
	picture.texture = texture
	picture.texture_filter = texture_filter
	return picture


func lynx_icon(id: String) -> Texture2D:
	if astera_art == null:
		return LYNX
	if astera_art.has_illustrated_lynx(id):
		return astera_art.illustrated_lynx(id, {}, "").get("texture")
	return astera_art.lynx_pose(id, {}).get("texture", LYNX)


func result_portraits(id: String, has_lynx: bool) -> Array[TextureRect]:
	var person := unit_icon(id, party_art(id), Vector2.ZERO)
	var companion := _picture(Vector2.ZERO)
	if astera_art != null:
		if _result_outcome == "victory" and astera_art.has_illustrated_unit(id):
			# Display bounds measured from the alpha of the registered battle PNGs.
			person.texture = _crop_result_art(astera_art.illustration("kai_victory")["texture"],
				Rect2(159, 76, 414, 488))
		if astera_art.has_illustrated_lynx(id):
			companion.texture_filter = TEXTURE_FILTER_LINEAR
	if person.texture == null:
		person = portrait(party_art(id), Vector2.ZERO)
	var pictures: Array[TextureRect] = [person]
	if has_lynx:
		companion.texture = lynx_icon(id)
		pictures.append(companion)
	return pictures


static func _crop_result_art(source: Texture2D, region: Rect2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = source
	texture.region = region
	texture.filter_clip = true
	return texture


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


func show_result_party(outcome := "") -> void:
	_result_pose = true
	_result_outcome = outcome
	_official_fx = {}
	_effect = {}
	_fx.clear()
	highlight([], false)
	var images := {}
	for id: Variant in _snapshot.get("active_slots", []):
		if id != null:
			_result_art[id] = _result_art_for(id, images)
	_layout()


func set_result_space(width: float, ground: Vector2) -> void:
	_result_space = width
	_result_ground = ground
	if _result_pose:
		_layout()


func _layout() -> void:
	if _snapshot.is_empty():
		return
	_units.clear()
	var party: Array = _snapshot["active_slots"].filter(func(id: Variant) -> bool: return id != null)
	if _result_pose:
		_place_result_party(party)
	elif astera_art != null and astera_art.illustrated:
		_place_illustrated(_snapshot["enemy_order"], size.x * Vector2(0.025, 0.455), false)
		_place_illustrated(party, size.x * Vector2(0.485, 0.985), true)
	else:
		_place_side(_snapshot["enemy_order"], 0.035, 0.41)
		_place_side(party, 0.535, 0.44)
	queue_redraw()


func _result_art_for(id: String, images: Dictionary) -> Dictionary:
	var unit: Dictionary = _snapshot["units"][id]
	var figure := {}
	var lynx := {}
	var needs_lynx: bool = unit["lynx_name"] != null
	var has_illustration := astera_art != null and astera_art.has_illustrated_unit(id)
	if astera_art != null:
		figure = (astera_art.illustrated_unit(id, unit, {}, {}, _result_outcome, 0.0) if has_illustration
			else astera_art.unit_pose(id, unit, {}, {}, true, 0.0))
		if needs_lynx:
			lynx = (astera_art.illustrated_lynx(id, {}, _result_outcome) if astera_art.has_illustrated_lynx(id)
				else astera_art.lynx_pose(id, {}))
	if needs_lynx and lynx.is_empty():
		lynx = {"texture": LYNX}
	if figure.is_empty():
		figure = {"texture": ATLAS, "frame": Rect2i(party_art(id) * 64, 0, 64, 72), "mirrored": true}
	return {
		"figure": _result_visible_art(figure, images),
		"lynx": _result_visible_art(lynx, images),
		"tint": Color("#7e8694") if unit["ko"] and not has_illustration else Color.WHITE,
	}


static func _result_visible_art(art: Dictionary, images: Dictionary) -> Dictionary:
	if art.is_empty():
		return {}
	var texture: Texture2D = art["texture"]
	if not images.has(texture):
		images[texture] = texture.get_image()
	var source: Image = images[texture]
	var frame: Rect2i = art.get("frame", Rect2i(Vector2i.ZERO, Vector2i(texture.get_size())))
	var used := frame
	if source != null:
		var alpha := source.get_region(frame).get_used_rect()
		if alpha.has_area():
			used = Rect2i(frame.position + alpha.position, alpha.size)
	var anchor: Vector2 = art.get("anchor", Vector2(frame.get_center()))
	var mirrored: bool = art.get("mirrored", false)
	var anchor_x := clampf(anchor.x - used.position.x, 0.0, used.size.x)
	return {"texture": texture, "region": Rect2(used),
		"foot_x": used.size.x - anchor_x if mirrored else anchor_x, "mirrored": mirrored}


func _place_result_party(ids: Array) -> void:
	_result_figure_rects.clear()
	_result_lynx_rects.clear()
	if ids.is_empty() or _result_space <= 0.0 or _result_ground == Vector2.ZERO:
		return
	var lane := minf(size.x, _result_space)
	var pair_width := lane * (0.89 if ids.size() == 1 else 0.43)
	var near_contact := minf(_result_ground.y, size.y - 10.0)
	var far_contact := clampf(_result_ground.x, 0.0, near_contact)
	for index in ids.size():
		var id: String = ids[index]
		if not _result_art.has(id):
			continue
		# Place two allies at the front, then center one ally or stagger two in the back.
		var rear := index >= 2
		var fraction := 0.5
		if not rear and ids.size() > 1:
			fraction = 0.25 if index == 0 else 0.75
		elif rear and ids.size() == 4:
			fraction = 0.29 if index == 2 else 0.71
		var contact := far_contact if rear else near_contact
		if ids.size() == 1:
			contact = lerpf(far_contact, near_contact, 0.57)
		_place_result_pair(id, lane * fraction, contact, pair_width * (0.78 if rear else 1.0),
			size.y * (0.35 if ids.size() == 1 else (0.16 if rear else 0.20)))


func _place_result_pair(id: String, center: float, contact: float, max_width: float, max_height: float) -> void:
	var pair: Dictionary = _result_art[id]
	var figure_region: Rect2 = pair["figure"]["region"]
	var lynx: Dictionary = pair["lynx"]
	var lynx_region: Rect2 = lynx.get("region", Rect2())
	var lynx_ratio := 0.68 if astera_art != null else 0.64
	var gap := figure_region.size.y * 0.07 if not lynx.is_empty() else 0.0
	var group_width := figure_region.size.x + gap + lynx_region.size.x * lynx_ratio
	var factor := minf(max_width / group_width, max_height / figure_region.size.y)
	var left := center - group_width * factor * 0.5
	var figure_size := figure_region.size * factor
	var figure_x := left
	if not lynx.is_empty():
		var lynx_size := lynx_region.size * factor * lynx_ratio
		_result_lynx_rects[id] = Rect2(Vector2(left, contact - figure_size.y * 0.13 - lynx_size.y), lynx_size)
		figure_x += lynx_size.x + gap * factor
	var bounds := Rect2(Vector2(figure_x, contact - figure_size.y), figure_size)
	_result_figure_rects[id] = bounds
	_units[id] = bounds


func _draw_result_party() -> void:
	var order := _result_figure_rects.keys()
	order.sort_custom(func(a: String, b: String) -> bool: return _result_figure_rects[a].end.y < _result_figure_rects[b].end.y)
	for id: String in order:
		var pair: Dictionary = _result_art[id]
		var figure: Rect2 = _result_figure_rects[id]
		var region: Rect2 = pair["figure"]["region"]
		var foot := Vector2(figure.position.x + pair["figure"]["foot_x"] * figure.size.x / region.size.x, figure.end.y)
		draw_ellipse(foot, figure.size.y * 0.22, maxf(2.0, figure.size.y * 0.034), Color("#091521aa"))
		if _result_lynx_rects.has(id):
			var lynx_rect: Rect2 = _result_lynx_rects[id]
			var shadow := Vector2(lynx_rect.get_center().x, foot.y - figure.size.y * 0.035)
			draw_ellipse(shadow, lynx_rect.size.x * 0.29, maxf(1.5, figure.size.y * 0.021), Color("#09152170"))
			_draw_result_texture(pair["lynx"], lynx_rect, pair["tint"])
		_draw_result_texture(pair["figure"], figure, pair["tint"])


func _draw_result_texture(art: Dictionary, bounds: Rect2, tint: Color) -> void:
	if art["mirrored"]:
		draw_set_transform(Vector2(bounds.end.x, bounds.position.y), 0.0, Vector2(-1.0, 1.0))
		draw_texture_rect_region(art["texture"], Rect2(Vector2.ZERO, bounds.size), art["region"], tint)
		draw_set_transform(Vector2.ZERO)
	else:
		draw_texture_rect_region(art["texture"], bounds, art["region"], tint)


func _place_illustrated(ids: Array, lanes: Vector2, party: bool) -> void:
	if ids.is_empty() or lanes.y <= lanes.x:
		return
	var pitch := (lanes.y - lanes.x) / ids.size()
	var width := pitch - minf(28.0, pitch * 0.13)
	var ground := minf(size.y * 0.96, size.y - 27.0)
	var height := minf(376.0, size.y * 0.72)
	for i in ids.size():
		var x := lanes.x + pitch * (i + 0.5)
		if party and ids.size() == 1:
			x = size.x * 0.755
		var bottom := ground - (i % 2) * minf(24.0, width * 0.09)
		# Use the neutral stance as the reference for every pose.
		var stance := Vector2(448, 480) if party else Vector2(679, 439)
		var extent := stance * minf(width / stance.x, height / stance.y)
		_units[ids[i]] = Rect2(Vector2(x - extent.x * 0.5, bottom - extent.y), extent)


func _place_side(ids: Array, offset: float, width: float) -> void:
	if ids.is_empty():
		return
	var stride := minf(size.x * width / ids.size(), size.x * 0.15)
	var left := size.x * (offset + width * 0.5) - stride * ids.size() * 0.5
	var height := minf(196.0, size.y * 0.74)
	for index in ids.size():
		var bottom := size.y * 0.90
		if astera_art != null:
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
	if _result_pose:
		_draw_result_party()
		return
	if astera_art != null and astera_art.illustrated:
		_draw_illustrated_battle()
		return
	for id: String in _units:
		_draw_unit(id, _units[id])
	if astera_art == null or not astera_art.quay_presentation:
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


func _draw_illustrated_battle() -> void:
	var drawn := _units.keys()
	drawn.sort_custom(func(a: String, b: String) -> bool: return _units[a].end.y < _units[b].end.y)
	for id: String in drawn:
		if astera_art.has_illustrated_unit(id) and not _leaving_beast(id):
			var bounds: Rect2 = _units[id]
			var foot := Vector2(bounds.get_center().x, bounds.end.y)
			draw_ellipse(foot + Vector2(0, 2), bounds.size.x * 0.35, 6.0, Color("#091521aa"))
			if astera_art.has_illustrated_lynx(id):
				draw_ellipse(_lux_ground(bounds), bounds.size.x * 0.10, 3.0, Color("#09152180"))
	for id: String in drawn:
		_draw_illustrated_actor(id, _units[id])
	_draw_illustrated_effects()
	if not _result_pose:
		for id: String in drawn:
			if not _leaving_beast(id):
				_draw_illustrated_caption(id, _units[id])
		var actor: String = _effect.get("id", "")
		if _units.has(actor) and not _leaving_beast(actor):
			var bounds: Rect2 = _units[actor]
			var caption: String = _effect.get("text", "")
			if not caption.is_empty():
				if astera_art.is_beast(actor) and _effect.get("motion") == "cast":
					caption = "予兆　" + caption
				_draw_caption(caption, Vector2(bounds.get_center().x, maxf(20.0, bounds.position.y - 6)),
					minf(240.0, size.x), _effect.get("color", Color.WHITE))


func _leaving_beast(id: String) -> bool:
	return astera_art.is_beast(id) and _snapshot["units"][id]["ko"]


func _lux_ground(bounds: Rect2) -> Vector2:
	return Vector2(bounds.get_center().x - bounds.size.x * 0.39, bounds.end.y)


func _draw_illustrated_actor(id: String, bounds: Rect2) -> void:
	if not astera_art.has_illustrated_unit(id):
		_draw_unit(id, bounds)
		return
	var unit: Dictionary = _snapshot["units"][id]
	var effect: Dictionary = _effect if id == _effect.get("id") else {}
	var fields: Dictionary = _snapshot.get("lynx", {})
	var field: Dictionary = fields.get("fields", {}).get(fields.get("field_id_by_enemy", {}).get(id), {})
	var picture := astera_art.illustrated_unit(id, unit, effect, field, _result_outcome, _motion)
	if picture.is_empty():
		return
	var beast := astera_art.is_beast(id)
	var scale := bounds.size.y / (439.0 if beast else 480.0)
	var foot := Vector2(bounds.get_center().x, bounds.end.y)
	var shift := 0.0
	var tint := Color.WHITE
	if _leaving_beast(id):
		foot.x -= (1.0 - _motion) * minf(bounds.size.x * 0.7, foot.x)
		tint.a = _motion
	elif effect.get("motion") == "cast" or effect.get("motion") == "damage":
		var direction := 1.0 if beast else -1.0
		if effect.get("motion") == "damage":
			direction = -direction
		shift = direction * _motion * minf(12.0, bounds.size.x * 0.055)
	_draw_art(picture, foot + Vector2(shift, 0), scale, tint)
	if not beast:
		var lux := astera_art.illustrated_lynx(id, effect, _result_outcome)
		_draw_art(lux, _lux_ground(bounds), scale * 0.82)
		if unit["guarding"] and not _result_pose:
			var cart := astera_art.cart(effect.get("motion") == "damage")
			_draw_art(cart, foot + Vector2(bounds.size.x * 0.23, 4),
				minf(2.0, bounds.size.x * 0.5 / cart["texture"].get_width()))
	if not _result_pose and (id in _targets or id == _snapshot["actor_id"]):
		_draw_art(astera_art.fx("fx_target_ring" if id in _targets else "fx_focus_ring"), foot, 0.85)
		if id in _targets:
			var tip := Vector2(foot.x, maxf(12.0, bounds.position.y - 8.0))
			draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, -8), tip + Vector2(7, -8)]),
				Color("#f7dfa4"))


func _draw_illustrated_effects() -> void:
	var actor: String = _effect.get("id", "")
	if _units.has(actor):
		var bounds: Rect2 = _units[actor]
		var foot := Vector2(bounds.get_center().x, bounds.end.y)
		var extent := clampf(bounds.size.y / 1450.0, 0.055, 0.23)
		var move: String = _effect.get("motion", "")
		var option: String = _effect.get("option_id", "")
		var tint := Color(1, 1, 1, clampf(_motion * 2.0, 0.0, 1.0))
		if move == "damage":
			_draw_art(astera_art.illustration("fx_impact"), foot - Vector2(0, bounds.size.y * 0.26), extent, tint)
		elif move == "cast":
			if astera_art.is_beast(actor):
				_draw_art(astera_art.illustration("fx_claw"), bounds.get_center(), extent, tint)
				if _motion <= 0.30:
					_draw_art(astera_art.illustration("fx_dust"), foot, extent, tint)
				for target: String in _effect.get("targets", []):
					if _units.has(target):
						_draw_art(astera_art.fx("fx_target_ring"), _units[target].get_center(), 1.6)
			elif option == "attack":
				_draw_art(astera_art.illustration("fx_slash"), bounds.get_center(), extent, tint)
			elif option.begins_with("art/") or option.begins_with("link_art/"):
				_draw_art(astera_art.illustration("fx_charge"), _lux_ground(bounds) - Vector2(0, bounds.size.y * 0.54), extent, tint)
				_draw_art(astera_art.illustration("fx_slash"), bounds.get_center(), extent, tint)
			elif option == "guard":
				_draw_art(astera_art.illustration("fx_shield"), bounds.get_center(), extent, tint)
	var target: String = _official_fx.get("target", "")
	if _units.has(target):
		if _official_fx["kind"] == "law_break":
			_draw_art(astera_art.fx("fx_focus_ring"), _units[target].get_center(), 1.5)
		else:
			_draw_art(astera_art.illustration("fx_shield"), _units[target].get_center(), 0.17)


func illustrated_caption(id: String, bounds: Rect2, fit_sprite_lane := false) -> Dictionary:
	var unit: Dictionary = _snapshot["units"][id]
	var font := get_theme_default_font()
	var font_size := clampi(roundi(size.x * 0.011), 16, 21)
	var name := BattleField.unit_name(_snapshot, id, true)
	var width := bounds.size.x
	var hp := ""
	if unit["side"] == "enemy":
		hp = "%d/%d" % [unit["hp"], unit["max_hp"]]
		if not fit_sprite_lane:
			width = size.x * 0.43 / _snapshot["enemy_order"].size()
		width -= 4.0
		# Reserve room for the entire HP value before fitting the name.
		while font_size > 1 and font.get_string_size(hp, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 > width:
			font_size -= 1
		var suffix := "  " + hp
		while font_size > 13 and font.get_string_size(name + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 8.0 > width:
			font_size -= 1
		var available := width - 8.0 - font.get_string_size(suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if available <= font.get_string_size("…", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x:
			name = hp
		else:
			name = _ellipsize_caption(name, available, font, font_size) + suffix
	else:
		name = _ellipsize_caption(name, width - 8.0, font, font_size)
	var text_width := font.get_string_size(name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	return {"text": name, "font_size": font_size, "width": width, "text_width": text_width, "hp": hp}


func _ellipsize_caption(value: String, width: float, font: Font, font_size: int) -> String:
	if font.get_string_size(value, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= width:
		return value
	while not value.is_empty() and font.get_string_size(value + "…", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > width:
		value = value.left(-1)
	return value + "…"


func _draw_illustrated_caption(id: String, bounds: Rect2, fit_sprite_lane := false) -> void:
	var caption := illustrated_caption(id, bounds, fit_sprite_lane)
	var font_size: int = caption["font_size"]
	var width: float = caption["text_width"] + 8.0
	var baseline := minf(bounds.end.y + 18.0, size.y - 5.0)
	var left := clampf(bounds.get_center().x - width * 0.5, 0.0, maxf(0.0, size.x - width))
	draw_rect(Rect2(left, baseline - font_size - 1.0, width, font_size + 6.0), Color("#12202ee8"))
	get_theme_default_font().draw_string(get_canvas_item(), Vector2(left + 4.0, baseline), caption["text"],
		HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, Color.WHITE)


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
	var quay := astera_art != null and astera_art.quay_presentation
	if unit["guarding"] and not quay:
		draw_arc(center - Vector2(0, art_size.y * 0.45), width * 0.44,
			PI, TAU, 24, Color("#ade5f7"), 2.0, true)
	var art_rect := Rect2(center - Vector2(art_size.x * 0.5 - shift, art_size.y), art_size)
	var picture := {}
	if astera_art != null:
		var fields: Dictionary = _snapshot.get("lynx", {})
		var field: Dictionary = fields.get("fields", {}).get(fields.get("field_id_by_enemy", {}).get(id), {})
		picture = astera_art.unit_pose(id, unit, effect, field, _result_pose, _motion)
	if not picture.is_empty():
		var scale := maxf(2.0, floorf(minf(bounds.size.x / 60.0, bounds.size.y / 89.0)))
		if astera_art.is_beast(id):
			scale = clampf(minf(bounds.size.x * 1.40 / 128.0, bounds.size.y / 86.0), 1.0, 3.0)
		elif astera_art.has_illustrated_unit(id):
			# The same visible neutral stance measurement used by the quay's illustrated lane.
			scale = minf(art_size.x / 448.0, art_size.y / 480.0)
			color = Color.WHITE
		elif not quay:
			var texture: Texture2D = picture["texture"]
			scale = minf(art_size.x / texture.get_width(), art_size.y / texture.get_height())
		art_rect = _draw_art(picture, center + Vector2(shift, 0), scale, color)
		if quay and party and unit["guarding"] and not _result_pose:
			var cart_pos := center + Vector2(bounds.size.x * 0.23, 4)
			_draw_art(astera_art.cart(effect.get("motion") == "damage"), cart_pos, scale * 0.9)
		if quay and (active or targeted):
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
	var lynx := astera_art.lynx_pose(id, effect) if astera_art != null else {}
	if party and unit["lynx_name"] != null and not lynx.is_empty():
		var point := center + Vector2(-bounds.size.x * 0.40, -16)
		var companion: Texture2D = lynx["texture"]
		var scale := 2.0 if quay else minf(38.0, bounds.size.x * 0.35) / float(companion.get_height())
		_draw_art(lynx, point, scale, color)
		if quay and effect.get("motion") == "cast":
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
		if not party and astera_art != null and not quay:
			_draw_illustrated_caption(id, bounds, true)
		else:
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
