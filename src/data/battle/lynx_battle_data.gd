extends "res://src/data/battle/battle_validation.gd"

const RULES_PATH := "res://data/battle/lynx_rules.json"
const CONTRIBUTING_KINDS := ["attack", "art", "item"]
const PROFILE_KEYS := [
	"lynx_instance_id", "job_id", "stats", "art_ids", "sync", "link_gauge", "link_art_candidate_ids", "support_ids",
]


static func load_rules(catalog: Dictionary, path: String = RULES_PATH) -> Dictionary:
	var checked := validate_catalog(catalog)
	if checked["error"] != null:
		return {"rules": null, "error": checked["error"]}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"rules": null, "error": error(
			"invalid_catalog", "Cannot open Lynx rules: %s." % error_string(FileAccess.get_open_error()), path
		)}
	var json := JSON.new()
	if json.parse(file.get_as_text()) != OK:
		return {"rules": null, "error": error(
			"invalid_catalog", "Invalid JSON on line %d: %s" % [json.get_error_line(), json.get_error_message()], path
		)}
	return validate_rules(json.data, checked["catalog"])


## The base catalog must already have passed v1 validation.
static func validate_rules(value: Variant, catalog: Dictionary) -> Dictionary:
	var validator := new()
	validator._code = "invalid_catalog"
	var rules := validator._rules(value, catalog)
	return {"rules": rules if validator._error == null else null, "error": validator._error}


## The catalog and rules must already have passed validation.
static func validate_lynx_start(start: Dictionary, context: Variant, catalog: Dictionary, rules: Dictionary) -> Dictionary:
	var validator := new()
	validator._code = "invalid_start"
	var profiles := validator._profiles(context, catalog, rules)
	if validator._error != null:
		return {"start": null, "profiles": null, "error": validator._error}
	var checked := validator._start(start, catalog, profiles)
	if validator._error == null:
		validator._check_pairs(checked["party"], profiles)
	if validator._error != null:
		return {"start": null, "profiles": null, "error": validator._error}
	return {"start": checked, "profiles": profiles, "error": null}


func _record(value: Variant, keys: Array, path: String) -> bool:
	if not _object(value, keys, path):
		return false
	for key in value:
		if key not in keys:
			return _fail("%s.%s" % [path, key], "Unsupported field.")
	return true


func _rules(value: Variant, catalog: Dictionary) -> Dictionary:
	var sections := ["art_interference", "link_arts", "supports", "enemies", "enemy_actions"]
	var keys := ["version", "link_gauge_max", "sync_max", "gauge_gain", "mandatory_break_formations"] + sections
	if (not _record(value, keys, "rules") or not _version(value["version"])
			or not _integer(value["link_gauge_max"], "rules.link_gauge_max", 1)
			or not _integer(value["sync_max"], "rules.sync_max", 1)
			or not _array(value["mandatory_break_formations"], "rules.mandatory_break_formations")):
		return {}
	if not value["mandatory_break_formations"].is_empty():
		_fail("rules.mandatory_break_formations", "Mandatory breaks are unsupported.")
		return {}
	for section in sections:
		var path: String = "rules." + section
		if not _object(value[section], [], path):
			return {}
		for id in value[section]:
			if not _id(id, path):
				return {}

	var rules := {
		"version": 1, "link_gauge_max": int(value["link_gauge_max"]), "sync_max": int(value["sync_max"]),
		"gauge_gain": _gauge_gain(value["gauge_gain"]), "mandatory_break_formations": [],
	}
	if _error != null:
		return {}
	for section in sections:
		rules[section] = {}
	var defaults: Dictionary = catalog["damage_defaults"]
	for id in value["enemy_actions"]:
		var path: String = "rules.enemy_actions." + id
		var action := _rule_action(value["enemy_actions"][id], defaults, path)
		if _error != null:
			return {}
		if not _interfering_action(action) or action["target"]["scope"] != "single":
			_fail(path, "Expected damage against a single living opponent.")
			return {}
		rules["enemy_actions"][id] = action
	for id in value["enemies"]:
		var path: String = "rules.enemies." + id
		if not catalog["enemies"].has(id):
			_fail(path, "Unknown enemy definition.")
			return {}
		rules["enemies"][id] = _enemy(value["enemies"][id], rules["enemy_actions"], path)
		if _error != null:
			return {}
	for id in value["art_interference"]:
		var path: String = "rules.art_interference." + id
		if not catalog["arts"].has(id) or not _interfering_action(catalog["arts"][id]):
			_fail(path, "Expected a known art that damages living opponents.")
			return {}
		rules["art_interference"][id] = _interference(value["art_interference"][id], path)
		if _error != null:
			return {}
	for id in value["link_arts"]:
		rules["link_arts"][id] = _link_art(value["link_arts"][id], defaults, rules, "rules.link_arts." + id)
		if _error != null:
			return {}
	for id in value["supports"]:
		rules["supports"][id] = _support(value["supports"][id], rules["sync_max"], "rules.supports." + id)
		if _error != null:
			return {}
	_check_reward_totals(catalog["formations"], rules["enemies"])
	return rules


func _gauge_gain(value: Variant) -> Dictionary:
	const PATH := "rules.gauge_gain"
	if (not _record(value, ["base_by_kind", "effective_bonus"], PATH)
			or not _object(value["base_by_kind"], [], PATH + ".base_by_kind")
			or not _integer(value["effective_bonus"], PATH + ".effective_bonus")):
		return {}
	var base := {}
	for kind in value["base_by_kind"]:
		var field := "%s.base_by_kind.%s" % [PATH, kind]
		if not _one_of(kind, CONTRIBUTING_KINDS + ["guard"], field) or not _integer(value["base_by_kind"][kind], field):
			return {}
		base[kind] = int(value["base_by_kind"][kind])
	return {"base_by_kind": base, "effective_bonus": int(value["effective_bonus"])}


func _rule_action(value: Variant, defaults: Dictionary, path: String) -> Dictionary:
	if (not _record(value, ["name", "target", "ap_cost", "effect"], path)
			or not _record(value["target"], ["side", "scope", "condition"], path + ".target")
			or not _object(value["effect"], ["kind"], path + ".effect")):
		return {}
	var keys := ["kind", "channel", "power", "hit_rate", "modifiers"] if value["effect"]["kind"] == "damage" else [
		"kind", "resource", "mode", "amount", "stat",
	]
	if not _record(value["effect"], keys, path + ".effect"):
		return {}
	return _action(value, defaults, path, false)


func _interfering_action(action: Dictionary) -> bool:
	return (action["effect"]["kind"] == "damage" and action["target"]["side"] == "opponent"
			and action["target"]["condition"] == "alive")


func _interference(value: Variant, path: String) -> Dictionary:
	if (not _record(value, ["channel", "power"], path) or not _id(value["channel"], path + ".channel")
			or not _integer(value["power"], path + ".power", 1)):
		return {}
	return {"channel": value["channel"], "power": int(value["power"])}


func _link_art(value: Variant, defaults: Dictionary, rules: Dictionary, path: String) -> Dictionary:
	var keys := ["action", "gauge_cost", "min_sync", "pair_lock", "interference", "sync_power_bonus_percent"]
	if (not _record(value, keys, path)
			or not _integer(value["gauge_cost"], path + ".gauge_cost", 1, rules["link_gauge_max"])
			or not _integer(value["min_sync"], path + ".min_sync", 0, rules["sync_max"])
			or not _integer(value["sync_power_bonus_percent"], path + ".sync_power_bonus_percent", 0, 100)):
		return {}
	var action := _rule_action(value["action"], defaults, path + ".action")
	if _error != null:
		return {}
	if value["sync_power_bonus_percent"] > 0 and action["effect"]["kind"] != "damage":
		_fail(path + ".sync_power_bonus_percent", "Only damage supports a sync power bonus.")
		return {}
	var interference: Variant = null
	if value["interference"] != null:
		if not _interfering_action(action):
			_fail(path + ".interference", "Interference requires damage against living opponents.")
			return {}
		interference = _interference(value["interference"], path + ".interference")

	var lock: Variant = value["pair_lock"]
	if lock != null:
		var lock_path := path + ".pair_lock"
		if (not _record(lock, ["unit_id", "lynx_instance_id"], lock_path)
				or not _id(lock["unit_id"], lock_path + ".unit_id")
				or not _id(lock["lynx_instance_id"], lock_path + ".lynx_instance_id")):
			return {}
		lock = {"unit_id": lock["unit_id"], "lynx_instance_id": lock["lynx_instance_id"]}
	return {
		"action": action, "gauge_cost": int(value["gauge_cost"]), "min_sync": int(value["min_sync"]),
		"pair_lock": lock, "interference": interference, "sync_power_bonus_percent": int(value["sync_power_bonus_percent"]),
	}


func _support(value: Variant, sync_max: int, path: String) -> Dictionary:
	if (not _record(value, ["trigger", "min_sync", "once_per_round", "gauge_gain"], path)
			or not _one_of(value["trigger"], ["guard_resolved"], path + ".trigger")
			or not _integer(value["min_sync"], path + ".min_sync", 0, sync_max)
			or not _boolean(value["once_per_round"], path + ".once_per_round")
			or not _integer(value["gauge_gain"], path + ".gauge_gain", 1)):
		return {}
	if not value["once_per_round"]:
		_fail(path + ".once_per_round", "Support must be limited to once per round.")
		return {}
	return {
		"trigger": "guard_resolved", "once_per_round": true,
		"min_sync": int(value["min_sync"]), "gauge_gain": int(value["gauge_gain"]),
	}


func _enemy(value: Variant, actions: Dictionary, path: String) -> Dictionary:
	if (not _record(value, ["learning", "sync", "field"], path)
			or not _integer(value["learning"], path + ".learning")
			or not _integer(value["sync"], path + ".sync")):
		return {}
	var field: Variant = null
	if value["field"] != null:
		field = _field(value["field"], actions, path + ".field")
	return {"learning": int(value["learning"]), "sync": int(value["sync"]), "field": field}


func _field(value: Variant, actions: Dictionary, path: String) -> Dictionary:
	if (not _record(value, ["maximum", "break_rounds", "affinity_percent", "dependent_action_id"], path)
			or not _integer(value["maximum"], path + ".maximum", 1)
			or not _integer(value["break_rounds"], path + ".break_rounds", 1, INT_MAX - 2)
			or not _id(value["dependent_action_id"], path + ".dependent_action_id")
			or not _object(value["affinity_percent"], [], path + ".affinity_percent")):
		return {}
	if not actions.has(value["dependent_action_id"]):
		_fail(path + ".dependent_action_id", "Unknown enemy action.")
		return {}
	var affinities := {}
	for channel in value["affinity_percent"]:
		if (not _id(channel, path + ".affinity_percent")
				or not _integer(value["affinity_percent"][channel], path + ".affinity_percent." + channel)):
			return {}
		affinities[channel] = int(value["affinity_percent"][channel])
	return {
		"maximum": int(value["maximum"]), "break_rounds": int(value["break_rounds"]),
		"affinity_percent": affinities, "dependent_action_id": value["dependent_action_id"],
	}


func _check_reward_totals(formations: Dictionary, enemies: Dictionary) -> void:
	for id in formations:
		var totals := {"learning": 0, "sync": 0}
		for slot in formations[id]["enemy_slots"]:
			var enemy: Dictionary = enemies.get(slot["enemy_id"], {})
			for key in totals:
				var amount: int = enemy.get(key, 0)
				if amount > INT_MAX - totals[key]:
					_fail("formations.%s.enemy_slots" % id, "Total %s cannot be represented as an integer." % key)
					return
				totals[key] += amount


func _profiles(context: Variant, catalog: Dictionary, rules: Dictionary) -> Dictionary:
	if (not _object(context, ["version", "party_by_unit"], "context") or not _version(context["version"])
			or not _object(context["party_by_unit"], [], "context.party_by_unit")):
		return {}
	var profiles := {}
	for id in context["party_by_unit"]:
		if not _id(id, "context.party_by_unit"):
			return {}
		var path: String = "context.party_by_unit." + id
		var value: Variant = context["party_by_unit"][id]
		if (not _object(value, PROFILE_KEYS, path) or not _id(value["lynx_instance_id"], path + ".lynx_instance_id")
				or not _id(value["job_id"], path + ".job_id")
				or not _integer(value["sync"], path + ".sync", 0, rules["sync_max"])
				or not _integer(value["link_gauge"], path + ".link_gauge", 0, rules["link_gauge_max"])):
			return {}
		profiles[id] = {
			"lynx_instance_id": value["lynx_instance_id"], "job_id": value["job_id"],
			"stats": _stats(value["stats"], path + ".stats"),
			"art_ids": _reference_ids(value["art_ids"], catalog["arts"], path + ".art_ids"),
			"link_art_candidate_ids": _reference_ids(
				value["link_art_candidate_ids"], rules["link_arts"], path + ".link_art_candidate_ids", "link art"
			),
			"support_ids": _reference_ids(value["support_ids"], rules["supports"], path + ".support_ids", "support"),
			"sync": int(value["sync"]), "link_gauge": int(value["link_gauge"]),
		}
		if _error != null:
			return {}
	return profiles


func _check_pairs(party: Array, profiles: Dictionary) -> void:
	for member in party:
		var id: String = member["unit_id"]
		var path := "context.party_by_unit." + id
		if not profiles.has(id):
			_fail(path, "Missing combat profile.")
			return
		if member["lynx_id"] != profiles[id]["lynx_instance_id"]:
			_fail(path + ".lynx_instance_id", "Combat profile and start must use the same Lynx instance.")
			return
	if profiles.size() != party.size():
		_fail("context.party_by_unit", "Profiles must match the starting party.")
