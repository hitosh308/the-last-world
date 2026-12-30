extends Node
## Observations and the native contract test seed for Playwright. Installed only in the staged project.

const Launch := preload("res://src/game/vsl/launch.gd")
const Flow := preload("res://src/game/vsl/ui/start_save/flow.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const BattleView := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")

var _window: JavaScriptObject
var _callback: JavaScriptObject
var _motion_callback: JavaScriptObject
var _proto_route_callback: JavaScriptObject


func _ready() -> void:
	if OS.has_feature("web"):
		_window = JavaScriptBridge.get_interface("window")
		_callback = JavaScriptBridge.create_callback(_observe)
		_window.vslContractObserve = _callback
		_motion_callback = JavaScriptBridge.create_callback(_observe_motion)
		_window.vslContractObserveMotion = _motion_callback
		_proto_route_callback = JavaScriptBridge.create_callback(_prepare_proto_route)
		_window.protoVerificationRoute = _proto_route_callback
		get_tree().scene_changed.connect(_seed_battle)


func _seed_battle() -> void:
	var game := get_tree().current_scene as Launch
	# Match launch_integration.gd. Manual play of the verification build keeps its normal RNG.
	if game == null or game.startup_error != null:
		return
	if _window.vslPublisherCapture == true and game._publisher.visible:
		# Hold a real rendered frame for pixel comparisons without racing the fade.
		# The timed browser checks use a separate load without this setting.
		var start := Time.get_ticks_msec()
		game._publisher.set_process(false)
		game._publisher._advance(start)
		game._publisher._advance(start + Launch.Publisher.FADE_IN_MS)
	if _window.vslContractSeed == 17:
		game._runner._rng.seed = 17
	if game._astera and _window.vslAsteraRetry == true:
		# Inject a missing pose binding in the first presenter only. Launch's real
		# retry handler creates the replacement and receives the original step again.
		game._presentation._replacements.erase("astera_cue_abduction_east")
	if game._astera and _window.vslAsteraChapter == true:
		game._flow.run_ready.connect(func(restored: bool) -> void:
			if restored:
				game._controller._roll = func() -> float: return 0.99999)


func _observe(_args: Array) -> void:
	_window.vslContractFrame = JSON.stringify(_frame())


func _prepare_proto_route(args: Array) -> void:
	var game := get_tree().current_scene
	if game == null or game.scene_file_path != "res://scenes/exploration.tscn":
		_window.protoVerificationResult = JSON.stringify({"ready": false, "reason": "wrong scene"})
		return
	if game._mode != game.Mode.EXPLORE or game._meter == null:
		_window.protoVerificationResult = JSON.stringify({"ready": false, "mode": game._mode})
		return
	var values: Variant = JSON.parse_string(args[0]) if args.size() == 1 and args[0] is String else null
	if not values is Dictionary or not values.get("roll") is float or not values.get("seed") is float:
		_window.protoVerificationResult = JSON.stringify({"ready": false, "args": args.size()})
		return
	var encounter_roll: float = values["roll"]
	# After one scripted encounter, further distance checks fail until the next case.
	var rolls: Array[float] = []
	if encounter_roll >= 0.0:
		rolls.append(0.0)
		rolls.append(encounter_roll)
	game._meter._roll = func() -> float: return 1.0 if rolls.is_empty() else rolls.pop_front()
	game._battle_seeds.seed = int(values["seed"])
	_window.protoVerificationResult = JSON.stringify({"ready": true})


func _observe_motion(_args: Array) -> void:
	var game := get_tree().current_scene as Launch
	if game == null or game.host == null:
		return
	var location: Dictionary = game.host.snapshot().get("location", {})
	_window.vslContractMotion = JSON.stringify([location.get("position_cell", []), game.host.locked()])


func _frame() -> Dictionary:
	var scene := get_tree().current_scene
	if scene == null:
		return {}
	var buttons: Array[Dictionary] = []
	_buttons(scene, buttons)
	var frame := {"scene": scene.scene_file_path, "buttons": buttons}
	if scene.scene_file_path == "res://scenes/exploration.tscn":
		frame["legacy_ready"] = scene._mode == scene.Mode.EXPLORE
		frame["legacy_trial"] = scene._trial != null
		if scene._battle != null:
			var attempt = scene._battle
			frame["proto_battle"] = {
				"formation": attempt.start["formation_id"], "seed": attempt.seed,
				"attempt": attempt.start["attempt"], "party": attempt.start["party"],
				"actor": attempt.session.get_snapshot()["actor_id"],
			}
	if scene is not Launch:
		return frame

	var game: Launch = scene
	var surface := game._surface
	var top := game._flow.navigation.top()
	var near: String = game._exploration._target
	var location: Dictionary = game.host.snapshot().get("location", {}) if game.host != null else {}
	var screen_point := []
	if not near.is_empty():
		var cell: Array = game.host.projection()["interaction_targets"][near]["cell"]
		var center: Vector2 = game._world.cell_to_viewport(Vector2(cell[0] + 0.5, cell[1] + 0.5))
		var point := _normalize(center)
		screen_point = [point.x, point.y]
	var title_point := _button_center(top.new_game) if top is Flow.Title else Vector2.ZERO
	var splash := game._publisher
	if splash.visible:
		buttons.clear()
	var battle := game._battle_scene
	var battle_snapshot: Dictionary = battle._snapshot if is_instance_valid(battle) else {}
	var battle_view := battle.get_node_or_null("View") as BattleView if is_instance_valid(battle) else null
	var battle_art := battle_view.astera_art if battle_view != null else null
	var stage := battle_view._stage if battle_view != null else null
	var driver_caption := stage.illustrated_caption("pile_driver", stage._units["pile_driver"], true) \
		if stage != null and stage._units.has("pile_driver") else {}
	var battle_request: Variant = battle_snapshot.get("request")
	var state := game.host.snapshot() if game.host != null else {}
	var projection := game.host.projection() if not state.is_empty() else {}
	var astera_presentation := game._presentation as Launch.AsteraPresentation
	var armor := astera_presentation._armor_demonstration if astera_presentation != null else null
	var return_shot := astera_presentation._return_shot if astera_presentation != null else ""
	var dawn_crew := astera_presentation != null and astera_presentation._dawn_crew_visible
	frame.merge({
		"status": top.status.text if top is Flow.Title or top is Flow.Slots else "",
		"save_preview": _save_preview(top) if top is Flow.Slots else {},
		"ui_width": game._flow.size.x,
		"auto_text": top.auto_status.text if top is Flow.Menu or top is Flow.Slots else "",
		"auto": game._save_ports.autosave_state() if game._save_ports != null else {},
		"location": location.get("map_id", ""),
		"target": near,
		"target_point": screen_point,
		"locked": game.host != null and game.host.locked(),
		"input_ready": game._exploration._world_has_input and not game._exploration._release_required,
		"world_visible": game._world.visible,
		"hud_context": _hud_context(game._world),
		"autosave_notice": _autosave_notice(game._world),
		"lift_shot": game._world._world._lift_shot,
		"bridge_shot": game._world._world._bridge_shot,
		"return_shot": return_shot,
		"staged_map": game._world._world._frame.get("map", {}).get("id", "") if not return_shot.is_empty() else "",
		"staged_feet": game._world._world._location.get("position_cell", []) if not return_shot.is_empty() else [],
		"dawn_crew": game._world._world._frame["placements"]["port_worker"]["cell"] if dawn_crew else [],
		"clinic_illustrated": game._world._astera_floor.is_visible_in_tree() and location.get("map_id") == "astera_clinic",
		"world_tone": game._world._world_surface.self_modulate.to_html(false),
		"rescue_shot": game._world._world._rescue_shot,
		"skiff_departure": game._world._world._skiff_departure(),
		"effect_alpha": surface.effect.modulate.a,
		"minimap": _minimap(game._world, location),
		"opening_page": game._opening._page if is_instance_valid(game._opening) else -1,
		"opening_projection": is_instance_valid(game._opening) and game._opening._backdrop.projection_visible
			and game._opening._backdrop.projection != null,
		"audio_available": game._audio_available,
		"music_playing": game._music.playing,
		"audio_levels": [roundi(game._music.volume_linear * 100), roundi(game._surface.audio.volume_linear * 100)],
		"publisher": {
			"visible": splash.visible,
			"elapsed": (splash._hidden_at if splash._hidden_at >= 0 else Time.get_ticks_msec()) - splash._started_at
			if splash._started_at >= 0 else -1,
		"paused": splash._hidden_at >= 0,
			"logo": splash._logo.texture != null,
			"logo_alpha": splash._logo.modulate.a,
			"alpha": splash.modulate.a,
			"skip": splash._skip_at,
			"title_fade": splash._title_fade_at - splash._started_at if splash._title_fade_at >= 0 else -1,
			"new_game_point": [title_point.x, title_point.y] if top is Flow.Title else [],
		},
		"dialogue": surface.dialogue.body.text,
		"portrait": surface.dialogue.portrait.texture != null,
		"cg": surface.cg.picture.texture != null,
		"cg_playback": surface.cg.playback_active,
		"cg_elapsed": surface.cg.playback_elapsed,
		"cg_phase": surface.cg.motion.phase,
		"cg_receiver_light": surface.cg.motion.receiver_light,
		"cg_can_confirm": surface.cg.accepts_confirmation(),
		"cg_holding_skip": surface.cg._skip_input != null,
		"effect": surface.effect.visible,
		"battle": is_instance_valid(battle),
		"state": state,
		"collision": projection.get("collision", []) if game._astera else [],
		"placements": projection.get("interaction_targets", {}) if game._astera else {},
		"pose": game._world._world._pose.get("target", "") if game._astera else "",
		"harbor_illustrated": game._astera and is_instance_valid(game._world._illustration)
			and game._world._illustration.is_visible_in_tree(),
		"event": str(game._runner._event.get("id", "")) if game._runner != null else "",
		"step": game._runner._step_index if game._runner != null else -1,
		"page": game._presentation._page if surface.dialogue.visible else -1,
		"armor_demo": ("cut" if armor.cut else "both") if is_instance_valid(armor) else "",
		"armor_above_dialogue": is_instance_valid(armor)
			and armor.get_rect().end.y + 20.0 <= surface.dialogue.get_rect().position.y,
		"cue": game._runner._event["steps"][game._runner._step_index].get("cue_id", "")
			if surface.timer.time_left > 0 and game._runner._step_index < game._runner._event.get("steps", []).size() else "",
		"retry_step": is_instance_valid(game._step_prompt),
		"cue_remaining": surface.timer.time_left,
		"cut_visible": game._presentation is Launch.AsteraPresentation
			and is_instance_valid(game._presentation._blackout) and game._presentation._blackout.is_visible_in_tree(),
		"battle_attempt": battle_snapshot.get("attempt", 0),
		"battle_request": battle_request["request_id"] if battle_request is Dictionary else "",
		"battle_actor": battle_snapshot.get("actor_id"),
		"chapter_art": {"kai": battle_art.has_illustrated_unit("astera_kai"),
			"lux": battle_art.has_illustrated_lynx("astera_kai"),
			"rina": battle_art.icon("eden_rina") != null, "quay": battle_art.quay_presentation}
			if battle_art != null else {},
		"battle_units": battle_snapshot.get("units", {}),
		"driver_caption": driver_caption,
		"battle_hp": battle_snapshot.get("units", {}).get("astera_kai", {}).get("hp"),
		"beast_hp": battle_snapshot.get("units", {}).get("enemy_first", {}).get("hp"),
		"battle_feedback": _battle_feedback(battle) if is_instance_valid(battle) else {},
		"focused_control": str(get_viewport().gui_get_focus_owner().name) if get_viewport().gui_get_focus_owner() != null else "",
		"guard": projection.get("placements", {}).get("guard", {}).get("enabled"),
		"goal_blocked": projection["collision"][1][3] if state.get("location", {}).get("map_id") == "lookout" else null,
	})
	return frame


func _minimap(world: Control, location: Dictionary) -> Dictionary:
	var panel: Control = world._minimap
	if panel == null or not panel.is_visible_in_tree():
		return {}
	var bounds := panel.get_global_rect()
	var center := _normalize(bounds.get_center())
	var feet: Array = location["position_cell"]
	var actor_right: Vector2 = world.cell_to_viewport(Vector2(feet[0] + Coordinates.ACTOR / (2.0 * Coordinates.TILE), feet[1]))
	var door: Rect2 = world._world._lab_door_bounds
	var door_right: Vector2 = world.cell_to_viewport(door.end / Coordinates.TILE)
	return {
		"status": panel.displayed["status"],
		"map": panel.displayed["scope"]["mapId"],
		"summary": panel.displayed["summary"],
		"guide": panel.displayed["instruction"],
		"markers": panel.displayed["markers"].map(func(marker: Dictionary) -> String: return marker["kind"]),
		"goals": panel.displayed["markers"].filter(func(marker: Dictionary) -> bool: return marker["kind"] == "goal")
			.map(func(marker: Dictionary) -> Array: return [marker["cell"].x, marker["cell"].y]),
		"exits": panel.displayed["markers"].filter(func(marker: Dictionary) -> bool: return marker["kind"] == "exit")
			.map(func(marker: Dictionary) -> Array: return [marker["direction"], marker["state"], marker["guide"]]),
		"within_hud": world._hud.get_global_rect().encloses(bounds),
		"clear_of_actor": actor_right.x <= bounds.position.x,
		"clear_of_lab_door": door.has_area() and door_right.x <= bounds.position.x,
		"center": [center.x, center.y],
		"objective_visible": world._objective_card.is_visible_in_tree(),
	}


func _autosave_notice(world: Control) -> Dictionary:
	var notice: Control = world._save_notice
	if notice == null or not notice.is_visible_in_tree():
		return {}
	var plate: Control = world._minimap if world._minimap_visible() else world._objective_card
	var rect := notice.get_global_rect()
	return {
		"text": world._save_notice_text.text,
		"clear": world._hud.get_global_rect().encloses(rect)
			and not rect.intersects(world._region_card.get_global_rect())
			and not rect.intersects(plate.get_global_rect()),
	}


func _hud_context(world: Control) -> Dictionary:
	if not world._context_card.is_visible_in_tree():
		return {}
	var prompt: Rect2 = world._context_card.get_global_rect()
	return {"text": world._context.text, "is_clear": (
		not prompt.intersects(world._leader_card.get_global_rect())
		and not prompt.intersects(world._menu.get_global_rect()))}


func _save_preview(slots: Flow.Slots) -> Dictionary:
	if not slots._summary.is_visible_in_tree():
		return {}
	var progress := slots._progress.get_global_rect()
	var caption := slots._progress_caption.get_global_rect()
	var clip := slots._summary.get_parent().get_parent() as ScrollContainer
	return {
		"place": slots._place.text,
		"progress": slots._progress.text,
		"generation": slots._generation.text,
		"readable": not slots._progress.text.is_empty()
			and slots._progress.get_line_count() == slots._progress.get_visible_line_count()
			and caption.end.x <= progress.position.x and clip.get_global_rect().encloses(progress),
	}


func _battle_feedback(battle: Control) -> Dictionary:
	var feedback := {}
	for node_name in ["BattleGuide", "CommandAvailability", "BattleInputHelp", "RecoveryDirections", "RecoveryInputHelp"]:
		var label := battle.find_child(node_name, true, false) as Label
		if label == null or not label.is_visible_in_tree():
			continue
		var bounds := label.get_global_rect()
		feedback[node_name] = {
			"text": label.text, "left": bounds.position.x, "right": bounds.end.x,
			"width": bounds.size.x, "minimum_width": label.get_combined_minimum_size().x,
			"lines": label.get_line_count(), "visible_lines": label.get_visible_line_count(),
		}
	return feedback


func _buttons(node: Node, result: Array[Dictionary]) -> void:
	if node is Button and node.is_visible_in_tree() and node.can_process() and not node.disabled:
		var center := _button_center(node)
		result.append({"id": str(node.name), "text": node.text, "x": center.x, "y": center.y})
	for child in node.get_children():
		_buttons(child, result)


func _button_center(button: Button) -> Vector2:
	return _normalize(button.get_global_transform_with_canvas() * (button.size / 2.0))


func _normalize(viewport_point: Vector2) -> Vector2:
	# Apply the viewport stretch and letterboxing to obtain canvas-relative pointer coordinates.
	var window_size := Vector2(DisplayServer.window_get_size())
	return get_viewport().get_final_transform() * viewport_point / window_size
