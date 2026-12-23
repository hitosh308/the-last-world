extends SceneTree

const Exploration := preload("res://scenes/exploration.tscn")
const Driver := preload("res://tests/battle/integration/battle_driver.gd")
const Loot := preload("res://src/domain/equipment/loot.gd")
const ROWAN := "p_rowan"
const MIRA := "p_mira"
const COAT := "starter_reed_coat"
const BLADE := "starter_reed_blade"
const REEDMARCH_DROP := "encounter-1:equipment:map:reedmarch"

var _game: Node
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_mount("004", true)
	_check("004 retains its v1 GrowthView and ignores the demo flag",
		_game._growth["version"] == 1 and not _game._demo_enabled)
	_check("004 retains the original fox and Warden attack stats",
		_game._catalog["enemies"]["fox"]["stats"]["physical_attack"] == 16
		and _game._catalog["enemies"]["warden"]["stats"]["physical_attack"] == 20)
	_game.free()
	await _demo_route()
	await _trial_recovery()
	await _retry_and_restore()
	print("EQUIPMENT INTEGRATION: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _mount(prototype: String, demo: bool) -> void:
	_game = Exploration.instantiate()
	_game.prototype_override = prototype
	_game.demo_override = demo
	_game._battle_seeds.seed = 64
	_game._loot_seeds.seed = 203
	_game.encounter_roll = func() -> float: return 0.99
	root.add_child(_game)


func _demo_route() -> void:
	_mount("005", true)
	var initial: Dictionary = _game._growth.duplicate(true)
	_check("005 checkpoints the validated v2 state with Rowan's demo starter coat",
		initial["version"] == 2 and initial == _game._checkpoint["growth"]
		and initial["equipment_instances"][COAT] == _coat(1) and _equipped_armor() == COAT)
	_game._travel("reedmarch", "road")
	var table: Dictionary = _game._map["random"]
	var encounter: String = _game._meter.advance(208.0)
	_check("demo forces the first walking encounter to be the fox using normal entry distance",
		encounter == "mire_fox" and table["chance"] == 0.18)
	var position: Vector2 = _game._player.position
	_game._begin_battle("random", encounter)
	var battle: RefCounted = _game._battle
	if not _check("first demo battle freezes the specified ID, map and seeds",
			battle != null and battle.start["battle_id"] == "encounter-1" and battle.seed == 17
			and battle.loot_context == {"map_id": "reedmarch", "loot_seed": 9}):
		_game.free()
		return
	if not _check("ordinary attacks win the demo", _fight(battle, "attack") == "victory"):
		_game.free()
		return
	var pending: Dictionary = _game._state.pending_battle()

	# A duplicate loot ID makes 005B reject the entire return candidate.
	_game._growth["equipment_instances"][REEDMARCH_DROP] = _coat(1)
	var conflicting: Dictionary = _game._growth.duplicate(true)
	battle.scene._view.exit_selected.emit("return")
	_check("a failed commit leaves growth, location, ledger and HUD unchanged and re-enables selection",
		_game._growth == conflicting and _game._state.pending_battle() == pending
		and _game._applied_attempts.is_empty() and _game._player.position == position
		and _game._hud._equipment_notice.text.is_empty() and not _game._exit_busy
		and not battle.scene._exit_succeeded and battle.last_exit_request == 1)
	_game._growth["equipment_instances"].erase(REEDMARCH_DROP)
	_game._exit_battle(_exit(battle, 1, "return"), battle.scene)
	_check("resending the rejected request does not commit", _game._growth == initial)
	battle.scene._view.exit_selected.emit("return")
	var committed: Dictionary = _game._growth.duplicate(true)
	_check("return commits growth, loot and the ledger under the exit lock before showing the HUD",
		_game._exit_busy and battle.scene._exit_succeeded and _game._state.pending_battle().is_empty()
		and committed["revision"] == initial["revision"] + 1 and committed["members"][ROWAN]["exp"] > 0
		and committed["equipment_instances"].get(REEDMARCH_DROP) == _coat(3)
		and _game._applied_attempts == {"encounter-1": 1} and not _game._hud.is_visible_in_tree()
		and _game._hud._equipment_notice.text.is_empty())
	_game._exit_battle(_exit(battle, 3, "return"), battle.scene)
	await process_frame
	_check("the player returns to the same position and observes one named reward",
		_game._growth == committed and _game._player.position == position
		and _game._hud._equipment_notice.text == "Equipment acquired\n葦織りの上着"
		and not _game._exit_busy and _game._meter._table == table)
	_open_growth()
	var growth_scene: Control = _game._growth_scene
	var view: Dictionary = _game._growth_port.get_view()
	var old_defense: int = view["members"][0]["stats"]["physical_defense"]
	var armor: Dictionary = _slot(view, "armor")
	var candidate: Dictionary = _candidate(armor, REEDMARCH_DROP)
	_check("the real G screen receives both coat instances and a physical defense gain of two",
		growth_scene._shown == view and view["version"] == 2 and armor["current"]["instance_id"] == COAT
		and candidate.get("stat_changes") == [{"stat": "physical_defense", "before": old_defense, "after": old_defense + 2}])
	_equip_in_view("armor", REEDMARCH_DROP)
	_check("confirming the coat through Equipment equips the owned reward while keeping the old coat",
		_equipped_armor() == REEDMARCH_DROP and _game._growth["equipment_instances"][COAT] == _coat(1))
	_equip_in_view("weapon", BLADE)
	var active := _slot(_game._growth_port.get_view(), "weapon")
	_check("Rowan can equip the starter blade with Cinder", active["current"]["enabled"])
	_swap_link("lynx_mira")
	var inactive := _slot(_game._growth_port.get_view(), "weapon")
	_check("changing Rowan's link to Dew disables the blade while preserving its slot",
		inactive["current"]["instance_id"] == BLADE and not inactive["current"]["enabled"]
		and inactive["current"]["reason"] == "incompatible_equipment")
	_swap_link("lynx_rowan")
	_check("restoring the Cinder link reactivates the same blade",
		_slot(_game._growth_port.get_view(), "weapon")["current"] == active["current"])
	growth_scene.close_requested.emit()
	_game._begin_battle("random", "mire_fox")
	var next: RefCounted = _game._battle
	_check("next real battle starts with the compared defense exactly once",
		next != null and next.session._units[ROWAN]["stats"]["physical_defense"] == old_defense + 2
		and next.session._units[ROWAN]["stats"] == next.lynx["context"]["party_by_unit"][ROWAN]["stats"])
	if next != null and _check("the next fox battle allows escape", _fight(next, "escape") == "escaped"):
		var owned: Dictionary = _game._growth["equipment_instances"].duplicate(true)
		next.scene._view.exit_selected.emit("return")
		await process_frame
		_check("escape carries the loadout and gives no equipment or loot notice",
			_game._growth["equipment_instances"] == owned and _equipped_armor() == REEDMARCH_DROP
			and _game._hud._equipment_notice.text.is_empty())
	_game.free()


func _trial_recovery() -> void:
	_mount("005", false)
	_check("005 lowers the fox and Warden attack stats without changing their HP",
		_game._catalog["enemies"]["fox"]["stats"]["physical_attack"] == 11
		and _game._catalog["enemies"]["warden"]["stats"]["physical_attack"] == 14
		and _game._catalog["enemies"]["warden"]["stats"]["max_hp"] == 64)
	var members: Dictionary = _game._growth["members"]
	members[ROWAN]["hp"] = 24
	members[ROWAN]["ap"] = 2
	members[MIRA]["hp"] = 0
	members[MIRA]["ap"] = 1
	_game._travel("reedmarch", "road")
	_game._begin_battle("random", "mire_fox")
	var fight: RefCounted = _game._battle
	if not _check("a wounded 005 party can win a fox encounter with attacks",
			fight != null and _fight(fight, "attack") == "victory"):
		_game.free()
		return
	var result: Dictionary = fight.session.get_result()
	_check("the combat result still shows spent AP and a knocked-out ally",
		result["party_vitals"][ROWAN]["ap"] == 2 and result["party_vitals"][MIRA]["hp"] == 0)
	fight.scene._view.exit_selected.emit("return")
	await process_frame
	var profiles: Dictionary = _game.growth_domain.build_profiles(
		_game._growth, _game._growth_catalog, _game._catalog)["context"]["party_by_unit"]
	var restored := true
	for unit_id in _game._growth["members"]:
		var stats: Dictionary = profiles[unit_id]["stats"]
		var member: Dictionary = _game._growth["members"][unit_id]
		restored = restored and member["hp"] == stats["max_hp"] and member["ap"] == stats["max_ap"]
	_check("005 victory return refills all HP and AP, including the knocked-out ally, in one revision",
		restored and _game._growth["revision"] == 1)
	_game._growth["members"][ROWAN]["ap"] = 2
	_game._begin_battle("random", "mire_fox")
	var fleeing: RefCounted = _game._battle
	if _check("the 005 party can still escape the fox", fleeing != null and _fight(fleeing, "escape") == "escaped"):
		fleeing.scene._view.exit_selected.emit("return")
		await process_frame
		_check("escape return does not refill spent AP", _game._growth["members"][ROWAN]["ap"] == 2)
	_game.free()


func _retry_and_restore() -> void:
	_mount("005", false)
	var initial: Dictionary = _game._checkpoint["growth"].duplicate(true)
	_game._travel("reedmarch", "road")
	_check("regular 005 uses the ordinary encounter table and an unrolled starter coat",
		_game._meter.advance(208.0).is_empty() and initial["equipment_instances"][COAT]["affixes"].is_empty())
	_game._travel("hollow_mine", "landing")
	_game._player.position = Vector2(304, 368)
	var position: Vector2 = _game._player.position
	var battle_rng := RandomNumberGenerator.new()
	battle_rng.seed = 64
	var loot_rng := RandomNumberGenerator.new()
	loot_rng.seed = 203
	_game._interact()
	var first: RefCounted = _game._battle
	if not _check("the Warden freezes its map and uses independently seeded streams",
			first != null and first.seed == battle_rng.randi()
			and first.loot_context == {"map_id": "hollow_mine", "loot_seed": loot_rng.randi()}):
		_game.free()
		return
	if not _check("a Warden defeat leaves equipment, slots and the ledger intact",
			_fight(first, "guard") == "defeat" and _game._growth == initial and _game._applied_attempts.is_empty()):
		_game.free()
		return
	var pending: Dictionary = _game._state.pending_battle()
	first.scene._view.exit_selected.emit("retry")
	await process_frame
	var retry: RefCounted = _game._battle
	_check("retry preserves both seeds, map, original position and battle ID and uses a new attempt",
		retry != first and retry.start == first.start.merged({"attempt": 2}, true)
		and retry.loot_context == first.loot_context and retry.seed == first.seed
		and _game._battle_seeds.state == battle_rng.state and _game._loot_seeds.state == loot_rng.state
		and _game._state.pending_battle() == pending)
	var result := Driver.finish(retry, _warden_option.bind(retry))
	if not _check("the Warden is beatable on retry", result.get("result", {}).get("outcome") == "victory"):
		_game.free()
		return
	var drops := Loot.generate(_game._growth_catalog["equipment"], first.start["battle_id"],
		"hollow_mine", ["warden", "fox"], first.loot_context["loot_seed"])
	var unique_id: String = first.start["battle_id"] + ":equipment:enemy:warden"
	_game._exit_battle(_exit(first, 2, "return"), retry.scene)
	_check("a return request from the old attempt cannot use the current result",
		retry.last_exit_request == 0 and _game._growth == initial)
	retry.scene._view.exit_selected.emit("return")
	await process_frame
	_check("Warden victory commits the original roll including the guaranteed enemy reward",
		_game._growth["equipment_instances"] == initial["equipment_instances"].merged(drops)
		and drops[unique_id]["definition_id"] == "warden_maul"
		and "番人の大槌" in _game._hud._equipment_notice.text
		and _game._applied_attempts == {first.start["battle_id"]: 2} and _game._player.position == position)
	_open_growth()
	_equip_in_view("weapon", BLADE)
	_game._growth_scene.close_requested.emit()
	_game._interact()
	var rematch: RefCounted = _game._battle
	if _check("a later defeat permits restoring the checkpoint with a changed loadout",
			rematch != null and _fight(rematch, "guard") == "defeat"
			and _game._growth["members"][ROWAN]["equipment_slots"]["weapon"] == BLADE
			and rematch.loot_context["loot_seed"] == loot_rng.randi()):
		rematch.scene._view.exit_selected.emit("load_checkpoint")
		await process_frame
		_check("checkpoint restores both equipment ownership and occupied slots along with exploration",
			_game._growth == initial and _game._state.map_id == "ashford"
			and _game._player.position == Vector2(336, 400) and _game._battle == null)
		_game._travel("reedmarch", "road")
		_game._begin_battle("random", "mire_fox")
		_check("the checkpoint leaves the encounter ID and loot streams moving forward",
			_game._battle.start["battle_id"] == "encounter-3"
			and _game._battle.loot_context["loot_seed"] == loot_rng.randi()
			and _game._applied_attempts == {first.start["battle_id"]: 2})
	_game.free()


func _open_growth() -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_G
	event.pressed = true
	_game._input(event)


func _equip_in_view(slot_id: String, instance_id: String) -> void:
	var view: Control = _game._growth_scene._view
	view._tabs.get_child(view.EQUIPMENT_TAB).pressed.emit()
	view._equipment._slot_buttons.get_node("Slot_" + slot_id).pressed.emit()
	var candidates: Array = _slot(_game._growth_port.get_view(), slot_id)["candidates"]
	for index in candidates.size():
		if candidates[index]["instance_id"] == instance_id:
			view._equipment._candidates.get_child(index).pressed.emit()
			view._equipment._apply.pressed.emit()
			return


func _swap_link(instance_id: String) -> void:
	var scene: Control = _game._growth_scene
	for choice: Dictionary in scene._shown["choices"]:
		if choice["kind"] == "swap_link" and choice["unit_id"] == ROWAN and choice["lynx_instance_id"] == instance_id:
			scene._choose(choice)
			scene._confirm_choice()
			return


func _equipped_armor() -> Variant:
	return _game._growth["members"][ROWAN]["equipment_slots"]["armor"]


func _slot(view: Dictionary, slot_id: String) -> Dictionary:
	for slot: Dictionary in view["equipment"]["members"][ROWAN]["slots"]:
		if slot["slot_id"] == slot_id:
			return slot
	return {}


func _candidate(slot: Dictionary, id: String) -> Dictionary:
	for candidate: Dictionary in slot["candidates"]:
		if candidate["instance_id"] == id:
			return candidate
	return {}


func _coat(guard: int) -> Dictionary:
	return {"definition_id": "reed_coat", "affixes": [{"id": "guard", "value": guard}]}


func _fight(battle: RefCounted, tactic: String) -> String:
	return Driver.finish(battle, Driver.prefer.bind([tactic])).get("result", {}).get("outcome", "")


func _warden_option(options: Array, battle: RefCounted) -> Dictionary:
	var snapshot: Dictionary = battle.session.get_snapshot()
	var rowan_hp: int = snapshot["units"][ROWAN]["hp"]
	var priorities := ["attack"]
	if rowan_hp == 0:
		priorities.push_front("item/salts")
	elif rowan_hp < 20:
		if snapshot["request"]["actor_id"] != ROWAN or rowan_hp < 12:
			priorities.push_front("item/tonic")
		priorities.push_front("art/mend")
	for id: String in priorities:
		for option: Dictionary in options:
			if option["option_id"] == id and option["enabled"]:
				var target := "e2" if id == "attack" and "e2" in option.get("target_ids", []) else ROWAN
				return option.merged({"target_ids": [target]}, true) if target in option.get("target_ids", []) else option
	return {}


func _exit(battle: RefCounted, number: int, action: String) -> Dictionary:
	return {"battle_id": battle.start["battle_id"], "attempt": battle.start["attempt"],
		"request_id": number, "action": action}


func _check(label: String, passed: bool) -> bool:
	_checks += 1
	if passed:
		print("PASS: ", label)
	else:
		_failures += 1
		printerr("FAIL: ", label)
	return passed
