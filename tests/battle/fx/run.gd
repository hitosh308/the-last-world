extends SceneTree

const Exploration := preload("res://scenes/exploration.tscn")
const ROWAN := "p_rowan"
const CINDER := "link_art/cinder_arc"

var _directory := "user://proto-006/fx-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Engine.time_scale = 4.0
	var baseline := await _route(false)
	var enabled := await _route(true)
	_check(not baseline.is_empty() and baseline == enabled,
		"same seeds and commands produce identical per-turn snapshots, defeat, victory and committed rewards")
	for name in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(_directory.path_join(name))
	DirAccess.remove_absolute(_directory)
	print("PROTO-007B integration: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _route(effects: bool) -> Dictionary:
	var game := Exploration.instantiate()
	game.save_directory = _directory
	root.add_child(game)
	if not _check(game._trial != null and game._battle_fx_enabled,
			"native entry enables effects (run with -- --prototype=006 --battle-fx)"):
		game.free()
		return {}
	game._battle_fx_enabled = effects
	game._battle_seeds.seed = 64
	game._loot_seeds.seed = 203
	_interact_at(game, "ashford_guide")
	for button: Button in game._hud._choices.get_children():
		if button.text == "Accept request":
			button.pressed.emit()
			break
	game._advance_modal()
	game._travel("reedmarch", "road")
	_interact_at(game, "mine_entrance")
	# Reproduce a trained pairing in the isolated test party.
	game._growth["members"][ROWAN]["link_gauge"] = 52
	game._growth["members"][ROWAN]["equipment_slots"]["weapon"] = "starter_reed_blade"
	game._growth["sync"][ROWAN] = {"lynx_rowan": 30}
	if effects:
		game._commit_exploration()
		var saved: Dictionary = await game._trial.save("manual")
		var fixture := FileAccess.open("res://build/proto-007b-preboss.json", FileAccess.WRITE)
		if not _check(saved["status"] == "saved" and fixture != null,
				"write a validated pre-boss save for the browser test"):
			game.free()
			return {}
		fixture.store_string(FileAccess.get_file_as_string(_directory.path_join("manual.json")))
		fixture.close()
	_interact_at(game, "warden_seal")
	var first: RefCounted = game._battle
	if not _check(first != null and first.start["formation_id"] == "mine_warden", "real Lantern seal starts Gate Warden"):
		game.free()
		return {}
	_check(first.scene.battle_fx_enabled == effects, "Gate Warden honors the playback flag")
	var defeated := await _fight(first, effects, false)
	if defeated.is_empty():
		game.free()
		return {}
	_check(defeated["result"]["outcome"] == "defeat", "Cinder Arc followed by Guard reaches defeat")
	var old: WeakRef = weakref(first.scene)
	first.scene._view.exit_selected.emit("retry")
	await process_frame
	var retry: RefCounted = game._battle
	if not _check(retry != first and retry.start["attempt"] == 2 and retry.seed == first.seed
			and old.get_ref() == null and retry.scene._view.field._fx == null,
			"retry frees the previous scene and starts without lingering effects"):
		game.free()
		return {}
	var won := await _fight(retry, effects, true)
	if won.is_empty():
		game.free()
		return {}
	_check(won["result"]["outcome"] == "victory", "the second attempt reaches victory")
	old = weakref(retry.scene)
	retry.scene._view.exit_selected.emit("return")
	await process_frame
	var growth: Dictionary = game._growth.duplicate(true)
	_check(game._battle == null and old.get_ref() == null and game._hud.visible
		and game._state.map_id == "hollow_mine", "victory frees playback and restores exploration")
	_check(game._trial.stage == "defeated" and growth["equipment_instances"].has("encounter-1:equipment:enemy:warden"),
		"exploration receives the Warden reward")
	game.free()
	return {"defeat": defeated, "victory": won, "growth": growth}


func _fight(attempt: RefCounted, effects: bool, win: bool) -> Dictionary:
	var scene: Control = attempt.scene
	var snapshots: Array[Dictionary] = []
	var cast := false
	for turn in 60:
		if not await _wait_for_input(scene):
			return {}
		var state: Dictionary = attempt.session.get_snapshot()
		snapshots.append(state)
		if state["phase"] == "finished":
			_check(cast and _active_fx(scene).is_empty(), "Cinder Arc played and no effect survives the result")
			return {"turns": snapshots, "result": attempt.session.get_result()}
		var request: Dictionary = state["request"]
		var choice := _choose(state, win, cast)
		if choice.is_empty():
			_check(false, "a legal command is available")
			return {}
		var option: String = choice[0]
		var target: Variant = choice[1]
		if option == CINDER:
			if not await _cast_arc(attempt, request, effects):
				return {}
			cast = true
		else:
			scene._view.intent_selected.emit(request["request_id"], option, target)
	_check(false, "fight reached a result within the turn budget")
	return {}


func _cast_arc(attempt: RefCounted, request: Dictionary, effects: bool) -> bool:
	var scene: Control = attempt.scene
	var view: Control = scene._view
	var gauge: int = attempt.session.get_snapshot()["lynx"]["party"][ROWAN]["link_gauge"]
	view._command_buttons["link_art"].pressed.emit()
	view._options.get_node("Option_link_art_cinder_arc").pressed.emit()
	view._options.get_node("Target_e1").pressed.emit()
	var seen: Array[String] = []
	var locked := true
	for frame in 1200:
		if not scene._playing:
			break
		var kind := _active_fx(scene)
		if not kind.is_empty() and kind not in seen:
			seen.append(kind)
		var before: Dictionary = attempt.session.get_snapshot()
		view.intent_selected.emit(request["request_id"], CINDER, "e1")
		view._command_buttons["attack"].pressed.emit()
		locked = locked and view._request.is_empty() and before == attempt.session.get_snapshot()
		await process_frame
	var state: Dictionary = attempt.session.get_snapshot()
	_check(locked, "repeated inputs during playback do not mutate the session")
	_check(state["lynx"]["party"][ROWAN]["link_gauge"] == gauge - 45,
		"Cinder Arc is charged once")
	_check(state["lynx"]["fields"]["field/e1"]["state"] == "broken",
		"the real field breaks on hit")
	_check(seen == (["charge", "arc", "impact", "law_break"] if effects else []),
		"charge, arc, impact and break use distinct ordered playback frames only when enabled")
	return _check(state["phase"] == "awaiting_command" and not view._request.is_empty()
		and _active_fx(scene).is_empty(), "input is restored with no leftover effect")


func _choose(state: Dictionary, win: bool, cast: bool) -> Array:
	var enabled := {}
	for option: Dictionary in state["request"]["options"]:
		if option["enabled"]:
			enabled[option["option_id"]] = option
	if not cast and enabled.has(CINDER):
		return [CINDER, "e1"]
	if not win:
		return ["guard", null]
	var rowan_hp: int = state["units"][ROWAN]["hp"]
	if rowan_hp == 0 and enabled.has("item/salts"):
		return ["item/salts", ROWAN]
	if rowan_hp in range(1, 20):
		for id in ["art/mend", "item/tonic"]:
			if enabled.has(id):
				return [id, ROWAN]
	var targets: Array = enabled.get("attack", {}).get("target_ids", [])
	return ["attack", "e2" if "e2" in targets else "e1"] if not targets.is_empty() else []


func _active_fx(scene: Control) -> String:
	var fx: Node2D = scene._view.field._fx
	return fx._kind if fx != null else ""


func _wait_for_input(scene: Control) -> bool:
	for frame in 1200:
		if not scene._playing:
			return true
		await process_frame
	return _check(false, "playback unlocks within the frame budget")


func _interact_at(game: Node, id: String) -> void:
	for event: Dictionary in game._map["events"]:
		if event["id"] == id:
			game._player.position = game._cell_center(event["at"])
			game._interact()
			return
	_check(false, "map contains " + id)


func _check(ok: bool, description: String) -> bool:
	_checks += 1
	if not ok:
		_failures += 1
	print("PASS: " if ok else "FAIL: ", description)
	return ok
