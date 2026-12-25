extends Node
## Independent fixture. Map/texture data and the battle response exist only for testing.

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const Adapter := preload("res://src/game/vsl/ui/exploration/exploration_adapter.gd")
const Presentation := preload("res://src/game/vsl/presentation_port.gd")
const Ports := preload("res://tests/vsl/contracts/mock_ports.gd")
const Confirm := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

const MANIFEST := "res://tests/vsl/ui/exploration/fixtures/manifest.json"
const OBJECTIVE := "見張り台の入口を確認"
const OBJECTIVE_DETAIL := "地形の段差と通行できる道を確認しながら進む。案内人に聞いた目印を順にたどる。"
const OBJECTIVE_END := "最後に青い印を確かめる。"
const MENU_ACTION := &"h2_fixture_menu"

var host: Host
var runner: Runner
var controller := Controller.new()
var adapter := Adapter.new()
var battle := Ports.Battle.new()
var bundle: Dictionary
var issues: Array[Dictionary] = []
var saved: Dictionary
var objective := -1
var failure: Variant
var _menu := false
var _battle_view := false
var _battle_request := {}
var _pointer_cell: Variant

@onready var h2 = $H2
@onready var presentation = $Presentation
@onready var nav = $Navigation


func _ready() -> void:
	var result := Loader.load(MANIFEST)
	if result["error"] != null:
		failure = result["error"]
		push_error(str(failure))
		return
	bundle = result["bundle"]
	var projector := World.new()
	host = Host.new(bundle, projector)
	var party := Party.new(host, bundle)
	var started := host.initialize(party)
	if started["error"] != null:
		failure = started["error"]
		push_error(str(failure))
		return
	saved = host.snapshot()
	battle.begin_reply["attempt"] = {"scene": self}
	var presenter := Presentation.new(bundle, presentation, host, h2.cell_to_viewport)
	runner = Runner.new(host, bundle, party, presenter, battle, null, projector)
	runner.remember_recovery(saved)
	runner.battle_started.connect(_open_battle)
	runner.step_failed.connect(func (error: Dictionary) -> void: push_error(str(error)))
	presentation.visibility_changed.connect(_owner_changed)
	nav.theme = ThemeTokens.shared(true)
	add_child(controller)
	add_child(adapter)
	h2.asset_issue.connect(issues.append)
	adapter.bind(h2, controller, host, runner, bundle, _objective)
	controller.configure(host, runner, bundle, false, func() -> float: return 0.99)
	adapter.menu_requested.connect(_open_menu)
	if not InputMap.has_action(MENU_ACTION):
		InputMap.add_action(MENU_ACTION)
		var key := InputEventKey.new()
		key.keycode = KEY_M
		InputMap.action_add_event(MENU_ACTION, key)
	adapter.set_menu_available(true, MENU_ACTION)


func _objective(state: Dictionary) -> String:
	match objective:
		0: return ""
		1: return OBJECTIVE + "。" + OBJECTIVE_DETAIL.repeat(4) + OBJECTIVE_END
	if state["scenario_node_id"] == "goal":
		return ""
	return OBJECTIVE


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_pointer_cell = h2.viewport_to_cell(event.position)
	if nav.depth() > 0:
		if nav.consume_input(event):
			get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey or not event.pressed or event.echo or host == null or host.locked():
		return
	match event.keycode:
		KEY_F2:
			objective = wrapi(objective + 1, -1, 2)
			adapter.refresh_status()
		KEY_L:
			restore_saved()


func restore_saved() -> void:
	adapter.set_input_owner(Adapter.Owner.OTHER)
	var op := host.acquire("load", host.snapshot()["revision"], self)
	if op["error"] == null:
		var reply := host.commit(op["base_revision"], op["run_token"], saved, true)
		assert(reply["error"] == null)
		runner.remember_recovery(host.snapshot())
	_owner_changed()


func _open_menu() -> void:
	var dialog := Confirm.new()
	dialog.configure("メニュー", "検証用の保存地点へ戻りますか？", "ロード", false)
	_menu = true
	_owner_changed()
	dialog.decided.connect(func(accepted: bool) -> void:
		if accepted:
			restore_saved()
		nav.pop()
	)
	nav.push(dialog, dialog.cancel_button, true)
	nav.depth_changed.connect(func(depth: int) -> void:
		if depth == 0:
			_menu = false
			_owner_changed()
	, CONNECT_ONE_SHOT)


func _open_battle(request: Dictionary, _attempt: Variant) -> void:
	_battle_request = request
	_battle_view = true
	_owner_changed()
	var dialog := Confirm.new()
	dialog.configure("戦闘検証", "帰還時のHPとAP、対象セル演出を確認します。", "勝利して帰還", false)
	dialog.decided.connect(func (accepted: bool) -> void:
		if accepted:
			win_battle()
		else:
			runner.cancel()
		nav.pop()
		_battle_view = false
		_owner_changed()
	)
	nav.push(dialog, dialog.confirm_button, true, false)


func win_battle() -> void:
	var growth: Dictionary = battle.calls.back()["growth"].duplicate(true)
	growth["revision"] += 1
	growth["members"]["nagi"]["hp"] -= 3
	growth["members"]["nagi"]["ap"] -= 1
	battle.finish_reply = {"outcome": "victory", "candidate": {"state": growth, "equipment_drops": [], "error": null},
		"error": null}
	var result := runner.battle_exit({"battle_id": _battle_request["battle_id"], "attempt": _battle_request["attempt"],
		"request_id": 1, "action": "return"}, self)
	assert(result["error"] == null)


func _owner_changed() -> void:
	if _battle_view:
		adapter.set_input_owner(Adapter.Owner.BATTLE)
	elif presentation.visible:
		adapter.set_input_owner(Adapter.Owner.PRESENTATION)
	elif _menu:
		adapter.set_input_owner(Adapter.Owner.MENU)
	else:
		adapter.set_input_owner(Adapter.Owner.EXPLORATION)


func _process(_delta: float) -> void:
	if OS.has_feature("web") and host != null:
		JavaScriptBridge.eval("window.h2Probe = " + JSON.stringify(probe()))


func probe() -> Dictionary:
	var snapshot := host.snapshot()
	var location: Dictionary = snapshot["location"]
	var pixel_transform: Transform2D = h2.viewport_raster_transform() * h2.get_global_transform_with_canvas()
	var rect: Rect2 = pixel_transform * h2.coordinates.fitted_rect
	var hud: Control = h2.get_node("HUD")
	var cells := {}
	var placements: Dictionary = host.projection()["placements"]
	for id in placements:
		var cell: Array = placements[id]["cell"]
		var logical := Vector2(cell[0] + 0.5, cell[1] + 0.5)
		var point: Vector2 = h2.viewport_raster_transform() * h2.cell_to_viewport(logical)
		cells[id] = [point.x, point.y]
	var menu_rect := _drawable_rect(h2._menu)
	var objective_scroll: ScrollContainer = h2._objective_scroll
	var scroll_bar := objective_scroll.get_v_scroll_bar()
	var effect: Sprite2D = presentation.effect
	var fx := Vector2.ZERO
	if effect.visible:
		fx = h2.viewport_raster_transform() * (effect.get_global_transform_with_canvas() * (effect.texture.get_size() / 2.0))
	return {"map": location["map_id"], "feet": location["position_cell"], "hp": snapshot["growth"]["members"]["nagi"]["hp"],
		"ap": snapshot["growth"]["members"]["nagi"]["ap"], "hud": hud.visible, "objective": h2._objective_card.visible,
		"target": h2._context.text if h2._context_card.visible else "", "locked": host.locked(), "menu": _menu,
		"battle": _battle_view, "dialogue": presentation.dialogue.visible, "cg": presentation.cg.visible,
		"fx": [fx.x, fx.y] if effect.visible else [], "cells": cells, "issues": issues,
		"rect": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"pointer_cell": [_pointer_cell.x, _pointer_cell.y] if _pointer_cell is Vector2i else null,
		"camera": [h2.coordinates.camera_origin.x, h2.coordinates.camera_origin.y],
		"objective_rect": _drawable_rect(h2._objective_card),
		"objective_scroll": [scroll_bar.value, scroll_bar.max_value - scroll_bar.page],
		"objective_tail": h2._objective.text.ends_with(OBJECTIVE_END),
		"region_rect": _drawable_rect(h2._region_card),
		"leader_rect": _drawable_rect(h2._leader_card),
		"menu_rect": menu_rect}


func _drawable_rect(control: Control) -> Array:
	var rect: Rect2 = h2.viewport_raster_transform() * control.get_global_rect()
	return [rect.position.x, rect.position.y, rect.size.x, rect.size.y]
