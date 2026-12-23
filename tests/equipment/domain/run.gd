extends SceneTree

const Domain := preload("res://src/domain/lynx/growth_domain.gd")
const GrowthCatalog := preload("res://src/data/lynx/growth_catalog.gd")
const BattleCatalog := preload("res://src/data/battle/battle_catalog.gd")
const EquipmentCatalog := preload("res://src/data/equipment/equipment_catalog.gd")
const Loot := preload("res://src/domain/equipment/loot.gd")
const Exploration := preload("res://scenes/exploration.tscn")
const ExplorationScript := preload("res://src/game/exploration.gd")
const GrowthPort := preload("res://src/game/battle_integration/growth_port.gd")
const Party := preload("res://src/game/battle_integration/party.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const BattleAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const Driver := preload("res://tests/battle/integration/battle_driver.gd")

const ROWAN := "p_rowan"
const MIRA := "p_mira"
const SLOTS := ["weapon", "armor", "accessory_1", "accessory_2"]
const ENCOUNTER := "test-mine-1"
const LOOT_SEED := 781

var _checks := 0
var _failures := 0
var _growth: Dictionary
var _battle: Dictionary
var _rules: Dictionary
var _state: Dictionary
var _equipment: Dictionary


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var battle := BattleCatalog.load_catalog()
	if not _ok(battle, "load battle catalog"):
		quit(1)
		return
	_battle = battle["catalog"]
	var initial := LynxParty.load_trial(Party.initial(_battle), _battle, Domain)
	if not _ok(initial, "initialize the existing trial"):
		quit(1)
		return
	_growth = initial["growth"]
	_rules = initial["rules"]
	var equipment := EquipmentCatalog.load_catalog(_growth["jobs"], _battle["enemies"])
	if not _ok(equipment, "load equipment catalog"):
		quit(1)
		return
	_equipment = equipment["catalog"]
	_rarities()

	var old: Dictionary = initial["state"]
	old["members"][ROWAN]["equipment_ids"] = ["heat_band"]
	var upgraded := Domain.upgrade_to_v2(old, _growth, _battle)
	if not _ok(upgraded, "upgrade existing growth state"):
		quit(1)
		return
	_state = upgraded["state"]
	_check(old["version"] == 1 and not old.has("equipment_instances"), "v1 input remains detached")
	_equal(_state["members"][ROWAN]["equipment_ids"], ["heat_band"], "legacy equipment IDs are preserved")
	_equal(_state["inventory"], old["inventory"], "consumable inventory is preserved")
	_equal(_state["equipment_instances"], {}, "upgrade starts with empty shared ownership")
	_equal(_state["members"][ROWAN]["equipment_slots"].keys(), SLOTS, "slot dictionary order")
	_equal(_state["members"][ROWAN]["equipment_slots"].values(), [null, null, null, null], "all initial slots empty")
	# Pass a preloaded catalog through the production domain calls, so loot preparation uses only its inputs.
	_growth = _growth.merged({"equipment": _equipment})
	_state["equipment_instances"] = {
		"z_charm": _instance("reed_charm", "haste", 3),
		"a_charm": _instance("reed_charm", "haste", 1),
		"first_bead": _instance("wisp_bead", "ward", 2),
		"blade": _instance("reed_blade", "force", 2),
		"coat": _instance("reed_coat", "guard", 1),
		"staff": _instance("wisp_staff", "focus", 3),
	}
	_edits()
	_restore()
	_loot()
	_battle_return()
	_reedmarch_victory()
	print("PROTO-005B equipment: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, label: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		printerr(label)
	return condition


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s | expected %s, got %s" % [label, expected, actual])


func _ok(reply: Dictionary, label: String) -> bool:
	return _check(reply.has("error") and reply["error"] == null, "%s | %s" % [label, reply.get("error")])


func _instance(definition_id: String, affix_id: String, value: int) -> Dictionary:
	return {"definition_id": definition_id, "affixes": [{"id": affix_id, "value": value}]}


func _rarities() -> void:
	var catalog := _equipment.duplicate(true)
	for rarity in ["epic", "legendary"]:
		catalog["definitions"]["reed_coat"]["rarity"] = rarity
		var checked := EquipmentCatalog.validate(catalog, _growth["jobs"], _battle["enemies"])
		if _ok(checked, "catalog accepts " + rarity):
			_equal(checked["catalog"]["definitions"]["reed_coat"]["rarity"], rarity, "catalog preserves " + rarity)
	catalog["definitions"]["reed_coat"]["rarity"] = "unknown"
	var rejected := EquipmentCatalog.validate(catalog, _growth["jobs"], _battle["enemies"])
	_check(rejected["catalog"] == null and rejected["error"] != null
		and rejected["error"]["code"] == "invalid_catalog"
		and rejected["error"]["path"] == "definitions.reed_coat.rarity", "catalog rejects an unknown rarity")


func _slots(view: Dictionary, unit: String = ROWAN) -> Array:
	return view["equipment"]["members"][unit]["slots"]


func _command(view: Dictionary, unit: String, slot: String, instance: Variant) -> Dictionary:
	return {"view_id": view["view_id"], "revision": view["revision"], "action": "set_equipment",
		"unit_id": unit, "slot_id": slot, "instance_id": instance}


func _submit(port: GrowthPort, unit: String, slot: String, instance: Variant) -> bool:
	var reply := port.submit(_command(port.get_view(), unit, slot, instance))
	return _check(reply["ok"], "equip %s in %s on %s | %s" % [instance, slot, unit, reply["error"]])


func _reject(port: GrowthPort, command: Dictionary, code: String) -> void:
	var before := port.get_view()
	var reply := port.submit(command)
	_check(not reply["ok"] and reply["error"].get("code") == code,
		"expect rejection %s | %s" % [code, reply["error"]])
	_equal(reply["view"], before, "rejection returns the latest view for " + code)
	_equal(port.get_view(), before, "rejection leaves the view unchanged for " + code)


func _choose_link(port: GrowthPort, lynx_id: String) -> bool:
	var view := port.get_view()
	for choice: Dictionary in view["choices"]:
		if choice["unit_id"] == ROWAN and choice["lynx_instance_id"] == lynx_id and choice["enabled"]:
			var command := {"view_id": view["view_id"], "revision": view["revision"], "action": "choose",
				"option_id": choice["option_id"], "unit_id": null, "inherited_art_ids": []}
			return _check(port.submit(command)["ok"], "change Rowan's link to " + lynx_id)
	return _check(false, "missing link choice " + lynx_id)


func _edits() -> void:
	var game := Exploration.instantiate()
	game._catalog = _battle
	game._growth_catalog = _growth
	game._growth = _state
	game._mode = ExplorationScript.Mode.GROWTH
	var port := GrowthPort.new(game, "equipment-test")
	game._growth_port = port
	_edit_through_port(game, port)
	_state = game._growth
	game.free()


func _edit_through_port(game: Node, port: GrowthPort) -> void:
	var view := port.get_view()
	if not _check(view.get("version") == 2, "GrowthPort returns v2"):
		return
	_equal(view["members"][0]["equipment"], [], "legacy MemberView equipment is empty in v2")
	var slots := _slots(view)
	_equal(slots.map(func(slot: Dictionary) -> String: return slot["slot_id"]), SLOTS, "SlotView order")
	var choices: Array = slots[2]["candidates"]
	_equal(choices.map(func(candidate: Dictionary) -> String: return candidate["instance_id"]),
		["a_charm", "z_charm", "first_bead"], "candidates sort by definition then instance ID")
	var first: Dictionary = choices[0]["item"]
	var second: Dictionary = choices[1]["item"]
	for key in ["label", "rarity", "base_modifiers"]:
		_equal(first[key], second[key], "same definition shares " + key)
	_equal([first["affixes"][0]["value"], second["affixes"][0]["value"]], [1, 3], "affix values are per instance")
	var speed: int = view["members"][0]["stats"]["speed"]
	_equal(choices[0]["stat_changes"], [{"stat": "speed", "before": speed, "after": speed + 2}], "first charm preview")
	_equal(choices[1]["stat_changes"], [{"stat": "speed", "before": speed, "after": speed + 4}], "second charm preview")
	_equal(slots[0]["candidates"][1]["reason"], "incompatible_equipment", "wrong job is displayed")
	_equal(slots[0]["candidates"][1]["stat_changes"], [], "unavailable candidate has no preview")

	var stale := _command(view, ROWAN, "armor", "coat")
	if not _submit(port, ROWAN, "weapon", "blade"):
		return
	_reject(port, stale, "stale_revision")
	var current := port.get_view()
	var mismatched := _command(current, ROWAN, "armor", "coat")
	mismatched["view_id"] = "closed-screen"
	_reject(port, mismatched, "stale_view")
	_reject(port, _command(current, ROWAN, "head", "coat"), "invalid_equipment_slot")
	_reject(port, _command(current, ROWAN, "armor", "missing"), "equipment_not_owned")
	_reject(port, _command(current, ROWAN, "weapon", "coat"), "wrong_equipment_slot")
	_reject(port, _command(current, ROWAN, "weapon", "staff"), "incompatible_equipment")
	if not (_submit(port, ROWAN, "armor", "coat") and _submit(port, ROWAN, "accessory_1", "a_charm")):
		return
	_reject(port, _command(port.get_view(), ROWAN, "accessory_2", "a_charm"), "equipment_in_use")
	_reject(port, _command(port.get_view(), MIRA, "accessory_1", "a_charm"), "equipment_in_use")
	if not _submit(port, ROWAN, "accessory_2", "z_charm"):
		return
	current = port.get_view()
	var equipped := _slots(current)
	_equal(equipped.map(func(slot: Dictionary) -> String: return slot["current"]["instance_id"]),
		["blade", "coat", "a_charm", "z_charm"], "all four slots and both instances can be equipped")
	var accessory_options: Array = equipped[3]["candidates"]
	_equal(accessory_options.map(func(candidate: Dictionary) -> Variant: return candidate["instance_id"]),
		[null, "a_charm", "first_bead"], "unequip first, current excluded, equipped peer offered disabled")
	var changes: Array = accessory_options[2]["stat_changes"]
	_equal(changes.map(func(change: Dictionary) -> String: return change["stat"]),
		["art_resistance", "speed"], "preview contains only changed stats in battle order")
	_equal(accessory_options[0]["item"], null, "unequip candidate has null item")
	_equal(accessory_options[1]["reason"], "equipment_in_use", "equipped candidate is disabled")
	var repeated := port.submit(_command(current, ROWAN, "weapon", "blade"))
	_check(repeated["ok"] and repeated["view"] == current, "setting the same item is a no-op")
	var inherited := port.submit({"view_id": current["view_id"], "revision": current["revision"],
		"action": "set_inherited", "option_id": null, "unit_id": ROWAN, "inherited_art_ids": []})
	_check(inherited["ok"] and inherited["view"] == current, "v2 accepts the existing inherited art command")

	if not _choose_link(port, "lynx_mira"):
		return
	var disabled := port.get_view()
	var weapon: Dictionary = _slots(disabled)[0]
	_check(weapon["current"]["instance_id"] == "blade" and not weapon["current"]["enabled"]
		and weapon["current"]["reason"] == "incompatible_equipment", "link change retains and disables the weapon")
	_equal(weapon["candidates"][0]["stat_changes"], [], "unequipping an inactive weapon has no stat changes")
	var without_blade: Dictionary = game._growth.duplicate(true)
	without_blade["members"][ROWAN]["equipment_slots"]["weapon"] = null
	var built := Domain.build_profiles(without_blade, _growth, _battle)
	_equal(disabled["members"][0]["stats"], built["context"]["party_by_unit"][ROWAN]["stats"],
		"inactive weapon grants no starting or display bonuses")
	if not _choose_link(port, "lynx_rowan"):
		return
	var restored := port.get_view()
	_check(_slots(restored)[0]["current"]["enabled"], "eligible link reactivates the same weapon")
	_equal(restored["members"][0]["stats"], current["members"][0]["stats"], "link restoration restores the bonuses")
	if _submit(port, ROWAN, "accessory_2", null):
		var empty := port.get_view()
		_equal(_slots(empty)[3]["current"], null, "unequipping clears the slot")
		_check(game._growth["equipment_instances"].has("z_charm"), "unequipping keeps ownership")
		var no_op := port.submit(_command(empty, ROWAN, "accessory_2", null))
		_check(no_op["ok"] and no_op["view"] == empty, "unequipping an empty slot is a no-op")
		_submit(port, ROWAN, "accessory_2", "z_charm")
	game._mode = ExplorationScript.Mode.BATTLE
	var locked := port.get_view()
	_equal(_slots(locked)[0]["reason"], "battle_active", "battle locks equipment slot")
	_equal(_slots(locked)[0]["candidates"][0]["stat_changes"], [], "locked candidate has no preview")
	_check(_slots(locked)[0]["current"]["enabled"], "lock preserves active weapon effects")
	_reject(port, _command(locked, ROWAN, "weapon", null), "battle_active")


func _restore() -> void:
	var encoded := JSON.stringify(_state)
	var reply := Domain.validate_state(JSON.parse_string(encoded), _growth, _battle)
	if not _ok(reply, "restore v2 snapshot"):
		return
	_equal(reply["state"], _state, "snapshot round trip including rolled affixes and slots")
	_equal(reply["state"]["members"][ROWAN]["equipment_slots"].keys(), SLOTS, "restore normalizes slot order")
	_equal(Domain.upgrade_to_v2(_state, _growth, _battle)["state"], _state, "upgrade is idempotent")
	for invalid in ["duplicate", "wrong_slot", "missing_instance", "bad_affix", "extra_slot"]:
		var bad: Dictionary = _state.duplicate(true)
		match invalid:
			"duplicate":
				bad["members"][MIRA]["equipment_slots"]["accessory_1"] = "a_charm"
			"wrong_slot":
				bad["members"][MIRA]["equipment_slots"]["armor"] = "staff"
			"missing_instance":
				bad["equipment_instances"].erase("a_charm")
			"bad_affix":
				bad["equipment_instances"]["blade"]["affixes"][0]["value"] = 0
			"extra_slot":
				bad["members"][MIRA]["equipment_slots"]["accessory_3"] = null
		var rejected := Domain.validate_state(bad, _growth, _battle)
		_equal(rejected["error"]["code"], "invalid_state", "reject invalid v2 snapshot " + invalid)


func _loot() -> void:
	var enemy_ids := ["shale_bat", "warden"]
	var first := Loot.generate(_equipment, ENCOUNTER, "hollow_mine", enemy_ids, LOOT_SEED)
	var repeated := Loot.generate(_equipment, ENCOUNTER, "hollow_mine",
		["warden", "shale_bat", "shale_bat"], LOOT_SEED)
	_equal(first, repeated, "each enemy definition rolls once regardless of order and duplicate slots")
	var map_id := ENCOUNTER + ":equipment:map:hollow_mine"
	var warden_id := ENCOUNTER + ":equipment:enemy:warden"
	_check(first.has(warden_id) and first[warden_id]["definition_id"] == "warden_maul",
		"enemy-specific table keyed by enemy definition")
	var other_map := Loot.generate(_equipment, ENCOUNTER, "unlisted", enemy_ids, LOOT_SEED)
	_check(not other_map.has(map_id) and first[warden_id] == other_map[warden_id],
		"map and enemy loot sources are independent")
	_equal(Loot.generate(_equipment, ENCOUNTER, "hollow_mine", [], LOOT_SEED).get(map_id),
		first.get(map_id), "area roll depends on the map and frozen encounter")
	_check(Loot.generate(_equipment, ENCOUNTER, "hollow_mine", enemy_ids, LOOT_SEED + 1) != first,
		"changing the loot seed can change the drops")
	_equal(first, {
		map_id: _instance("wisp_bead", "focus", 3),
		warden_id: _instance("warden_maul", "force", 2),
	}, "fixed-seed drop IDs, definitions and affixes")
	var guaranteed := _equipment.duplicate(true)
	guaranteed["enemy_drops"]["shale_bat"] = {"shale_vest": 100}
	var bats := Loot.generate(guaranteed, ENCOUNTER, "unlisted", ["shale_bat", "shale_bat"], LOOT_SEED)
	_equal(bats.keys(), [ENCOUNTER + ":equipment:enemy:shale_bat"], "two guaranteed bats yield exactly one item")


func _finish(start: Dictionary, context: Dictionary, battle_seed: int, kind: String) -> Dictionary:
	var created := BattleAttempt.prepare(start, _battle, battle_seed, {"context": context, "rules": _rules})
	if not _ok(created, "start real session"):
		return {}
	var attempt: RefCounted = created["attempt"]
	root.add_child(attempt.scene)
	var applied: Dictionary = attempt.session._units[ROWAN]
	_equal(applied["stats"], context["party_by_unit"][ROWAN]["stats"], "real session starts with adjusted stats")
	_equal(applied["strength"], start["strength_overrides"][ROWAN], "real session uses original escape strength")
	var played := Driver.finish(attempt, func(options: Array) -> Dictionary: return Driver.prefer(options, [kind]))
	attempt.scene.free()
	return played


func _prepare(setup: Dictionary, result: Dictionary, loot_context: Variant, state: Dictionary = _state) -> Dictionary:
	return Domain.prepare_battle_return(state, _growth, _battle, setup["start"], setup["context"],
		setup["recipients"], result, loot_context)


func _battle_return() -> void:
	var setup := LynxParty.prepare_start(_state, _growth, _battle, Domain, "mine_bats", ENCOUNTER)
	if not _ok(setup, "prepare the real Lynx party with equipment"):
		return
	var bare: Dictionary = _state.duplicate(true)
	bare["members"][ROWAN]["equipment_slots"] = {"weapon": null, "armor": null, "accessory_1": null, "accessory_2": null}
	var original := Domain.build_profiles(bare, _growth, _battle)
	var start_stats: Dictionary = setup["context"]["party_by_unit"][ROWAN]["stats"]
	var base_stats: Dictionary = original["context"]["party_by_unit"][ROWAN]["stats"]
	_equal(start_stats["physical_attack"], base_stats["physical_attack"] + 6, "base and rolled weapon attack")
	_equal(start_stats["physical_defense"], base_stats["physical_defense"] + 3, "base and rolled armor defense")
	_equal(start_stats["speed"], base_stats["speed"] + 6, "both same-definition accessories affect speed")
	for stat in ["max_hp", "max_ap"]:
		_equal(start_stats[stat], base_stats[stat], stat + " remains governed by the growth rules")
	_equal(setup["start"]["strength_overrides"], original["strength_overrides"], "equipment leaves escape strength intact")
	var played := _finish(setup["start"], setup["context"], 17, "attack")
	if not _check(played.get("result", {}).get("outcome") == "victory", "real session reaches victory"):
		return
	var result: Dictionary = played["result"]
	var frozen := {"map_id": "hollow_mine", "loot_seed": LOOT_SEED}
	var input := _state.duplicate(true)
	var prepared := _prepare(setup, result, frozen)
	if not _ok(prepared, "return matches the adjusted start and prepares all rewards"):
		return
	var drops := Loot.generate(_equipment, ENCOUNTER, "hollow_mine", ["shale_bat"], LOOT_SEED)
	_check(not drops.is_empty(), "return fixture produces equipment")
	_equal(prepared["equipment_drops"], drops, "return uses map and the original formation's enemy definitions")
	_equal(prepared["state"]["equipment_instances"], _state["equipment_instances"].merged(drops), "shared equipment is awarded")
	_equal(prepared["state"]["revision"], input["revision"] + 1, "equipment and growth share a single revision")
	_check(prepared["state"]["members"][ROWAN]["exp"] > input["members"][ROWAN]["exp"]
		and prepared["state"]["owned_lynxes"]["lynx_rowan"]["learning"] > input["owned_lynxes"]["lynx_rowan"]["learning"],
		"the same detached candidate includes ordinary growth rewards")
	_equal(_state, input, "preparing a return leaves its input untouched")
	_equal(_prepare(setup, result, frozen), prepared, "resending the same return yields the same candidate")
	var committed := _prepare(setup, result, frozen, prepared["state"])
	_equal(committed["error"]["path"], "recipients.revision", "committed result cannot be granted again")
	var collision: Dictionary = _state.duplicate(true)
	collision["equipment_instances"].merge(drops)
	var duplicate := _prepare(setup, result, frozen, collision)
	_check(duplicate["state"] == null and duplicate["error"]["path"].begins_with("equipment_instances."),
		"an owned drop ID rejects the whole return candidate")
	prepared["equipment_drops"].clear()
	_equal(prepared["state"]["equipment_instances"], collision["equipment_instances"], "award summary is detached")

	var modified := setup.duplicate(true)
	modified["context"]["party_by_unit"][ROWAN]["stats"] = base_stats
	var wrong_start := _prepare(modified, result, frozen)
	_equal(wrong_start["error"]["path"], "context.party_by_unit.p_rowan.stats.physical_attack",
		"return rejects an unadjusted starting profile")
	var bad_loot := _prepare(setup, result, {"map_id": "hollow_mine", "loot_seed": -1})
	_check(bad_loot["state"] == null and bad_loot["error"]["path"] == "loot_context.loot_seed",
		"invalid loot context rejects the entire growth candidate")

	var retry := setup.duplicate(true)
	retry["start"]["attempt"] = 2
	var second := _finish(retry["start"], retry["context"], 101, "attack")
	if _check(second.get("result", {}).get("outcome") == "victory", "retried session reaches victory"):
		var retried := _prepare(retry, second["result"], frozen)
		_equal(retried.get("equipment_drops"), drops, "retry and different battle rolls leave encounter loot fixed")

	var escape := LynxParty.prepare_start(_state, _growth, _battle, Domain, "reedmarch_fox", "test-escape")
	var escaped := _finish(escape["start"], escape["context"], 17, "escape")
	if _check(escaped.get("result", {}).get("outcome") == "escaped", "real session reaches escape"):
		var no_drop := _prepare(escape, escaped["result"], {"map_id": "reedmarch", "loot_seed": LOOT_SEED})
		_equal(no_drop.get("equipment_drops"), {}, "escaping gives no equipment")
		_equal(no_drop["state"]["equipment_instances"], _state["equipment_instances"], "escape preserves owned equipment")


func _reedmarch_victory() -> void:
	var total_weight := 0
	for weight: int in _equipment["map_drops"]["reedmarch"].values():
		total_weight += weight
	_equal(total_weight, EquipmentCatalog.DROP_SCALE, "Reedmarch's common table always awards one item")

	var state := _state.duplicate(true)
	var starter_id := "starter_reed_coat"
	state["equipment_instances"] = {starter_id: _instance("reed_coat", "guard", 1)}
	state["members"][ROWAN]["equipment_slots"] = {"weapon": null, "armor": starter_id,
		"accessory_1": null, "accessory_2": null}
	state["members"][MIRA]["equipment_slots"] = {"weapon": null, "armor": null,
		"accessory_1": null, "accessory_2": null}
	var setup := LynxParty.prepare_start(state, _growth, _battle, Domain, "reedmarch_fox", "encounter-1")
	if not _ok(setup, "prepare the Reedmarch encounter with a starter coat"):
		return
	var played := _finish(setup["start"], setup["context"], 17, "attack")
	if not _check(played.get("result", {}).get("outcome") == "victory", "Reedmarch fox battle reaches victory"):
		return
	var frozen := {"map_id": "reedmarch", "loot_seed": 9}
	var prepared := _prepare(setup, played["result"], frozen, state)
	if not _ok(prepared, "prepare Reedmarch victory loot"):
		return
	var drops: Dictionary = prepared["equipment_drops"]
	var drop_id := "encounter-1:equipment:map:reedmarch"
	_equal(drops.keys(), [drop_id], "seed 9 gives exactly one map drop and no fox drop")
	_equal(drops.get(drop_id), _instance("reed_coat", "guard", 3), "seed 9 gives the same coat with guard +3")
	var built := Domain.build_growth_view(prepared["state"], _growth, _battle, "reedmarch-demo", true)
	if not _ok(built, "build the post-victory equipment comparison"):
		return
	var view: Dictionary = built["view"]
	var armor: Dictionary = _slots(view)[1]
	var candidates: Array = armor["candidates"].filter(
		func(row: Dictionary) -> bool: return row["instance_id"] == drop_id)
	if _check(candidates.size() == 1, "the new coat is offered alongside the equipped starter"):
		var before: int = view["members"][0]["stats"]["physical_defense"]
		_equal(candidates[0]["stat_changes"], [{"stat": "physical_defense", "before": before, "after": before + 2}],
			"comparing the coats shows the difference between guard +1 and guard +3")
