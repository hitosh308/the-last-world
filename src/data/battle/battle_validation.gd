extends RefCounted

const STATS := [
	"max_hp", "max_ap", "physical_attack", "physical_defense", "art_power", "art_resistance", "speed",
]
const DAMAGE_MODIFIERS := ["variance_min", "variance_max", "crit_enabled", "crit_rate", "crit_multiplier"]
const INT_LIMIT := 9223372036854775808.0
const INT_MAX := 9223372036854775807

static var _whitespace := RegEx.create_from_string("[\\s\\p{Z}\\x{0085}]")

var _code: String
var _error: Variant


static func error(code: String, message: String, path: Variant = null) -> Dictionary:
	return {"code": code, "message": message, "path": path}


static func is_id(value: Variant) -> bool:
	return value is String and not value.is_empty() and _whitespace.search(value) == null


static func validate_catalog(value: Variant) -> Dictionary:
	var validator := new()
	validator._code = "invalid_catalog"
	var catalog := validator._catalog(value)
	return {"catalog": catalog if validator._error == null else null, "error": validator._error}


static func validate_start(value: Dictionary, catalog: Dictionary) -> Dictionary:
	var validator := new()
	validator._code = "invalid_start"
	var start := validator._start(value, catalog)
	return {"start": start if validator._error == null else null, "error": validator._error}


func _fail(path: String, message: String) -> bool:
	if _error == null:
		_error = error(_code, message, path)
	return false


func _object(value: Variant, keys: Array, path: String) -> bool:
	if not value is Dictionary:
		return _fail(path, "Expected an object.")
	for key in keys:
		if not value.has(key):
			var field := "%s.%s" % [path, key] if not path.is_empty() else String(key)
			return _fail(field, "Missing required field.")
	return true


func _integer(value: Variant, path: String, minimum: int = 0, maximum: int = INT_MAX) -> bool:
	if value is float and is_finite(value) and value == floor(value) and value >= 0.0 and value < INT_LIMIT:
		value = int(value)
	if value is int and value >= minimum and value <= maximum:
		return true
	return _fail(path, "Expected an integer between %d and %d." % [minimum, maximum])


func _version(value: Variant) -> bool:
	if not _integer(value, "version"):
		return false
	if int(value) == 1:
		return true
	_error = error("unsupported_version", "Expected battle data version 1.", "version")
	return false


func _id(value: Variant, path: String) -> bool:
	return is_id(value) or _fail(path, "Expected a non-empty ID without whitespace.")


func _string(value: Variant, path: String) -> bool:
	return value is String or _fail(path, "Expected a string.")


func _boolean(value: Variant, path: String) -> bool:
	return value is bool or _fail(path, "Expected a boolean.")


func _array(value: Variant, path: String) -> bool:
	return value is Array or _fail(path, "Expected an array.")


func _one_of(value: Variant, allowed: Array, path: String) -> bool:
	return (value is String and value in allowed) or _fail(path, "Expected one of %s." % [allowed])


func _number(value: Variant, path: String, minimum: float, maximum: float, inclusive: bool = true) -> bool:
	if (value is float or value is int) and is_finite(float(value)):
		var number := float(value)
		if number <= maximum and (number >= minimum if inclusive else number > minimum):
			return true
	return _fail(path, "Expected a finite number in the permitted range.")


func _catalog(value: Variant) -> Dictionary:
	var sections := ["characters", "enemies", "arts", "items", "formations"]
	if not _object(value, ["version", "damage_defaults"] + sections, "catalog") or not _version(value["version"]):
		return {}
	var defaults := _modifiers(value["damage_defaults"], {}, "damage_defaults")
	if _error != null:
		return {}
	for section in sections:
		if not _object(value[section], [], section):
			return {}
		for id in value[section]:
			if not _id(id, section):
				return {}

	var catalog := {"version": 1, "damage_defaults": defaults}
	for section in sections:
		catalog[section] = {}
	for section in ["arts", "items"]:
		for id in value[section]:
			catalog[section][id] = _action(value[section][id], defaults, "%s.%s" % [section, id], section == "arts")
			if _error != null:
				return {}
	for section in ["characters", "enemies"]:
		for id in value[section]:
			catalog[section][id] = _combatant(
				value[section][id], catalog["arts"], defaults, "%s.%s" % [section, id], section == "enemies"
			)
			if _error != null:
				return {}

	var encounters := {"random": {}, "fixed": {}}
	for id in value["formations"]:
		var path := "formations.%s" % id
		var formation := _formation(value["formations"][id], catalog["enemies"], path)
		if _error != null:
			return {}
		var seen: Dictionary = encounters[formation["kind"]]
		if seen.has(formation["encounter_id"]):
			_fail(path + ".encounter_id", "Duplicate encounter for this kind.")
			return {}
		seen[formation["encounter_id"]] = true
		catalog["formations"][id] = formation
	return catalog


func _combatant(value: Variant, arts: Dictionary, defaults: Dictionary, path: String, enemy: bool) -> Dictionary:
	var extra_key := "exp" if enemy else "art_ids"
	if not _object(value, ["name", "stats", "attack", "strength", extra_key], path):
		return {}
	if not _string(value["name"], path + ".name") or not _integer(value["strength"], path + ".strength", 1):
		return {}
	var stats := _stats(value["stats"], path + ".stats")
	if _error != null:
		return {}

	var attack := _action(value["attack"], defaults, path + ".attack", false)
	if _error != null:
		return {}
	if (attack["target"] != {"side": "opponent", "scope": "single", "condition": "alive"}
			or attack["effect"]["kind"] != "damage" or attack["effect"]["channel"] != "physical"):
		_fail(path + ".attack", "Basic attacks require physical damage and a living single opponent.")
		return {}
	var definition := {"name": value["name"], "stats": stats, "attack": attack, "strength": int(value["strength"])}
	if enemy:
		if _integer(value["exp"], path + ".exp"):
			definition["exp"] = int(value["exp"])
	else:
		definition["art_ids"] = _reference_ids(value["art_ids"], arts, path + ".art_ids")
	return definition


func _stats(value: Variant, path: String) -> Dictionary:
	if not _object(value, STATS, path):
		return {}
	var stats := {}
	for stat in STATS:
		var minimum := 1 if stat == "max_hp" else 0
		if not _integer(value[stat], path + "." + stat, minimum):
			return {}
		stats[stat] = int(value[stat])
	return stats


func _reference_ids(value: Variant, known: Dictionary, path: String, label: String = "art") -> Array:
	if not _array(value, path):
		return []
	var ids := []
	var seen := {}
	for index in range(value.size()):
		var id: Variant = value[index]
		var field := "%s[%d]" % [path, index]
		if not _id(id, field):
			return []
		if not known.has(id) or seen.has(id):
			_fail(field, "Unknown or duplicate %s ID." % label)
			return []
		seen[id] = true
		ids.append(id)
	return ids


func _formation(value: Variant, enemies: Dictionary, path: String) -> Dictionary:
	if not _object(value, ["encounter_id", "kind", "name", "escape_allowed", "enemy_slots"], path):
		return {}
	if (not _id(value["encounter_id"], path + ".encounter_id")
			or not _one_of(value["kind"], ["random", "fixed"], path + ".kind")
			or not _string(value["name"], path + ".name")
			or not _boolean(value["escape_allowed"], path + ".escape_allowed")
			or not _array(value["enemy_slots"], path + ".enemy_slots")):
		return {}
	if value["enemy_slots"].is_empty():
		_fail(path + ".enemy_slots", "Expected at least one enemy.")
		return {}

	var slots: Array = []
	var seen := {}
	var exp_total := 0
	for index in range(value["enemy_slots"].size()):
		var slot: Variant = value["enemy_slots"][index]
		var slot_path := "%s.enemy_slots[%d]" % [path, index]
		if (not _object(slot, ["unit_id", "enemy_id"], slot_path)
				or not _id(slot["unit_id"], slot_path + ".unit_id")
				or not _id(slot["enemy_id"], slot_path + ".enemy_id")):
			return {}
		if seen.has(slot["unit_id"]):
			_fail(slot_path + ".unit_id", "Duplicate enemy unit ID.")
			return {}
		if not enemies.has(slot["enemy_id"]):
			_fail(slot_path + ".enemy_id", "Unknown enemy definition.")
			return {}
		var exp_value: int = enemies[slot["enemy_id"]]["exp"]
		if exp_value > INT_MAX - exp_total:
			_fail(path + ".enemy_slots", "Total EXP cannot be represented as an integer.")
			return {}
		exp_total += exp_value
		seen[slot["unit_id"]] = true
		slots.append({"unit_id": slot["unit_id"], "enemy_id": slot["enemy_id"]})
	var formation := {
		"encounter_id": value["encounter_id"], "kind": value["kind"], "name": value["name"],
		"escape_allowed": value["escape_allowed"], "enemy_slots": slots,
	}
	if value.has("linked_part"):
		formation["linked_part"] = _linked_part(value["linked_part"], seen, path + ".linked_part")
	return formation


func _linked_part(value: Variant, units: Dictionary, path: String) -> Dictionary:
	if (not _object(value, ["core_id", "part_id", "kind"], path)
			or not _id(value["core_id"], path + ".core_id")
			or not _id(value["part_id"], path + ".part_id")
			or not _one_of(value["kind"], ["repair", "interference"], path + ".kind")):
		return {}
	if value["core_id"] == value["part_id"] or not units.has_all([value["core_id"], value["part_id"]]):
		_fail(path, "The core and the part must be distinct units in the formation.")
		return {}
	var part := {"core_id": value["core_id"], "part_id": value["part_id"], "kind": value["kind"]}
	if value["kind"] == "repair":
		if (not _object(value, ["amount", "charges"], path)
				or not _integer(value["amount"], path + ".amount", 1)
				or not _integer(value["charges"], path + ".charges", 1)):
			return {}
		part["amount"] = int(value["amount"])
		part["charges"] = int(value["charges"])
	else:
		if (not _object(value, ["damage_multiplier"], path)
				or not _number(value["damage_multiplier"], path + ".damage_multiplier", 0.0, 1.0, false)):
			return {}
		part["damage_multiplier"] = float(value["damage_multiplier"])
	return part


func _action(value: Variant, defaults: Dictionary, path: String, is_art: bool) -> Dictionary:
	if (not _object(value, ["name", "target", "ap_cost", "effect"], path)
			or not _string(value["name"], path + ".name")
			or not _integer(value["ap_cost"], path + ".ap_cost", 0, INT_MAX if is_art else 0)):
		return {}
	var target: Variant = value["target"]
	var target_path := path + ".target"
	if (not _object(target, ["side", "scope", "condition"], target_path)
			or not _one_of(target["side"], ["self", "ally", "opponent"], target_path + ".side")
			or not _one_of(target["scope"], ["single", "all"], target_path + ".scope")
			or not _one_of(target["condition"], ["alive", "ko"], target_path + ".condition")):
		return {}
	if target["side"] == "self" and (target["scope"] != "single" or target["condition"] != "alive"):
		_fail(target_path, "Self targeting requires single/alive.")
		return {}
	var effect := _effect(value["effect"], target, defaults, path + ".effect")
	return {
		"name": value["name"], "ap_cost": int(value["ap_cost"]), "effect": effect,
		"target": {"side": target["side"], "scope": target["scope"], "condition": target["condition"]},
	}


func _effect(value: Variant, target: Dictionary, defaults: Dictionary, path: String) -> Dictionary:
	if (not _object(value, ["kind"], path)
			or not _one_of(value["kind"], ["damage", "heal", "revive"], path + ".kind")):
		return {}
	if value["kind"] == "damage":
		if (not _object(value, ["channel", "power", "hit_rate", "modifiers"], path)
				or not _one_of(value["channel"], ["physical", "art"], path + ".channel")
				or not _number(value["power"], path + ".power", 0.0, INF, false)
				or not _number(value["hit_rate"], path + ".hit_rate", 0.0, 1.0)):
			return {}
		if target["condition"] != "alive":
			_fail(path, "Damage requires a living target.")
			return {}
		var modifiers := _modifiers(value["modifiers"], defaults, path + ".modifiers")
		return {
			"kind": "damage", "channel": value["channel"], "power": float(value["power"]),
			"hit_rate": float(value["hit_rate"]), "modifiers": modifiers,
		}

	if (not _object(value, ["resource", "mode", "amount", "stat"], path)
			or not _one_of(value["resource"], ["hp", "ap"], path + ".resource")
			or not _one_of(value["mode"], ["fixed", "ratio", "stat"], path + ".mode")
			or not _number(value["amount"], path + ".amount", 0.0, 1.0 if value["mode"] == "ratio" else INF, false)):
		return {}
	if value["mode"] == "stat":
		if not _one_of(value["stat"], STATS, path + ".stat"):
			return {}
	elif value["stat"] != null:
		_fail(path + ".stat", "Only stat-based recovery specifies a stat.")
		return {}
	if value["kind"] == "heal" and (target["side"] == "opponent" or target["condition"] != "alive"):
		_fail(path, "Healing requires a living ally or self.")
		return {}
	if value["kind"] == "revive" and (target["side"] != "ally" or target["condition"] != "ko" or value["resource"] != "hp"):
		_fail(path, "Revival requires HP recovery for a KO ally.")
		return {}
	return {
		"kind": value["kind"], "resource": value["resource"], "mode": value["mode"],
		"amount": float(value["amount"]), "stat": value["stat"],
	}


func _modifiers(value: Variant, defaults: Dictionary, path: String) -> Dictionary:
	if not _object(value, DAMAGE_MODIFIERS if defaults.is_empty() else [], path):
		return {}
	var modifiers := {}
	for key in value:
		var field := "%s.%s" % [path, key]
		match key:
			"crit_enabled":
				if not _boolean(value[key], field):
					return {}
				modifiers[key] = value[key]
				continue
			"crit_rate":
				if not _number(value[key], field, 0.0, 1.0):
					return {}
			"crit_multiplier":
				if not _number(value[key], field, 1.0, INF):
					return {}
			"variance_min", "variance_max":
				if not _number(value[key], field, 0.0, INF, false):
					return {}
			_:
				_fail(field, "Unknown damage modifier.")
				return {}
		modifiers[key] = float(value[key])
	var merged := defaults.merged(modifiers, true)
	if merged["variance_min"] > merged["variance_max"]:
		_fail(path, "Variance minimum exceeds its maximum.")
	return modifiers


func _start(value: Dictionary, catalog: Dictionary, profiles: Dictionary = {}) -> Dictionary:
	if (not _object(value, ["version", "battle_id", "attempt", "formation_id", "party",
			"active_slots", "inventory", "strength_overrides"], "start") or not _version(value["version"])
			or not _id(value["battle_id"], "battle_id") or not _integer(value["attempt"], "attempt", 1)
			or not _id(value["formation_id"], "formation_id") or not _array(value["party"], "party")
			or not _array(value["active_slots"], "active_slots")
			or not _object(value["inventory"], [], "inventory")
			or not _object(value["strength_overrides"], [], "strength_overrides")):
		return {}
	if not catalog["formations"].has(value["formation_id"]):
		_fail("formation_id", "Unknown formation.")
		return {}
	if value["active_slots"].size() != 4:
		_fail("active_slots", "Expected exactly four battle slots.")
		return {}

	var enemy_ids := {}
	for slot in catalog["formations"][value["formation_id"]]["enemy_slots"]:
		enemy_ids[slot["unit_id"]] = true
	var party := []
	var party_hp := {}
	var lynx_ids := {}
	for index in range(value["party"].size()):
		var path := "party[%d]" % index
		var member := _party_member(value["party"][index], catalog["characters"], path, profiles)
		if _error != null:
			return {}
		if party_hp.has(member["unit_id"]) or enemy_ids.has(member["unit_id"]):
			_fail(path + ".unit_id", "Duplicate combatant unit ID.")
			return {}
		if lynx_ids.has(member["lynx_id"]):
			_fail(path + ".lynx_id", "Duplicate Lynx ID.")
			return {}
		party.append(member)
		party_hp[member["unit_id"]] = member["hp"]
		lynx_ids[member["lynx_id"]] = true

	var active_slots: Array = []
	var living := false
	for index in range(4):
		var id: Variant = value["active_slots"][index]
		var path := "active_slots[%d]" % index
		if id != null:
			if not _id(id, path):
				return {}
			if not party_hp.has(id) or id in active_slots:
				_fail(path, "Unknown or duplicate party unit ID.")
				return {}
			living = living or party_hp[id] > 0
		active_slots.append(id)
	if not living:
		_fail("active_slots", "Expected at least one living party member in battle.")
		return {}

	var inventory := _id_counts(value["inventory"], catalog["items"], "inventory", 0)
	var strengths := _id_counts(value["strength_overrides"], party_hp.merged(enemy_ids), "strength_overrides", 1)
	return {
		"version": 1, "battle_id": value["battle_id"], "attempt": int(value["attempt"]),
		"formation_id": value["formation_id"], "party": party, "active_slots": active_slots,
		"inventory": inventory, "strength_overrides": strengths,
	}


func _party_member(value: Variant, characters: Dictionary, path: String, profiles: Dictionary) -> Dictionary:
	if (not _object(value, ["unit_id", "character_id", "lynx_id", "lynx_name", "hp", "ap"], path)
			or not _id(value["unit_id"], path + ".unit_id")
			or not _id(value["character_id"], path + ".character_id")
			or not _id(value["lynx_id"], path + ".lynx_id")
			or not _string(value["lynx_name"], path + ".lynx_name")):
		return {}
	if not characters.has(value["character_id"]):
		_fail(path + ".character_id", "Unknown character definition.")
		return {}
	var stats: Dictionary = characters[value["character_id"]]["stats"]
	if profiles.has(value["unit_id"]):
		stats = profiles[value["unit_id"]]["stats"]
	if not _integer(value["hp"], path + ".hp", 0, stats["max_hp"]) or not _integer(value["ap"], path + ".ap", 0, stats["max_ap"]):
		return {}
	return {
		"unit_id": value["unit_id"], "character_id": value["character_id"],
		"lynx_id": value["lynx_id"], "lynx_name": value["lynx_name"], "hp": int(value["hp"]), "ap": int(value["ap"]),
	}


func _id_counts(value: Dictionary, known: Dictionary, path: String, minimum: int) -> Dictionary:
	var counts := {}
	for id in value:
		if not _id(id, path):
			return {}
		var field := "%s.%s" % [path, id]
		if not known.has(id):
			_fail(field, "Unknown ID.")
			return {}
		if not _integer(value[id], field, minimum):
			return {}
		counts[id] = int(value[id])
	return counts
