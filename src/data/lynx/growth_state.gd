extends "res://src/data/lynx/value_reader.gd"

const Catalog := preload("res://src/data/lynx/growth_catalog.gd")
const Rules := preload("res://src/domain/lynx/growth_rules.gd")
const EquipmentCatalog := preload("res://src/data/equipment/equipment_catalog.gd")
const EquipmentState := preload("res://src/data/equipment/equipment_state.gd")
const Loadout := preload("res://src/domain/equipment/loadout.gd")
const STATE_FIELDS := ["version", "revision", "members", "roster", "active_slots",
	"owned_lynxes", "links", "sync", "inventory", "materials"]
const MEMBER_FIELDS := ["character_id", "exp", "hp", "ap", "link_gauge", "equipment_ids",
	"inherited_art_ids", "protocol_wins", "learned_art_ids"]
const INSTANCE_FIELDS := ["species_id", "learning", "evolution_id"]
const PARTY_MEMBER_FIELDS := ["unit_id", "character_id", "lynx_id", "lynx_name", "hp", "ap"]


## Normalize all definitions and the saved value before domain operations use them.
static func checked_inputs(value: Variant, growth: Variant, battle: Variant, upgrade: bool = false) -> Dictionary:
	var definitions := checked_catalogs(growth, battle)
	if definitions["error"] != null:
		return definitions
	if upgrade or (value is Dictionary and value.get("version") == 2):
		var jobs: Dictionary = definitions["growth"]["jobs"]
		var enemies: Dictionary = definitions["battle"]["enemies"]
		var equipment := (EquipmentCatalog.validate(growth["equipment"], jobs, enemies)
			if growth.has("equipment") else EquipmentCatalog.load_catalog(jobs, enemies))
		if equipment["error"] != null:
			return {"error": equipment["error"]}
		definitions["growth"]["equipment"] = equipment["catalog"]
	var checked := validate(value, definitions["growth"], definitions["battle"])
	definitions["state"] = checked["state"]
	definitions["error"] = checked["error"]
	return definitions


## Preserve all legacy progression fields when opting a validated checkpoint into PROTO-005.
static func add_equipment(state: Dictionary) -> void:
	if state["version"] == 2:
		return
	state["version"] = 2
	state["equipment_instances"] = {}
	for member: Dictionary in state["members"].values():
		member["equipment_slots"] = Loadout.empty_slots()


static func checked_catalogs(growth: Variant, battle: Variant) -> Dictionary:
	var base := Battle.validate_catalog(battle)
	if base["error"] != null:
		return {"error": base["error"]}
	var growth_catalog := Catalog.validate(growth, base["catalog"])
	if growth_catalog["error"] != null:
		return {"error": growth_catalog["error"]}
	return {"growth": growth_catalog["catalog"], "battle": base["catalog"], "error": null}


static func validate(value: Variant, growth: Dictionary, battle: Dictionary) -> Dictionary:
	var reader := new("invalid_state")
	var state: Variant = value.duplicate(true) if value is Dictionary else value
	if reader._state(state, growth, battle):
		return {"state": state, "error": null}
	return {"state": null, "error": reader.problem}


static func initialize(party: Variant, initial: Variant, growth: Dictionary, battle: Dictionary) -> Dictionary:
	var reader := new("checkpoint_restore_failed")
	var state := reader._initial_state(party, initial, growth, battle)
	if reader.problem == null:
		reader._state(state, growth, battle)
	return {"state": state if reader.problem == null else null, "error": reader.problem}


func _initial_state(party: Variant, initial: Variant, growth: Dictionary, battle: Dictionary) -> Dictionary:
	if (not fields(party, ["party", "active_slots", "inventory", "exp"], "party")
			or not fields(initial, ["species_by_instance", "unlinked_instances", "materials"], "initial")
			or not fields(initial["species_by_instance"], [], "initial.species_by_instance")
			or not fields(initial["unlinked_instances"], [], "initial.unlinked_instances")
			or not fields(party["exp"], [], "party.exp")
			or not counts(party["inventory"], battle["items"], "party.inventory")
			or not counts(initial["materials"], growth["materials"], "initial.materials")):
		return {}
	if not party["party"] is Array:
		fail("party.party", "Expected a party member array.")
		return {}

	var state := {
		"version": 1, "revision": 0, "members": {}, "roster": [], "active_slots": party["active_slots"],
		"owned_lynxes": initial["unlinked_instances"], "links": {}, "sync": {},
		"inventory": party["inventory"], "materials": initial["materials"],
	}.duplicate(true)
	var linked_instances := []
	var mapped_species: Dictionary = initial["species_by_instance"]
	for index in range(party["party"].size()):
		var row: Variant = party["party"][index]
		var path := "party.party[%d]" % index
		if (not fields(row, PARTY_MEMBER_FIELDS, path) or not id(row["unit_id"], path + ".unit_id")
				or not known_id(row["character_id"], growth["characters"], path + ".character_id")
				or not known_id(row["lynx_id"], mapped_species, path + ".lynx_id")):
			return {}
		var unit_id: String = row["unit_id"]
		var instance_id: String = row["lynx_id"]
		if state["members"].has(unit_id) or state["owned_lynxes"].has(instance_id):
			fail(path, "Duplicate person or Lynx instance.")
			return {}
		if not row["lynx_name"] is String:
			fail(path + ".lynx_name", "Expected a Lynx name.")
			return {}
		var stats: Dictionary = battle["characters"][row["character_id"]]["stats"]
		if (not integer(row["hp"], path + ".hp", 0, stats["max_hp"])
				or not integer(row["ap"], path + ".ap", 0, stats["max_ap"])
				or not integer(party["exp"].get(unit_id), "party.exp." + unit_id)):
			return {}

		state["roster"].append(unit_id)
		linked_instances.append(instance_id)
		state["links"][unit_id] = instance_id
		state["owned_lynxes"][instance_id] = {
			"species_id": mapped_species[instance_id], "learning": 0, "evolution_id": null,
		}
		state["members"][unit_id] = {
			"character_id": row["character_id"], "exp": party["exp"][unit_id], "hp": row["hp"], "ap": row["ap"],
			"link_gauge": 0, "equipment_ids": [], "inherited_art_ids": [], "protocol_wins": {}, "learned_art_ids": [],
		}
	if not same_keys(mapped_species, linked_instances) or not same_keys(party["exp"], state["roster"]):
		fail("initial", "Species mappings and saved EXP must match the linked instances and roster.")
		return {}
	return state


func _state(state: Variant, growth: Dictionary, battle: Dictionary) -> bool:
	if not fields(state, STATE_FIELDS, "state"):
		return false
	var state_version: Variant = state["version"]
	var v2: bool = state_version == 2
	# An old snapshot carrying only a changed version is still an unsupported layout.
	if (not v2 or not state.has("equipment_instances")) and not version(state_version, "state.version"):
		return false
	if (not integer(state_version, "state.version", 1, 2)
			or not integer(state["revision"], "revision")
			or not fields(state["members"], [], "members") or not ids(state["members"].keys(), "members")
			or not ids(state["roster"], "roster", state["members"])
			or not fields(state["owned_lynxes"], [], "owned_lynxes")
			or not ids(state["owned_lynxes"].keys(), "owned_lynxes")
			or not fields(state["links"], [], "links") or not fields(state["sync"], [], "sync")
			or not counts(state["inventory"], battle["items"], "inventory")
			or not counts(state["materials"], growth["materials"], "materials")):
		return false
	keep(state, STATE_FIELDS + ["equipment_instances"] if v2 else STATE_FIELDS)
	state["version"] = int(state_version)
	state["revision"] = int(state["revision"])
	normalize_counts(state["inventory"])
	normalize_counts(state["materials"])
	if not _instances(state["owned_lynxes"], growth) or not _formation_and_links(state):
		return false
	for unit_id in state["sync"]:
		var path := "sync." + str(unit_id)
		if (not known_id(unit_id, state["members"], path)
				or not counts(state["sync"][unit_id], state["owned_lynxes"], path, 0, growth["sync_max"])):
			return false
		normalize_counts(state["sync"][unit_id])
	var equipment_reader := EquipmentState.new(code)
	var occupied := {}
	if v2 and not equipment_reader.normalize_instances(state["equipment_instances"], growth["equipment"]):
		problem = equipment_reader.problem
		return false
	for unit_id in state["members"]:
		var member: Variant = state["members"][unit_id]
		var path: String = "members." + unit_id
		if not _member(member, growth, path, v2):
			return false
		if v2:
			var slots: Variant = equipment_reader.normalize_slots(member["equipment_slots"],
				state["equipment_instances"], growth["equipment"], occupied, path + ".equipment_slots")
			if slots == null:
				problem = equipment_reader.problem
				return false
			member["equipment_slots"] = slots
		var facts := Rules.member_facts(unit_id, state, growth, battle)
		if facts.is_empty():
			return fail(path, "Derived stats or strength exceed the supported integer range.")
		if (not integer(member["hp"], path + ".hp", 0, facts["stats"]["max_hp"])
				or not integer(member["ap"], path + ".ap", 0, facts["stats"]["max_ap"])):
			return false
		member["hp"] = int(member["hp"])
		member["ap"] = int(member["ap"])
	return true


func _formation_and_links(state: Dictionary) -> bool:
	var slots: Variant = state["active_slots"]
	if not slots is Array or slots.size() != 4:
		return fail("active_slots", "Expected exactly four slots.")
	var occupied := []
	for slot_id in slots:
		if slot_id != null:
			occupied.append(slot_id)
	if not ids(occupied, "active_slots", state["roster"]):
		return false
	var links: Dictionary = state["links"]
	if (not ids(links.keys(), "links", state["members"])
			or not ids(links.values(), "links", state["owned_lynxes"])):
		return false
	if not links.has_all(state["roster"]):
		return fail("links", "Every roster member needs a current Lynx link.")
	return true


func _instances(instances: Dictionary, growth: Dictionary) -> bool:
	var unique_species := {}
	for instance_id in instances:
		var path: String = "owned_lynxes." + instance_id
		var instance: Variant = instances[instance_id]
		if (not fields(instance, INSTANCE_FIELDS, path)
				or not known_id(instance["species_id"], growth["species"], path + ".species_id")
				or not integer(instance["learning"], path + ".learning")):
			return false
		var species_id: String = instance["species_id"]
		if growth["species"][species_id]["story_unique"]:
			if unique_species.has(species_id):
				return fail(path + ".species_id", "Only one instance of this species can be owned.")
			unique_species[species_id] = true
		var evolution_id: Variant = instance["evolution_id"]
		if evolution_id != null:
			if not known_id(evolution_id, growth["evolutions"], path + ".evolution_id"):
				return false
			var evolution: Dictionary = growth["evolutions"][evolution_id]
			if evolution["species_id"] != species_id or instance["learning"] < evolution["min_learning"]:
				return fail(path + ".evolution_id", "Evolution does not match the species or learning threshold.")
		keep(instance, INSTANCE_FIELDS)
		instance["learning"] = int(instance["learning"])
	return true


func _member(member: Variant, growth: Dictionary, path: String, v2: bool) -> bool:
	var protocols: Dictionary = growth["protocols"]
	var keys := MEMBER_FIELDS + ["equipment_slots"] if v2 else MEMBER_FIELDS
	if (not fields(member, keys, path)
			or not known_id(member["character_id"], growth["characters"], path + ".character_id")
			or not integer(member["exp"], path + ".exp")
			or not integer(member["link_gauge"], path + ".link_gauge", 0, growth["link_gauge_max"])
			or not ids(member["equipment_ids"], path + ".equipment_ids", growth["equipment_compatibility"])
			or not ids(member["learned_art_ids"], path + ".learned_art_ids", protocols)
			or not ids(member["inherited_art_ids"], path + ".inherited_art_ids", member["learned_art_ids"])
			or not counts(member["protocol_wins"], protocols, path + ".protocol_wins")):
		return false
	var wins: Dictionary = member["protocol_wins"]
	for art_id in wins.keys() + member["learned_art_ids"]:
		var threshold: int = protocols[art_id]["victories_required"]
		var progress: int = int(wins.get(art_id, 0))
		if progress > threshold or (progress == threshold) != (art_id in member["learned_art_ids"]):
			return fail(path + ".protocol_wins." + art_id, "Protocol progress and learned arts disagree.")
	keep(member, keys)
	member["exp"] = int(member["exp"])
	member["link_gauge"] = int(member["link_gauge"])
	normalize_counts(wins)
	return true
