extends SceneTree

const Exploration := preload("res://scenes/exploration.tscn")
const Driver := preload("res://tests/battle/integration/battle_driver.gd")
const ROWAN := "p_rowan"
const MIRA := "p_mira"

var _directory := "user://proto-006/integration-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
var _game: Node
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_mount()
	await _route()
	_game.free()
	for name in DirAccess.get_files_at(_directory):
		DirAccess.remove_absolute(_directory.path_join(name))
	DirAccess.remove_absolute(_directory)
	print("PROTO-006D integration: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _route() -> void:
	if not _check(_game._trial != null and _game._growth["version"] == 2, "006 uses the equipment trial"):
		return
	_menu()
	_choose("Load  ·  Manual")
	_check("Empty slot" in _status(), "empty slot is shown")
	_choose("Back")

	_interact_at("ashford_guide")
	_game._cancel_modal()
	_check(_game._trial.stage == "not_started" and _file("auto.json").is_empty(),
		"leaving the dialogue does not accept")
	_game._travel("reedmarch", "road")
	_interact_at("mine_entrance")
	_check(_game._state.map_id == "reedmarch" and not _game._state.is_unlocked("hollow_mine"),
		"Reedmarch visit and an early entrance do not unlock the mine")
	_game._return_to_town()
	_interact_at("ashford_guide")
	_choose("Accept request")
	_game._advance_modal()
	_check(_slot("auto")["quest_stage"] == "investigating" and _slot("auto")["generation"] == 1
		and "Enter Hollow Mine" in _game._hud._objective.text, "accept commits and autosaves once")

	_game._travel("reedmarch", "road")
	_interact_at("roadside_chest")
	_game._begin_battle("random", "mire_fox")
	if not _check(_finish(_game._battle, ["attack"]) == "victory", "a Reedmarch victory earns EXP before the boss"):
		return
	_exit("return")
	await process_frame
	_interact_at("mine_entrance")
	_check(_game._state.map_id == "hollow_mine" and _slot("auto")["generation"] == 2
		and _slot("auto")["progress"] == _game._state.progress()
		and "Defeat the Gate Warden" in _game._hud._objective.text,
		"first arrival and unlock are stored together, with the opened chest")
	_game._travel("reedmarch", "mine_trail")
	_interact_at("mine_entrance")
	_check(_slot("auto")["generation"] == 2, "mine revisits do not autosave")

	# Save a wounded party to exercise healing and revival in both restore paths.
	_game._growth["members"][ROWAN]["hp"] = 20
	_game._growth["members"][ROWAN]["ap"] = 1
	_game._growth["members"][MIRA]["hp"] = 0
	_game._commit_exploration()
	_menu()
	_choose("Save to manual slot")
	_check(_slot("manual")["generation"] == 1 and "Saved (generation 1)" in _status(),
		"manual save starts its own generation and shows success")
	var original := _files()
	var manual_growth: Dictionary = _game._growth.duplicate(true)
	_game.free()
	_mount()

	_menu()
	_choose("街から再開  ·  Manual")
	_check(_game._state.map_id == "ashford" and _full_health(), "direct town load heals and revives")
	_check(_game._trial.stage == "investigating" and _game._state.is_chest_open("roadside_chest")
		and _without_vitals(_game._growth) == _without_vitals(manual_growth),
		"town load keeps quest, chest, equipment, inventory, Lynxes and EXP")
	_check(_files() == original, "town load leaves both slots byte-identical")
	_menu()
	_choose("Load  ·  Manual")
	_check(_game._state.map_id == "hollow_mine" and _game._player.position == Vector2(208, 368)
		and _game._growth["members"][MIRA]["hp"] == 0 and _game._await_release
		and _game._meter._grace == _game._world["entry_grace"], "ordinary load restores landing, vitals and grace")
	_interact_at("warden_seal")
	var first: RefCounted = _game._battle
	if not _check(first != null and _finish(first, ["guard"]) == "defeat", "the loaded boss fight can be lost"):
		return
	var stale := _request(first, 2, "return_to_town")
	_exit("retry")
	_game._exit_battle(stale, first.scene)
	await process_frame
	var retry: RefCounted = _game._battle
	_check(retry != first and retry.start["attempt"] == 2
		and retry.start["battle_id"] == first.start["battle_id"], "retry retains encounter and rejects pre-switch requests")
	var lost := Driver.finish(retry, _tonic_then_guard)
	_check(lost["result"]["outcome"] == "defeat" and lost["result"]["inventory"] != retry.start["inventory"],
		"the defeated retry consumes a real combat item")
	_game._exit_battle(stale, retry.scene)
	_check(retry.last_exit_request == 0, "the old attempt cannot exit the current battle")
	_exit("return_to_town")
	await process_frame
	_check(_game._state.map_id == "ashford" and _full_health()
		and _without_vitals(_game._growth) == _without_vitals(manual_growth),
		"town return uses committed state and discards defeated battle consumption")
	_check(_files() == original, "town return leaves both slots byte-identical")

	_game._travel("reedmarch", "road")
	var exp_before: int = _game._growth["members"][ROWAN]["exp"]
	_game._begin_battle("random", "mire_fox")
	if not _check(_finish(_game._battle, ["attack"]) == "victory", "a second Reedmarch fight is winnable"):
		return
	_exit("return")
	await process_frame
	_check(_game._growth["members"][ROWAN]["exp"] > exp_before, "training EXP is committed")
	_equip_blade()
	_check(_game._growth["members"][ROWAN]["equipment_slots"]["weapon"] == "starter_reed_blade",
		"equipment change is applied through the real Growth UI")
	_interact_at("mine_entrance")
	_interact_at("warden_seal")
	var winner: RefCounted = _game._battle
	if not _check(winner != null and Driver.finish(winner, _warden_option.bind(winner))["result"]["outcome"] == "victory",
			"regular attacks and recovery can win without Law Break or random equipment"):
		return
	var blocker := _directory.path_join("auto.json.stage")
	_check(DirAccess.make_dir_absolute(blocker) == OK, "block native autosave stage")
	_exit("return")
	var duplicate := _request(winner, 2, "return")
	_game._exit_battle(duplicate, winner.scene)
	await process_frame
	var won: Dictionary = _game._growth.duplicate(true)
	var maul: String = winner.start["battle_id"] + ":equipment:enemy:warden"
	_check(_game._trial.stage == "defeated" and won["equipment_instances"][maul]["definition_id"] == "warden_maul"
		and _game._applied_attempts == {"encounter-3": 1, "encounter-4": 1},
		"victory return commits the guaranteed reward once and turns off the boss")
	_check("Save storage unavailable (stage_primary)" in _status() and _files() == original
		and _game._trial.pending_saves["auto"]["growth"] == won, "failure retains the live victory and the previous slots")
	_interact_at("warden_seal")
	_check(_game._battle == null, "the defeated boss stays gone even before persistence")
	_game._return_to_town()
	_check(DirAccess.remove_absolute(blocker) == OK, "unblock autosave stage")
	_menu()
	_choose("Retry autosave")
	_check(_slot("auto")["generation"] == 3 and _slot("auto")["progress"]["map_id"] == "hollow_mine"
		and _slot("auto")["growth"] == JSON.parse_string(JSON.stringify(won)) and _game._state.map_id == "ashford",
		"retry persists the original victory snapshot after moving to town")
	_choose("Back")

	_interact_at("ashford_guide")
	_choose("Report victory")
	_game._advance_modal()
	_check(_slot("auto")["quest_stage"] == "complete" and _slot("auto")["generation"] == 4
		and _slot("auto")["growth"] == JSON.parse_string(JSON.stringify(won)) and "investigation complete" in _game._hud._objective.text,
		"report saves completion once with the committed victory rewards")
	_interact_at("ashford_guide")
	_choose("Close")
	_check(_slot("auto")["generation"] == 4, "talking to Mara again does not reapply the report")
	_check(_file("manual.json") == original[0], "autosaves never replace the manual slot")

	_menu()
	_choose("Load  ·  Autosave")
	_check(_game._trial.stage == "complete" and _game._growth == won, "report reload retains rewards and completion")
	var complete := _file("auto.json")
	_write("auto.json", "{broken")
	_menu()
	_choose("Load  ·  Autosave")
	_check("Recovered backup (generation 3, json)" in _status()
		and _game._state.map_id == "hollow_mine" and _game._trial.stage == "defeated"
		and _game._growth == won and _file("auto.json") == "{broken", "damaged primary loads the same slot's backup read-only")
	_interact_at("warden_seal")
	_check(_game._battle == null, "defeated backup cannot respawn the boss")
	_write("auto.json", complete)
	_menu()
	_choose("Load  ·  Autosave")
	_game._travel("hollow_mine", "landing")
	_interact_at("warden_seal")
	_check(_game._battle == null and _game._growth == won, "reported primary cannot respawn the boss or pay it again")
	_write("manual.json", '{"format_version":2}')
	_menu()
	_choose("Load  ·  Manual")
	_check("Unsupported save version 2" in _status() and _game._growth == won, "future version is shown without applying it")
	_write("manual.json", "{broken")
	_choose("Load  ·  Manual")
	_check("Corrupt save" in _status() and _game._growth == won, "unrecoverable corruption has a separate status")
	_write("manual.json", original[0])
	_choose("Back")

	_game._travel("reedmarch", "road")
	_game._begin_battle("random", "mire_fox")
	if _check(_finish(_game._battle, ["guard"]) == "defeat", "a later defeat offers checkpoint restore"):
		_exit("load_checkpoint")
		await process_frame
		_check(_game._trial.stage == "complete" and _game._state.map_id == "ashford" and _game._growth == won,
			"checkpoint restores the latest validated save instead of the initial state")


func _mount() -> void:
	_game = Exploration.instantiate()
	_game.prototype_override = "006"
	_game.save_directory = _directory
	_game._battle_seeds.seed = 64
	_game._loot_seeds.seed = 203
	_game.encounter_roll = func() -> float: return 0.99
	root.add_child(_game)


func _interact_at(id: String) -> void:
	for event: Dictionary in _game._map["events"]:
		if event["id"] == id:
			_game._player.position = _game._cell_center(event["at"])
			_game._interact()
			return
	_check(false, "map contains " + id)


func _menu() -> void:
	_game._hud._save_menu.pressed.emit()


func _choose(text: String) -> void:
	for button: Button in _game._hud._choices.get_children():
		if button.text == text:
			button.pressed.emit()
			return
	_check(false, "menu contains " + text)


func _exit(action: String) -> void:
	_game._battle.scene._view.exit_selected.emit(action)


func _request(battle: RefCounted, number: int, action: String) -> Dictionary:
	return {"battle_id": battle.start["battle_id"], "attempt": battle.start["attempt"],
		"request_id": number, "action": action}


func _finish(battle: RefCounted, kinds: Array) -> String:
	return Driver.finish(battle, Driver.prefer.bind(kinds)).get("result", {}).get("outcome", "")


func _tonic_then_guard(options: Array) -> Dictionary:
	return Driver.prefer(options, ["item", "guard"])


func _warden_option(options: Array, battle: RefCounted) -> Dictionary:
	var snapshot: Dictionary = battle.session.get_snapshot()
	for id: String in ["art/mend", "item/tonic", "attack"]:
		if id != "attack" and snapshot["units"][ROWAN]["hp"] > 19:
			continue
		for option: Dictionary in options:
			if option["option_id"] == id and option["enabled"]:
				var target := "e2" if id == "attack" and "e2" in option["target_ids"] else ROWAN
				return option.merged({"target_ids": [target]}, true) if target in option["target_ids"] else option
	return {}


func _equip_blade() -> void:
	_game._open_growth()
	var view: Control = _game._growth_scene._view
	view._tabs.get_child(view.EQUIPMENT_TAB).pressed.emit()
	view._equipment._slot_buttons.get_node("Slot_weapon").pressed.emit()
	view._equipment._candidates.get_child(0).pressed.emit()
	view._equipment._apply.pressed.emit()
	_game._growth_scene.close_requested.emit()


func _full_health() -> bool:
	var profiles: Dictionary = _game.growth_domain.build_profiles(_game._growth, _game._growth_catalog,
		_game._catalog)["context"]["party_by_unit"]
	for id: String in _game._growth["members"]:
		var member: Dictionary = _game._growth["members"][id]
		if member["hp"] != profiles[id]["stats"]["max_hp"] or member["ap"] != profiles[id]["stats"]["max_ap"]:
			return false
	return true


func _without_vitals(growth: Dictionary) -> Dictionary:
	var copy := growth.duplicate(true)
	for member: Dictionary in copy["members"].values():
		member.erase("hp")
		member.erase("ap")
	return copy


func _slot(slot: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(_file(slot + ".json"))
	return parsed if parsed is Dictionary else {}


func _status() -> String:
	return _game._hud._save_status.text


func _file(name: String) -> String:
	return FileAccess.get_file_as_string(_directory.path_join(name))


func _files() -> Array[String]:
	return [_file("manual.json"), _file("manual.bak.json"), _file("auto.json"), _file("auto.bak.json")]


func _write(name: String, source: String) -> void:
	var file := FileAccess.open(_directory.path_join(name), FileAccess.WRITE)
	file.store_string(source)
	file.close()


func _check(passed: bool, label: String) -> bool:
	_checks += 1
	if passed:
		print("PASS: ", label)
	else:
		_failures += 1
		printerr("FAIL: ", label)
	return passed
