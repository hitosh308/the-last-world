extends Node2D

const VslLaunch := preload("res://src/game/vsl/launch.gd")
const Data := preload("res://src/data/exploration_loader.gd")
const State := preload("res://src/domain/exploration_state.gd")
const EncounterMeter := preload("res://src/domain/encounter_meter.gd")
const Catalog := preload("res://src/data/battle/battle_catalog.gd")
const Party := preload("res://src/game/battle_integration/party.gd")
const BattleAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const GrowthPort := preload("res://src/game/battle_integration/growth_port.gd")
const Trial := preload("res://src/game/proto_006.gd")
const Story := preload("res://src/domain/story/mine_investigation.gd")
const TextJA := preload("res://src/data/exploration_text_ja.gd")
const PlayerArt := preload("res://src/view/exploration_player.gd")
const Ashford := preload("res://src/view/ashford_design.gd")
const StoryText := preload("res://src/data/story/mine_investigation_text.gd")
const SlotStore := preload("res://src/data/save/slot_store.gd")
const Snapshot := preload("res://src/data/save/snapshot.gd")
const GrowthScene := preload("res://scenes/lynx/growth.tscn")
const INTERACT_RADIUS := 46.0
const EQUIPMENT_TRIAL_ENEMY_OFFENSE := 0.7
const LEGACY_SCENE := "res://scenes/prototype.tscn"
const MOVE_ACTIONS := [&"move_left", &"move_right", &"move_up", &"move_down"]

enum Mode { LOADING, EXPLORE, DIALOGUE, WORLD, BATTLE, GROWTH, SAVE_MENU }

# Optional injection before the scene enters the tree.
var encounter_roll: Callable
var prototype_override := ""
var demo_override := false
var design_override := false
var save_directory := SlotStore.ROOT
var lynx_session_factory: Callable
var battle_scene_factory: Callable
var growth_domain: Script = preload("res://src/domain/lynx/growth_domain.gd")

@onready var _ground := $Board/Viewport/World/Ground
@onready var _solids: StaticBody2D = $Board/Viewport/World/Solids
@onready var _player: CharacterBody2D = $Board/Viewport/World/Player
@onready var _player_art: PlayerArt = $Board/Viewport/World/Player/Sprite
@onready var _camera: Camera2D = $Board/Viewport/World/Player/Camera
@onready var _hud := $UI/HUD
@onready var _growth_button: Button = $UI/HUD/Growth
@onready var _battle_layer := $BattleLayer

var _world: Dictionary
var _map: Dictionary
var _state: State
var _meter: EncounterMeter
var _mode := Mode.LOADING
var _await_release := false
var _dialogue: Dictionary
var _dialogue_index := 0
var _catalog: Dictionary
var _party: Dictionary
var _lynx_enabled := false
var _equipment_enabled := false
var _demo_enabled := false
var _battle_fx_enabled := false
var _design_enabled := false
var _exploration_art_enabled := false
var _growth: Dictionary
var _growth_catalog: Dictionary
var _lynx_rules: Dictionary
var _growth_scene: Control
var _growth_port: GrowthPort
var _view_number := 0
var _checkpoint: Dictionary
var _applied_attempts := {}
var _battle_seeds := RandomNumberGenerator.new()
var _loot_seeds := RandomNumberGenerator.new()
var _battle_number := 0
var _battle: BattleAttempt
var _exit_busy := false
var _trial: Trial
var _save_busy := false
var _active_events: Array


func _ready() -> void:
	var launch := VslLaunch.requested(not prototype_override.is_empty() or demo_override or design_override)
	if launch["error"] != null:
		_show_vsl_launch_error(launch["error"])
		return
	if launch["options"] != null:
		_enter_vsl.call_deferred(launch["options"])
		return
	var prototype := _requested_prototype()
	if prototype == "001":
		get_tree().change_scene_to_file.call_deferred(LEGACY_SCENE)
		return
	_equipment_enabled = prototype in ["005", "006"]
	_lynx_enabled = _equipment_enabled or prototype == "004"
	_demo_enabled = prototype == "005" and _requested_demo()
	_exploration_art_enabled = prototype == "006" and _requested_exploration_art()
	_design_enabled = _exploration_art_enabled or (prototype == "006" and _requested_design())
	if _design_enabled:
		_hud.enable_design(_exploration_art_enabled)
	_battle_fx_enabled = prototype == "006" and _requested_battle_fx()
	var result := Data.load_world()
	if result.has("error"):
		_hud.show_error(result["error"])
		push_error(result["error"])
		return
	_world = result["data"]
	if prototype == "006":
		# 006 unlocks the mine when the entrance and arrival are confirmed together.
		_world["maps"]["reedmarch"]["unlock_on_visit"].erase(Story.MINE)
	_state = State.new(_world)
	_meter = EncounterMeter.new(encounter_roll)
	var loaded := Catalog.load_catalog()
	var startup_error: Variant = loaded["error"]
	if startup_error == null:
		_catalog = loaded["catalog"]
		if _equipment_enabled:
			for enemy: Dictionary in _catalog["enemies"].values():
				var stats: Dictionary = enemy["stats"]
				for stat in ["physical_attack", "art_power"]:
					stats[stat] = roundi(stats[stat] * EQUIPMENT_TRIAL_ENEMY_OFFENSE)
		var v1_party := Party.initial(_catalog)
		if _lynx_enabled:
			startup_error = _initialize_growth(v1_party)
		else:
			_party = v1_party
	elif not _lynx_enabled:
		push_warning(startup_error["message"])
	if prototype == "006" and startup_error == null:
		var loaded_text := StoryText.load_text(TextJA.STORY_PATH if _design_enabled else StoryText.PATH)
		if loaded_text.has("error"):
			startup_error = {"message": loaded_text["error"]}
		else:
			_trial = Trial.new(_world, _growth_catalog, _catalog, save_directory)
			_trial.text = loaded_text["data"]
			_trial.commit(_state, _growth, _battle_number)
			_trial.checkpoint = _trial.committed
			_hud.save_menu_pressed.connect(_open_save_menu)
			_hud.town_pressed.connect(_return_to_town)
			_hud.save_selected.connect(_save_slot)
			_hud.load_selected.connect(_load_slot)
	if _trial == null and (not _party.is_empty() or not _growth.is_empty()):
		_checkpoint = {"progress": _state.progress(), "spawn": _world["start_spawn"]}
		if _lynx_enabled:
			_checkpoint["growth"] = _growth.duplicate(true)
		else:
			_checkpoint["party"] = _party.duplicate(true)
	_hud.destination_selected.connect(_travel)
	_hud.primary_pressed.connect(_advance_modal)
	_hud.back_pressed.connect(_cancel_modal)
	_growth_button.pressed.connect(_open_growth)
	if _lynx_enabled:
		$UI/HUD/Prototype.text = "PROTO-%s   /   EXPLORATION%s" % [
			prototype, "   ·   DEMO" if _demo_enabled else ""]
	if _equipment_enabled:
		_growth_button.text = "Growth  [G]"
	if _design_enabled:
		$UI/HUD/Prototype.text = "終焉の彼方"
		_growth_button.text = "育成・装備 [G]"
	_load_region(_world["start_spawn"])
	if _lynx_enabled and startup_error != null:
		_mode = Mode.LOADING
		_growth_button.hide()
		_hud.show_error(startup_error["message"])
		push_warning(startup_error["message"])


func _enter_vsl(options: Dictionary) -> void:
	var problem: Variant = VslLaunch.transition(get_tree(), options)
	if problem != null:
		_show_vsl_launch_error(problem)


func _show_vsl_launch_error(problem: Dictionary) -> void:
	var message := VslLaunch.format_error(problem)
	_hud.show_error(message)
	push_error(message)


func _requested_prototype() -> String:
	if not prototype_override.is_empty():
		return prototype_override
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('prototype') ?? ''"))
	for arg in OS.get_cmdline_user_args():
		if arg in ["--prototype=001", "--prototype=004", "--prototype=005", "--prototype=006"]:
			return arg.get_slice("=", 1)
	return ""


func _requested_demo() -> bool:
	if demo_override:
		return true
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('demo') ?? ''")) == "1"
	return "--demo" in OS.get_cmdline_user_args()


func _requested_design() -> bool:
	if design_override:
		return true
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('design') ?? ''")) == "1"
	return "--design" in OS.get_cmdline_user_args()


func _requested_exploration_art() -> bool:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('exploration_art') ?? ''")) == "1"
	return "--exploration-art" in OS.get_cmdline_user_args()


func _requested_battle_fx() -> bool:
	if OS.has_feature("web"):
		return str(JavaScriptBridge.eval("new URLSearchParams(location.search).get('battle_fx') ?? ''")) == "1"
	return "--battle-fx" in OS.get_cmdline_user_args()


func _initialize_growth(v1_party: Dictionary) -> Variant:
	var loaded := LynxParty.load_trial(v1_party, _catalog, growth_domain, _equipment_enabled, _demo_enabled)
	if loaded["error"] == null:
		_growth = loaded["state"]
		_growth_catalog = loaded["growth"]
		_lynx_rules = loaded["rules"]
	return loaded["error"]


func _open_growth() -> void:
	if _mode != Mode.EXPLORE or _save_busy or not _lynx_enabled or _growth.is_empty():
		return
	_view_number += 1
	_growth_port = GrowthPort.new(self, "growth-%d-%d" % [get_instance_id(), _view_number])
	_growth_scene = GrowthScene.instantiate() as Control
	_growth_scene.bind_growth_port(_growth_port)
	_growth_scene.close_requested.connect(_close_growth.bind(_growth_scene))
	_mode = Mode.GROWTH
	_player.velocity = Vector2.ZERO
	_hud.hide()
	_battle_layer.add_child(_growth_scene)


func _close_growth(source: Control) -> void:
	if _mode != Mode.GROWTH or source != _growth_scene:
		return
	_growth_port = null
	_growth_scene = null
	source.hide()
	source.queue_free()
	_resume_exploration()


func _growth_view(port: GrowthPort) -> Dictionary:
	var editable := _mode == Mode.GROWTH and port == _growth_port
	var built: Dictionary = growth_domain.build_growth_view(_growth, _growth_catalog, _catalog, port.view_id, editable)
	return built["view"] if built["error"] == null else {}


func _submit_growth(port: GrowthPort, command: Dictionary) -> Dictionary:
	var view := _growth_view(port)
	var error: Variant
	if command.get("view_id") != port.view_id:
		error = {"code": "stale_view", "message": "This growth screen has changed.", "path": "view_id"}
	elif _mode == Mode.BATTLE:
		error = {"code": "battle_active", "message": "Editing is locked during battle.", "path": null}
	elif _mode != Mode.GROWTH or port != _growth_port:
		error = {"code": "stale_view", "message": "This growth screen has closed.", "path": "view_id"}
	else:
		var prepared: Dictionary = growth_domain.prepare_growth_change(_growth, _growth_catalog, _catalog, view, command)
		error = prepared["error"]
		if error == null:
			if _mode == Mode.GROWTH and port == _growth_port and _growth["revision"] == view["revision"]:
				_growth = prepared["state"]
				_commit_exploration()
				view = _growth_view(port)
			else:
				error = {"code": "stale_view", "message": "This growth screen has changed.", "path": "view_id"}
				view = _growth_view(port)
	return {"ok": error == null, "view": view, "error": error}


func _physics_process(_delta: float) -> void:
	var exploring := _mode == Mode.EXPLORE and not _save_busy
	if not exploring or _await_release:
		if _exploration_art_enabled:
			_player_art.rest()
		if exploring:
			_await_release = _movement_held()
		return
	var direction := Input.get_vector(MOVE_ACTIONS[0], MOVE_ACTIONS[1], MOVE_ACTIONS[2], MOVE_ACTIONS[3])
	if direction == Vector2.ZERO:
		_player.velocity = Vector2.ZERO
		if _exploration_art_enabled:
			_player_art.rest()
		return
	var before := _player.position
	_player.velocity = direction * float(_world["movement_speed"])
	_player.move_and_slide()
	var displacement := _player.position - before
	if _exploration_art_enabled:
		_player_art.show_motion(direction, displacement)
	_refresh_position()
	var encounter := _meter.advance(displacement.length())
	if not encounter.is_empty():
		_begin_battle("random", encounter)


func _input(event: InputEvent) -> void:
	if _save_busy or _mode in [Mode.BATTLE, Mode.GROWTH, Mode.LOADING] or event.is_echo():
		return
	if _lynx_enabled and _mode == Mode.EXPLORE and event is InputEventKey \
			and event.physical_keycode == KEY_G and event.pressed:
		get_viewport().set_input_as_handled()
		_open_growth()
	elif event.is_action_pressed("explore_interact"):
		get_viewport().set_input_as_handled()
		if _mode == Mode.EXPLORE:
			_interact()
		else:
			_advance_modal()
	elif event.is_action_pressed("explore_cancel") and _mode in [Mode.WORLD, Mode.DIALOGUE, Mode.SAVE_MENU]:
		get_viewport().set_input_as_handled()
		_cancel_modal()


func _interact() -> void:
	if _mode != Mode.EXPLORE or _save_busy:
		return
	var event := _nearest_event()
	if event.is_empty():
		return
	match event["kind"]:
		"npc":
			_mode = Mode.DIALOGUE
			_player.velocity = Vector2.ZERO
			_hide_exploration_actions()
			_dialogue = event
			if _trial != null and event["id"] == "ashford_guide":
				var lines := StoryText.for_progress(_trial.text, _trial.stage, _state.progress())
				_dialogue = event.merged({"lines": lines["mara_lines"]}, true)
			_dialogue_index = 0
			_show_dialogue_line()
		"chest":
			if _state.open_chest(event["id"]):
				_commit_exploration()
				_ground.show_open_chest(event["id"])
				_hud.show_notice("Found  ·  %s" % event["item"])
			else:
				_hud.show_notice("The chest is empty.")
		"world":
			_mode = Mode.WORLD
			_hide_exploration_actions()
			_hud.show_destinations(_state.map_id, _world["destinations"], _world["maps"], _state.is_unlocked)
		"exit":
			if _trial != null and event["id"] == "mine_entrance" and not _state.is_unlocked(Story.MINE):
				_enter_mine(event)
			else:
				_travel(event["map"], event["spawn"])
		"fixed":
			_begin_battle("fixed", event["encounter"])


func _travel(map_id: String, spawn_id: String) -> void:
	if _save_busy or _mode not in [Mode.EXPLORE, Mode.WORLD]:
		return
	if not _state.visit(map_id, spawn_id):
		_hud.show_notice("That region is unavailable.")
		return
	_commit_exploration()
	_load_region(spawn_id)


func _load_region(spawn_id: String) -> void:
	_map = _world["maps"][_state.map_id]
	_ground.use_ashford_art = _design_enabled and _state.map_id == "ashford"
	_ground.art_region = _state.map_id if _exploration_art_enabled else ""
	if _exploration_art_enabled:
		_player_art.enable_walk()
	else:
		_player_art.texture = Ashford.ACTORS if _ground.use_ashford_art else _ground.ACTORS
	_replace_colliders()
	_refresh_map_events()
	var rows: Array = _map["layout"]
	_camera.limit_right = rows[0].length() * Data.TILE_SIZE
	_camera.limit_bottom = rows.size() * Data.TILE_SIZE
	_place_player(_cell_center(_map["spawns"][spawn_id]))
	_reset_encounters(float(_world["entry_grace"]))
	_hud.show_map(_map, _state.map_id)
	_resume_exploration()


func _refresh_map_events() -> void:
	_active_events = _map["events"]
	if _trial != null and not Story.can_spawn_gate_warden(_trial.stage, _state.progress()):
		_active_events = _active_events.filter(func(event: Dictionary) -> bool:
			return event.get("encounter") != Story.WARDEN)
	_ground.show_map(_map.merged({"events": _active_events}, true))
	_ground.restore_opened_chests(_state.progress()["opened"])


func _replace_colliders() -> void:
	for child in _solids.get_children():
		_solids.remove_child(child)
		child.queue_free()
	var rows: Array = _map["layout"]
	var tiles: Dictionary = _map["tiles"]
	for y in rows.size():
		var row: String = rows[y]
		# Each contiguous run of solid cells shares one collision shape.
		var start := -1
		for x in row.length() + 1:
			var solid: bool = x < row.length() and tiles[row[x]]["solid"]
			if solid and start == -1:
				start = x
			elif not solid and start != -1:
				var rectangle := RectangleShape2D.new()
				rectangle.size = Vector2((x - start) * Data.TILE_SIZE, Data.TILE_SIZE)
				var collider := CollisionShape2D.new()
				collider.shape = rectangle
				collider.position = Vector2(start, y) * Data.TILE_SIZE + rectangle.size * 0.5
				_solids.add_child(collider)
				start = -1


func _nearest_event() -> Dictionary:
	var nearest := {}
	var best := INTERACT_RADIUS * INTERACT_RADIUS
	for event in _active_events:
		var squared_distance := _player.position.distance_squared_to(_cell_center(event["at"]))
		if squared_distance < best:
			nearest = event
			best = squared_distance
	return nearest


func _refresh_position() -> void:
	var event := _nearest_event()
	_ground.set_nearby(event.get("id", ""))
	_hud.show_interaction(_event_label(event))
	_hud.show_position(_player.position)


func _event_label(event: Dictionary) -> String:
	var fallback: String = event.get("label", "")
	return TextJA.EVENTS.get(event.get("id"), fallback) if _design_enabled else fallback


func _show_dialogue_line() -> void:
	var lines: Array = _dialogue["lines"]
	var action := _mara_event()
	var label := "Close"
	if _design_enabled:
		label = TextJA.ACTIONS.get(action, "閉じる")
	else:
		match action:
			"accept": label = "Accept request"
			"report": label = "Report victory"
	_hud.show_dialogue(_event_label(_dialogue), lines[_dialogue_index],
		_dialogue_index == lines.size() - 1, label, not action.is_empty())


func _advance_modal() -> void:
	match _mode:
		Mode.DIALOGUE:
			_dialogue_index += 1
			if _dialogue_index == _dialogue["lines"].size():
				var event := _mara_event()
				_resume_exploration()
				if not event.is_empty():
					var quest := Story.transition(_trial.stage,
						{"kind": event, "event_id": _dialogue["id"]}, _state.progress())
					_commit_quest(quest)
			else:
				_show_dialogue_line()


func _cancel_modal() -> void:
	if not _save_busy and _mode in [Mode.DIALOGUE, Mode.WORLD, Mode.SAVE_MENU]:
		_resume_exploration()


func _begin_battle(kind: String, encounter_id: String) -> void:
	if _mode != Mode.EXPLORE or _save_busy:
		return
	if _trial != null:
		if encounter_id == Story.WARDEN and not Story.can_spawn_gate_warden(_trial.stage, _state.progress()):
			return
		if _battle_number >= Snapshot.MAX_COUNTER:
			_hud.show_notice("No more encounter numbers are available.")
			return
	var encounter := _state.begin_battle(kind, encounter_id, _player.position)
	if encounter.is_empty():
		return
	_mode = Mode.BATTLE
	_player.velocity = Vector2.ZERO
	var formation: Variant = null if _catalog.is_empty() else Catalog.find_formation(_catalog, kind, encounter_id)
	if formation == null or (_growth.is_empty() if _lynx_enabled else _party.is_empty()):
		_cancel_battle_start("No battle data for %s (%s)." % [encounter_id, kind])
		return
	_battle_number += 1
	var battle_id := "encounter-%d" % _battle_number
	var data: Dictionary
	var extension := {}
	if _lynx_enabled:
		var setup := LynxParty.prepare_start(_growth, _growth_catalog, _catalog, growth_domain, formation, battle_id)
		if setup["error"] != null:
			_cancel_battle_start(setup["error"]["message"])
			return
		data = setup["start"]
		extension = {"context": setup["context"], "recipients": setup["recipients"], "rules": _lynx_rules}
	else:
		data = Party.battle_start(_party, formation, battle_id)
	var battle_rng_state := _battle_seeds.state
	var loot_rng_state := _loot_seeds.state
	var demo_fox: bool = _demo_enabled and _battle_number == 1 \
		and encounter["map_id"] == "reedmarch" and formation == "reedmarch_fox"
	var seed := 17 if demo_fox else _battle_seeds.randi()
	var loot_context := {}
	if _equipment_enabled:
		loot_context = {"map_id": encounter["map_id"], "loot_seed": 9 if demo_fox else _loot_seeds.randi()}
	var prepared := BattleAttempt.prepare(data, _catalog, seed, extension,
		lynx_session_factory, battle_scene_factory, loot_context)
	if prepared["error"] != null:
		if _lynx_enabled:
			_battle_seeds.state = battle_rng_state
			_loot_seeds.state = loot_rng_state
		_cancel_battle_start(prepared["error"]["message"])
		return
	_show_battle(prepared["attempt"])


func _cancel_battle_start(message: String) -> void:
	_return_to_exploration(_state.finish_battle())
	_hud.show_notice("The encounter could not start.")
	push_warning(message)


func _show_battle(attempt: BattleAttempt) -> void:
	_battle = attempt
	if _design_enabled:
		_battle.scene.design_enabled = true
		_battle.scene.in_mine = _state.map_id == "hollow_mine"
	if _trial != null:
		_battle.scene.allow_town_return = true
	if _battle_fx_enabled and attempt.start["formation_id"] == "mine_warden":
		_battle.scene.battle_fx_enabled = true
	_battle.scene.exit_requested.connect(_exit_battle.bind(_battle.scene))
	_hud.hide()
	_battle_layer.add_child(_battle.scene)


func _exit_battle(request: Dictionary, source: Control) -> void:
	if _mode != Mode.BATTLE or _battle == null or source != _battle.scene or _exit_busy:
		return
	var number: Variant = request.get("request_id")
	var action: Variant = request.get("action")
	if not number is int or number <= _battle.last_exit_request or not action is String \
			or not request.get("battle_id") is String or request["battle_id"] != _battle.start["battle_id"] \
			or not request.get("attempt") is int or request["attempt"] != _battle.start["attempt"]:
		return
	var result: Variant = _battle.session.get_result()
	if not result is Dictionary or not result.get("available_actions") is Array \
			or result.get("battle_id") != request["battle_id"] \
			or result.get("attempt") != request["attempt"]:
		return
	if _applied_attempts.has(request["battle_id"]):
		return

	_exit_busy = true
	_battle.last_exit_request = number
	var allowed: bool = action in result["available_actions"] \
		or (_trial != null and action == "return_to_town" and result.get("outcome") == "defeat")
	var transition := _prepare_exit(action, result) if allowed else {"error": "invalid_exit_action"}
	var code: String = transition.get("error", "")
	if code.is_empty():
		match action:
			"return":
				_commit_party(transition)
				transition["return"] = _state.finish_battle()
				_applied_attempts[request["battle_id"]] = request["attempt"]
				if transition.has("quest"):
					_trial.stage = transition["quest"]["quest_stage"]
			"load_checkpoint":
				if _trial == null:
					_state = transition["state"]
					_commit_party(transition)
	var reply := {"battle_id": request["battle_id"], "attempt": request["attempt"],
		"request_id": number, "action": action, "ok": code.is_empty(), "error": null}
	if not code.is_empty():
		reply["error"] = {"code": code, "message": transition.get("message", code), "path": null}
		_exit_busy = false
	source.receive_exit_reply(reply)
	if code.is_empty():
		source.exit_requested.disconnect(_exit_battle.bind(source))
		_complete_exit.call_deferred(action, transition)


func _commit_party(transition: Dictionary) -> void:
	if _lynx_enabled:
		_growth = transition["growth"]
	else:
		_party = transition["party"]


func _prepare_exit(action: String, result: Dictionary) -> Dictionary:
	match action:
		"return":
			var location := _state.pending_battle()
			if not _valid_return(location):
				return {"error": "result_apply_failed"}
			var quest := {}
			if _trial != null and location["encounter_id"] == Story.WARDEN:
				quest = Story.transition(_trial.stage, {"kind": "battle_return",
					"encounter_id": location["encounter_id"], "outcome": result.get("outcome")}, _state.progress())
				if not quest["changed"]:
					return {"error": "result_apply_failed"}
			if _lynx_enabled:
				var prepared: Dictionary = growth_domain.prepare_battle_return(_growth, _growth_catalog,
					_battle.catalog, _battle.start, _battle.lynx["context"], _battle.lynx["recipients"], result,
					_battle.loot_context if _equipment_enabled else null, _equipment_enabled)
				if prepared["error"] != null:
					return {"error": "result_apply_failed", "message": prepared["error"]["message"]}
				var applied := {"growth": prepared["state"], "equipment_drops": prepared.get("equipment_drops", {})}
				if not quest.is_empty():
					applied["quest"] = quest
				return applied
			var party := Party.apply_result(_party, _catalog, result)
			return {"error": "result_apply_failed"} if party.is_empty() else {"party": party}
		"retry":
			var data := _battle.start.duplicate(true)
			data["attempt"] += 1
			var catalog := _battle.catalog if _lynx_enabled else _catalog
			var prepared := BattleAttempt.prepare(data, catalog, _battle.seed, _battle.lynx,
				lynx_session_factory, battle_scene_factory, _battle.loot_context)
			if prepared["error"] != null:
				return {"error": "retry_failed", "message": prepared["error"]["message"]}
			return {"attempt": prepared["attempt"]}
		"return_to_town":
			return _restore_transition(_trial.return_to_town(_battle_number))
		"load_checkpoint":
			if _trial != null:
				return _restore_transition(_trial.restore_checkpoint(_battle_number))
			if _checkpoint.is_empty():
				return {"error": "checkpoint_unavailable"}
			var spawn: Variant = _checkpoint.get("spawn")
			var state := State.restore(_world, _checkpoint.get("progress"), spawn) as State
			if state == null:
				return {"error": "checkpoint_restore_failed"}
			if _lynx_enabled:
				var checked: Dictionary = growth_domain.validate_state(_checkpoint.get("growth"), _growth_catalog, _catalog)
				if checked["error"] != null:
					return {"error": "checkpoint_restore_failed", "message": checked["error"]["message"]}
				return {"state": state, "growth": checked["state"], "spawn": spawn}
			var party: Variant = _checkpoint.get("party")
			if not Party.valid_checkpoint(party, _catalog):
				return {"error": "checkpoint_restore_failed"}
			return {"state": state, "party": party.duplicate(true), "spawn": spawn}
	return {"error": "invalid_exit_action"}


func _valid_return(location: Dictionary) -> bool:
	if not location.get("map_id") is String or location["map_id"] != _state.map_id \
			or not location.get("position") is Vector2:
		return false
	var position: Vector2 = location["position"]
	var rows: Array = _map["layout"]
	var bounds := Rect2(Vector2.ZERO, Vector2(rows[0].length(), rows.size()) * Data.TILE_SIZE)
	if not position.is_finite() or not bounds.has_point(position):
		return false
	var cell := Vector2i(position / Data.TILE_SIZE)
	return not _map["tiles"][rows[cell.y][cell.x]]["solid"]


func _complete_exit(action: String, transition: Dictionary) -> void:
	var old_scene := _battle.scene
	_battle = null
	_battle_layer.remove_child(old_scene)
	old_scene.queue_free()
	match action:
		"retry":
			_show_battle(transition["attempt"])
		"return":
			if transition.has("quest"):
				_refresh_map_events()
			_return_to_exploration(transition["return"])
			if _equipment_enabled:
				_show_equipment_drops(transition["equipment_drops"])
			_commit_exploration(transition.has("quest"))
		"load_checkpoint":
			if _trial != null:
				_trial.pending_saves.clear()
				_apply_restore(transition["candidate"])
			else:
				_load_region(transition["spawn"])
			_hud.show_notice("Checkpoint restored.")
		"return_to_town":
			_apply_restore(transition["candidate"])
			_hud.show_notice("Party fully restored in Ashford.")
	_exit_busy = false


func _return_to_exploration(location: Dictionary) -> void:
	_place_player(location["position"])
	_reset_encounters(float(_world["return_grace"]))
	_resume_exploration()


func _reset_encounters(grace: float) -> void:
	var table: Dictionary = _map["random"]
	if _demo_enabled and _battle_number == 0 and _state.map_id == "reedmarch":
		table = table.merged({"chance": 1.0, "ids": ["mire_fox"]}, true)
	_meter.reset(table, grace)


func _show_equipment_drops(drops: Dictionary) -> void:
	var definitions: Dictionary = _growth_catalog["equipment"]["definitions"]
	var labels := PackedStringArray()
	for item: Dictionary in drops.values():
		labels.append(definitions[item["definition_id"]]["label"])
	_hud.show_equipment_notice(labels)


func _place_player(position: Vector2) -> void:
	if _exploration_art_enabled:
		_player_art.rest()
	_player.position = position
	_player.velocity = Vector2.ZERO
	_camera.reset_smoothing()
	_camera.force_update_scroll()


func _resume_exploration() -> void:
	_await_release = _movement_held()
	_mode = Mode.EXPLORE
	_hud.dismiss()
	_hud.show()
	_growth_button.visible = _lynx_enabled and not _growth.is_empty()
	if _trial != null:
		_hud.show_save_controls(not _save_busy)
		_show_objective()
	_refresh_position()


func _movement_held() -> bool:
	for action in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			return true
	return false


func _cell_center(cell: Array) -> Vector2:
	return (Vector2(float(cell[0]), float(cell[1])) + Vector2(0.5, 0.5)) * Data.TILE_SIZE


func _hide_exploration_actions() -> void:
	if _exploration_art_enabled:
		_player_art.rest()
	_growth_button.hide()
	_hud.show_save_controls(false)


func _mara_event() -> String:
	if _trial == null or _dialogue["id"] != "ashford_guide":
		return ""
	match _trial.stage:
		Story.NOT_STARTED: return "accept"
		Story.DEFEATED: return "report"
	return ""


func _enter_mine(event: Dictionary) -> void:
	var quest := Story.transition(_trial.stage,
		{"kind": "enter_mine", "event_id": event["id"]}, _state.progress())
	if not quest["changed"]:
		_hud.show_notice("Speak to Mara before entering the mine.")
		return
	var arrival: Dictionary = quest["arrival"]
	var arrived := State.restore(_world, arrival["progress"], arrival["spawn_id"]) as State
	if arrived != null:
		_state = arrived
		_load_region(arrival["spawn_id"])
		_commit_quest(quest)


func _commit_quest(quest: Dictionary) -> void:
	if quest["changed"]:
		_trial.stage = quest["quest_stage"]
		_show_objective()
		_commit_exploration(quest["autosave_requested"])


func _show_objective() -> void:
	var current := StoryText.for_progress(_trial.text, _trial.stage, _state.progress())
	_hud.show_objective(current["objective"])


func _commit_exploration(autosave: bool = false) -> void:
	if _trial == null:
		return
	var captured := _trial.commit(_state, _growth, _battle_number)
	if captured["status"] != "ok":
		_hud.show_save_result("Progress", captured)
	elif autosave:
		_save_slot("auto", false, true)


func _open_save_menu() -> void:
	if _mode != Mode.EXPLORE or _save_busy:
		return
	_mode = Mode.SAVE_MENU
	_player.velocity = Vector2.ZERO
	_hide_exploration_actions()
	_hud.show_save_menu(_trial.pending_saves)


func _save_slot(slot: String, retry: bool, autosave: bool = false) -> void:
	if _save_busy or (_mode != Mode.EXPLORE if autosave else _mode != Mode.SAVE_MENU):
		return
	_save_busy = true
	var label := "Autosave" if slot == "auto" else "Manual save"
	_hud.show_save_progress(label)
	var written := await _trial.save(slot, retry)
	_save_busy = false
	_hud.show_save_result(label, written)
	if _mode == Mode.SAVE_MENU:
		_hud.show_save_menu(_trial.pending_saves)
	else:
		_await_release = true


func _load_slot(slot: String, to_town: bool) -> void:
	if _mode != Mode.SAVE_MENU or _save_busy:
		return
	_save_busy = true
	var label := "Manual load" if slot == "manual" else "Autosave load"
	_hud.show_save_progress(label)
	var loaded := await _trial.load_slot(slot, _battle_number, to_town)
	_save_busy = false
	if loaded["status"] in ["ok", "recovered"]:
		_apply_restore(loaded["candidate"])
	_hud.show_save_result(label, loaded)
	if _mode == Mode.SAVE_MENU:
		_hud.show_save_menu(_trial.pending_saves)


func _return_to_town() -> void:
	if _mode != Mode.EXPLORE or _save_busy:
		return
	var restored := _trial.return_to_town(_battle_number)
	if restored["status"] == "ok":
		_apply_restore(restored["candidate"])
		_hud.show_notice("Party fully restored in Ashford.")
	else:
		_hud.show_save_result("Town return", restored)


func _restore_transition(restored: Dictionary) -> Dictionary:
	if restored["status"] != "ok":
		return {"error": "checkpoint_restore_failed"}
	return restored


func _apply_restore(candidate: Dictionary) -> void:
	_state = candidate["state"]
	_growth = candidate["growth"]
	_trial.stage = candidate["quest_stage"]
	_battle_number = candidate["encounter_number"]
	_load_region(candidate["spawn_id"])
	_await_release = candidate["await_movement_release"]
	_commit_exploration()
