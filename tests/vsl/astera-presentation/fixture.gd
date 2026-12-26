extends Node
## Fixture dependencies are mounted explicitly. The launch scene is not involved.

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Battle := preload("res://src/game/vsl/battle_port.gd")
const Binding := preload("res://src/game/vsl/ui/battle/horizon_battle_binding.gd")
const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const Adapter := preload("res://src/game/vsl/ui/exploration/exploration_adapter.gd")
const Presentation := preload("res://src/game/vsl/ui/exploration/astera_presentation.gd")
const Confirm := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")
const FlowScene := preload("res://scenes/vsl/ui/start_save/flow.tscn")
const Title := preload("res://src/game/vsl/ui/start_save/astera_title.gd")
const Ports := preload("res://src/game/vsl/ui/start_save/ports.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const REPLACEMENTS := {"astera_cue_abduction_east": {"mina": ["mina"]},
	"astera_cue_rescue_west": {"child": ["child", ""]}}

var host: Host
var runner: Runner
var adapter := Adapter.new()
var controller := Controller.new()
var bundle: Dictionary
var presenter: Presentation
var save_ports: Ports
var shell: Control
var screen: Control
var battle_attempt: Dictionary
var result: Dictionary
var ignored_stale := false
var issues: Array[Dictionary] = []
var _started := false
var _checks := 0
var _failures := 0
var _capture_telegraph := false
var _telegraph_held := false
var _last_effect := {}

@onready var h2 = $H2
@onready var surface = $Presentation
@onready var navigation = $Navigation


func _ready() -> void:
	var loaded := Loader.load("res://tests/vsl/astera-presentation/manifest.json")
	if loaded["error"] != null:
		push_error(str(loaded["error"]))
		get_tree().quit(1)
		return
	bundle = loaded["bundle"]
	var world := World.new()
	host = Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var save := Save.new(bundle, host)
	var battle := Battle.new(host, bundle)
	# The first abduction fails on purpose to exercise the retry and old sender path.
	presenter = Presentation.new(bundle, surface, host, h2,
		{"astera_cue_rescue_west": REPLACEMENTS["astera_cue_rescue_west"]})
	runner = Runner.new(host, bundle, party, presenter, battle, save, world)
	runner.step_failed.connect(_show_retry)
	runner.finished.connect(func(reply: Dictionary) -> void: result = reply)
	runner.battle_started.connect(_show_battle)
	surface.visibility_changed.connect(_sync_owner)
	navigation.depth_changed.connect(func(_count: int) -> void: _sync_owner())
	add_child(controller)
	add_child(adapter)
	h2.asset_issue.connect(issues.append)
	h2.hide()
	shell = FlowScene.instantiate()
	add_child(shell)
	shell.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	save_ports = Ports.new(bundle, host, party, runner, save)
	shell.bind(save_ports)
	shell.run_ready.connect(_start)
	if not Title.open(shell, Callable(), get_tree().quit):
		push_error("Astera title could not open.")
		get_tree().quit(1)
		return
	if OS.has_feature("web"):
		_capture_telegraph = JavaScriptBridge.eval("new URLSearchParams(location.search).has('capture_telegraph')")
	if "--self-test" in OS.get_cmdline_user_args():
		_self_test.call_deferred()


func _start(_restored: bool) -> void:
	_started = true
	h2.show()
	adapter.bind(h2, controller, host, runner, bundle,
		func(_state: Dictionary) -> String: return "港で話を聞く")
	controller.configure(host, runner, bundle, false, func() -> float: return 0.99)
	_sync_owner()


func _show_retry(issue: Dictionary) -> void:
	var prompt := Confirm.new()
	prompt.configure("演出を再試行", str(issue["message"]), "再試行", true)
	prompt.decided.connect(func(retry: bool) -> void:
		navigation.pop()
		if not retry:
			runner.cancel()
			return
		var old := presenter
		var token := runner._token()
		presenter = Presentation.new(bundle, surface, host, h2, REPLACEMENTS)
		if runner.retry_step(presenter):
			old.finished.emit({"status": "done", "run_token": token, "step_index": 0})
			ignored_stale = host.locked() and surface.visible
	)
	navigation.push(prompt, prompt.confirm_button, true, false)


func _show_battle(request: Dictionary, attempt: Dictionary) -> void:
	if not Binding.install(request, attempt, bundle["catalogs"], runner.cancel, bundle, host.snapshot()["growth"]):
		push_error("Could not bind Astera battle art.")
		runner.cancel()
		return
	battle_attempt = attempt
	screen = attempt["scene"]
	screen.visibility_changed.connect(_sync_owner)
	screen.tree_exiting.connect(func() -> void: _sync_owner.call_deferred(), CONNECT_ONE_SHOT)
	_sync_owner()
	add_child(screen)


func _sync_owner() -> void:
	if not _started:
		return
	if is_instance_valid(screen) and screen.visible:
		adapter.set_input_owner(Adapter.Owner.BATTLE)
	elif surface.visible:
		adapter.set_input_owner(Adapter.Owner.PRESENTATION)
	elif navigation.depth() > 0:
		adapter.set_input_owner(Adapter.Owner.OTHER)
	else:
		adapter.set_input_owner(Adapter.Owner.EXPLORATION)


func _input(event: InputEvent) -> void:
	if shell != null and (shell.consume_input(event) or navigation.consume_input(event)):
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	if OS.has_feature("web") and host != null:
		var state := probe()
		if state["screen"] == "effect":
			_last_effect = {"asset": state["asset"], "point": state["effect_point"]}
		state["last_effect"] = _last_effect
		if _capture_telegraph:
			_hold_telegraph_for_capture(state.get("cast", {}))
		JavaScriptBridge.eval("window.astera = " + JSON.stringify(state))


func _hold_telegraph_for_capture(cast: Dictionary) -> void:
	if not is_instance_valid(screen):
		return
	var timer: Timer = screen.get_node("PlaybackTimer")
	var stage: Binding.View.Stage = screen.get_node("View")._stage
	if _telegraph_held and JavaScriptBridge.eval("window.asteraResumeTelegraph === true"):
		timer.paused = false
		stage._tween.play()
		_capture_telegraph = false
	elif not _telegraph_held and "nagi" in cast.get("targets", []):
		# Freeze only this evidence frame. Browser input releases the real playback timer.
		timer.paused = true
		stage._tween.pause()
		_telegraph_held = true


func probe() -> Dictionary:
	var title: Control = shell.navigation.top()
	var out := {"screen": "title" if not _started else "harbor", "buttons": {}, "cells": {}, "issues": issues,
		"stale_ignored": ignored_stale, "status": result.get("status", ""), "locked": host.locked()}
	if not _started:
		_measure(title, out["buttons"])
		return out
	var projection := host.projection()
	for id: String in projection["interaction_targets"]:
		var cell: Array = projection["interaction_targets"][id]["cell"]
		var point: Vector2 = h2.cell_to_viewport(Vector2(cell[0] + 0.5, cell[1] + 0.5))
		var observed: Variant = h2.viewport_to_cell(point)
		out["cells"][id] = {"point": _screen_point(point), "cell": [observed.x, observed.y] if observed != null else []}
	out["bridge"] = projection["placements"]["bridge"]["asset_id"]
	out["bridge_blocked"] = projection["collision"][8][15]
	out["scenario"] = host.snapshot()["scenario_node_id"]
	out["revision"] = host.snapshot()["revision"]
	out["nearby"] = adapter._target
	out["ready"] = adapter._world_has_input and not adapter._release_required
	out["feet"] = host.snapshot()["location"]["position_cell"]
	if surface.dialogue.visible:
		out["screen"] = "dialogue"
		out["asset"] = _texture_path(surface.dialogue.portrait.texture)
	elif surface.cg.visible:
		out["screen"] = "cg"
		out["asset"] = _texture_path(surface.cg.picture.texture)
	elif navigation.depth() > 0:
		out["screen"] = "retry"
		_measure(navigation.top(), out["buttons"])
	elif surface.visible and surface.effect.visible:
		out["screen"] = "effect"
		out["asset"] = _texture_path(surface.effect.texture)
		var anchor: Vector2 = surface.effect.texture.get_size() * 0.5
		out["effect_point"] = _screen_point(surface.effect.get_global_transform_with_canvas() * anchor)
	elif surface.visible:
		var pose: Dictionary = h2._world._active_pose()
		out["screen"] = "pose"
		out["pose"] = pose.get("id", "")
		out["hidden"] = pose.get("hidden", [])
		if not pose.is_empty():
			var texture: AtlasTexture = pose["texture"]
			out["asset"] = _texture_path(texture.atlas)
			out["pose_row"] = int(texture.region.position.y / 48.0)
			var point: Vector2 = h2.cell_to_viewport(pose["feet"])
			out["pose_point"] = _screen_point(point)
	elif is_instance_valid(screen) and screen.visible:
		var view: Binding.View = screen.get_node("View")
		var stage := view._stage
		out["screen"] = "result" if stage._result_pose else "battle"
		out["asset"] = _texture_path(view._backdrop.texture)
		out["cast"] = stage._effect if stage._effect.get("motion") == "cast" else {}
		out["art"] = {}
		for id: String in stage._snapshot.get("units", {}):
			out["art"][id] = _texture_path(stage.astera_art.icon(id))
		out["lynx"] = _texture_path(stage.astera_art.lynx_pose("nagi", {}).get("texture"))
		_measure(view, out["buttons"])
		if stage._result_pose:
			out["result_art"] = []
			_picture_paths(view._result_view, out["result_art"])
	return out


static func _texture_path(texture: Texture2D) -> String:
	return texture.resource_path if texture != null else ""


func _screen_point(point: Vector2) -> Array:
	var pixel: Vector2 = h2.viewport_raster_transform() * point
	return [pixel.x, pixel.y]


func _picture_paths(node: Node, paths: Array) -> void:
	if node is CanvasItem and not node.is_visible_in_tree():
		return
	if node is TextureRect and node.texture != null:
		var texture: Texture2D = node.texture.atlas if node.texture is AtlasTexture else node.texture
		if not texture.resource_path.is_empty():
			paths.append(texture.resource_path)
	for child: Node in node.get_children():
		_picture_paths(child, paths)


func _measure(node: Node, buttons: Dictionary) -> void:
	if node is CanvasItem and not node.is_visible_in_tree():
		return
	if node is Button and not node.disabled:
		var rect: Rect2 = node.get_global_rect()
		buttons[node.text] = _screen_point(rect.get_center())
	for child: Node in node.get_children():
		_measure(child, buttons)


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		push_error(label)


func _self_test() -> void:
	var assets := Resolver.new(bundle)
	for row: Dictionary in bundle["tables"]["assets"].values():
		var read := assets.resolve(row["id"], row["kind"])
		_check(read["error"] == null, row["id"])
	_check((load(Title.BACKGROUND) as Texture2D).get_size() == Vector2(1672, 941), "title native dimensions")
	_check((load(Title.LOGO) as Texture2D).get_size() == Vector2(1752, 734), "logo native dimensions")
	var title = shell.navigation.top()
	title.new_game.pressed.emit()
	await get_tree().process_frame
	_check(_started, "title to harbor")
	_check(h2.get_node("WorldPixels").size == Vector2i(480, 270), "H2 native raster")
	_check(_interact("guide", [9.1, 6.5]), "dialogue start")
	var cue := probe()
	_check(cue.get("asset", "").ends_with("receive_pulse.png"), "02 receive cue resolves")
	_check(cue.get("effect_point") == cue["cells"]["guide"]["point"], "generic cue points to the same cell")
	await get_tree().create_timer(0.55).timeout
	_check(probe().get("asset") == "", "NPC has no portrait")
	surface.action_requested.emit("ui_accept")
	_check(probe().get("asset", "").ends_with("kai_neutral.png"), "neutral portrait")
	surface.action_requested.emit("ui_accept")
	_check(probe().get("asset", "").ends_with("kai_resolve.png"), "portrait override")
	surface.action_requested.emit("ui_accept")
	_check(probe().get("asset") == "", "narrator has no portrait")
	surface.action_requested.emit("ui_accept")
	_check(surface.cg.picture.texture != null and surface.cg.picture.texture.get_size() == Vector2(1672, 941), "CG native dimensions")
	surface.action_requested.emit("ui_cancel")
	_check(not host.locked() and result.get("status") == "cancelled", "CG cancellation")
	_check(_interact("mina", [9.9, 6.5]), "abduction start")
	var retry = navigation.top()
	if retry != null:
		retry.decided.emit(true)
	_check(ignored_stale, "retired presentation reply rejection")
	var state := probe()
	_check(state.get("pose") == "mina" and state.get("hidden") == ["mina"], "abduction replacements")
	_check(state.get("pose_point") == state["cells"]["mina"]["point"], "abduction cell center")
	await get_tree().create_timer(1.5).timeout
	_check(h2._world._pose.is_empty() and not host.locked(), "pose release")
	_check(_interact("child", [9.5, 6.1]), "rescue start")
	_check(probe().get("hidden") == ["child", ""], "rescue replacements")
	await get_tree().create_timer(1.5).timeout
	_check(probe()["bridge"] == "astera_event_bridge_plank" and not probe()["bridge_blocked"], "bridge state projection")
	await _test_battle()
	_check(issues.is_empty(), "no missing field assets")
	print("Astera checks: %d passed, %d failed" % [_checks - _failures, _failures])
	get_tree().quit(0 if _failures == 0 else 1)

func _interact(id: String, point: Array) -> bool:
	var location: Dictionary = host.snapshot()["location"].duplicate()
	location["position_cell"] = point
	if host.move(location, host.map_entry_token())["error"] != null:
		return false
	return runner.start({"kind": "interact", "source_id": id, "map_id": location["map_id"],
		"map_entry_token": host.map_entry_token()})

func _test_battle() -> void:
	var original_revision: int = host.snapshot()["revision"]
	_check(_interact("guard", [9.5, 6.9]), "fixed battle start")
	if not is_instance_valid(screen):
		return
	var view: Binding.View = screen.get_node("View")
	var saw_warning := false
	for _frame in 180:
		await get_tree().process_frame
		var cast: Dictionary = view._stage._effect
		saw_warning = saw_warning or (cast.get("motion") == "cast" and cast.get("targets") == ["nagi"])
		if view._palette.visible:
			break
	_check(saw_warning, "confirmed enemy target is visible before impact")
	_check(view._backdrop.texture == view.astera_art.background, "official battle background")
	var enemy_id: String = view._stage._snapshot["enemy_order"][0]
	_check(view._stage.astera_art.icon(enemy_id).resource_path.ends_with("beast_idle.png"), "official beast icon")
	view._buttons["attack"].pressed.emit()
	view._stage.target_pressed.emit(enemy_id)
	for _frame in 180:
		await get_tree().process_frame
		if is_instance_valid(view._result_view):
			break
	_check(is_instance_valid(view._result_view), "fixed battle reaches victory result")
	if not is_instance_valid(view._result_view):
		return
	var pictures: Array = probe()["result_art"]
	_check(pictures.any(func(path: String) -> bool: return path.ends_with("lux_hover.png")), "official result Lynx icon")
	_check(pictures.all(func(path: String) -> bool: return path.begins_with("res://assets/vsl/astera/")), "no PROTO result textures")
	var read: Callable = battle_attempt["get_result_view"]
	_check(is_same(read.call(view._identity), view._projection), "unchanged candidate identity")
	_check(host.snapshot()["revision"] == original_revision, "result has not committed")
	view._result_view._actions["return"].pressed.emit()
	await get_tree().process_frame
	_check(host.snapshot()["scenario_node_id"] == "goal" and not host.locked(), "fixed battle returned to harbor")
	_check(host.snapshot()["revision"] == original_revision + 1, "one terminal commit")
