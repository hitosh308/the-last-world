extends SceneTree

const Catalog := preload("res://src/data/battle/battle_catalog.gd")
const Session := preload("res://src/domain/battle/battle_session.gd")
const SAMPLES := "res://docs/battle/proto-003a/samples/"
const DATA := "res://data/battle/"

class RollQueue:
	var entries: Array
	var cursor := 0
	var errors: Array[String] = []
	var label: String

	func _init(name: String, values: Array) -> void:
		label = name
		entries = values

	func roll(tag: String) -> float:
		if cursor >= entries.size():
			errors.append("unexpected roll %s at %d" % [tag, cursor])
			return 0.5
		var entry: Dictionary = entries[cursor]
		cursor += 1
		var value: float = entry["value"]
		if entry["tag"] != tag:
			errors.append("roll %d expected %s, got %s" % [cursor, entry["tag"], tag])
		if not is_finite(value) or value < 0.0 or value >= 1.0:
			errors.append("roll %d outside [0, 1)" % cursor)
			return 0.5
		return value


var _sample_catalog: Dictionary
var _sample_session: Dictionary
var _four: Dictionary
var _rolls: Array[RollQueue] = []
var _case := ""
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_sample_catalog = _read_json(SAMPLES + "catalog.json")
	_sample_session = _read_json(SAMPLES + "session.json")
	_four = _read_json(SAMPLES + "formation.json")
	var groups := {
		"B01 Start and catalog": _b01, "B02 Initiative": _b02, "B03 Command validation": _b03,
		"B04 Targets": _b04, "B05 Swap, revival and guard": _b05, "B06 Reinforcements": _b06,
		"B07 Damage, resources and recovery": _b07, "B08 Escape": _b08, "B09 Results": _b09,
		"v1 sample exchange and deterministic replay": _samples,
	}
	for label in groups:
		_case = label
		var before := _failures
		var run: Callable = groups[label]
		_check(run.call() == true, "completed all scenarios")
		for queue in _rolls:
			_check(queue.cursor == queue.entries.size(), "%s consumed %d/%d rolls" % [queue.label, queue.cursor, queue.entries.size()])
			for error in queue.errors:
				_check(false, "%s: %s" % [queue.label, error])
		_rolls.clear()
		print("%s %s" % ["PASS" if _failures == before else "FAIL", label])
	print("Battle domain: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL %s: %s" % [_case, message])


func _equal(actual: Variant, expected: Variant, message: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [message, expected, actual])


func _read_json(path: String) -> Dictionary:
	var json := JSON.new()
	_check(json.parse(FileAccess.get_file_as_string(path)) == OK and json.data is Dictionary, "read " + path)
	return json.data


func _start() -> Dictionary:
	return _sample_session["start"].duplicate(true)


func _catalog() -> Dictionary:
	return _sample_catalog.duplicate(true)


func _entries(count: int, tag: String = "initiative", value: float = 0.5) -> Array:
	var entries: Array = []
	for index in range(count):
		entries.append({"tag": tag, "value": value})
	return entries


func _queue(entries: Array, label: String) -> RollQueue:
	var queue := RollQueue.new(label, entries)
	_rolls.append(queue)
	return queue


func _open(start: Dictionary, catalog: Dictionary, rolls: Array, name: String) -> RefCounted:
	var reply := Session.create(start, catalog, _queue(rolls, name).roll)
	_equal(reply["error"], null, name + " opens")
	return reply["session"]


func _advance(session: RefCounted, phase: String) -> Dictionary:
	var reply: Dictionary = session.advance()
	_equal(reply["error"], null, "advance succeeds")
	_equal(reply["snapshot"]["phase"], phase, "phase after advance")
	return reply


func _first_command(session: RefCounted, actor: String) -> void:
	_advance(session, "turn_start")
	_next_command(session, actor)


func _next_command(session: RefCounted, actor: String) -> Dictionary:
	var reply := _advance(session, "awaiting_command")
	_equal(reply["snapshot"]["actor_id"], actor, "command actor")
	return reply


func _intent(session: RefCounted, option: String, target: Variant = null) -> Dictionary:
	var snapshot: Dictionary = session.get_snapshot()
	return {
		"battle_id": snapshot["battle_id"], "attempt": snapshot["attempt"],
		"request_id": snapshot["request"]["request_id"], "actor_id": snapshot["actor_id"],
		"option_id": option, "selected_target_id": target,
	}


func _action(session: RefCounted, option: String, target: Variant = null) -> Dictionary:
	var reply: Dictionary = session.submit(_intent(session, option, target))
	_equal(reply["error"], null, "submit " + option)
	_equal(reply["snapshot"]["phase"], "resolve", "submit queues action")
	_equal(reply["events"], [], "submit emits no event")
	return _resolution(session)


func _resolution(session: RefCounted) -> Dictionary:
	var events: Array = _advance(session, "after_action")["events"]
	_equal(events.size(), 1, "one action event")
	_equal(events[0]["type"], "action_resolved", "action event type")
	return events[0]["data"]


func _option(session: RefCounted, id: String) -> Dictionary:
	for option in session.get_snapshot()["request"]["options"]:
		if option["option_id"] == id:
			return option
	_check(false, "missing option " + id)
	return {}


func _reject(session: RefCounted, method: String, code: String, intent: Dictionary = {}) -> void:
	var before: Dictionary = session.get_snapshot()
	var cursor := _rolls.back().cursor as int
	var reply: Dictionary = session.advance() if method == "advance" else session.submit(intent)
	_equal(reply["ok"], false, "rejected operation")
	_equal(reply["error"]["code"], code, "error code")
	_equal(reply["events"], [], "rejected operation emits no events")
	_equal(reply["snapshot"], before, "rejection reply preserves snapshot")
	_equal(session.get_snapshot(), before, "rejection preserves session")
	_equal(_rolls.back().cursor, cursor, "rejection consumes no rolls")


func _set_path(root: Dictionary, path: Array, value: Variant) -> void:
	var parent: Variant = root
	for index in range(path.size() - 1):
		parent = parent[path[index]]
	parent[path.back()] = value


func _bad_start(start: Dictionary, catalog: Dictionary, code: String) -> void:
	var queue := _queue([], code)
	var reply := Session.create(start, catalog, queue.roll)
	_equal(reply["session"], null, "failed create returns no session")
	_equal(reply["error"]["code"], code, "create error code")
	_check(reply["error"]["path"] is String, "create error identifies the input path")
	_equal(queue.cursor, 0, "failed create consumes no rolls")


func _fixed_hit(catalog: Dictionary, enemy_id: String = "fox") -> void:
	catalog["enemies"][enemy_id]["attack"]["effect"]["modifiers"] = {
		"crit_enabled": false, "variance_min": 1.0, "variance_max": 1.0,
	}


func _b01() -> bool:
	var loaded := Catalog.load_catalog()
	_equal(loaded["error"], null, "shipping catalog loads")
	var catalog: Dictionary = loaded["catalog"]
	var starts := [_read_json(DATA + "start_two.json"), _read_json(DATA + "start_four.json")]
	for start in starts:
		var session := _open(start, catalog, [], start["battle_id"])
		var snapshot: Dictionary = session.get_snapshot()
		_equal(snapshot["active_slots"], start["active_slots"], "four ordered slots")
		_equal(snapshot["reserve_ids"].size(), 0 if start["party"].size() == 2 else 2, "reserve count")
		for member in start["party"]:
			var view: Dictionary = snapshot["units"][member["unit_id"]]
			_equal(view["lynx_name"], member["lynx_name"], "Lynx attached to character")
			_check(not snapshot["units"].has(member["lynx_id"]), "no separate Lynx unit")
			_check(view["hp"] is int and view["ap"] is int, "JSON vitals normalized to integers")
			_equal(view["hp"], int(member["hp"]), "start HP")
			_equal(view["ap"], int(member["ap"]), "start AP")
	var example := _open(_four, _catalog(), [], "formation.json")
	_equal(example.get_snapshot()["active_slots"], _four["active_slots"], "sample formation opens against sample catalog")
	_equal(example.get_snapshot()["reserve_ids"], ["p_sera", "p_nilo"], "sample reserve order")

	var exploration := _read_json("res://data/exploration.json")
	var encounters: Dictionary = exploration["encounters"]
	_equal(catalog["formations"].size(), encounters.size(), "shipping catalog covers current exploration")
	for id in encounters:
		var kind: String = encounters[id]["kind"]
		var formation: Variant = Catalog.find_formation(catalog, kind, id)
		_check(formation is String, "lookup " + id)
		var start: Dictionary = starts[0].duplicate(true)
		start["formation_id"] = formation
		_open(start, catalog, [], id)
	_equal(Catalog.find_formation(catalog, "random", "gate_warden"), null, "lookup includes kind")
	_equal(Catalog.load_catalog(DATA + "missing.json")["error"]["code"], "invalid_catalog", "missing catalog")
	for source in ["{ broken", "[]", "null"]:
		_equal(Catalog.parse(source)["error"]["code"], "invalid_catalog", "invalid catalog JSON")

	var invalid := [
		[["active_slots"], ["p_rowan", "p_mira", "p_lena", "p_toma", "p_sera"]],
		[["active_slots", 2], "p_rowan"], [["active_slots", 0], "unknown"],
		[["active_slots"], [null, null, null, null]],
		[["party", 1, "unit_id"], "p_rowan"], [["party", 1, "unit_id"], "e1"],
		[["party", 1, "lynx_id"], "lynx_rowan"], [["party", 1, "lynx_id"], "lynx\u00a0mira"],
		[["party", 1, "character_id"], "unknown"], [["party", 1, "hp"], 33],
		[["party", 1, "ap"], 17], [["party", 1, "hp"], 1.5], [["party", 1, "ap"], -1],
		[["party", 1, "hp"], 9223372036854775808.0], [["party", 1, "hp"], NAN],
		[["party", 1, "lynx_name"], null], [["attempt"], 0], [["formation_id"], "unknown"],
		[["inventory"], {"unknown": 1}], [["inventory"], {"tonic": -1}], [["inventory"], {"tonic": true}],
		[["strength_overrides"], {"lynx_rowan": 1}], [["strength_overrides"], {"e1": 0}],
		[["strength_overrides"], {"p_rowan": -1}], [["strength_overrides"], {"p_rowan": 2.5}],
	]
	for entry in invalid:
		var start := _four.duplicate(true)
		_set_path(start, entry[0], entry[1])
		_bad_start(start, catalog, "invalid_start")
	var unsupported := _start()
	unsupported["version"] = 2
	_bad_start(unsupported, catalog, "unsupported_version")
	var dead_front := _four.duplicate(true)
	for index in range(4):
		dead_front["party"][index]["hp"] = 0
	_bad_start(dead_front, catalog, "invalid_start")

	var invalid_catalog := [
		[["characters", "rowan", "art_ids"], ["unknown"]],
		[["characters", "rowan", "art_ids"], ["ember", "ember"]],
		[["characters", "rowan", "stats", "max_hp"], 0],
		[["characters", "rowan", "attack", "effect", "channel"], "art"],
		[["characters", "rowan", "attack", "ap_cost"], 1],
		[["formations", "mine_warden", "enemy_slots", 1, "unit_id"], "e1"],
		[["formations", "mine_warden", "enemy_slots", 1, "enemy_id"], "unknown"],
		[["formations", "mine_warden", "enemy_slots"], []],
		[["formations", "mine_warden", "escape_allowed"], 1],
		[["formations", "mine_warden"], _sample_catalog["formations"]["reedmarch_fox"]],
	]
	for entry in invalid_catalog:
		var damaged := _catalog()
		_set_path(damaged, entry[0], entry[1])
		_bad_start(_start(), damaged, "invalid_catalog")
	var invalid_version := _catalog()
	invalid_version["version"] = 2
	_bad_start(_start(), invalid_version, "unsupported_version")
	_equal(Session.create(_start(), catalog, Callable())["error"]["path"], "roll", "invalid Callable rejected")
	return true


func _duplicate_enemy(catalog: Dictionary) -> void:
	catalog["formations"]["reedmarch_fox"]["enemy_slots"].append({"unit_id": "e2", "enemy_id": "fox"})


func _b02() -> bool:
	var catalog := _catalog()
	_duplicate_enemy(catalog)
	catalog["enemies"]["fox"]["stats"]["max_hp"] = 15
	var start := _start()
	start["active_slots"] = ["p_rowan", null, "p_mira", null]
	var queue := [
		{"tag": "initiative", "value": 0.0}, {"tag": "initiative", "value": 0.9999},
		{"tag": "initiative", "value": 0.9999}, {"tag": "initiative", "value": 0.8},
		{"tag": "hit", "value": 0.95}, {"tag": "hit", "value": 0.0},
	]
	var session := _open(start, catalog, queue, "reverse and tie")
	var round_start := _advance(session, "turn_start")
	_equal(round_start["events"][0]["data"]["order"], ["p_mira", "e1", "p_rowan", "e2"], "rolled rank and stable tie")
	_next_command(session, "p_mira")
	var action := _action(session, "art/pulse")
	_equal(action["targets"].map(func(t: Dictionary) -> Variant: return t["target_id"]), ["e1", "e2"], "hit order follows formation")
	_equal(session.get_snapshot()["turn_order"], ["e1", "p_rowan"], "KO slot removed immediately")
	_advance(session, "turn_start")
	_advance(session, "resolve")
	_equal(session.get_snapshot()["actor_id"], "e1", "only the living enemy gets a turn")
	return true


func _b03() -> bool:
	var start := _start()
	start["party"][0]["ap"] = 2
	var session := _open(start, _catalog(), _entries(3), "input rejections")
	_first_command(session, "p_rowan")
	_reject(session, "advance", "invalid_phase")
	_equal(session.get_snapshot(), session.get_snapshot(), "idle snapshots stable")
	var intent := _intent(session, "attack", "e1")
	for change in [
		["attempt", 1.0, "invalid_intent"], ["actor_id", false, "invalid_intent"],
		["selected_target_id", [], "invalid_intent"], ["battle_id", "old-battle", "stale_request"],
		["attempt", 2, "stale_request"], ["request_id", "older", "stale_request"],
		["actor_id", "p_mira", "stale_request"], ["option_id", "missing", "unknown_option"],
		["option_id", "art/ember", "option_disabled"], ["selected_target_id", "p_mira", "invalid_target"],
		["selected_target_id", null, "invalid_target"],
	]:
		var bad := intent.duplicate()
		bad[change[0]] = change[1]
		_reject(session, "submit", change[2], bad)
	var malformed := intent.duplicate()
	malformed.erase("selected_target_id")
	_reject(session, "submit", "invalid_intent", malformed)
	_reject(session, "submit", "invalid_target", _intent(session, "guard", "p_rowan"))

	var item := _intent(session, "item/tonic", "p_mira")
	var prepared: Dictionary = session.submit(item)
	_equal(prepared["events"], [], "no effects on submit")
	_equal(prepared["snapshot"]["units"]["p_mira"]["hp"], 26, "HP unchanged on submit")
	_reject(session, "submit", "stale_request", item)
	var effect := _resolution(session)
	_equal(effect["item_spent"], 1, "item consumed once")
	_equal(effect["targets"][0]["hp_after"], 32, "item applied once")
	_advance(session, "turn_start")
	_next_command(session, "p_mira")
	_equal(_option(session, "item/tonic")["item_count"], 0, "next turn sees consumed item")
	_reject(session, "submit", "stale_request", item)
	_reject(session, "submit", "option_disabled", _intent(session, "item/tonic", "missing"))
	return true


func _b04() -> bool:
	var catalog := _catalog()
	_duplicate_enemy(catalog)
	catalog["arts"]["pulse"]["effect"]["modifiers"] = {}
	var start := _four.duplicate(true)
	start["formation_id"] = "reedmarch_fox"
	start["strength_overrides"] = {}
	start["active_slots"] = ["p_mira", null, "p_lena", "p_toma"]
	start["party"][2]["hp"] = 0
	start["party"][5]["hp"] = 0
	var rolls := _entries(4) + [
		{"tag": "hit", "value": 0.0}, {"tag": "crit", "value": 0.0}, {"tag": "variance", "value": 0.5},
		{"tag": "hit", "value": 0.0}, {"tag": "crit", "value": 0.1}, {"tag": "variance", "value": 0.5},
	]
	var session := _open(start, catalog, rolls, "target classes and per-target roll order")
	_first_command(session, "p_mira")
	var ordered_options: Array = session.get_snapshot()["request"]["options"]
	_equal(ordered_options.map(func(option: Dictionary) -> Variant: return option["option_id"]), [
		"attack", "art/mend", "art/pulse", "art/focus", "guard", "item/salts", "item/tonic", "swap", "escape",
	], "command layout and sorted items")
	for expected in [
		["attack", "choose_one", ["e1", "e2"]], ["art/pulse", "automatic", ["e1", "e2"]],
		["art/focus", "automatic", ["p_mira"]], ["art/mend", "choose_one", ["p_mira", "p_toma"]],
		["item/salts", "choose_one", ["p_lena"]], ["item/tonic", "choose_one", ["p_mira", "p_toma"]],
		["swap", "choose_one", ["p_rowan", "p_sera"]], ["guard", "none", []], ["escape", "none", []],
	]:
		var option := _option(session, expected[0])
		_equal(option["target_mode"], expected[1], "target mode " + expected[0])
		_equal(option["target_ids"], expected[2], "target IDs " + expected[0])
		_equal(option["reason"], null, "offered command enabled")
	_reject(session, "submit", "invalid_target", _intent(session, "art/focus", "p_mira"))
	_reject(session, "submit", "invalid_target", _intent(session, "art/pulse", "e1"))
	_reject(session, "submit", "invalid_target", _intent(session, "item/tonic", "p_lena"))
	_reject(session, "submit", "invalid_target", _intent(session, "item/salts", "p_nilo"))
	var effect := _action(session, "art/pulse")
	_equal(effect["targets"].map(func(t: Dictionary) -> Variant: return t["target_id"]), ["e1", "e2"], "all targets applied")
	_equal(effect["targets"].map(func(t: Dictionary) -> Variant: return t["critical"]), [true, false], "critical is independent per target")
	_equal(effect["ap_spent"], 5, "one AP payment for all targets")
	return true


func _b05() -> bool:
	# A swaps out before an enemy attack. B swaps A into a different slot in the same round.
	var start := _four.duplicate(true)
	start["formation_id"] = "reedmarch_fox"
	start["active_slots"] = ["p_rowan", "p_mira", "p_lena", null]
	var catalog := _catalog()
	catalog["characters"]["rowan"]["stats"]["speed"] = 30
	catalog["characters"]["mira"]["stats"]["speed"] = 20
	catalog["enemies"]["fox"]["stats"]["speed"] = 25
	_fixed_hit(catalog)
	var session := _open(start, catalog, _entries(4) + _entries(1, "hit", 0.0) + _entries(4), "swap out and back")
	_first_command(session, "p_rowan")
	_equal(_action(session, "swap", "p_sera")["swap_in_id"], "p_sera", "swap action identifies replacement")
	_equal(session.get_snapshot()["turn_order"], ["e1", "p_mira", "p_lena"], "swap-in has no immediate turn")
	_advance(session, "turn_start")
	_advance(session, "resolve")
	_equal(_resolution(session)["targets"][0]["target_id"], "p_sera", "AI attacks the first living slot after swap")
	_advance(session, "turn_start")
	_next_command(session, "p_mira")
	_action(session, "swap", "p_rowan")
	_equal(session.get_snapshot()["active_slots"], ["p_sera", "p_rowan", "p_lena", null], "same-round return")
	_equal(session.get_snapshot()["turn_order"], ["p_lena"], "returning actor gets no second turn")
	_advance(session, "turn_start")
	_next_command(session, "p_lena")
	_action(session, "guard")
	_advance(session, "round_start")
	_advance(session, "turn_start")
	_next_command(session, "p_rowan")

	# A fast enemy KOs Rowan before his turn. Mira revives without putting him back in the queue.
	start = _start()
	start["party"][0]["hp"] = 1
	start["inventory"]["salts"] = 1
	catalog = _catalog()
	catalog["enemies"]["fox"]["stats"]["speed"] = 30
	catalog["characters"]["mira"]["stats"]["speed"] = 20
	_fixed_hit(catalog)
	session = _open(start, catalog, _entries(3) + _entries(1, "hit", 0.0) + _entries(3), "KO and revival")
	_advance(session, "turn_start")
	_advance(session, "resolve")
	_resolution(session)
	_equal(session.get_snapshot()["turn_order"], ["p_mira"], "unspent turn removed on KO")
	_advance(session, "turn_start")
	_next_command(session, "p_mira")
	var revived: Dictionary = _action(session, "item/salts", "p_rowan")["targets"][0]
	_equal(revived, {
		"target_id": "p_rowan", "hit": true, "critical": false,
		"hp_before": 0, "hp_after": 11, "ap_before": 5, "ap_after": 5,
	}, "revive restores HP and keeps AP")
	_equal(session.get_snapshot()["turn_order"], [], "revival does not restore this round's turn")
	_advance(session, "round_start")
	_equal(_advance(session, "turn_start")["snapshot"]["turn_order"], ["e1", "p_mira", "p_rowan"], "revived unit acts next round")

	start = _start()
	start["active_slots"] = ["p_rowan", null, null, null]
	catalog = _catalog()
	_fixed_hit(catalog)
	session = _open(start, catalog, _entries(2) + _entries(1, "hit", 0.0) + _entries(2), "guard lifetime")
	_first_command(session, "p_rowan")
	var guard := _action(session, "guard")
	_equal(guard["ap_spent"], 0, "guard is free")
	_equal(guard["guard_applied"], true, "guard event")
	_advance(session, "turn_start")
	_advance(session, "resolve")
	_equal(_resolution(session)["targets"][0]["hp_after"], 38, "guard halves physical damage before rounding")
	_check(session.get_snapshot()["units"]["p_rowan"]["guarding"], "guard lasts after enemy turn")
	_advance(session, "round_start")
	_advance(session, "turn_start")
	_check(session.get_snapshot()["units"]["p_rowan"]["guarding"], "guard lasts into next round")
	var next := _next_command(session, "p_rowan")
	_equal(next["events"].map(func(event: Dictionary) -> Variant: return event["type"]), ["guard_expired", "turn_started"], "guard expires before turn start")
	_check(not next["snapshot"]["units"]["p_rowan"]["guarding"], "guard cleared before command input")
	return true


func _b06() -> bool:
	for slots in range(1, 5):
		for reinforce in [false, true]:
			var catalog := _catalog()
			catalog["enemies"]["fox"]["stats"]["speed"] = 99
			catalog["enemies"]["fox"]["stats"]["physical_attack"] = 100
			_fixed_hit(catalog)
			var start := _four.duplicate(true)
			start["formation_id"] = "reedmarch_fox"
			# Use exactly two designated reserves in every case.
			start["party"] = start["party"].slice(0, slots) + start["party"].slice(4)
			for index in range(4):
				start["active_slots"][index] = start["party"][index]["unit_id"] if index < slots else null
			for index in range(start["party"].size()):
				start["party"][index]["hp"] = 1 if index < slots else (20 if reinforce else 0)
			var rolls: Array = []
			for count in range(slots, 0, -1):
				rolls.append_array(_entries(count + 1))
				rolls.append_array(_entries(1, "hit", 0.0))
			if reinforce:
				rolls.append_array(_entries(3))
			var session := _open(start, catalog, rolls, "%d active, reinforce=%s" % [slots, reinforce])
			for round_index in range(slots):
				_advance(session, "turn_start")
				_advance(session, "resolve")
				var target: Dictionary = _resolution(session)["targets"][0]
				_equal(target["target_id"], start["active_slots"][round_index], "AI picks first surviving slot")
				_equal(target["hp_after"], 0, "enemy KOs active unit")
				if round_index < slots - 1:
					_advance(session, "turn_start")
					for remaining in range(slots - round_index - 1, 0, -1):
						_advance(session, "awaiting_command")
						_action(session, "guard")
						_advance(session, "round_start" if remaining == 1 else "turn_start")
			if reinforce:
				var reply := _advance(session, "round_start")
				_equal(reply["events"][0]["type"], "reinforcements", "reinforcement event")
				_equal(reply["events"][0]["data"]["active_slots"], ["p_sera", "p_nilo", null, null], "reserve joins in party order")
				_equal(reply["snapshot"]["turn_order"], [], "old initiative discarded")
				_equal(reply["snapshot"]["reserve_ids"], start["active_slots"].slice(0, slots), "KO members become reserves")
				_equal(_advance(session, "turn_start")["snapshot"]["round"], slots + 1, "new initiative after reinforcement")
			else:
				_equal(_advance(session, "finished")["snapshot"]["outcome"], "defeat", "defeat only without living reserves")
	return true


func _single_hit(
		option: String, overrides: Variant, rolls: Array, expected_damage: int,
		expected_hit: bool, expected_critical: bool, hit_rate: float = 0.95
) -> void:
	var catalog := _catalog()
	catalog["enemies"]["fox"]["stats"]["max_hp"] = 100
	var effect: Dictionary = (catalog["characters"]["rowan"]["attack"] if option == "attack" else catalog["arts"]["ember"])["effect"]
	if overrides != null:
		effect["modifiers"] = overrides
	effect["hit_rate"] = hit_rate
	var session := _open(_start(), catalog, _entries(3) + rolls, option + " damage")
	_first_command(session, "p_rowan")
	var action := _action(session, option, "e1")
	_equal(action["targets"][0], {
		"target_id": "e1", "hit": expected_hit, "critical": expected_critical, "hp_before": 100,
		"hp_after": 100 - expected_damage, "ap_before": 0, "ap_after": 0,
	}, "damage, hit and critical")
	var cost := 0 if option == "attack" else 3
	_equal(action["actor_ap_before"], 5, "AP before effect payment")
	_equal(action["actor_ap_after_cost"], 5 - cost, "AP after effect payment")
	_equal(session.get_snapshot()["units"]["p_rowan"]["ap"], 5 - cost, "payment persists even on a miss")


func _b07() -> bool:
	var hit := _entries(1, "hit", 0.0)
	var crit := _entries(1, "crit", 0.1)
	_single_hit("attack", null, hit + crit + _entries(1, "variance", 0.0), 22, true, false)
	_single_hit("attack", null, hit + crit + _entries(1, "variance", 0.9999), 27, true, false)
	_single_hit("attack", null, _entries(1, "hit", 0.95), 0, false, false)
	_single_hit("attack", null, _entries(1, "hit", 0.0), 0, false, false, 0.0)
	_single_hit("attack", {"crit_rate": 1.0, "variance_min": 1.0, "variance_max": 1.0},
		hit + _entries(1, "crit", 0.9999), 37, true, true, 1.0)
	_single_hit("attack", {"crit_rate": 0.0}, hit + _entries(1, "crit", 0.0) + _entries(1, "variance"), 25, true, false)
	_single_hit("attack", {"crit_enabled": false, "variance_min": 0.01, "variance_max": 0.01}, hit, 1, true, false)
	_single_hit("art/ember", null, hit + _entries(1, "crit", 0.15) + _entries(1, "variance"), 15, true, false)
	_single_hit("art/ember", {"crit_multiplier": 2.0}, hit + _entries(1, "crit", 0.0) + _entries(1, "variance"), 31, true, true)
	_single_hit("art/ember", null, _entries(1, "hit", 0.9), 0, false, false, 0.9)

	var catalog := _catalog()
	catalog["arts"]["pulse"]["target"] = {"side": "ally", "scope": "single", "condition": "alive"}
	catalog["arts"]["pulse"]["effect"]["power"] = 1.0
	var session := _open(_start(), catalog, _entries(3) + hit, "art damage against guard")
	_first_command(session, "p_rowan")
	_action(session, "guard")
	_advance(session, "turn_start")
	_next_command(session, "p_mira")
	_equal(_action(session, "art/pulse", "p_rowan")["targets"][0]["hp_after"], 33, "guard also halves art damage")

	var invalid := [
		[["damage_defaults", "variance_min"], 2.0], [["damage_defaults", "variance_max"], INF],
		[["damage_defaults", "crit_multiplier"], 0.999],
		[["damage_defaults", "crit_enabled"], 1], [["damage_defaults", "crit_rate"], 1.01],
		[["arts", "ember", "effect", "power"], 0], [["arts", "ember", "effect", "hit_rate"], -0.1],
		[["arts", "ember", "effect", "modifiers"], {"variance_min": 1.2}],
		[["arts", "ember", "effect", "modifiers"], {"bogus": 1}],
		[["arts", "ember", "effect", "modifiers"], {"crit_enabled": false, "crit_rate": -1.0}],
		[["arts", "ember", "effect", "modifiers"], null],
		[["items", "salts", "effect", "resource"], "ap"], [["items", "salts", "effect", "amount"], 1.01],
		[["arts", "focus", "target", "scope"], "all"], [["arts", "focus", "target", "condition"], "ko"],
		[["arts", "mend", "effect", "stat"], "unknown"], [["arts", "focus", "effect", "stat"], "max_hp"],
	]
	for bad in invalid:
		var damaged := _catalog()
		_set_path(damaged, bad[0], bad[1])
		_bad_start(_start(), damaged, "invalid_catalog")

	# Resource, mode, amount, maximum, initial value, expected value.
	for recovery in [
		["hp", "fixed", 2.9, 32, 26, 28], ["hp", "ratio", 0.25, 32, 23, 31],
		["hp", "stat", 0.5, 32, 10, 22], ["hp", "fixed", 0.01, 32, 30, 31],
		["hp", "fixed", 2.0, 32, 32, 32], ["hp", "fixed", 1e300, 32, 31, 32],
		["ap", "fixed", 3.9, 16, 9, 12], ["ap", "ratio", 0.25, 16, 9, 13],
		["ap", "stat", 0.25, 16, 2, 8], ["ap", "ratio", 1.0, 16, 15, 16],
		["ap", "fixed", 1.0, 16, 16, 16], ["ap", "fixed", 1.0, 0, 0, 0],
	]:
		_recovery_case(recovery)

	var no_resources := _start()
	no_resources["party"][0]["ap"] = 0
	no_resources["inventory"] = {}
	session = _open(no_resources, _catalog(), _entries(3), "disabled reasons")
	_first_command(session, "p_rowan")
	_equal(_option(session, "art/ember")["reason"], "no_ap", "insufficient AP")
	_equal(_option(session, "item/salts")["reason"], "out_of_stock", "no stock takes precedence over no target")
	_equal(_option(session, "swap")["reason"], "no_reserve", "no living reserve")
	var stocked := _start()
	stocked["inventory"]["salts"] = 1
	session = _open(stocked, _catalog(), _entries(3), "no target")
	_first_command(session, "p_rowan")
	_equal(_option(session, "item/salts")["reason"], "no_target", "stocked item has no legal target")
	return true


func _recovery_case(recovery: Array) -> void:
	var res: String = recovery[0]
	var mode: String = recovery[1]
	var start := _start()
	start["active_slots"] = ["p_mira", null, null, null]
	start["party"][1][res] = recovery[4]
	var catalog := _catalog()
	catalog["characters"]["mira"]["stats"]["max_" + res] = recovery[3]
	catalog["arts"]["focus"]["ap_cost"] = 0
	catalog["arts"]["focus"]["effect"] = {
		"kind": "heal", "resource": res, "mode": mode, "amount": recovery[2],
		"stat": "art_power" if mode == "stat" else null,
	}
	var session := _open(start, catalog, _entries(2), "%s %s recovery" % [res, mode])
	_first_command(session, "p_mira")
	var effect: Dictionary = _action(session, "art/focus")["targets"][0]
	var other := "ap" if res == "hp" else "hp"
	_equal(effect[res + "_before"], recovery[4], "recovery before value")
	_equal(effect[res + "_after"], recovery[5], "recovery result and cap")
	_equal(effect[other + "_before"], effect[other + "_after"], "other resource unchanged")
	_check(effect["hit"] and not effect["critical"], "recovery is deterministic")


func _escape_session(strength: int, rolls: Array, allowed: bool = true, enemy_strength: int = 100) -> RefCounted:
	var start := _start()
	start["active_slots"] = ["p_rowan", null, null, null]
	start["strength_overrides"] = {"p_rowan": strength, "p_mira": 1000, "e1": enemy_strength}
	var catalog := _catalog()
	catalog["formations"]["reedmarch_fox"]["escape_allowed"] = allowed
	var session := _open(start, catalog, _entries(2) + rolls, "escape %d/%d" % [strength, enemy_strength])
	_first_command(session, "p_rowan")
	return session


func _b08() -> bool:
	var session := _escape_session(126, [], false)
	_equal(_option(session, "escape")["reason"], "escape_forbidden", "blocked formation")
	_reject(session, "submit", "option_disabled", _intent(session, "escape"))
	for sample in [[1, 0.05], [90, 0.45], [100, 0.5], [101, 0.505], [124, 0.62]]:
		for succeeds in [true, false]:
			var roll: float = sample[1] - 0.0001 if succeeds else sample[1]
			session = _escape_session(sample[0], _entries(1, "escape", roll))
			_equal(_action(session, "escape")["escape_succeeded"], succeeds, "strict odds boundary")
			_advance(session, "finished" if succeeds else "turn_start")
			if not succeeds:
				_equal(session.get_snapshot()["turn_order"], ["e1"], "failed escape consumes actor's turn")
	for strength in [125, 126]:
		session = _escape_session(strength, [])
		_equal(_action(session, "escape")["escape_succeeded"], true, "guaranteed at or over 1.25")

	# Duplicate character and enemy definitions can have different per-unit strengths.
	var start := _four.duplicate(true)
	start["formation_id"] = "reedmarch_fox"
	start["party"][0]["character_id"] = "mira"
	start["party"][0]["hp"] = 26
	start["party"][2]["hp"] = 0
	start["active_slots"] = ["p_rowan", "p_mira", "p_lena", null]
	start["strength_overrides"] = {
		"p_rowan": 20, "p_mira": 25, "p_lena": 999, "p_sera": 100, "p_nilo": 999, "e1": 65, "e2": 35,
	}
	var catalog := _catalog()
	_duplicate_enemy(catalog)
	var pre_swap := _open(start, catalog, _entries(4) + _entries(1, "escape", 0.225), "battle slots only")
	_first_command(pre_swap, "p_rowan")
	_equal(_action(pre_swap, "escape")["escape_succeeded"], false, "KO and unentered reserves excluded")
	for attempt in [1, 2]:
		start["attempt"] = attempt
		session = _open(start, catalog, _entries(4), "swap changes strength on attempt %d" % attempt)
		_first_command(session, "p_rowan")
		_action(session, "swap", "p_sera")
		_advance(session, "turn_start")
		_next_command(session, "p_mira")
		_equal(_action(session, "escape")["escape_succeeded"], true, "new active strength reaches exact threshold")
		_advance(session, "finished")
		_equal(session.get_result()["attempt"], attempt, "attempt identity retained")

	start = _start()
	start["party"][0]["hp"] = 0
	start["inventory"]["salts"] = 1
	start["strength_overrides"] = {"p_rowan": 25, "p_mira": 100, "e1": 100}
	session = _open(start, _catalog(), _entries(2) + _entries(1, "hit", 0.95) + _entries(3), "revival updates strength")
	_first_command(session, "p_mira")
	_action(session, "item/salts", "p_rowan")
	_advance(session, "turn_start")
	_advance(session, "resolve")
	_resolution(session)
	_advance(session, "round_start")
	_first_command(session, "p_rowan")
	_equal(_action(session, "escape")["escape_succeeded"], true, "revived active strength is included")

	start = _start()
	start["strength_overrides"] = {
		"p_rowan": 6000000000000000000, "p_mira": 6500000000000000000,
		"e1": 5000000000000000000, "e2": 5000000000000000000,
	}
	session = _open(start, catalog, _entries(4), "threshold beyond signed sum")
	_first_command(session, "p_rowan")
	_equal(_action(session, "escape")["escape_succeeded"], true, "exact boundary when totals exceed int64")
	start["strength_overrides"]["p_rowan"] -= 1
	session = _open(start, catalog, _entries(4) + _entries(1, "escape", 0.8), "one below threshold beyond signed sum")
	_first_command(session, "p_rowan")
	_equal(_action(session, "escape")["escape_succeeded"], false, "one less remains probabilistic")
	return true


func _b09() -> bool:
	var start := _four.duplicate(true)
	start["formation_id"] = "reedmarch_fox"
	start["party"][0]["hp"] = 40
	start["party"][2]["hp"] = 0
	start["active_slots"] = ["p_rowan", "p_mira", "p_lena", null]
	start["inventory"] = {"tonic": 1}
	var catalog := _catalog()
	_duplicate_enemy(catalog)
	catalog["enemies"]["fox"]["stats"]["max_hp"] = 1
	var session := _open(start, catalog, _entries(4) + _entries(2, "hit", 0.0), "victory and all recipients")
	_equal(session.get_result(), null, "no result before finish")
	_first_command(session, "p_rowan")
	_action(session, "item/tonic", "p_rowan")
	_advance(session, "turn_start")
	_next_command(session, "p_mira")
	_action(session, "art/pulse")
	_equal(session.get_result(), null, "no result until after_action")
	var finished := _advance(session, "finished")
	_equal(finished["events"][0]["data"], {"outcome": "victory"}, "victory event")
	_equal(finished["snapshot"]["turn_order"], [], "finished queue empty")
	var result: Dictionary = session.get_result()
	_equal(result["available_actions"], ["return"], "victory exit")
	_equal(result["inventory"], {"tonic": 0}, "last item leaves zero and omits absent item keys")
	_equal(result["rewards"]["character_exp"], {
		"p_rowan": 16, "p_mira": 16, "p_lena": 16, "p_toma": 16, "p_sera": 16, "p_nilo": 16,
	}, "EXP distributed to all allies")
	for member in start["party"]:
		var id: String = member["unit_id"]
		var view: Dictionary = finished["snapshot"]["units"][id]
		_equal(result["party_vitals"][id], {"hp": view["hp"], "ap": view["ap"]}, "absolute final vitals " + id)
	_equal(result["party_vitals"]["p_rowan"], {"hp": 44, "ap": 5}, "healing carried out")
	_equal(result["party_vitals"]["p_mira"], {"hp": 26, "ap": 4}, "AP cost carried out")
	var modified: Dictionary = session.get_result()
	modified["inventory"]["tonic"] = 99
	modified["party_vitals"]["p_mira"]["ap"] = 0
	modified["rewards"]["character_exp"].clear()
	_equal(session.get_result(), result, "result read is independent and repeatable")
	_reject(session, "advance", "invalid_phase")

	session = _escape_session(125, [])
	_action(session, "escape")
	_advance(session, "finished")
	result = session.get_result()
	_equal(result["outcome"], "escaped", "escaped outcome")
	_equal(result["available_actions"], ["return"], "escape exit")
	_equal(result["rewards"], {"character_exp": {}}, "no escape EXP")
	_equal(result["party_vitals"], {"p_rowan": {"hp": 44, "ap": 5}, "p_mira": {"hp": 26, "ap": 9}}, "escape keeps active and reserve vitals")
	_equal(result["inventory"], {"tonic": 1, "salts": 0}, "escape inventory")
	return true


func _fixture_ints(value: Variant) -> Variant:
	# The samples contain integral JSON numbers in these exchange records.
	if value is float and value == floor(value):
		return int(value)
	if value is Array:
		return value.map(_fixture_ints)
	if value is Dictionary:
		var normalized := {}
		for key in value:
			normalized[key] = _fixture_ints(value[key])
		return normalized
	return value


func _samples() -> bool:
	var start := _start()
	var catalog := _catalog()
	var sample_rolls: Array = _sample_session["rolls"]
	var first := _open(start, catalog, sample_rolls, "session.json first run")
	var second := _open(start, catalog, sample_rolls, "session.json replay")
	var initial: Variant = _fixture_ints(_sample_session["initial_snapshot"])
	_equal(first.get_snapshot(), initial, "sample initial snapshot")
	_equal(second.get_snapshot(), first.get_snapshot(), "deterministic initial snapshot")
	# Change both inputs and obtained data after creation to exercise ownership.
	start["party"][0]["hp"] = 1
	start["active_slots"][0] = null
	catalog["enemies"]["fox"]["stats"]["max_hp"] = 999
	var initial_copy: Dictionary = first.get_snapshot()
	initial_copy["units"]["e1"]["hp"] = 999
	initial_copy["active_slots"].clear()
	_equal(first.get_snapshot(), initial, "start, catalog and snapshot are isolated")
	for step in _sample_session["steps"]:
		var intent: Variant = _fixture_ints(step.get("intent"))
		var actual: Dictionary = first.advance() if step["call"] == "advance" else first.submit(intent)
		var replay: Dictionary = second.advance() if step["call"] == "advance" else second.submit(intent)
		_equal(actual, _fixture_ints(step["reply"]), "sample reply " + step["call"])
		_equal(replay, actual, "replay matches snapshots, events, seq and revisions")
		if actual["snapshot"]["request"] != null:
			actual["snapshot"]["request"]["options"][0]["target_ids"].clear()
		if not actual["events"].is_empty():
			var event: Dictionary = actual["events"][0]
			if event["type"] == "round_started":
				event["data"]["order"].clear()
			elif event["type"] == "action_resolved":
				event["data"]["targets"][0]["hp_after"] = 999
	_equal(first.get_result(), _fixture_ints(_sample_session["result"]), "sample victory result")
	_equal(second.get_result(), first.get_result(), "replay matches result")

	var recovery := _read_json(SAMPLES + "recovery.json")
	start = _start()
	start["active_slots"] = ["p_mira", null, null, null]
	var recover := _open(start, _catalog(), _entries(2) + recovery["rolls"], "recovery.json")
	_first_command(recover, recovery["actor_before"]["unit_id"])
	var before: Dictionary = recover.get_snapshot()["units"]["p_mira"]
	_equal(before["ap"], int(recovery["actor_before"]["ap"]), "sample recovery starting AP")
	recover.submit(_intent(recover, "art/" + recovery["art_id"]))
	var applied := _advance(recover, "after_action")
	_equal(applied["events"][0], _fixture_ints(recovery["event"]), "sample recovery event including cost and effect")
	_equal(applied["snapshot"]["units"]["p_mira"]["ap"], int(recovery["actor_after"]["ap"]), "sample recovery ending AP")
	_equal(applied["snapshot"]["units"]["p_mira"]["hp"], int(recovery["actor_after"]["hp"]), "sample recovery unchanged HP")

	var exits := _read_json(SAMPLES + "result-exit.json")
	for key in ["retry", "load_checkpoint"]:
		var expected: Dictionary = _fixture_ints(exits[key]["result"])
		start = _start()
		start["battle_id"] = expected["battle_id"]
		start["inventory"] = expected["inventory"]
		for member in start["party"]:
			member["hp"] = 1
			member["ap"] = expected["party_vitals"][member["unit_id"]]["ap"]
		catalog = _catalog()
		catalog["enemies"]["fox"]["stats"]["speed"] = 99
		_fixed_hit(catalog)
		var defeated := _open(start, catalog,
			_entries(3) + _entries(1, "hit", 0.0) + _entries(2) + _entries(1, "hit", 0.0), key + " exit result")
		_advance(defeated, "turn_start")
		_advance(defeated, "resolve")
		_resolution(defeated)
		_advance(defeated, "turn_start")
		_next_command(defeated, "p_mira")
		_action(defeated, "guard")
		_advance(defeated, "round_start")
		_advance(defeated, "turn_start")
		_advance(defeated, "resolve")
		_resolution(defeated)
		_advance(defeated, "finished")
		_equal(defeated.get_result(), expected, "sample defeat matches result exit options")
	# Exit messages are exchanged by C/D. Compare their actions with real B results.
	for key in exits:
		var result: Dictionary = first.get_result() if key == "return" else exits[key]["result"]
		for step in exits[key]["steps"]:
			_check(step["request"]["action"] in result["available_actions"], "sample exit action offered by result")
			_equal(step["request"]["battle_id"], result["battle_id"], "sample exit is for result battle ID")
	return true
