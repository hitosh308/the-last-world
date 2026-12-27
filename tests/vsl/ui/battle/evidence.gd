extends Control
## Deterministic display fixtures for layout, interaction and image capture. See run.gd for real game state.

const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Identity := {"battle_id": "evidence", "attempt": 1, "run_token": "fixture", "base_revision": 0}
const NAMES := ["ローワン", "ミラ", "レナ", "トマ", "セラ"]
const COMPANIONS := ["シンダー", "デュー", "フリント", "ルクス", "エコー"]
const ENEMIES := ["沼地の狐", "葦原の鬼火", "坑道の番人"]

var _view: View
var _event: Dictionary
var _mode := "battle"
var _count := 4
var _measurement_time := 0.0
var _hold_growth := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		_mode = JavaScriptBridge.eval("new URLSearchParams(location.search).get('case') || 'battle'")
		_count = int(JavaScriptBridge.eval("new URLSearchParams(location.search).get('count') || '4'"))
		_hold_growth = JavaScriptBridge.eval("new URLSearchParams(location.search).has('hold_growth')")
	elif args.size() >= 2:
		_mode = args[0]
		_count = int(args[1])
	_count = clampi(_count, 1, 4)
	var interactive := _mode == "ci"
	if interactive:
		_mode = "both"
	if OS.has_feature("web"):
		# Use the same logical canvas size at DPR 1 and 2, as in the integrated HORIZON screens.
		var dpr := float(JavaScriptBridge.eval("window.devicePixelRatio"))
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		get_window().content_scale_size = Vector2i((Vector2(get_window().size) / dpr).round())

	var catalogs := _catalogs()
	var projection := _victory()
	_view = View.new()
	_view.name = "View"
	_view.in_mine = true
	var read := func(identity: Dictionary) -> Dictionary:
		return projection if identity == Identity and _mode != "missing" else {}
	if not _view.bind_result(Identity, self, read, catalogs, func() -> void: _event = {"action": "cancel"}):
		push_error("Could not bind the evidence projection.")
		return
	add_child(_view)
	_view.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var snapshot := _battle(not interactive)
	_view.show_snapshot(snapshot)
	_view.intent_selected.connect(func(request_id: String, option_id: String, target: Variant) -> void:
		_event = {"request": request_id, "option": option_id, "target": target}
		_view.show_progress()
		if interactive:
			_show_victory()
	)
	_view.exit_selected.connect(func(action: String) -> void:
		_event = {"action": action}
		_view.set_exit_status(true, "要求を送信しました")
	)
	if interactive:
		_view.show_request(snapshot["request"])
		return
	match _mode:
		"battle", "fields":
			_view.show_request(snapshot["request"])
		"fx":
			_view.show_progress()
			_view.show_snapshot(snapshot, {"id": "enemy_2", "text": "法則ブレイク", "color": Color.SKY_BLUE},
				{"kind": "law_break", "target": "enemy_2", "source": "", "duration": 5.0})
		"defeat":
			for id: String in snapshot["active_slots"]:
				snapshot["units"][id]["ko"] = true
				snapshot["units"][id]["hp"] = 0
				snapshot["units"][id]["guarding"] = false
			_view.show_snapshot(snapshot)
			_view.show_progress("Encounter complete")
			_view.show_result(Identity.merged({"outcome": "defeat", "available_actions": ["retry", "load_checkpoint"]}))
		"escaped":
			_view.show_progress("Encounter complete")
			_view.show_result(Identity.merged({"outcome": "escaped", "available_actions": ["return"]}))
		_:
			_view.show_progress("Encounter complete")
			_show_victory()


func _show_victory() -> void:
	_view.show_result(Identity.merged({"outcome": "victory", "available_actions": ["return"]}))
	if _hold_growth:
		var tween: Tween = _view.get_node("BattleResult").get("_tween")
		tween.pause()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and _view.cancel_selection():
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if not OS.has_feature("web") or not is_instance_valid(_view):
		return
	_measurement_time += delta
	if _measurement_time < 0.05:
		return
	_measurement_time = 0.0
	var focus := get_viewport().gui_get_focus_owner()
	var state := {"width": _view.size.x, "height": _view.size.y, "event": _event,
		"focus": str(focus.name) if focus != null else "", "nodes": {}, "text": [], "gauges": {}}
	_measure(_view, state)
	if is_instance_valid(_view._result_view):
		var stage := _view._stage
		var pairs := {}
		for id: String in stage._result_figure_rects:
			var figure: Rect2 = stage._result_figure_rects[id]
			var lynx: Rect2 = stage._result_lynx_rects.get(id, Rect2())
			pairs[id] = {
				"figure": _rect_info(Rect2(figure.position + stage.global_position, figure.size)),
				"lynx": _rect_info(Rect2(lynx.position + stage.global_position, lynx.size)),
			}
		state["result_pairs"] = pairs
	JavaScriptBridge.eval("window.horizonBattle = " + JSON.stringify(state))


func _measure(node: Node, state: Dictionary) -> void:
	if node is Control and not node.is_visible_in_tree():
		return
	if node is Control and not str(node.name).begins_with("@"):
		var info := _rect(node)
		if node is ScrollContainer:
			var scroll: VScrollBar = node.get_v_scroll_bar()
			info["scroll"] = node.scroll_vertical
			info["scroll_max"] = scroll.max_value - scroll.page
		if node is Label:
			info["text"] = node.text
			info["min_w"] = node.get_minimum_size().x
		if node is Label or node is Button:
			info["font_size"] = node.get_theme_font_size("font_size")
			info["text"] = node.text
		if node is BaseButton:
			info["disabled"] = node.disabled
		state["nodes"][str(node.name)] = info
	if node is Components.Gauge:
		var card := node.get_parent().get_parent().get_parent()
		if str(card.name).begins_with("Status_"):
			var gauges: Dictionary = state["gauges"].get_or_add(str(card.name), {})
			var fill := node.track.get_theme_stylebox("fill") as StyleBoxFlat
			gauges[node.caption.text] = _rect(node).merged({
				"track": _rect(node.track), "fill": fill.bg_color.to_html(false) if fill != null else "",
				"value": node.value_label.text, "fraction": node.track.ratio,
			})
	if node is Label:
		state["text"].append(node.text)
	for child: Node in node.get_children():
		_measure(child, state)


static func _rect(control: Control) -> Dictionary:
	return _rect_info(control.get_global_rect())


static func _rect_info(rect: Rect2) -> Dictionary:
	return {"x": rect.position.x, "y": rect.position.y, "w": rect.size.x, "h": rect.size.y}


func _battle(with_reserve: bool) -> Dictionary:
	var units := {}
	var party := {}
	var active := []
	var enemies := []
	var reserves := []
	for index in NAMES.size():
		var id := "party_%d" % index
		units[id] = {"name": NAMES[index], "hp": 0 if index == 2 else 120 + index * 10, "max_hp": 180,
			"ap": 24 + index * 2, "max_ap": 36, "lynx_name": COMPANIONS[index],
			"side": "party", "ko": index == 2, "guarding": index == 1}
		party[id] = {"link_gauge": 25 + index * 10, "link_gauge_max": 100}
		if index < _count:
			active.append(id)
		elif with_reserve:
			reserves.append(id)
	for index in ENEMIES.size():
		var id := "enemy_%d" % index
		enemies.append(id)
		units[id] = {"name": ENEMIES[index], "hp": 85 + index * 35, "max_hp": 180,
			"ap": 8, "max_ap": 12, "lynx_name": null, "side": "enemy", "ko": false, "guarding": false}
	var options := [
		_option("attack", "attack", "攻撃", enemies),
		_option("art/strike", "art", "波紋斬", enemies, 8),
		_option("art/long", "art", "霧を裂く探索隊の連続衝撃波", enemies, 42, "no_ap"),
		_option("link_art/arc", "link_art", "炎の弧", enemies, 6, "no_link_gauge").merged({"link_gauge_cost": 50}),
		_option("guard", "guard", "防御", []),
		_option("item/salve", "item", "回復薬", [active[0]], 0, null, 3),
		_option("item/restore", "item", "復活薬", [active[0]], 0, "out_of_stock", 0),
		_option("swap", "swap", "交代", reserves, 0, "no_reserve" if reserves.is_empty() else null),
		_option("escape", "escape", "逃走", [], 0, "escape_forbidden"),
	]
	var field_state := "broken" if _mode == "fx" else "active"
	var by_enemy := {"enemy_2": "field"}
	var fields := {"field": {"current": 64, "maximum": 100, "state": field_state, "break_rounds_remaining": 2}}
	if _mode == "fields":
		units["enemy_0"]["name"] = "長い名前の敵対個体・第七研究区画の監視装置"
		by_enemy["enemy_0"] = "wide"
		by_enemy["enemy_1"] = "broken"
		fields["wide"] = {"current": 12345, "maximum": 67890, "state": "active", "break_rounds_remaining": 0}
		fields["broken"] = {"current": 0, "maximum": 123456, "state": "broken", "break_rounds_remaining": 12}
	return Identity.merged({"units": units, "active_slots": active, "enemy_order": enemies,
		"phase": "awaiting_command", "actor_id": active[0], "round": 2, "encounter_name": "地下送水路の遭遇",
		"turn_order": enemies.slice(0, 1) + active.slice(1) + enemies.slice(1),
		"request": {"request_id": "turn-2-1", "actor_id": active[0], "options": options},
		"lynx": {"party": party, "field_id_by_enemy": by_enemy, "fields": fields}})


func _option(id: String, kind: String, label: String, targets: Array, ap := 0,
		reason: Variant = null, inventory: Variant = null) -> Dictionary:
	return {"option_id": id, "kind": kind, "label": label, "target_ids": targets, "ap_cost": ap,
		"enabled": reason == null, "reason": reason, "item_count": inventory,
		"target_mode": "none" if targets.is_empty() else "choose_one"}


func _catalogs() -> Dictionary:
	var characters := {}
	var species := {}
	for i in NAMES.size():
		characters["party_%d" % i] = {"name": NAMES[i]}
		species["lynx_%d" % i] = {"name": COMPANIONS[i]}
	if _mode == "long":
		characters["party_0"]["name"] = "第七研究区画・遠征調査隊の主任観測員ローワン"
		species["lynx_0"]["name"] = "長距離同調試験用リンクス・シンダー"
	species["spare"] = {"name": "スパーク"}
	return {"battle": {"characters": characters}, "growth": {"species": species}, "equipment": {
		"definitions": {"coat": {"label": "旅の上着"}, "guard": {"label":
			"第七研究区画の遠征調査で使用した長距離用の水路の守護具" if _mode == "long" else "水路の守護具"}},
		"affixes": {"defense": {"label": "守り"}},
	}}


func _victory() -> Dictionary:
	var members := []
	var lynxes := {}
	for i in (_count if _mode == "unpaired" else _count + 1):
		var id := "party_%d" % i
		var lynx := "lynx_%d" % i
		var level_up := _mode in ["both", "fixed", "level"] and i != 1
		var version_up := _mode in ["both", "fixed", "version"] and i != 2
		var changes := []
		if level_up:
			changes.append({"stat": "max_hp", "before": 120, "after": 138})
		if version_up:
			changes.append({"stat": "physical_defense", "before": 14, "after": 18})
		if _mode == "both" and i == 0:
			for stat: String in ["max_ap", "physical_attack", "art_power", "art_resistance", "speed"]:
				changes.append({"stat": stat, "before": 10, "after": 15})
		members.append({"unit_id": id, "character_id": id, "lynx_instance_id": lynx,
			"pair_id": {"unit_id": id, "lynx_instance_id": lynx}, "standby": i == _count,
			"exp_gained": 0 if _mode == "zero" else 140, "sync_gained": 0 if i == 3 or _mode == "zero" else 4,
			"level_before": 8, "level_after": 10 if level_up else 8, "stat_changes": changes})
		lynxes[lynx] = {"lynx_instance_id": lynx, "species_id": lynx, "learning_gained": 0 if _mode == "zero" else 48,
			"version_before": 1, "version_after": 3 if version_up else 1}
	if _mode == "unpaired":
		lynxes["spare"] = {"lynx_instance_id": "spare", "species_id": "spare", "learning_gained": 48,
			"version_before": 0, "version_after": 2}
	var drops := {}
	var drop_count := 20 if _mode == "both" else (0 if _mode in ["capped", "zero"] else 2)
	for i in drop_count:
		drops["drop_%02d" % i] = {"definition_id": "coat" if i % 2 == 1 else "guard",
			"affixes": [{"id": "defense", "value": i + 1}]}
	var value := Identity.merged({"outcome": "victory", "kind": "fixed" if _mode == "fixed" else "random",
		"members": members, "lynxes": lynxes, "equipment_drops": drops})
	Data.freeze(value)
	return value
