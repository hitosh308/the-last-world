extends Control

signal target_pressed(unit_id: String)

const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const StageUnit := preload("res://src/view/battle/battle_stage_unit.gd")
const Style := preload("res://src/view/battle/battle_style.gd")
const Unit := preload("res://src/view/battle/battle_unit.gd")
const BattleFx := preload("res://src/view/battle/battle_fx.gd")
const BACKDROP := preload("res://assets/battle/relay.png")
const PAGE_SIZE := 4

var design_enabled := false
var in_mine := false
var shown: Dictionary
var _party_cards: Array[Control] = []
var _enemy_cards: Array[Control] = []
var _enemy_page := 0
var _party_art: Dictionary
var _actor: Variant
var _targets: Array
var _choose_targets := false
var _effect: Dictionary
var _reserve_toggle: Button
var _reserve_page := -1
var _navigation_enabled := true
var _page_label: Label
var _prev: Button
var _next: Button
var _fx: BattleFx


func _ready() -> void:
	clip_contents = true
	var groups := [{"cards": _party_cards, "start": 12}, {"cards": _enemy_cards, "start": 564}]
	for group: Dictionary in groups:
		for index in PAGE_SIZE:
			var card: Control = StageUnit.new() if design_enabled else Unit.new()
			card.design_enabled = design_enabled
			card.name = ("Party" if group["start"] == 12 else "Enemy") + str(index + 1)
			Style.place(card, self, Rect2(group["start"] + index * 126, 60, 116, 270))
			card.target_pressed.connect(target_pressed.emit)
			group["cards"].append(card)
	if not design_enabled:
		Style.place(Style.label("PARTY", 13, Style.MINT), self, Rect2(15, 11, 140, 23))
	_reserve_toggle = Style.button("")
	_reserve_toggle.name = "Reserves"
	_reserve_toggle.custom_minimum_size.y = 26
	Style.place(_reserve_toggle, self, Rect2(187, 472, 179, 26) if design_enabled else Rect2(170, 11, 192, 26))
	_reserve_toggle.pressed.connect(_toggle_reserves)
	if not design_enabled:
		Style.place(Style.label("HOSTILES", 13, Style.CORAL), self, Rect2(566, 11, 140, 23))
	_page_label = Style.label("", 12, Style.MUTED)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	Style.place(_page_label, self, Rect2(967, 124, 65, 27) if design_enabled else Rect2(943, 11, 65, 27))
	_prev = Style.button("‹")
	_next = Style.button("›")
	for button in [_prev, _next]:
		button.focus_mode = Control.FOCUS_ALL
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		button.custom_minimum_size.y = 26
	_prev.name = "PreviousEnemies"
	_next.name = "NextEnemies"
	_prev.tooltip_text = "前の敵一覧" if design_enabled else "Previous enemies"
	_next.tooltip_text = "次の敵一覧" if design_enabled else "Next enemies"
	Style.place(_prev, self, Rect2(935, 124, 32, 26) if design_enabled else Rect2(911, 11, 32, 26))
	Style.place(_next, self, Rect2(1032, 124, 32, 26) if design_enabled else Rect2(1008, 11, 32, 26))
	_prev.pressed.connect(_flip.bind(-1))
	_next.pressed.connect(_flip.bind(1))


func show_state(snapshot: Dictionary, targets: Array = [], choose_targets := false,
		effect: Dictionary = {}, fx: Dictionary = {}) -> void:
	var order: Array = snapshot["enemy_order"]
	for id: Variant in snapshot["active_slots"] + snapshot["reserve_ids"]:
		if id != null and not _party_art.has(id):
			_party_art[id] = _party_art.size() % PAGE_SIZE
	var next_actor: Variant = snapshot["actor_id"]
	if next_actor != _actor and next_actor in snapshot["active_slots"]:
		_reserve_page = -1
	var subject: Variant = effect.get("id", next_actor)
	if effect != _effect or _actor != next_actor:
		var index := order.find(subject)
		if index >= 0:
			_enemy_page = floori(float(index) / PAGE_SIZE)
	if not fx.is_empty():
		if fx["kind"] in ["charge", "arc"]:
			_reserve_page = -1
		var index := order.find(fx["target"])
		if index >= 0:
			_enemy_page = floori(float(index) / PAGE_SIZE)
	shown = snapshot
	_actor = next_actor
	_targets = targets
	_choose_targets = choose_targets
	_effect = effect
	_draw_cards()
	_play_fx(fx)


func _play_fx(fx: Dictionary) -> void:
	if _fx != null:
		_fx.clear()
	if fx.is_empty():
		return
	var target := _visible_card(fx["target"])
	var source := _visible_card(fx["source"])
	if target == null or (fx["kind"] == "arc" and source == null):
		return
	if _fx == null:
		_fx = BattleFx.new()
		_fx.name = "BattleFx"
		add_child(_fx)
	# Aim through the sprite band, between floating feedback and unit gauges.
	var end := target.position + Vector2(target.size.x * 0.5, 104)
	var start := end if source == null else source.position + Vector2(source.size.x * 0.5 + 25, 104)
	if fx["kind"] == "charge":
		end.x += 25
	_fx.play(fx["kind"], start, end, fx["duration"])


func _visible_card(id: String) -> Control:
	if not id.is_empty():
		for card in _party_cards + _enemy_cards:
			if card.visible and card.unit_id == id:
				return card
	return null


func display_name(id: String) -> String:
	return unit_name(shown, id, design_enabled)


static func unit_name(snapshot: Dictionary, id: String, japanese := false) -> String:
	var unit: Dictionary = snapshot["units"][id]
	var title: String = unit["name"]
	var name_text: String = BattleText.NAMES.get(title, title) if japanese else title
	if unit["side"] == "enemy":
		var order: Array = snapshot["enemy_order"]
		for other: String in order:
			if other != id and snapshot["units"][other]["name"] == title:
				return "%s %d" % [name_text, order.find(id) + 1]
	return name_text


func set_navigation_enabled(enabled: bool) -> void:
	_navigation_enabled = enabled
	if not shown.is_empty():
		_draw_cards()


func _toggle_reserves() -> void:
	_reserve_page += 1
	if _reserve_page * PAGE_SIZE >= shown["reserve_ids"].size():
		_reserve_page = -1
	_draw_cards()


func _flip(direction: int) -> void:
	_enemy_page += direction
	_draw_cards()


func _draw_cards() -> void:
	var order: Array = shown["enemy_order"]
	var last_page := maxi(0, ceili(float(order.size()) / PAGE_SIZE) - 1)
	_enemy_page = clampi(_enemy_page, 0, last_page)
	_page_label.visible = last_page > 0
	_prev.visible = last_page > 0
	_next.visible = last_page > 0
	_page_label.text = "%d / %d" % [_enemy_page + 1, last_page + 1]
	_prev.disabled = not _navigation_enabled or _enemy_page == 0
	_next.disabled = not _navigation_enabled or _enemy_page == last_page
	var reserves: Array = shown["reserve_ids"]
	_reserve_toggle.visible = shown.has("lynx") and not reserves.is_empty()
	_reserve_toggle.disabled = not _navigation_enabled
	var showing_reserves := _reserve_toggle.visible and _reserve_page >= 0
	var party_ids: Array = shown["active_slots"]
	if showing_reserves:
		var pages := ceili(float(reserves.size()) / PAGE_SIZE)
		_reserve_page = mini(_reserve_page, pages - 1)
		var first := _reserve_page * PAGE_SIZE
		party_ids = reserves.slice(first, first + PAGE_SIZE)
		_reserve_toggle.text = "出場中の味方" if design_enabled else "Show active party"
		if _reserve_page < pages - 1:
			_reserve_toggle.text = ("次の控え (%d/%d)" if design_enabled else "Next reserves (%d / %d)") % [_reserve_page + 1, pages]
	else:
		_reserve_toggle.text = ("控えを見る (%d)" if design_enabled else "Show reserves (%d)") % reserves.size()
	if design_enabled:
		party_ids = party_ids.filter(func(id: Variant) -> bool: return id != null)
	var visible_count := mini(PAGE_SIZE, order.size() - _enemy_page * PAGE_SIZE)
	for index in PAGE_SIZE:
		var party_id: Variant = party_ids[index] if index < party_ids.size() else null
		_party_cards[index].visible = (not showing_reserves and not design_enabled) or index < party_ids.size()
		if _party_cards[index].visible:
			if design_enabled:
				_layout_stage_card(_party_cards[index], index, party_ids.size(), true)
			_update_card(_party_cards[index], party_id, true, index)
		var enemy_card := _enemy_cards[index]
		enemy_card.visible = index < visible_count
		if enemy_card.visible:
			if design_enabled:
				_layout_stage_card(enemy_card, index, visible_count, false)
			else:
				enemy_card.position.x = 564 + (PAGE_SIZE - visible_count + index) * 126
			_update_card(enemy_card, order[_enemy_page * PAGE_SIZE + index], false, index)

	queue_redraw()


func _layout_stage_card(card: Control, index: int, count: int, party: bool) -> void:
	var stride := minf(184.0, 480.0 / count)
	var left := (253.0 if party else 812.0) - stride * count / 2.0
	card.position = Vector2(left + stride * index, 233)
	card.size = Vector2(stride, 192)


func _update_card(card: Control, id: Variant, is_party: bool, index: int) -> void:
	var info: Dictionary = shown["units"].get(id, {})
	var label_text := str(index + 1) if id == null else display_name(id)
	var art_index: int = _party_art.get(id, index)
	if not is_party:
		art_index = 4 if info["max_hp"] < 50 else 5
	var lynx: Dictionary = shown.get("lynx", {})
	var extension: Dictionary
	if is_party:
		extension = lynx.get("party", {}).get(id, {})
	else:
		var field_id: Variant = lynx.get("field_id_by_enemy", {}).get(id)
		extension = lynx.get("fields", {}).get(field_id, {})
	if not design_enabled:
		card.position.y = 60 if shown.has("lynx") else 76
	card.show_unit("" if id == null else id, info, label_text, is_party, id != null and id == _actor,
		id in _targets, _choose_targets and id in _targets, art_index, extension)
	var has_effect: bool = id != null and id == _effect.get("id")
	card.show_feedback(_effect["text"] if has_effect else "",
		_effect["color"] if has_effect else Color.WHITE, _effect["motion"] if has_effect else "")


func _draw() -> void:
	draw_texture_rect(BACKDROP, Rect2(Vector2.ZERO, size), false)
	draw_rect(Rect2(0, 0, size.x, 42), Color("#10212fe8"))
	draw_line(Vector2(0, 42), Vector2(size.x, 42), Color("#426170"))
	draw_rect(Rect2(Vector2.ZERO, size), Style.EDGE, false, 1.0)
