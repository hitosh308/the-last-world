extends "res://tests/vsl/battle/run.gd"
## Walk the shipped 02 map/event tables with real controller, runner and battle ports.
## Only the source-dependent catalogs, presentation and checkpoints are fixtures.

const Controller := preload("res://src/game/vsl/exploration_controller.gd")
const Runner := preload("res://src/game/vsl/astera_event_runner.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Canvas := preload("res://src/view/vsl/ui/exploration/world_canvas.gd")
const Saves := preload("res://src/data/vsl/save_service.gd")
const AsteraPresentation := preload("res://src/game/vsl/ui/exploration/astera_presentation.gd")
const AsteraNavigation := preload("res://src/game/vsl/ui/exploration/astera_navigation.gd")
const Field := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const Surface := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const Session := preload("res://src/domain/battle/battle_session.gd")
const HARBOR := "astera_harbor"
const ALLEY := "astera_backstreet"
const FIXED := "astera_black_beast"
const TRIAL_DIR_ARG := "--trial-dir="
const TRIAL_FILES := ["dawn.json", "m01.json", "b01.json", "ending.json", "chapter-balance.json"]
const BALANCE_SEEDS := 24
const BALANCE_POLICIES := ["part_first", "core_first", "attack_only"]
const VICTORY_KEY := "fixed:astera_quay_beast"
const CARDINALS := [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]


class Route extends RefCounted:
	var host: Host
	var runner: Runner
	var controller: Controller
	var party: Party
	var presentation := Mocks.Presentation.new()
	var saves: Saves
	var battle_starts := []
	var failures := []
	var writes := []
	var encounter_rolls := 0
	var encounter_values: Array[float] = []
	var encounter_default := 0.0

	func roll() -> float:
		encounter_rolls += 1
		return encounter_default if encounter_values.is_empty() else encounter_values.pop_front()


var _trial_dir := ""
var _balance_rows: Array[Dictionary] = []


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args[0] == "--g1":
		if not _prepare_trial_dir(args):
			quit(1)
			return
		await _check_g1()
		if not _trial_dir.is_empty():
			_write_trial_evidence()
		await process_frame
		print("ASTERA G1: %d passed, %d failed" % [_passed, _failed])
		quit(1 if _failed else 0)
		return
	if args.size() != 2:
		printerr("Expected the route and boundary fixture manifest paths.")
		quit(1)
		return
	for i in range(args.size()):
		var loaded := Loader.load(args[i])
		_check(loaded["error"] == null, "ContentLoader validates fixture %d: %s" % [i, loaded["error"]])
		if loaded["error"] != null:
			continue
		if i == 0:
			_check_map_data(loaded["bundle"])
		await _playthrough(loaded["bundle"], i == 1)
	await process_frame
	print("ASTERA 02: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _prepare_trial_dir(args: PackedStringArray) -> bool:
	if args.size() == 1:
		return true
	if args.size() != 2 or not args[1].begins_with(TRIAL_DIR_ARG):
		printerr("Use --g1 [--trial-dir=<new absolute directory>].")
		return false
	var path := args[1].trim_prefix(TRIAL_DIR_ARG)
	if not path.is_absolute_path() or DirAccess.dir_exists_absolute(path) or FileAccess.file_exists(path):
		printerr("Trial evidence needs a new absolute directory: ", path)
		return false
	var error := DirAccess.make_dir_absolute(path)
	if error != OK:
		printerr("Cannot create trial evidence directory: ", error_string(error))
		return false
	_trial_dir = path
	return true


func _capture_trial_slot(name: String, loaded: Dictionary, node: String, generation: int) -> void:
	if _trial_dir.is_empty():
		return
	var ready: bool = (loaded["status"] == "ok" and loaded["generation"] == generation
		and loaded["candidate"]["scenario_node_id"] == node)
	_check(ready, "Trial save is readable at %s generation %d" % [name, generation])
	if not ready:
		return
	var bytes := FileAccess.get_file_as_bytes("user://vsl/auto.json")
	_check(not bytes.is_empty() and _write_trial_file(name + ".json", bytes), "Capture trial save " + name)


func _write_trial_file(name: String, bytes: PackedByteArray) -> bool:
	var path := _trial_dir.path_join(name)
	if FileAccess.file_exists(path):
		return false
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	var stored := file.store_buffer(bytes)
	file.close()
	return stored and FileAccess.get_file_as_bytes(path) == bytes


func _write_trial_evidence() -> void:
	var expected := 2 * BALANCE_POLICIES.size() * BALANCE_SEEDS
	_check(_balance_rows.size() == expected, "Chapter balance records %d scheduled battles" % expected)
	if _failed != 0:
		return
	var report := {"schema_version": 1, "kind": "independent_boss_simulations",
		"source": "official_route_live_battle_starts", "runs": _balance_rows}
	_check(_write_trial_file("chapter-balance.json", (JSON.stringify(report, "  ") + "\n").to_utf8_buffer()),
		"Write the chapter balance report")
	for name: String in TRIAL_FILES:
		_check(FileAccess.file_exists(_trial_dir.path_join(name)), "Trial evidence includes " + name)


func _check_map_data(bundle: Dictionary) -> void:
	var tables: Dictionary = bundle["tables"]
	var battle_steps := []
	for event: Dictionary in tables["events"].values():
		for step: Dictionary in event["steps"]:
			if step["kind"] == "battle":
				battle_steps.append(step["encounter_id"])
	_check(tables["encounter_tables"].is_empty() and tables["encounters"].keys() == [FIXED]
		and battle_steps == [FIXED], "Zero random encounters; exactly one fixed encounter and step")
	var map: Dictionary = tables["maps"][HARBOR]
	var gates: Array = map["placements"].filter(func(placement: Dictionary) -> bool:
		return placement["id"] in ["bakery_alley", "upper_alley_door"])
	_check(gates.size() == 2 and gates.all(func(gate: Dictionary) -> bool:
		return gate["kind"] == "object" and gate["asset_id"] in [
			"astera_object_gate_left_open", "astera_object_gate_right_open"]),
		"Both alley approaches reuse visible gates")
	var guidance_cells := []
	for id: String in Canvas.GUIDANCE_LIGHTS:
		var placement: Dictionary = map["placements"].filter(func(record: Dictionary) -> bool:
			return record["id"] == id).front()
		guidance_cells.append(Data.cell_key(placement["cell"]))
	_check(guidance_cells == [Vector2i(30, 16), Vector2i(27, 17), Vector2i(24, 17)],
		"The lighthouse cue lights the offshore, middle, then near-shore anchors")
	var shore: Array = map["terrain_layers"][1]["tiles"]
	var cliff: Array = map["terrain_layers"][2]["tiles"]
	var stairs: Array = map["terrain_layers"][3]["tiles"]
	var matches := true
	var wall_cells := true
	for y in range(shore.size()):
		for x in range(shore[y].size()):
			var mask := _shore_mask(shore[y][x])
			matches = matches and mask not in [6, 9]
			if x + 1 < shore[y].size():
				matches = matches and ((mask & 10) >> 1) == (_shore_mask(shore[y][x + 1]) & 5)
			if y + 1 < shore.size():
				matches = matches and ((mask & 12) >> 2) == (_shore_mask(shore[y + 1][x]) & 3)
			if mask != 15 or cliff[y][x] != null:
				wall_cells = wall_cells and map["collision"][y][x]
			if cliff[y][x] != null:
				wall_cells = wall_cells and cliff[y][x] == "mask_03" and mask == 15
				wall_cells = wall_cells and _shore_mask(shore[y - 1][x]) == 15 and _shore_mask(shore[y + 1][x]) == 15
	_check(matches and wall_cells, "Shore corner masks agree along adjacent edges; water and cliff faces block")
	for x in [16, 17]:
		_check([stairs[4][x], stairs[5][x], stairs[6][x]] == ["top_landing", "tread", "bottom_landing"]
			and cliff[5][x] == null and not map["collision"][5][x], "Stair joins the two elevations at x=%d" % x)
	_check(Coordinates.SIZE == Vector2i(480, 270) and Coordinates.TILE == 24 and Coordinates.ACTOR == 48,
		"H2 raster, terrain tile and actor cell use the existing dimensions")
	for id in ["astera_actor_kai", "astera_actor_lux", "astera_npc_mina", "astera_npc_npc_child_red",
			"astera_pose_kai_carry_rescue_r2", "astera_pose_soldier_abduction_r2"]:
		_check(tables["assets"][id]["frames"].all(func(frame: Dictionary) -> bool:
			return Vector2i(frame["rect_px"][2], frame["rect_px"][3]) == Vector2i(48, 48) \
				and Data.cell_key(frame["anchor_px"]) == Vector2i(24, 40)),
			"Approved 48 px frame and ground anchor: " + id)
	_check(Canvas._feet_order({"id": "player", "feet": Vector2(4.5, 7.5)},
			{"id": "bakery", "feet": Vector2(4.5, 8.5)})
		and Canvas._feet_order({"id": "bakery", "feet": Vector2(4.5, 8.5)},
			{"id": "player", "feet": Vector2(4.5, 9.5)}),
		"Building and actor sort by feet on both sides of the placement")


static func _shore_mask(frame: Variant) -> int:
	return 15 if frame == null else int(frame.trim_prefix("mask_"))


func _new_route(bundle: Dictionary) -> Route:
	var rig := Route.new()
	var world := World.new()
	rig.host = Host.new(bundle, world)
	var party := Party.new(rig.host, bundle)
	rig.party = party
	var initial := rig.host.initialize(party)
	_check(initial["error"] == null, "Initialize real party and run: %s" % [initial["error"]])
	if initial["error"] != null:
		return null
	rig.saves = Saves.new(bundle, rig.host)
	rig.runner = Runner.new(rig.host, bundle, party, rig.presentation, Port.new(rig.host, bundle), rig.saves, world)
	# Capture the arrays directly to avoid signal closures retaining the whole rig.
	rig.runner.battle_started.connect(_record_battle.bind(rig.battle_starts))
	rig.runner.step_failed.connect(rig.failures.append)
	rig.runner.save_finished.connect(rig.writes.append)
	rig.controller = Controller.new()
	rig.controller.automatic_input = false
	rig.controller.configure(rig.host, rig.runner, bundle, false, rig.roll)
	root.add_child(rig.controller)
	rig.controller.tick(Vector2i.ZERO, 0.0, false)
	return rig


static func _record_battle(request: Dictionary, attempt: Dictionary, list: Array) -> void:
	list.append({"request": request, "battle": attempt["battle"]})


func _playthrough(bundle: Dictionary, boundaries: bool) -> void:
	var rig := _new_route(bundle)
	if rig == null:
		return
	if boundaries:
		var blank := await rig.saves.load("auto")
		rig.runner.configure_autosave("auto", blank["expected"], rig.saves.reconcile)
	if _check_opening_and_morning(rig) and _reach_evacuation(rig, boundaries):
		rig.runner.remember_recovery(rig.host.snapshot())
		if _check_fixed(rig, boundaries) and _finish_route(rig):
			_check(rig.encounter_rolls == 0 and rig.battle_starts.size() == (3 if boundaries else 1),
				"No random encounter rolls; fixed counts match the route and explicit retries")
			var prologue: Array = bundle["tables"]["events"].keys().filter(func(id: String) -> bool:
				return id.substr(0, 6) in ["vs_s00", "vs_s01", "vs_s02", "vs_s03"])
			var completed: Dictionary = rig.host.snapshot()["completed_event_ids"]
			_check(completed.has_all(prologue) and completed.size() == prologue.size(),
				"Reach dawn with every prologue event completed")
			if boundaries:
				await _check_resume(rig, bundle)
			else:
				_check(rig.writes.is_empty() and rig.saves.capture_manual()["status"] == "save_unavailable",
					"Route contains no approved saves or autosaves")
	rig.controller.free()


func _check_opening_and_morning(rig: Route) -> bool:
	var window: Dictionary = rig.host.projection()["interaction_targets"]["fogged_window"]
	_check(window["kind"] == "object" and window["asset_id"] == "astera_opening_fogged_window"
		and Data.cell_key(window["cell"]) == Vector2i(3, 2), "Opening window is drawn at its existing interaction cell")
	_press_at(rig, Vector2i(11, 6))
	_check(not rig.host.locked() and not World.walkable(rig.host.projection(), Vector2i(11, 5)),
		"Out-of-order door interaction leaves the exit closed")
	if not _event(rig, Vector2i(3, 3), "vs_s00_window"):
		return false
	_check(rig.host.projection()["placements"]["receiver"]["asset_id"] == "astera_opening_receiver_on",
		"Receiver switches to the approved lit asset")
	return (_event(rig, Vector2i(11, 6), "vs_s00_receiver_and_knock")
		and _contact(rig, Vector2i(11, 5), "vs_s00_to_bakery")
		and _event(rig, Vector2i(4, 9), "vs_s01_bakery")
		and _event(rig, Vector2i(8, 9), "vs_s01_mina")
		and _event(rig, Vector2i(2, 10), "vs_s01_enter_alley")
		and _event(rig, Vector2i(16, 3), "vs_s01_leave_alley")
		and _event(rig, Vector2i(19, 4), "vs_s01_lighthouse")
		and _event(rig, Vector2i(21, 4), "vs_s01_terminal")
		and _event(rig, Vector2i(21, 15), "vs_s01_sightseeing_boat"))


func _reach_evacuation(rig: Route, boundaries: bool, official := false) -> bool:
	var before := rig.host.projection()
	_check(not before["placements"]["astera_quay_beast"]["enabled"]
		and not before["placements"]["upper_alley"]["enabled"], "Combat and alley return are initially unavailable")
	if not _event(rig, Vector2i(24, 15), "vs_s02_black_ship"):
		return false
	_check(_cell(rig) == Vector2i(19, 4), "The ship sequence arrives at the existing emergency lever landing")
	if not _event(rig, Vector2i(19, 4), "vs_s02_cut_guidance") or not _event(rig, Vector2i(11, 11), "vs_s02_evacuation"):
		return false
	var frame := rig.host.projection()
	_check(not World.walkable(frame, Vector2i(16, 5)) and not World.walkable(frame, Vector2i(17, 5))
		and frame["placements"]["stair_rail"]["enabled"], "Emergency closure projects both stair collision and rail")
	if not _walk(rig, Vector2i(16, 6)):
		return false
	rig.controller.tick(Vector2i.UP, 4.0, false)
	_check(_cell(rig) == Vector2i(16, 6), "Swept movement stops at a closed stair")
	if official:
		_check(rig.writes.size() == 1 and rig.writes[0]["status"] == "saved"
			and rig.host.snapshot()["checkpoint_id"] == "astera_g1_evacuation", "G1 evacuation autosave is eligible")
	else:
		_check(rig.writes.is_empty() and rig.host.snapshot()["checkpoint_id"] ==
			("fixture_evacuation" if boundaries else "astera_entry"), "Evacuation does not autosave")
	return true


func _check_fixed(rig: Route, boundaries: bool) -> bool:
	if not _press_at(rig, Vector2i(17, 11)):
		return false
	_complete_presentation(rig)
	var before := rig.host.snapshot()
	if not _check_battle_start(rig, 1):
		return false
	var battle: RefCounted = rig.battle_starts.back()["battle"]
	if boundaries:
		_check(_play(battle.session, [], "guard").get("outcome") == "defeat", "Guarding loses the fixture fight")
		var source: Control = battle.scene
		_check(rig.runner.battle_exit(_exit(battle, "retry", 1), source)["error"] == null
			and rig.host.snapshot() == before, "Defeat retry keeps exploration, ledgers and vitals unchanged")
		if not _check_battle_start(rig, 2):
			return false
		var retry: RefCounted = rig.battle_starts.back()["battle"]
		_check(retry.start == battle.start.merged({"attempt": 2}, true) and retry.seed == battle.seed
			and retry.loot_context == battle.loot_context, "Retry preserves battle identity, party and both seeds")
		_check(rig.runner.battle_exit(_exit(battle, "retry", 2), source)["error"] != null,
			"Reject old battle screen after retry")
		_check(_play(retry.session, [], "guard").get("outcome") == "defeat", "Retried fixture fight reaches defeat")
		_check(rig.runner.battle_exit(_exit(retry, "load_checkpoint", 1), retry.scene)["error"] == null
			and _cell(rig) == Vector2i(10, 12) and not rig.host.locked()
			and rig.host.snapshot()["claimed_reward_ids"].is_empty(), "Defeat restores the fixture recovery point without rewards")
		if not _press_at(rig, Vector2i(17, 11)):
			return false
		_complete_presentation(rig)
		if not _check_battle_start(rig, 3):
			return false
		battle = rig.battle_starts.back()["battle"]
		before = rig.host.snapshot()
	var result := _play(battle.session, [], "attack")
	_check(result.get("outcome") == "victory" and rig.host.snapshot() == before,
		"Battle victory remains staged until the event finishes")
	var source: Control = battle.scene
	var request := _exit(battle, "return", 1)
	_check(rig.runner.battle_exit(request, source)["error"] == null, "Return from the real fixed battle")
	if boundaries:
		if rig.presentation.calls.is_empty():
			_check(false, "Reach the fixture post-battle step")
			return false
		var pending: Dictionary = rig.presentation.calls.back()
		_check(pending["step"].get("dialogue_id") == "fixture_after_battle" and rig.host.snapshot() == before,
			"Battle growth and fixture reward both wait for post-battle presentation")
		rig.presentation.complete(pending["run_token"], pending["step_index"], "failed",
			Data.error("fixture_failure", "after_battle", "Injected presentation failure."))
		_check(rig.failures.size() == 1 and rig.host.locked() and rig.host.snapshot() == before,
			"Post-battle failure leaves the committed state intact")
		_check(rig.runner.battle_exit(request, source)["error"] != null, "Reject duplicate battle return")
		var replacement := Mocks.Presentation.new()
		_check(rig.runner.retry_step(replacement), "Resume at the failed step with a replacement presentation port")
		rig.presentation = replacement
	_complete_presentation(rig)
	var live := rig.host.snapshot()
	_check(live["revision"] == before["revision"] + 1 and live["claimed_reward_ids"].has(VICTORY_KEY)
		and live["growth"]["members"]["astera_kai"]["exp"] == 20
		and live["growth"]["inventory"].get("salve", 0) == (1 if boundaries else 0),
		"Fixed ledger, EXP and fixture reward commit exactly once")
	_check(rig.writes.is_empty() and World.walkable(rig.host.projection(), Vector2i(26, 12)),
		"Battle return opens the bridge without a save")
	var starts := rig.battle_starts.size()
	_press_at(rig, Vector2i(17, 11))
	_check(rig.battle_starts.size() == starts and rig.host.snapshot() == live, "Completed fixed encounter cannot start again")
	return live["completed_event_ids"].has("vs_s02_black_beast")


func _check_g1() -> void:
	var loaded := Loader.load(Loader.MANIFEST_PATH)
	_check(loaded["error"] == null, "Production manifest resolves: %s" % [loaded["error"]])
	if loaded["error"] != null:
		return
	var rig := _new_route(loaded["bundle"])
	if rig == null:
		return
	# Match the Web route fixture for the scripted black beast victory.
	rig.runner._rng.seed = 17
	var auto := await rig.saves.load("auto")
	_check(auto["status"] == "empty", "G1 test profile starts empty")
	rig.runner.configure_autosave("auto", auto["expected"], rig.saves.reconcile)
	_check_emergency_cut(rig, loaded["bundle"])
	if _check_opening_and_morning(rig) and _reach_evacuation(rig, false, true) and _press_at(rig, Vector2i(17, 11)):
		_complete_presentation(rig)
		if _check_battle_start(rig, 1):
			var attempt: RefCounted = rig.battle_starts.back()["battle"]
			var before := rig.host.snapshot()
			var result := _play(attempt.session, ["guard", "art/astera_aimed_cut", "art/astera_aimed_cut"], "art/astera_aimed_cut")
			_check(result.get("outcome") == "victory", "Official guard and tool-plus-Lux art defeat the black beast")
			if result.get("outcome") == "victory":
				_check(rig.runner.battle_exit(_exit(attempt, "return", 1), attempt.scene)["error"] == null
					and rig.host.snapshot() == before, "Official result waits for retreat presentation")
				_check_lift_shot(rig, loaded["bundle"], before)
				_complete_presentation(rig)
				var won := rig.host.snapshot()
				_check(won["growth"]["members"]["astera_kai"]["exp"] == 20
					and won["growth"]["equipment_instances"].size() == 1
					and won["claimed_reward_ids"].keys() == [VICTORY_KEY], "Official EXP, loot and fixed ledger commit together")
				if _finish_route(rig, loaded["bundle"]):
					var final := await rig.saves.load("auto")
					_check(final["status"] == "ok" and final["candidate"]["scenario_node_id"] == "vs_s03_complete"
						and rig.saves.capture_manual()["status"] == "ok"
						and rig.encounter_rolls == 0, "Official sequence ends at the dawn save point without a normal encounter")
					_capture_trial_slot("dawn", final, "vs_s03_complete", 2)
					await _check_resume(rig, loaded["bundle"], 2)
					await _check_chapter_one(rig)
	rig.controller.free()


func _check_chapter_one(rig: Route) -> void:
	var prologue := rig.host.snapshot()
	var navigation := AsteraNavigation.new().project(rig.host.projection(), prologue, prologue["location"],
		rig.host.map_entry_token(), rig.runner._bundle, "序章完了", rig.runner.interaction_radius)
	_check(navigation["instruction"] == "南西の丘道から観測所へ"
		and navigation["markers"] == [{"kind": "exit", "cell": Vector2i(3, 12),
			"state": "open", "direction": "out", "guide": true}],
		"The dawn checkpoint guides to the actual Chapter 1 exit")
	if not (_event(rig, Vector2i(3, 11), "vs_s04_leave_harbor")
			and _event(rig, Vector2i(4, 6), "vs_s04_meet_researcher")
			and _event(rig, Vector2i(10, 5), "vs_s04_review_recording")
			and _event(rig, Vector2i(7, 3), "vs_s04_descend")
			and _event(rig, Vector2i(7, 5), "vs_s04_reach_iron_beast")):
		return
	var pending := rig.host.snapshot()
	_check_chapter_join_slots(rig, pending["growth"])
	_check(pending["scenario_node_id"] == "vs_s04_m01_pending" and pending["checkpoint_id"] == "eden_iron_approach"
		and pending["growth"] == prologue["growth"] and pending["claimed_reward_ids"] == prologue["claimed_reward_ids"],
		"The dawn save leads into Chapter 1 without changing the party or prologue rewards")
	_check(not World.walkable(rig.host.projection(), Vector2i(8, 5)), "The pressure gate cannot skip M01")
	var saved := await rig.saves.load("auto")
	_check(saved["status"] == "ok" and saved["generation"] == 5
		and saved["candidate"]["scenario_node_id"] == "vs_s04_m01_pending",
		"The official playable route can resume immediately before M01")
	_capture_trial_slot("m01", saved, "vs_s04_m01_pending", 5)
	if not _check_maintenance_patrols(rig):
		return
	rig.encounter_default = 0.99999
	if not _event(rig, Vector2i(7, 8), "vs_s04_take_workwear"):
		return
	_check_workwear(rig)

	if not (_fight_chapter_boss(rig, Vector2i(7, 5), "eden_iron_beast", "iron_beast", "feed_pipe", true)
			and _event(rig, Vector2i(7, 5), "vs_s05_pass_pressure_gate")
			and _event(rig, Vector2i(13, 5), "vs_s05_meet_gald")
			and _event(rig, Vector2i(11, 6), "vs_s05_enter_underfloor")):
		return
	_check(_cell(rig) == Vector2i(16, 7) and not World.walkable(rig.host.projection(), Vector2i(14, 5)),
		"The maintenance route reaches the far side with the fire door still closed")
	if not _event(rig, Vector2i(16, 7), "vs_s05_turn_release_wheel"):
		return
	_check(World.walkable(rig.host.projection(), Vector2i(14, 5)), "The emergency wheel opens the fire door")
	if not (_event(rig, Vector2i(16, 5), "vs_s05_check_evacuees")
			and _event(rig, Vector2i(16, 2), "vs_s05_return_observatory")
			and _event(rig, Vector2i(4, 4), "vs_s05_read_ines_ledger")
			and _event(rig, Vector2i(12, 5), "vs_s05_to_capital")
			and _event(rig, Vector2i(4, 5), "vs_s06_observe_prisoner")):
		return
	_check_armor_demo(rig, "vs_s06_test_empty_armor", false)
	if not _event(rig, Vector2i(10, 5), "vs_s06_test_empty_armor"):
		return
	_check(_press_at(rig, Vector2i(4, 5)) and not rig.host.locked()
		and not rig.host.snapshot()["completed_event_ids"].has("vs_s06_treat_prisoner"),
		"The prisoner interaction waits for the clasp experiment")
	_check_armor_demo(rig, "vs_s06_lift_exterior_clasp", true)
	if not (_event(rig, Vector2i(11, 7), "vs_s06_lift_exterior_clasp")
			and _event(rig, Vector2i(4, 5), "vs_s06_treat_prisoner")
			and _event(rig, Vector2i(13, 7), "vs_s06_receive_dispatch")
			and _event(rig, Vector2i(12, 5), "vs_s06_to_seawall")
			and _event(rig, Vector2i(11, 4), "vs_s07_reach_captain")):
		return
	_check(_press_at(rig, Vector2i(15, 7)) and not rig.host.locked()
		and rig.host.snapshot()["scenario_node_id"] == "vs_s07_b01_pending",
		"The tracking console cannot skip B01")
	await _check_captain_recovery(rig)
	if not (_fight_chapter_boss(rig, Vector2i(11, 4), "novapolis_captain", "pile_driver", "outer_clasp", false)
			and _event(rig, Vector2i(15, 7), "vs_s07_trace_skiff")
			and _event(rig, Vector2i(16, 7), "vs_s07_family_call")):
		return
	var ending := await rig.saves.load("auto")
	_check(ending["status"] == "ok" and ending["generation"] == 11
		and ending["candidate"]["scenario_node_id"] == "vs_s07_complete"
		and ending["candidate"]["claimed_reward_ids"].has_all([
			VICTORY_KEY, "fixed:eden_iron_battle", "fixed:novapolis_captain_battle", "eden_workwear_supplies"])
		and rig.saves.capture_manual()["status"] == "ok",
		"Chapter-end save includes both boss victories, the optional reward and the original prologue reward")
	_capture_trial_slot("ending", ending, "vs_s07_complete", 11)
	if ending["status"] == "ok":
		var restored := _new_route(rig.runner._bundle)
		var state := restored.host.snapshot()
		var lock := restored.host.acquire("load", state["revision"])
		_check(restored.host.commit(lock["base_revision"], lock["run_token"], ending["candidate"], true)["error"] == null
			and restored.host.snapshot()["growth"] == ending["candidate"]["growth"],
			"Fresh host restores Chapter 1 party, equipment, EXP and Lynxes")
		var after := restored.host.snapshot()
		_press_at(restored, Vector2i(11, 4))
		_check(restored.battle_starts.is_empty() and restored.host.snapshot()["growth"] == after["growth"],
			"Loading the chapter end cannot replay B01 or its reward")
		restored.controller.free()


func _check_captain_recovery(route: Route) -> void:
	var saved := await route.saves.load("auto")
	var ready: bool = (saved["status"] == "ok"
		and saved["candidate"]["checkpoint_id"] == "novapolis_captain_approach"
		and saved["candidate"]["scenario_node_id"] == "vs_s07_b01_pending"
		and saved["candidate"]["claimed_reward_ids"].has("fixed:eden_iron_battle")
		and not saved["candidate"]["claimed_reward_ids"].has("fixed:novapolis_captain_battle"))
	_check(ready, "B01's real autosave preserves M01 and leaves B01 pending")
	_capture_trial_slot("b01", saved, "vs_s07_b01_pending", 9)
	if not ready:
		return
	var rig := _new_route(route.runner._bundle)
	if rig == null:
		return
	var lock := rig.host.acquire("load", rig.host.snapshot()["revision"])
	var loaded := rig.host.commit(lock["base_revision"], lock["run_token"], saved["candidate"], true)
	_check(loaded["error"] == null, "A fresh session resumes the B01 checkpoint")
	if loaded["error"] == null:
		rig.encounter_default = 0.99999
		rig.runner._rng.seed = 17
		rig.runner.remember_recovery(rig.host.snapshot())
		_exercise_captain_recovery(rig)
	var after := await route.saves.load("auto")
	_check(after == saved, "B01 defeats and checkpoint recovery do not overwrite the saved slot")
	rig.controller.free()


func _exercise_captain_recovery(rig: Route) -> void:
	var before := rig.host.snapshot()
	if not _press_at(rig, Vector2i(11, 4)) or rig.battle_starts.size() != 1:
		_check(false, "Open the real B01 encounter after loading")
		return
	var battle: RefCounted = rig.battle_starts[0]["battle"]
	var engaged := rig.host.snapshot()
	var defeated: bool = _play(battle.session, [], "guard").get("outcome") == "defeat"
	_check(defeated, "B01 can reach the defeat screen through actual battle turns")
	if not defeated:
		return
	var retried := rig.runner.battle_exit(_exit(battle, "retry", 1), battle.scene)
	var retry_open: bool = retried["error"] == null and rig.battle_starts.size() == 2
	_check(retry_open and rig.host.locked() and rig.host.snapshot() == engaged,
		"Retry keeps the live checkpoint and applies no intermediate battle rewards")
	if not retry_open:
		return
	var retry: RefCounted = rig.battle_starts[1]["battle"]
	_check(retry.start == battle.start.merged({"attempt": 2}, true) and retry.seed == battle.seed
		and retry.loot_context == battle.loot_context, "B01 retry reuses the start state and battle and loot seeds")
	_code(rig.runner.battle_exit(_exit(battle, "load_checkpoint", 2), retry.scene),
		"stale_battle_exit", "A delayed B01 attempt 1 exit cannot affect attempt 2")
	defeated = _play(retry.session, [], "guard").get("outcome") == "defeat"
	_check(defeated, "Repeating the same B01 input reproduces the defeat")
	if not defeated:
		return
	var restored := rig.runner.battle_exit(_exit(retry, "load_checkpoint", 1), retry.scene)
	var live := rig.host.snapshot()
	var recovered: bool = restored["error"] == null and not rig.host.locked() and rig.failures.is_empty()
	_check(recovered and live["location"] == before["location"] and live["checkpoint_id"] == before["checkpoint_id"]
		and live["scenario_node_id"] == before["scenario_node_id"] and live["growth"] == before["growth"]
		and live["claimed_reward_ids"] == before["claimed_reward_ids"]
		and live["completed_event_ids"] == before["completed_event_ids"],
		"Checkpoint return restores B01's real approach, party, items and event progress")
	if not recovered or not _press_at(rig, Vector2i(11, 4)) or rig.battle_starts.size() != 3:
		_check(false, "B01 is playable again from the restored checkpoint")
		return
	var resumed: RefCounted = rig.battle_starts[2]["battle"]
	_check(resumed.start["attempt"] == 1 and resumed.start["battle_id"] != battle.start["battle_id"]
		and resumed.start["formation_id"] == battle.start["formation_id"]
		and resumed.start["party"] == battle.start["party"] and resumed.start["inventory"] == battle.start["inventory"],
		"Checkpoint return allows a fresh B01 battle with the original party and inventory")


func _check_armor_demo(rig: Route, event_id: String, cut: bool) -> void:
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	var bundle: Dictionary = rig.runner._bundle
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	presenter.set_audio_available(false)
	var before := rig.host.snapshot()
	presenter.play(bundle["tables"]["events"][event_id]["steps"][0], "armor-demo", 0)
	var diagram := presenter._armor_demonstration
	_check(is_instance_valid(diagram) and diagram.cut == cut and not surface.audio.playing
		and diagram._caption.text.contains("包帯"), "Muted armor page visualizes the screw and intact bandage: " + event_id)
	presenter.cancel("armor-demo")
	_check(presenter._armor_demonstration == null and not surface.visible and rig.host.snapshot() == before,
		"Closing the demonstration leaves the committed encounter state unchanged")
	surface.free()
	field.free()


func _check_maintenance_patrols(rig: Route) -> bool:
	var exp_before: int = rig.host.snapshot()["growth"]["members"]["astera_kai"]["exp"]
	for index in 2:
		rig.encounter_values.assign([0.0, 0.0 if index == 0 else 0.99])
		if not _walk(rig, Vector2i(7, 5)):
			return false
		var before := rig.battle_starts.size()
		for cell in [Vector2i(7, 6), Vector2i(6, 6), Vector2i(5, 6)]:
			if not _walk(rig, cell):
				return false
		var encounter: String = ["eden_drain_patrol", "eden_pipe_patrol"][index]
		var started: bool = rig.battle_starts.size() == before + 1 and rig.battle_starts.back()["request"]["encounter_id"] == encounter
		_check(started, "Walking the inspection route starts " + encounter)
		if not started:
			return false
		var battle: RefCounted = rig.battle_starts.back()["battle"]
		var played := _play_chapter(battle.session, ["drone", "crawler"][index], "", false)
		var won: bool = played["result"].get("outcome") == "victory"
		_check(won and rig.runner.battle_exit(_exit(battle, "return", 1), battle.scene)["error"] == null,
			"Defeat the normal patrol and return to its starting cell")
		if not won or rig.host.locked():
			return false
	_check(rig.host.snapshot()["growth"]["members"]["astera_kai"]["exp"] == exp_before + 18
		and rig.host.snapshot()["claimed_reward_ids"].keys() == [VICTORY_KEY],
		"Both ordinary battles award EXP without consuming story or fixed rewards")
	return true


func _check_chapter_join_slots(rig: Route, growth: Dictionary) -> void:
	var moved := growth.duplicate(true)
	moved["active_slots"] = [null, "astera_kai", null, null]
	var rina := rig.party.prepare_join(moved, "eden_rina_join", rig.runner._bundle)
	_check(rina["error"] == null and rina["state"]["active_slots"] == ["eden_rina", "astera_kai", null, null],
		"Rina can join when the player moved Kai into her usual slot")
	if rina["error"] != null:
		return
	moved = rina["state"]
	moved["active_slots"] = ["eden_rina", null, "astera_kai", null]
	var gald := rig.party.prepare_join(moved, "novapolis_gald_join", rig.runner._bundle)
	_check(gald["error"] == null and gald["state"]["active_slots"] == ["eden_rina", "novapolis_gald", "astera_kai", null],
		"Gald fills another open slot without displacing a player-arranged party")


func _check_workwear(rig: Route) -> void:
	var view := rig.party.get_view()
	var armor := {"action": "set_equipment", "unit_id": "astera_kai", "slot_id": "armor"}
	var heavy := rig.party.submit(_command(view, armor.merged({"instance_id": "eden_maintenance_plate_01"})))
	var light := rig.party.submit(_command(heavy["view"], armor.merged({"instance_id": "eden_light_workwear_01"})))
	var heavy_stats: Dictionary = heavy["view"]["members"][0]["stats"]
	var light_stats: Dictionary = light["view"]["members"][0]["stats"]
	_check(heavy["ok"] and light["ok"] and heavy_stats["physical_defense"] - light_stats["physical_defense"] == 9
		and light_stats["speed"] - heavy_stats["speed"] == 10,
		"The two suits change actual defenses and initiative through the production equipment port")
	var ready := rig.party.submit(_command(light["view"], armor.merged({"instance_id": "eden_maintenance_plate_01"})))
	_check(ready["ok"], "The native boss route uses the slower protective armor")


func _fight_chapter_boss(rig: Route, approach: Vector2i, encounter: String, core: String, part: String,
		aim_first: bool) -> bool:
	var before_count := rig.battle_starts.size()
	if not _press_at(rig, approach):
		return false
	_complete_presentation(rig)
	var started: bool = (rig.battle_starts.size() == before_count + 1
		and rig.battle_starts.back()["request"]["encounter_id"] == encounter)
	_check(started, "The real event opens the boss battle " + encounter)
	if not started:
		return false
	var battle: RefCounted = rig.battle_starts.back()["battle"]
	var before := rig.host.snapshot()
	var wanted := ["astera_kai", "eden_rina"]
	if not aim_first:
		wanted.append("novapolis_gald")
	_check(battle.start["active_slots"].slice(0, wanted.size()) == wanted, "Roster at the start of " + encounter)
	if not _trial_dir.is_empty():
		_measure_chapter_boss(battle, encounter, core, part)
	if aim_first:
		_check(_play(battle.session, [], "guard").get("outcome") == "defeat", "Guard-only M01 reaches defeat")
		_check(rig.runner.battle_exit(_exit(battle, "retry", 1), battle.scene)["error"] == null
			and rig.host.snapshot() == before, "Retry cannot commit EXP, equipment or a party member early")
		var retry: RefCounted = rig.battle_starts.back()["battle"]
		_check(retry.start == battle.start.merged({"attempt": 2}, true) and retry.seed == battle.seed
			and retry.loot_context == battle.loot_context, "M01 retry uses the same party and seeds")
		battle = retry
	var rng := RandomNumberGenerator.new()
	rng.seed = battle.seed
	var alternate := Session.create_lynx(battle.start, battle.catalog, battle.lynx["context"], battle.lynx["rules"],
		func(_tag: String) -> float: return rng.randi() / 4294967296.0)
	_check(alternate["error"] == null, "Prepare a second legal strategy for " + encounter)
	if alternate["error"] != null:
		return false
	var targeted := _play_chapter(battle.session if aim_first else alternate["session"], core, part, true)
	var direct := _play_chapter(alternate["session"] if aim_first else battle.session, core, part, false)
	var effect := "part_repair" if aim_first else "part_interference"
	_check(direct["result"].get("outcome") == "victory" and targeted["result"].get("outcome") == "victory"
		and direct["snapshot"]["units"][part]["hp"] > 0 and targeted["snapshot"]["units"][part]["hp"] == 0,
		"Both direct and part-targeted victories work in " + encounter)
	var affected: int = direct["events"].count(effect)
	_check(affected > 0 and (targeted["events"].count(effect) < affected if aim_first
		else targeted["events"].count(effect) == 1) and (not aim_first or affected == 2),
		"Breaking the part stops its interaction; direct combat exposes " + effect)
	var returned: bool = (battle.session.get_result() != null and battle.session.get_result()["outcome"] == "victory"
		and rig.runner.battle_exit(_exit(battle, "return", 1), battle.scene)["error"] == null)
	if returned:
		_complete_presentation(rig)
	var after := rig.host.snapshot()
	var drop := "eden_pipe_wrench" if aim_first else "novapolis_resonance_clasp"
	var rewarded: bool = (returned and not rig.host.locked() and after["growth"]["roster"] == wanted
		and after["growth"]["equipment_instances"].values().any(
			func(item: Dictionary) -> bool: return item["definition_id"] == drop))
	_check(rewarded, "Live victory commits the party and named battle drop for " + encounter)
	return rewarded


func _measure_chapter_boss(battle: RefCounted, encounter: String, core: String, part: String) -> void:
	for policy: String in BALANCE_POLICIES:
		var victories := 0
		var defeats := 0
		var breaks := 0
		for seed in range(1, BALANCE_SEEDS + 1):
			var rng := RandomNumberGenerator.new()
			rng.seed = seed
			var setup := Session.create_lynx(battle.start, battle.catalog, battle.lynx["context"],
				battle.lynx["rules"], func(_tag: String) -> float: return rng.randi() / 4294967296.0)
			if setup["error"] != null:
				_check(false, "Balance setup failed for %s/%s/%d: %s" % [encounter, policy, seed, setup["error"]])
				return
			var run := _play_chapter(setup["session"], core, part, policy == "part_first", policy == "attack_only")
			var outcome: String = run["result"].get("outcome", "")
			if outcome not in ["victory", "defeat"]:
				_check(false, "Balance encounter did not finish: %s/%s/%d" % [encounter, policy, seed])
				return
			var snap: Dictionary = run["snapshot"]
			var part_broken: bool = snap["units"][part]["hp"] == 0
			victories += int(outcome == "victory")
			defeats += int(outcome == "defeat")
			breaks += int(part_broken)
			_balance_rows.append({"encounter": encounter, "policy": policy, "seed": seed,
				"outcome": outcome, "rounds": snap["round"], "part_broken": part_broken,
				"leader_hp": snap["units"]["astera_kai"]["hp"]})
		print("BALANCE %s %s: %d wins, %d losses, %d part breaks" % [encounter, policy, victories, defeats, breaks])
		_check(policy == "attack_only" or (victories > 0 and (breaks > 0) == (policy == "part_first")),
			"Chapter balance preserves a viable %s strategy for %s" % [policy, encounter])


func _play_chapter(session: RefCounted, core: String, part: String, target_part: bool,
		attack_only := false) -> Dictionary:
	var events: Array[String] = []
	for step in 320:
		var snap: Dictionary = session.get_snapshot()
		if snap["phase"] == "finished":
			return {"result": session.get_result(), "events": events, "snapshot": snap}
		if snap["phase"] != "awaiting_command":
			var advanced: Dictionary = session.advance()
			if not advanced["ok"]:
				break
			for narrated: Dictionary in advanced["events"]:
				events.append(narrated["type"])
			continue
		var actor: String = snap["actor_id"]
		var target := part if target_part and snap["units"][part]["hp"] > 0 else core
		var command := _option(snap, "attack")
		var kai: Dictionary = snap["units"]["astera_kai"]
		var heal := _option(snap, "art/eden_first_aid")
		var bandage := _option(snap, "item/bandage")
		var art := _option(snap, "art/astera_aimed_cut" if actor == "astera_kai" else "art/novapolis_rescue_strike")
		if not attack_only and kai["hp"] > 0 and kai["hp"] <= 24 and heal.get("enabled", false):
			command = heal
			target = "astera_kai"
		elif not attack_only and kai["hp"] > 0 and kai["hp"] <= 19 and bandage.get("enabled", false):
			command = bandage
			target = "astera_kai"
		elif not attack_only and art.get("enabled", false):
			command = art
		var submitted: Dictionary = session.submit({"battle_id": snap["battle_id"], "attempt": snap["attempt"],
			"request_id": snap["request"]["request_id"], "actor_id": actor, "option_id": command["option_id"],
			"selected_target_id": target})
		if not submitted["ok"]:
			printerr(submitted["error"])
			break
	return {"result": {}, "events": events, "snapshot": session.get_snapshot()}


func _check_emergency_cut(rig: Route, bundle: Dictionary) -> void:
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	var before := rig.host.snapshot()
	var steps: Array = bundle["tables"]["events"]["vs_s02_black_ship"]["steps"]
	var cuts := steps.filter(func(step: Dictionary) -> bool:
		return step.get("cue_id") == AsteraPresentation.EMERGENCY_CUT)
	_check(cuts.size() == 1 and steps.find(cuts.front()) == 4 and steps.back().get("spawn_id") == "lever_emergency",
		"The emergency cut follows the reversed lights dialogue before the existing travel step")
	if not cuts.is_empty():
		presenter.play(cuts.front(), "lever-cut-test", 0)
		_check(is_instance_valid(presenter._blackout) and presenter._blackout.color.a == 1.0
			and surface.timer.time_left > 0.0 and rig.host.snapshot() == before,
			"The real cut starts an opaque timed overlay")
		presenter.cancel("lever-cut-test")
		_check(presenter._blackout == null and not surface.visible and rig.host.snapshot() == before,
			"Cancelling the timed overlay clears it and preserves the existing snapshot")
	surface.free()
	field.free()


func _check_lift_shot(rig: Route, bundle: Dictionary, before: Dictionary) -> void:
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	var projection := rig.host.projection()
	field.configure_art(bundle)
	field.show_world(projection)
	field.show_position(before["location"], 0.0, true)
	var world := field._world as Canvas
	var lift: Dictionary = projection["placements"]["lift"]
	var normal_camera := field.coordinates.camera_origin
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	var step: Dictionary = rig.presentation.calls.back()["step"]
	presenter.play(step, "lift-shot-test", 0)
	_check(not world._lift_shot and world._placement_asset(lift) == "astera_event_lift_open",
		"The retreat page keeps the lift open until the worker speaks")
	surface.action_requested.emit("ui_accept")
	_check(world._lift_shot and world._placement_asset(lift) == "astera_event_lift_closed"
		and field.coordinates.camera_origin.x < normal_camera.x and rig.host.locked()
		and rig.host.snapshot() == before and rig.host.projection()["placements"]["lift"]["asset_id"] == "astera_event_lift_open",
		"The worker page cuts to the closed lift while the committed state stays open and locked")
	surface.action_requested.emit("ui_accept")
	_check(not world._lift_shot and world._placement_asset(lift) == "astera_event_lift_open"
		and field.coordinates.camera_origin == normal_camera, "The bridge dialogue restores the original view")
	presenter.cancel("lift-shot-test")
	presenter.play(step, "lift-shot-retry", 0)
	surface.action_requested.emit("ui_accept")
	presenter.cancel("lift-shot-retry")
	_check(not world._lift_shot and field.coordinates.camera_origin == normal_camera
		and rig.host.snapshot() == before, "Cancelling the lift shot clears it without changing the run")
	surface.free()
	field.free()


func _check_battle_start(rig: Route, expected: int) -> bool:
	var valid := rig.battle_starts.size() == expected and rig.host.locked()
	if valid:
		var request: Dictionary = rig.battle_starts.back()["request"]
		valid = request["kind"] == "fixed" and request["encounter_id"] == FIXED
	_check(valid, "Real BattlePort received fixed battle attempt %d" % expected)
	return valid


func _finish_route(rig: Route, official_bundle := {}) -> bool:
	if not _contact(rig, Vector2i(26, 12), "vs_s02_bridge"):
		return false
	var frame := rig.host.projection()
	_check(not World.walkable(frame, Vector2i(27, 12)) and not World.walkable(frame, Vector2i(28, 12))
		and not frame["placements"]["mina"]["enabled"]
		and frame["placements"]["bridge_edge"]["asset_id"] == "astera_event_bridge_broken",
		"Broken bridge blocks movement, swaps art and removes Mina in the same commit")
	var location: Dictionary = rig.host.snapshot()["location"]
	_check(location["position_cell"] == [26.5, 12.5],
		"The committed cut ends at the center of the existing rescue approach")
	rig.controller.tick(Vector2i.ZERO, 0.0, false)
	rig.controller.tick(Vector2i.ZERO, 0.0, true)
	_check_rescue_shots(rig)
	_complete_presentation(rig)
	if not _assert_completed(rig, "vs_s03_rescue_child"):
		return false
	rig.controller.tick(Vector2i.RIGHT, 4.0, false)
	_check(_cell(rig) == Vector2i(26, 12), "Swept movement cannot cross the broken bridge")
	frame = rig.host.projection()
	_check(not frame["placements"]["child_trapped"]["enabled"] and frame["placements"]["child_red"]["enabled"]
		and frame["placements"]["upper_alley"]["enabled"], "Rescue reveals child and enables the known alley return")
	if not _walk(rig, Vector2i(14, 11)) or not _event(rig, Vector2i(14, 10), "vs_s03_return_alley"):
		return false
	var alley_landing: Dictionary = rig.host.snapshot()["location"]
	_check(alley_landing["map_id"] == ALLEY and State.location_cell(alley_landing) == Vector2i(16, 5),
		"The lower detour opens the wooden door from its approach and arrives at the east alley spawn")
	var bakery := (_event(rig, Vector2i(1, 7), "vs_s03_return_bakery") if official_bundle.is_empty()
		else _check_bakery_return(rig, official_bundle))
	if alley_landing["map_id"] != ALLEY or not bakery:
		return false
	if official_bundle.is_empty():
		return (_event(rig, Vector2i(5, 5), "vs_s03_clinic")
			and _event(rig, Vector2i(5, 10), "vs_s03_dawn"))
	return _check_clinic_morning(rig, official_bundle)


func _check_clinic_morning(rig: Route, bundle: Dictionary) -> bool:
	if not _press_at(rig, Vector2i(5, 5)) or not rig.host.locked():
		return false
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	field.configure_art(bundle)
	var before := rig.host.snapshot()
	field.show_world(rig.host.projection())
	field.show_position(before["location"], 0.0, true)
	field.set_world_tone(AsteraPresentation.CLINIC_NIGHT, true)
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	var events: Dictionary = bundle["tables"]["events"]
	presenter.play(events["vs_s03_clinic"]["steps"][0], "clinic-light", 0)
	for page in range(presenter._pages.size() - 1):
		surface.action_requested.emit("ui_accept")
	var light := presenter._first_light
	_check(light != null, "The clinic's last page begins the first light")
	if light != null:
		light.custom_step(1.35)
	_check(field._astera_floor.modulate == AsteraPresentation.DAWN_LIGHT
		and field._world_surface.self_modulate == AsteraPresentation.DAWN_LIGHT
		and rig.host.snapshot() == before, "E24 warms the floor and actors under the original lock")
	presenter.cancel("clinic-light")
	_check(field._astera_floor.modulate == AsteraPresentation.CLINIC_NIGHT
		and rig.host.snapshot() == before, "Cancelling E24 restores the clinic lighting and snapshot")
	_complete_presentation(rig)
	var clinic_committed := _assert_completed(rig, "vs_s03_clinic")
	var dawn := rig.host.snapshot()
	var checkpoint_completed := false
	if clinic_committed and _press_at(rig, Vector2i(5, 10)) and rig.host.locked():
		var harbor := rig.host.projection()
		field.show_world(harbor)
		field.show_position(dawn["location"], 0.0, true)
		field.set_world_tone(AsteraPresentation.DAWN_LIGHT, true)
		presenter.play(events["vs_s03_dawn"]["steps"][0], "dawn-crew", 0)
		var seen: Array = field._world._frame["placements"]["port_worker"]["cell"]
		_check(presenter._dawn_crew_visible and Data.cell_key(seen) == Vector2i(7, 10)
			and Data.cell_key(harbor["placements"]["port_worker"]["cell"]) == Vector2i(10, 11)
			and rig.host.snapshot() == dawn, "The crew arrives beside Kai only during the dawn dialogue")
		presenter.cancel("dawn-crew")
		_check(not field._presenting_scene and field._world._frame == harbor and rig.host.snapshot() == dawn,
			"Cancelling the crew view restores the committed harbor projection")
		_complete_presentation(rig)
		checkpoint_completed = _assert_completed(rig, "vs_s03_dawn")
	surface.free()
	field.free()
	return checkpoint_completed


func _check_bakery_return(rig: Route, bundle: Dictionary) -> bool:
	if not _press_at(rig, Vector2i(1, 7)) or not rig.host.locked():
		return false
	var before := rig.host.snapshot()
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	field.configure_art(bundle)
	field.show_world(rig.host.projection())
	field.show_position(before["location"], 0.0, true)
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	var event: Dictionary = bundle["tables"]["events"]["vs_s03_return_bakery"]
	presenter.play(event["steps"][0], "bakery-preview", 0)
	var shot: Dictionary = field._world._frame
	_check(shot["map"]["id"] == HARBOR and shot["placements"]["toko"]["asset_id"] == "astera_pose_toko_ladle"
		and not shot["placements"]["morning_child"]["enabled"] and shot["placements"]["child_red"]["enabled"]
		and shot["placements"]["port_worker"]["cell"] == [7, 10] and not shot["placements"]["mina"]["enabled"],
		"At the bakery the ladle, child and returning port worker share the harbor view")
	presenter.cancel("bakery-preview")
	_check(field._world._frame["map"]["id"] == ALLEY and rig.host.snapshot() == before,
		"Cancelling bakery staging returns to the same west gate snapshot")
	presenter.play(event["steps"][1], "bakery-dialogue", 1)
	_check(field._world._frame["map"]["id"] == HARBOR
		and field._world._location["position_cell"] == [4.5, 9.5] and rig.host.snapshot() == before,
		"The bakery dialogue sees its speakers before any travel is committed")
	presenter.cancel("bakery-dialogue")
	presenter.play(event["steps"][2], "clinic-preview", 2)
	_check(field._world._frame["map"]["id"] == HARBOR and presenter._scene_label != null
		and presenter._scene_motion != null and rig.host.snapshot() == before,
		"The clinic entrance stages a walk under the original event lock")
	presenter.cancel("clinic-preview")
	_check(field._world._frame["map"]["id"] == ALLEY and presenter._scene_motion == null and rig.host.snapshot() == before,
		"Cancelling the entrance stops the scripted walk and restores the alley")
	surface.free()
	field.free()
	_complete_presentation(rig)
	var committed := _assert_completed(rig, "vs_s03_return_bakery")
	_check(rig.host.snapshot()["location"]["map_id"] == "astera_clinic" and _cell(rig) == Vector2i(5, 5)
		and rig.host.snapshot()["scenario_node_id"] == "vs_s03_back_at_bakery"
		and rig.host.snapshot()["claimed_reward_ids"] == before["claimed_reward_ids"],
		"The unchanged event boundary lands inside the clinic once with the same rewards")
	return committed


func _check_rescue_shots(rig: Route) -> void:
	var bundle: Dictionary = rig.runner._bundle
	var event: Dictionary = bundle["tables"]["events"]["vs_s03_rescue_child"]
	var effects: Array = event["steps"].filter(func(step: Dictionary) -> bool:
		return step.get("cue_id") == AsteraPresentation.SEA_FALL)
	if effects.is_empty():
		return
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	var before := rig.host.snapshot()
	var projection := rig.host.projection()
	field.configure_art(bundle)
	field.show_world(projection)
	field.show_position(before["location"], 0.0, true)
	var world := field._world as Canvas
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field, {})
	presenter.play(event["steps"][0], "rescue-frame", 0)
	var boat_camera := field.coordinates.camera_origin
	_check(world._rescue_shot == "skiff" and rig.host.locked(), "E20 frames the skiff while rescue owns input")
	surface.action_requested.emit("ui_accept")
	_check(world._rescue_shot == "child_trapped" and field.coordinates.camera_origin != boat_camera,
		"The child's call changes the view without moving its logical anchor")
	for page in range(4):
		surface.action_requested.emit("ui_accept")
	_check(world._rescue_player_asset() == "astera_pose_kai_twohand_tool"
		and world._show_placement(projection["placements"]["child_trapped"]),
		"The two-handed tool pose precedes the rescue with the child still in place")
	presenter.cancel("rescue-frame")
	presenter.play(effects.front(), "sea-fall-test", 0)
	_check(world._carrying_child() and not world._show_placement(projection["placements"]["child_trapped"])
		and world._show_placement(projection["placements"]["skiff"]) and surface.effect.modulate.a == 0.0,
		"The carry sprite replaces the child while water waits for the skiff")
	presenter.cancel("sea-fall-test")
	_check(world._rescue_shot.is_empty() and surface.effect.modulate.a == 1.0
		and rig.host.snapshot() == before and World.walkable(rig.host.projection(), Vector2i(13, 10)),
		"Cancelling the shot restores the world before the rubble commits")
	surface.free()
	field.free()


func _check_resume(rig: Route, bundle: Dictionary, auto_generation := 1) -> void:
	_check(rig.writes.size() == auto_generation and rig.writes.all(func(write: Dictionary) -> bool:
		return write["status"] == "saved"), "Each expected checkpoint commits one autosave")
	var captured := rig.saves.capture_manual()
	var empty := await rig.saves.load("manual")
	if captured["status"] != "ok" or empty["status"] != "empty":
		_check(false, "Capture eligible dawn manual save")
		return
	var manual := await rig.saves.save("manual", captured["candidate"], empty["expected"], "astera-dawn-manual-test")
	_check(manual["status"] == "saved", "Write eligible dawn manual save")
	for slot in ["auto", "manual"]:
		var resumed := _new_route(bundle)
		if resumed == null:
			return
		var loaded := await resumed.saves.load(slot)
		var generation := auto_generation if slot == "auto" else 1
		_check(loaded["status"] == "ok" and loaded["generation"] == generation, "Read isolated dawn %s slot" % slot)
		if loaded["status"] == "ok":
			var acquired := resumed.host.acquire("load", resumed.host.snapshot()["revision"])
			var commit := resumed.host.commit(acquired["base_revision"], acquired["run_token"], loaded["candidate"])
			var live := resumed.host.snapshot()
			_check(commit["error"] == null and live["scenario_node_id"] == "vs_s03_complete"
				and live["checkpoint_id"] == rig.host.snapshot()["checkpoint_id"]
				and live["location"] == rig.host.snapshot()["location"]
				and live["growth"] == rig.host.snapshot()["growth"]
				and live["claimed_reward_ids"] == rig.host.snapshot()["claimed_reward_ids"]
				and live["completed_event_ids"] == rig.host.snapshot()["completed_event_ids"],
				"Restore route, vitals and both ledgers into a fresh RunHost")
			_press_at(resumed, Vector2i(17, 11))
			_check(resumed.battle_starts.is_empty() and resumed.host.snapshot()["growth"] == live["growth"],
				"Resumed exploration cannot replay the fixed reward")
		resumed.controller.free()


func _event(rig: Route, approach: Vector2i, event_id: String) -> bool:
	if not _press_at(rig, approach):
		return false
	_complete_presentation(rig)
	return _assert_completed(rig, event_id)


func _contact(rig: Route, approach: Vector2i, event_id: String) -> bool:
	if not _walk(rig, approach):
		return false
	if event_id == "vs_s02_bridge" and rig.host.locked():
		_check_bridge_shots(rig)
	_complete_presentation(rig)
	return _assert_completed(rig, event_id)


func _check_bridge_shots(rig: Route) -> void:
	var bundle: Dictionary = rig.runner._bundle
	var field := Field.instantiate() as AsteraPresentation.H2
	var surface := Surface.instantiate() as AsteraPresentation.View
	root.add_child(field)
	root.add_child(surface)
	var before := rig.host.snapshot()
	var committed: Dictionary = rig.host.projection()
	field.configure_art(bundle)
	field.show_world(committed)
	field.show_position(before["location"], 0.0, true)
	var world := field._world as Canvas
	var presenter := AsteraPresentation.new(bundle, surface, rig.host, field,
		{"astera_cue_mina_throw": {"mina": ["mina"]}})
	var event: Dictionary = bundle["tables"]["events"]["vs_s02_bridge"]
	var props: Dictionary = committed["placements"]
	presenter.play(event["steps"][2], "bridge-stake", 2)
	_check(world._bridge_visible(props["stake"]) and world._placement_asset(props["bridge_far_plank"]) == "astera_event_bridge_plank",
		"The stake lands before the boards lift")
	surface.action_requested.emit("ui_accept")
	_check(world._placement_asset(props["bridge_far_plank"]) == "astera_event_bridge_lifted"
		and not props["stake"]["enabled"] and rig.host.snapshot() == before,
		"The lifted board is visible while committed bridge state stays intact")
	presenter.cancel("bridge-stake")
	presenter.play(event["steps"][3], "bridge-flight", 3)
	_check(world._bridge_shot == "flight" and world._pose.get("target") == "mina" and rig.host.snapshot() == before,
		"The tube follows the existing timed throwing pose")
	presenter.cancel("bridge-flight")
	presenter.play(event["steps"][6], "bridge-departure", 6)
	_check(not world._bridge_visible(props["mina"]) and world._bridge_visible(props["skiff"])
		and props["mina"]["enabled"] and rig.host.snapshot() == before, "The boat is revealed after Mina leaves")
	presenter.cancel("bridge-departure")
	_check(world._bridge_shot.is_empty() and world._bridge_visible(props["mina"]) and rig.host.snapshot() == before,
		"Cancelling the bridge scene restores the original placements and state")
	surface.free()
	field.free()


func _assert_completed(rig: Route, event_id: String) -> bool:
	var live := rig.host.snapshot()
	var completed: bool = not rig.host.locked() and live["completed_event_ids"].has(event_id)
	_check(completed, "%s at %s %s (node %s)" % [
		event_id, live["location"]["map_id"], _cell(rig), live["scenario_node_id"]])
	return completed


func _press_at(rig: Route, approach: Vector2i) -> bool:
	if not _walk(rig, approach):
		return false
	rig.controller.tick(Vector2i.ZERO, 0.0, false)
	rig.controller.tick(Vector2i.ZERO, 0.0, true)
	rig.controller.tick(Vector2i.ZERO, 0.0, false)
	return true


func _complete_presentation(rig: Route) -> void:
	var completed := {}
	while rig.host.locked() and not rig.presentation.calls.is_empty():
		var call: Dictionary = rig.presentation.calls.back()
		var key := "%s/%d" % [call["run_token"], call["step_index"]]
		if completed.has(key):
			return
		completed[key] = true
		rig.presentation.complete(call["run_token"], call["step_index"])


static func _cell(rig: Route) -> Vector2i:
	return State.location_cell(rig.host.snapshot()["location"])


func _walk(rig: Route, goal: Vector2i) -> bool:
	var start := _cell(rig)
	var previous := {start: start}
	var queue: Array[Vector2i] = [start]
	var frame := rig.host.projection()
	var index := 0
	while index < queue.size() and not previous.has(goal):
		var cell := queue[index]
		index += 1
		for direction: Vector2i in CARDINALS:
			var neighbor := cell + direction
			if World.walkable(frame, neighbor) and not previous.has(neighbor):
				previous[neighbor] = cell
				queue.append(neighbor)
	if not previous.has(goal):
		_check(false, "Unreachable approach %s from %s" % [goal, start])
		return false
	var path: Array[Vector2i] = []
	var here := goal
	while here != start:
		path.push_front(here)
		here = previous[here]
	var map_id: String = frame["map"]["id"]
	# Release any pending arrival before taking a real movement tick.
	rig.controller.tick(Vector2i.ZERO, 0.0, false)
	for next: Vector2i in path:
		var position: Array = rig.host.snapshot()["location"]["position_cell"]
		var direction := next - here
		var displacement := Vector2(next) + Vector2(0.5, 0.5) - Vector2(position[0], position[1])
		rig.controller.tick(direction, displacement.dot(Vector2(direction)), false)
		here = _cell(rig)
		if next == goal and rig.host.snapshot()["location"]["map_id"] != map_id:
			return true
		if here != next:
			_check(false, "Controller did not reach %s from %s on %s" % [next, start, map_id])
			return false
	return true
