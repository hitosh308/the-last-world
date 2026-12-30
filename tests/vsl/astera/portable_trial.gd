extends SceneTree
## Cold resume against the downloaded release PCK, with no source project mounted.

const Launch := preload("res://src/game/vsl/launch.gd")
const BattleView := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const CASES := {
	"dawn": {"node": "vs_s03_complete", "checkpoint": "astera_g1_dawn", "generation": "2",
		"progress": "丘道"},
	"m01": {"node": "vs_s04_m01_pending", "checkpoint": "eden_iron_approach", "generation": "5",
		"progress": "鉄の獣に挑む", "units": ["astera_kai", "iron_beast", "feed_pipe", "eden_rina"]},
	"b01": {"node": "vs_s07_b01_pending", "checkpoint": "novapolis_captain_approach", "generation": "9",
		"progress": "隊長に挑む", "units": ["astera_kai", "pile_driver", "outer_clasp", "eden_rina", "novapolis_gald"]},
	"ending": {"node": "vs_s07_complete", "checkpoint": "novapolis_departure", "generation": "11",
		"progress": "第1章「二つの鐘」終了"},
}
const SLOT := "user://vsl/auto.json"
const ENDING_REWARDS := ["fixed:astera_quay_beast", "fixed:eden_iron_battle",
	"fixed:novapolis_captain_battle", "eden_workwear_supplies"]


func _initialize() -> void:
	_replay.call_deferred()


func _replay() -> void:
	var route := OS.get_environment("VSL_TRIAL_ROUTE")
	var seed := OS.get_environment("VSL_TRIAL_SEED")
	var bytes := FileAccess.get_file_as_bytes(seed) if seed.is_absolute_path() else PackedByteArray()
	if not CASES.has(route) or bytes.is_empty() or not _stage_seed(bytes):
		_fail(route, "Expected a known trial case, a nonempty seed and an empty isolated profile")
		return
	if change_scene_to_file("res://scenes/exploration.tscn") != OK:
		_fail(route, "Cannot start the release scene")
		return

	var entry: Dictionary = CASES[route]
	var limit := Time.get_ticks_msec() + 20000
	var resume_started := false
	var slot_loaded := false
	var interaction_started := false
	while Time.get_ticks_msec() < limit:
		await process_frame
		var game := current_scene as Launch
		if game == null:
			continue
		if game.startup_error != null:
			_fail(route, str(game.startup_error))
			return
		var top := game._flow.navigation.top()
		if not resume_started and top is Launch.Flow.Title and not top.resume.disabled and not game._publisher.visible:
			resume_started = true
			top.resume.pressed.emit()
		elif not slot_loaded and top is Launch.Flow.Slots and not top.action.disabled:
			if not _preview_matches(top, entry):
				_fail(route, "Save preview progress or generation is wrong")
				return
			slot_loaded = true
			top.action.pressed.emit()
		elif slot_loaded and game._playing and not interaction_started and not game.host.locked():
			var state: Dictionary = game.host.snapshot()
			if state["scenario_node_id"] != entry["node"] or state["checkpoint_id"] != entry["checkpoint"]:
				_fail(route, "Resumed at the wrong checkpoint")
				return
			if route == "dawn":
				var panel: Control = game._world._minimap
				if panel.is_visible_in_tree() and panel.displayed.get("instruction") == "南西の丘道から観測所へ":
					_pass(route, seed, bytes)
					return
				continue
			if route == "ending":
				var ending_valid := await _check_ending(game, state)
				if ending_valid:
					_pass(route, seed, bytes)
				else:
					_fail(route, "Chapter ending, earned rewards or B01 completion was not preserved")
				return
			_interact(game)
			interaction_started = game.host.locked()
		if interaction_started and game._surface.dialogue.visible:
			game._surface.action_requested.emit("ui_accept")
		if interaction_started and is_instance_valid(game._battle_scene):
			var state: Dictionary = game._battle_scene._snapshot
			var view := game._battle_scene.get_node_or_null("View") as BattleView
			if (state.get("units", {}).has_all(entry["units"]) and view != null and view.astera_art != null
					and view.astera_art.has_illustrated_unit("astera_kai")
					and view.astera_art.has_illustrated_lynx("astera_kai") and not view.astera_art.quay_presentation):
				_pass(route, seed, bytes)
				return
	_fail(route, "Timed out waiting for title, load, exploration or battle")


func _stage_seed(bytes: PackedByteArray) -> bool:
	var profile := OS.get_environment("VSL_TEST_PROFILE")
	if not profile.is_absolute_path():
		return false
	profile = profile.replace("\\", "/").simplify_path().trim_suffix("/") + "/"
	var data_home := ProjectSettings.globalize_path("user://").replace("\\", "/").simplify_path()
	if OS.get_name() == "Windows":
		profile = profile.to_lower()
		data_home = data_home.to_lower()
	if not data_home.begins_with(profile) or FileAccess.file_exists(SLOT):
		return false
	if DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://vsl")) != OK:
		return false
	var file := FileAccess.open(SLOT, FileAccess.WRITE)
	if file == null:
		return false
	var stored := file.store_buffer(bytes)
	file.close()
	return stored


func _preview_matches(top: Launch.Flow.Slots, entry: Dictionary) -> bool:
	var progress := top.get("_progress") as Label
	var generation := top.get("_generation") as Label
	return (progress != null and progress.is_visible_in_tree() and progress.text.contains(entry["progress"])
		and generation != null and generation.is_visible_in_tree() and generation.text == entry["generation"])


func _interact(game: Launch) -> void:
	game._controller.tick(Vector2i.ZERO, 0.0, false)
	game._controller.tick(Vector2i.ZERO, 0.0, true)
	game._controller.tick(Vector2i.ZERO, 0.0, false)


func _check_ending(game: Launch, state: Dictionary) -> bool:
	if not state["claimed_reward_ids"].has_all(ENDING_REWARDS) or state["location"]["map_id"] != "novapolis_seawall":
		return false
	# Approach the previous B01 contact with the reloaded chapter state.
	var approach: Dictionary = state["location"].merged({"position_cell": [11.5, 4.5]}, true)
	if game.host.move(approach, game.host.map_entry_token())["error"] != null:
		return false
	_interact(game)
	for _frame in 4:
		await process_frame
	var after: Dictionary = game.host.snapshot()
	return (not game.host.locked() and not is_instance_valid(game._battle_scene)
		and after["scenario_node_id"] == state["scenario_node_id"]
		and after["claimed_reward_ids"] == state["claimed_reward_ids"] and after["growth"] == state["growth"])


func _pass(route: String, seed: String, bytes: PackedByteArray) -> void:
	if FileAccess.get_file_as_bytes(seed) != bytes or FileAccess.get_file_as_bytes(SLOT) != bytes:
		_fail(route, "Resuming changed the original seed or the active autosave")
		return
	print("PASS portable trial: " + route)
	quit(0)


func _fail(route: String, reason: String) -> void:
	printerr("FAIL portable trial %s: %s" % [route, reason])
	quit(1)
