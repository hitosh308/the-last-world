extends Control
## Isolated comparison of the real H2 backgrounds with the same HUD input.

const Cases := preload("res://tests/vsl/g1-hud-nav-01/harbor_cases.gd")
const HudPanel := preload("res://src/view/vsl/ui/exploration/minimap_panel.gd")
const H2 := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")

var _host: Host
var _bundle: Dictionary
var _start: Dictionary
var _sequence := 0
var _disclosed := true
var _render_illustrated := true
var _mode := 2
var _requested_position := Vector2(-1, -1)
var _illustration: Control
var _h2: Control
var _panel: HudPanel
var _probe: JavaScriptObject
var _render_without_background := false


func _ready() -> void:
	var loaded := Loader.load(Loader.MANIFEST_PATH)
	if loaded["error"] != null:
		push_error(str(loaded["error"]))
		return
	_bundle = loaded["bundle"]
	_host = Host.new(_bundle, World.new())
	var party := Party.new(_host, _bundle)
	if _host.initialize(party)["error"] != null:
		push_error("Could not initialize Astera for the HUD comparison.")
		return
	_start = _host.snapshot()
	_h2 = H2.instantiate()
	add_child(_h2)
	_h2.configure_art(_bundle)
	_h2.set_hud_visible(true)
	_h2.set_menu_hint(true, "メニュー [M]")
	_h2.show_status({"name": "カイ", "asset_id": "astera_actor_kai", "hp": 44, "max_hp": 44,
		"ap": 10, "max_ap": 10}, "")
	_illustration = _h2._illustration
	_panel = HudPanel.new()
	_h2._hud.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_panel.offset_left = -296
	_panel.offset_right = -12
	_panel.offset_top = 12
	_panel.size.x = 284
	if OS.has_feature("web"):
		get_window().size_changed.connect(_fit_web_canvas)
		_fit_web_canvas()
		_probe = JavaScriptBridge.create_callback(_observe)
		JavaScriptBridge.get_interface("window").observeHudComparison = _probe
	_enter()


func _fit_web_canvas() -> void:
	var ratio := maxf(1.0, float(JavaScriptBridge.get_interface("window").devicePixelRatio))
	get_window().content_scale_size = Vector2i((Vector2(get_window().size) / ratio).round())


func _unhandled_key_input(event: InputEvent) -> void:
	if _host == null or not event.is_pressed() or event.is_echo():
		return
	match event.keycode:
		KEY_1, KEY_2, KEY_3:
			_mode = event.keycode - KEY_0
			_enter()
		KEY_H:
			_disclosed = not _disclosed
			_refresh()
		KEY_T:
			_render_illustrated = not _render_illustrated
			if _illustration != null:
				_illustration.hide()
			_h2._illustration = _illustration if _render_illustrated else null
			_render_world()
		KEY_B:
			_render_without_background = not _render_without_background
			# Suspend only the drawing in this fixture, leaving the logical data and UI mounted.
			_h2._world_surface.self_modulate.a = 0.0 if _render_without_background else 1.0
			if _illustration != null:
				_illustration.modulate.a = 0.0 if _render_without_background else 1.0
		KEY_R:
			_enter()
		KEY_L:
			var revision: int = _host.snapshot()["revision"]
			var lock := _host.acquire("load", revision)
			if lock["error"] == null and _host.commit(revision, lock["run_token"], _start, true)["error"] == null:
				_render_world()
				_refresh()
		KEY_F1, KEY_F2, KEY_F3:
			_requested_position = [Vector2(19.5, 4.5), Vector2(16.5, 5.5), Vector2(24.5, 12.5)][event.keycode - KEY_F1]
			_enter()
		KEY_LEFT, KEY_RIGHT:
			var location: Dictionary = _host.snapshot()["location"]
			location["position_cell"][0] += -1.0 if event.keycode == KEY_LEFT else 1.0
			if _host.move(location, _host.map_entry_token())["error"] == null:
				_h2.show_position(location, 0.0, true)
				_refresh()


func _enter() -> void:
	var variants: Dictionary = [Cases.NORMAL, Cases.DETOUR, Cases.CLOSED][_mode - 1]
	var adopted := Cases.enter(_host, _bundle, variants, _requested_position)
	if adopted["error"] != null:
		push_error(str(adopted["error"]))
		return
	_render_world()
	_refresh()


func _render_world() -> void:
	_h2.show_world(_host.projection())
	_h2.show_position(_host.snapshot()["location"], 0.0, true)


func _refresh() -> void:
	_sequence += 1
	var scope := Cases.scope_for(_host)
	var state := _host.snapshot()
	var summary: String = Cases.OBJECTIVE["summaryKey"] if scope["mapId"] == Cases.MAP else "研究室を調べる"
	_panel.expect(scope, _sequence, Cases.OBJECTIVE["id"], summary)
	if scope["mapId"] == Cases.MAP:
		_panel.apply_projection(Cases.project(scope, _sequence, state, _host.projection(), _bundle, _disclosed))
	else:
		_panel.apply_projection({"scope": scope, "sequence": _sequence, "objective_id": Cases.OBJECTIVE["id"],
			"status": "unavailable", "summary": summary})


func _observe(_args: Array) -> void:
	var data := _panel.displayed
	var rect := _panel.get_global_rect()
	var screen: Rect2 = _h2._hud.get_global_rect()
	var nameplate: Rect2 = _h2._region_card.get_global_rect()
	var legend: BoxContainer = _panel._map.get_parent().get_child(2)
	var markers := []
	for marker: Dictionary in data.get("markers", []):
		var cell: Vector2i = marker["cell"]
		markers.append([marker["kind"], [cell.x, cell.y], marker.get("state", ""), marker.get("guide", false)])
	var location: Array = _host.snapshot()["location"]["position_cell"]
	JavaScriptBridge.get_interface("window").hudComparison = JSON.stringify({
		"mode": _mode, "status": data.get("status"), "scope": data.get("scope"),
		"sequence": _sequence, "location": location, "markers": markers,
		"summary": data.get("summary", ""), "instruction": data.get("instruction", ""),
		"cells": data.get("cells", {}).hash(), "disclosed": _disclosed,
		"illustrated": _illustration != null and _illustration.visible, "backgroundHidden": _render_without_background,
		"panelFits": screen.encloses(rect), "overlap": rect.intersects(nameplate),
		"view": [size.x, size.y], "panel": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"legendFits": rect.encloses(legend.get_global_rect()), "legendCount": legend.get_child_count(),
		"legendSingleLine": legend.get_children().all(func(item: Control) -> bool:
			var caption: Label = item.get_child(1)
			return caption.get_line_count() == 1),
	})
