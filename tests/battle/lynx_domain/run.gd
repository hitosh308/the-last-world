extends SceneTree

const Catalog := preload("res://src/data/battle/battle_catalog.gd")
const LynxData := preload("res://src/data/battle/lynx_battle_data.gd")
const Session := preload("res://src/domain/battle/battle_session.gd")
const LYNX_SAMPLES := "res://docs/lynx/proto-004a/samples/"
const V1_SAMPLES := "res://docs/battle/proto-003a/samples/"


class Rolls:
	var calls: Array[String] = []
	var fixed := {"initiative": 0.5, "hit": 0.25, "crit": 0.5, "variance": 0.5, "escape": 0.0}
	var queue: Array = []
	var cursor := 0
	var rng: RandomNumberGenerator

	func roll(tag: String) -> float:
		calls.append(tag)
		if cursor < queue.size():
			var entry: Dictionary = queue[cursor]
			cursor += 1
			return entry["value"]
		if rng != null:
			return rng.randf()
		return fixed[tag]


var _flow: Dictionary
var _rules: Dictionary
var _catalog: Dictionary
var _case: String
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_flow = _read(LYNX_SAMPLES + "battle-flow.json")
	_rules = _read(LYNX_SAMPLES + "catalog.json")["rules"]
	_catalog = Catalog.load_catalog()["catalog"]
	var cases := {
		"C01 v1, validation and resources": _c01,
		"C02 support and rewards": _c02,
		"C03 individual fields and interference": _c03,
		"C04 round boundaries and replay": _c04,
		"C05 pair locks and reason precedence": _c05,
		"C06 sync scaling": _c06,
	}
	for label in cases:
		_case = label
		var before := _failures
		var test: Callable = cases[label]
		_check(test.call() == true, "completed all scenarios")
		print("%s %s" % ["PASS" if _failures == before else "FAIL", label])
	print("Lynx battle domain: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL %s: %s" % [_case, message])


func _equal(actual: Variant, expected: Variant, message: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [message, expected, actual])


func _read(path: String) -> Dictionary:
	return _fixture_ints(JSON.parse_string(FileAccess.get_file_as_string(path)))


func _fixture_ints(value: Variant) -> Variant:
	# Godot parses all JSON numbers as floats, including exchange-contract integers.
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


func _fixture() -> Dictionary:
	return {
		"start": _flow["start"].duplicate(true), "context": _flow["context"].duplicate(true),
		"catalog": _catalog.duplicate(true), "rules": _rules.duplicate(true), "rolls": Rolls.new(),
	}


func _build(f: Dictionary) -> Dictionary:
	return Session.create_lynx(f["start"], f["catalog"], f["context"], f["rules"], f["rolls"].roll)


func _open(f: Dictionary) -> RefCounted:
	var reply := _build(f)
	_equal(reply["error"], null, "valid setup")
	return reply["session"]


func _profile(f: Dictionary, id: String = "p_rowan") -> Dictionary:
	return f["context"]["party_by_unit"][id]


func _prepare(f: Dictionary) -> RefCounted:
	var session := _open(f)
	if session != null:
		_to_command(session)
	return session


func _to_command(session: RefCounted) -> Array:
	var events := []
	for step in range(64):
		var snapshot: Dictionary = session.get_snapshot()
		if snapshot["request"] != null or snapshot["phase"] == "finished":
			return events
		var reply: Dictionary = session.advance()
		if not reply["ok"]:
			break
		events.append_array(reply["events"])
	_check(false, "advance reached a command or battle end")
	return events


func _intent(session: RefCounted, id: String, target: Variant = null) -> Dictionary:
	var snapshot: Dictionary = session.get_snapshot()
	return {
		"battle_id": snapshot["battle_id"], "attempt": snapshot["attempt"],
		"request_id": snapshot["request"]["request_id"], "actor_id": snapshot["actor_id"],
		"option_id": id, "selected_target_id": target,
	}


func _resolve(session: RefCounted, id: String, target: Variant = null) -> Dictionary:
	var reply: Dictionary = session.submit(_intent(session, id, target))
	_check(reply["ok"], "selected " + id)
	if not reply["ok"]:
		return reply
	return session.advance()


func _option(session: RefCounted, id: String) -> Dictionary:
	for option in session.get_snapshot()["request"]["options"]:
		if option["option_id"] == id:
			return option
	return {}


func _event_types(events: Array) -> Array:
	return events.map(func(event: Dictionary) -> String: return event["type"])


func _actions(events: Array) -> Array:
	return events.filter(func(event: Dictionary) -> bool: return event["type"] == "action_resolved")


func _gauge(session: RefCounted, id: String = "p_rowan") -> int:
	return session.get_snapshot()["lynx"]["party"][id]["link_gauge"]


func _field(session: RefCounted, id: String = "e1") -> Dictionary:
	return session.get_snapshot()["lynx"]["fields"]["field/" + id]


func _twins(f: Dictionary) -> void:
	f["catalog"]["formations"]["mine_warden"]["enemy_slots"][1]["enemy_id"] = "warden"


func _single_warden(f: Dictionary) -> void:
	f["catalog"]["formations"]["mine_warden"]["enemy_slots"].pop_back()


func _c01() -> bool:
	var v1 := _read(V1_SAMPLES + "session.json")
	var rolls := Rolls.new()
	rolls.queue = v1["rolls"]
	var opened := Session.create(v1["start"], _read(V1_SAMPLES + "catalog.json"), rolls.roll)
	_equal(opened["error"], null, "legacy create accepts the 003A start")
	var legacy: RefCounted = opened["session"]
	if legacy == null:
		return false
	_equal(legacy.get_snapshot(), v1["initial_snapshot"], "legacy snapshot shape and values")
	for step in v1["steps"]:
		var reply: Dictionary = legacy.call(step["call"], step["intent"]) if step["call"] == "submit" else legacy.advance()
		_equal(reply, step["reply"], "legacy " + step["call"])
	_equal(legacy.get_result(), v1["result"], "legacy results retain their original shape")
	_equal(rolls.calls, v1["rolls"].map(func(entry: Dictionary) -> String: return entry["tag"]), "legacy roll tags and order")

	var f := _fixture()
	var session := _open(f)
	if session == null:
		return false
	_equal(session.get_snapshot()["lynx"], _flow["initial_lynx_view"], "approved opening Lynx view")
	_equal(LynxData.load_rules(_catalog), LynxData.validate_rules(_rules, _catalog), "shipped rules match approved sample")
	_to_command(session)
	for id in ["attack", "art/mend", "guard", "item/tonic", "swap", "escape"]:
		_check(_option(session, id).has("link_gauge_cost") and _option(session, id)["link_gauge_cost"] == null, id + " has null gauge cost")
	f["context"]["party_by_unit"]["p_rowan"]["sync"] = 0
	f["rules"]["link_arts"]["cinder_arc"]["gauge_cost"] = 1
	var intent := _intent(session, "link_art/cinder_arc", "e1")
	var snapshot: Dictionary = session.get_snapshot()
	var original_calls: Array = f["rolls"].calls.duplicate()
	for bad in [
		[intent.merged({"attempt": 2}, true), "stale_request"],
		[intent.merged({"selected_target_id": "p_mira"}, true), "invalid_target"],
	]:
		var reply: Dictionary = session.submit(bad[0])
		_equal(reply["error"]["code"], bad[1], "reject invalid input")
		_equal(reply["snapshot"], snapshot, "rejected input preserves snapshot")
	_equal(f["rolls"].calls, original_calls, "rejected commands consume no rolls")
	_equal(session.submit(intent)["snapshot"]["lynx"], snapshot["lynx"], "accepted command pays only in resolve")
	_equal(session.submit(intent)["error"]["code"], "stale_request", "duplicate pending command")
	var resolved: Dictionary = session.advance()
	_equal(resolved["events"], _flow["link_art_excerpt"]["resolve_events"], "approved resolve events and order")
	_equal(_field(session), _flow["link_art_excerpt"]["field_after_resolve"], "approved broken field")
	_equal(f["rolls"].calls.slice(original_calls.size()), ["hit"], "link art uses v1 rolls")
	var after: Dictionary = session.get_snapshot()
	_equal(session.submit(intent)["snapshot"], after, "duplicate resolved command leaves state alone")

	_check_start_validation()
	_check_rule_validation()
	_check_gains()
	return true


func _check_start_validation() -> void:
	var f := _fixture()
	f["start"]["party"][1]["character_id"] = "rowan"
	f["start"]["party"][1]["ap"] = 20
	f["start"]["active_slots"] = ["p_mira", null, null, null]
	var session := _prepare(f)
	if session == null:
		return
	var snapshot: Dictionary = session.get_snapshot()
	_equal(snapshot["units"]["p_rowan"]["max_ap"], 10, "same character has distinct Rowan AP cap")
	_equal(snapshot["units"]["p_mira"]["max_ap"], 20, "same character has distinct Mira AP cap")
	_equal(snapshot["units"]["p_mira"]["ap"], 20, "v1 character cap does not constrain profile AP")
	_check(_option(session, "art/focus")["enabled"] and _option(session, "art/ember").is_empty(), "profile supplies ordinary arts")
	f["start"]["party"][1]["ap"] = 21
	_invalid(f, "invalid_start", "profile cap exceeded")

	f = _fixture()
	f["start"]["party"][0]["hp"] = 48
	session = _open(f)
	if session != null:
		_equal(session.get_snapshot()["units"]["p_rowan"]["hp"], 48, "accept HP beyond v1 character cap")
	_equal(Session.create(f["start"], f["catalog"], f["rolls"].roll)["error"]["code"], "invalid_start", "legacy start keeps v1 caps")

	for entry in [
		["art_ids", ["mend", "mend"]], ["art_ids", ["unknown"]], ["link_art_candidate_ids", ["unknown"]],
		["link_art_candidate_ids", ["cinder_arc", "cinder_arc"]], ["support_ids", ["unknown"]],
		["support_ids", ["guard_resonance", "guard_resonance"]], ["job_id", "bad id"], ["lynx_instance_id", "other"],
		["sync", 101], ["link_gauge", -1], ["stats", {"max_hp": 48}],
	]:
		f = _fixture()
		_profile(f)[entry[0]] = entry[1]
		_invalid(f, "invalid_start", "invalid profile " + str(entry))
	f = _fixture()
	f["context"]["party_by_unit"].erase("p_mira")
	_invalid(f, "invalid_start", "missing member profile")
	f = _fixture()
	f["context"]["party_by_unit"]["extra"] = _profile(f)
	_invalid(f, "invalid_start", "extra member profile")
	f = _fixture()
	f["context"]["version"] = 2
	_invalid(f, "unsupported_version", "unknown context version")


func _invalid(f: Dictionary, code: String, message: String) -> void:
	var before: Array = f["rolls"].calls.duplicate()
	var reply := _build(f)
	_equal(reply["session"], null, message + " rejects generation")
	_equal(reply["error"]["code"] if reply["error"] != null else null, code, message + " error code")
	_equal(f["rolls"].calls, before, message + " consumes no random numbers")


func _check_rule_validation() -> void:
	for entry in [
		[["version"], 2, "unsupported_version"],
		[["mandatory_break_formations"], ["mine_warden"], "invalid_catalog"],
		[["link_gauge_max"], 0, "invalid_catalog"],
		[["supports", "guard_resonance", "once_per_round"], false, "invalid_catalog"],
		[["supports", "guard_resonance", "trigger"], "turn_started", "invalid_catalog"],
		[["enemies", "unknown"], {"learning": 0, "sync": 0, "field": null}, "invalid_catalog"],
		[["enemies", "warden", "field", "dependent_action_id"], "unknown", "invalid_catalog"],
		[["enemies", "warden", "field", "affinity_percent", "heat"], -1, "invalid_catalog"],
		[["enemies", "warden", "field", "shared"], true, "invalid_catalog"],
		[["art_interference", "mend"], {"channel": "heat", "power": 1}, "invalid_catalog"],
		[["link_arts", "dew_veil", "sync_power_bonus_percent"], 1, "invalid_catalog"],
		[["link_arts", "dew_veil", "gauge_cost"], 101, "invalid_catalog"],
		[["link_arts", "cinder_arc", "action", "ap_cost"], 1, "invalid_catalog"],
		[["link_arts", "cinder_arc", "action", "effect", "hits"], 2, "invalid_catalog"],
		[["link_arts", "cinder_arc", "interference", "power"], 2.5, "invalid_catalog"],
		[["gauge_gain", "base_by_kind", "link_art"], 1, "invalid_catalog"],
	]:
		var f := _fixture()
		var object: Dictionary = f["rules"]
		var path: Array = entry[0]
		for key in path.slice(0, path.size() - 1):
			object = object[key]
		object[path[-1]] = entry[1]
		_invalid(f, entry[2], ".".join(path))


func _check_gains() -> void:
	for entry in [
		["attack", "e1", 0.25, 44, 52, 60],
		["attack", "e1", 0.99, 44, 52, 56],
		["art/mend", "p_rowan", 0.25, 44, 52, 60],
		["art/mend", "p_rowan", 0.25, 48, 52, 56],
		["item/tonic", "p_rowan", 0.25, 44, 52, 60],
		["item/tonic", "p_rowan", 0.25, 48, 52, 56],
		["art/focus", null, 0.25, 44, 52, 60],
		["art/pulse", null, 0.25, 44, 52, 60],
		["attack", "e1", 0.25, 44, 98, 100],
		["guard", null, 0.25, 44, 100, 100],
		["swap", "p_mira", 0.25, 44, 52, 52],
	]:
		var f := _fixture()
		f["start"]["party"][0]["hp"] = entry[3]
		f["rolls"].fixed["hit"] = entry[2]
		_profile(f)["link_gauge"] = entry[4]
		_profile(f)["art_ids"].append_array(["pulse", "focus"])
		var session := _prepare(f)
		if session == null:
			return
		var reply := _resolve(session, entry[0], entry[1])
		_equal(_gauge(session), entry[5], entry[0] + " gauge contribution")
		_equal(session.get_snapshot()["lynx"]["party"]["p_rowan"]["sync"], 42, "gauge gain preserves sync")
		if entry[0] == "art/focus":
			var event: Dictionary = _actions(reply["events"])[0]["data"]
			_equal([event["actor_ap_after_cost"], event["targets"][0]["ap_after"]], [7, 10],
				"AP recovery counts from post-cost vitals")
		if entry[0] == "guard":
			_equal(_event_types(reply["events"]), ["action_resolved"], "gauge cap suppresses both delta and support")
		if entry[0] == "swap":
			_equal(_gauge(session, "p_mira"), 12, "swap keeps both gauges on owners")

	var revive := _fixture()
	revive["start"]["party"][1]["hp"] = 0
	revive["start"]["active_slots"][1] = "p_mira"
	var session := _prepare(revive)
	if session != null:
		_resolve(session, "item/salts", "p_mira")
		_equal(_gauge(session), 60, "revival counts as contribution")
		_equal(_gauge(session, "p_mira"), 12, "revival retains target gauge")
		_check(session.get_snapshot()["units"]["p_mira"]["hp"] > 0, "revival restores HP")


func _c02() -> bool:
	for sync in [34, 35]:
		var f := _fixture()
		_profile(f)["sync"] = sync
		var session := _prepare(f)
		if session == null:
			return false
		var before: Array = f["rolls"].calls.duplicate()
		var reply := _resolve(session, "guard")
		var expected := ["action_resolved", "link_gauge_changed"]
		if sync == 35:
			expected.append_array(["lynx_support_triggered", "link_gauge_changed"])
		_equal(_event_types(reply["events"]), expected, "guard support threshold and event order")
		_equal(_gauge(session), 63 if sync == 35 else 60, "guard base and support gains")
		_equal(f["rolls"].calls, before, "guard and support do not consume RNG")
		_equal(reply["snapshot"]["units"]["p_rowan"]["ap"], 10, "support does not consume AP")
		_equal(reply["snapshot"]["lynx"]["party"]["p_rowan"]["sync"], sync, "support does not consume sync")
		_check(_actions(reply["events"])[0]["data"]["guard_applied"], "support preserves guard")
		var events := _to_command(session)
		_equal(_actions(events).size(), 2, "support leaves both enemy turns in place")
		_equal(session.get_snapshot()["round"], 2, "support requires no extra turn")

	var f := _fixture()
	_single_warden(f)
	f["rules"]["supports"]["second"] = f["rules"]["supports"]["guard_resonance"].duplicate()
	_profile(f)["support_ids"] = ["second", "guard_resonance"]
	_profile(f)["stats"]["physical_attack"] = 400
	var session := _prepare(f)
	if session == null:
		return false
	var reply := _resolve(session, "guard")
	_equal(reply["events"][2]["data"]["support_id"], "second", "support follows profile ordering")
	_equal(reply["events"][4]["data"]["support_id"], "guard_resonance", "both supports resolve")
	_to_command(session)
	_resolve(session, "attack", "e1")
	_to_command(session)
	var result: Dictionary = session.get_result()
	_equal(result["outcome"], "victory", "HP victory is possible without breaking")
	_equal(result["rewards"]["character_exp"], {"p_rowan": 20, "p_mira": 20}, "reserve earns EXP equally")
	_equal(result["lynx"], {
		"version": 1, "link_gauge_by_unit": {"p_rowan": 74, "p_mira": 12},
		"learning_per_owned": 8, "sync_per_pair": 4, "experienced_unit_ids": ["p_rowan"],
	}, "victory presents all gauges, per-recipient amounts and only resolved actors")
	result["lynx"]["link_gauge_by_unit"]["p_rowan"] = 0
	_equal(session.get_result()["lynx"]["link_gauge_by_unit"]["p_rowan"], 74, "result is a copy")

	f = _fixture()
	f["start"]["active_slots"][1] = "p_mira"
	_profile(f, "p_mira")["stats"]["speed"] = 40
	_profile(f)["stats"]["physical_attack"] = 400
	_twins(f)
	session = _prepare(f)
	if session == null:
		return false
	_resolve(session, "guard")
	_to_command(session)
	_resolve(session, "attack", "e1")
	_to_command(session)
	_resolve(session, "art/mend", "p_mira")
	_to_command(session)
	_resolve(session, "attack", "e2")
	_to_command(session)
	result = session.get_result()
	_equal(result["lynx"]["experienced_unit_ids"], ["p_rowan", "p_mira"], "different resolved commands qualify in party order")
	_equal([result["lynx"]["learning_per_owned"], result["lynx"]["sync_per_pair"]], [16, 8], "reward counts same enemy per slot")
	f = _fixture()
	_twins(f)
	f["rules"]["enemies"]["warden"]["learning"] = 9223372036854775807
	_invalid(f, "invalid_catalog", "reward overflows across two enemy slots")

	for outcome in ["escaped", "defeat"]:
		f = _fixture()
		if outcome == "escaped":
			f["start"]["formation_id"] = "reedmarch_fox"
			f["start"]["strength_overrides"]["p_rowan"] = 100
		else:
			_single_warden(f)
			f["start"]["party"][0]["hp"] = 1
			f["start"]["party"][1]["hp"] = 0
		session = _prepare(f)
		if session == null:
			return false
		_resolve(session, "escape" if outcome == "escaped" else "guard")
		_to_command(session)
		result = session.get_result()
		_equal(result["outcome"], outcome, "v1 outcome")
		_equal(result["rewards"]["character_exp"], {}, "no EXP outside victory")
		_equal(result["lynx"], {
			"version": 1, "link_gauge_by_unit": {"p_rowan": 52 if outcome == "escaped" else 63, "p_mira": 12},
			"learning_per_owned": 0, "sync_per_pair": 0, "experienced_unit_ids": [],
		}, outcome + " shows current gauges and zero progression")
		f["start"]["attempt"] = 2
		var next := _open(f)
		if next != null:
			_equal(_gauge(next), 52, "new attempt starts at saved gauge")
			if outcome == "defeat":
				_equal(_field(next)["current"], 30, "new attempt starts with full field")
	return true


func _c03() -> bool:
	var f := _fixture()
	_twins(f)
	var session := _prepare(f)
	if session == null:
		return false
	_resolve(session, "link_art/cinder_arc", "e1")
	_equal([_field(session)["current"], _field(session, "e2")["current"]], [0, 30], "identical enemies have individual fields")
	var actions := _actions(_to_command(session))
	_equal(actions.map(func(event: Dictionary) -> Variant: return event["actor_id"]), ["e1", "e2"], "both enemies still take turns")
	_equal(actions.map(func(event: Dictionary) -> String: return event["data"]["label"]), ["攻撃", "場の衝撃"], "only broken enemy falls back")
	_equal(actions[0]["data"]["targets"][0]["hp_after"], 27, "fallback deals ordinary HP damage")
	_equal(actions[1]["data"]["targets"][0]["hp_after"], 4, "active field uses dependent damage")

	for entry in [
		["attack", "e1", 0.25, 150, 30],
		["art/ember", "e2", 0.25, 150, 30],
		["art/ember", "e1", 0.99, 150, 30],
		["art/ember", "e1", 0.25, 0, 30],
		["art/ember", "e1", 0.25, 133, 20],
		["art/ember", "e1", 0.25, null, 22],
		["art/ember", "e1", 0.25, 500, 0],
	]:
		f = _fixture()
		f["rolls"].fixed["hit"] = entry[2]
		var affinities: Dictionary = f["rules"]["enemies"]["warden"]["field"]["affinity_percent"]
		if entry[3] == null:
			affinities.erase("heat")
		else:
			affinities["heat"] = entry[3]
		session = _prepare(f)
		if session == null:
			return false
		var reply := _resolve(session, entry[0], entry[1])
		_equal(_field(session)["current"], entry[4], "interference " + str(entry))
		_equal(_event_types(reply["events"]).count("law_break_started"), int(entry[4] == 0), "break emitted once at zero")
		_check(not session.get_snapshot()["lynx"]["field_id_by_enemy"].has("e2"), "weak foe has no field")
	f = _fixture()
	_twins(f)
	_profile(f)["art_ids"].append("pulse")
	f["rules"]["art_interference"]["pulse"]["power"] = 31
	session = _prepare(f)
	if session == null:
		return false
	var multi := _resolve(session, "art/pulse")
	_equal(_event_types(multi["events"]), [
		"action_resolved", "field_changed", "law_break_started", "field_changed", "law_break_started", "link_gauge_changed",
	], "multi-target effects precede per-target break pairs and one gain")
	_equal([multi["events"][1]["data"]["target_id"], multi["events"][3]["data"]["target_id"]], ["e1", "e2"], "fields notify in formation order")
	_equal(_gauge(session), 60, "multi-target interference grants one effective bonus")

	f = _fixture()
	f["rules"]["art_interference"]["ember"]["power"] = 9223372036854775807
	f["rules"]["enemies"]["warden"]["field"]["affinity_percent"]["heat"] = 9223372036854775807
	session = _prepare(f)
	if session == null:
		return false
	_resolve(session, "art/ember", "e1")
	_equal(_field(session)["current"], 0, "large valid interference saturates without integer overflow")
	return true


func _c04() -> bool:
	var f := _fixture()
	_single_warden(f)
	_profile(f)["stats"]["max_hp"] = 300
	f["start"]["party"][0]["hp"] = 300
	var session := _prepare(f)
	if session == null:
		return false
	_resolve(session, "link_art/cinder_arc", "e1")
	_to_command(session)
	var before: Dictionary = session.get_snapshot()
	OS.delay_msec(20)
	_equal(session.advance()["snapshot"], before, "waiting and rejected advance do not change a field")
	var repeated := _resolve(session, "art/ember", "e1")
	_equal(_event_types(repeated["events"]), ["action_resolved", "link_gauge_changed"], "interference during break is ignored")
	_equal(_field(session)["break_rounds_remaining"], 2, "break does not extend")
	_to_command(session)
	_equal(_field(session)["break_rounds_remaining"], 1, "field remains broken in round 3")
	_resolve(session, "guard")
	var restored := _to_command(session)
	var boundary: Array = restored.filter(func(event: Dictionary) -> bool: return event["round"] == 4)
	_equal(_event_types(boundary), ["round_started", "field_changed", "law_break_ended", "guard_expired", "turn_started"], "restore happens at round 4 before turn")
	_equal([boundary[0]["seq"] + 1, boundary[1]["seq"] + 1], [boundary[1]["seq"], boundary[2]["seq"]], "restore event sequence is contiguous")
	_equal(_field(session), {"current": 30, "maximum": 30, "state": "active", "break_rounds_remaining": 0}, "field is restored to full")
	_resolve(session, "art/ember", "e1")
	_to_command(session)
	_equal(_field(session)["current"], 18, "active damaged field does not regenerate at round start")

	f = _fixture()
	_single_warden(f)
	f["start"]["party"][0]["hp"] = 10
	f["rules"]["enemies"]["warden"]["field"]["break_rounds"] = 1
	session = _prepare(f)
	if session == null:
		return false
	_resolve(session, "link_art/cinder_arc", "e1")
	var emergency := _to_command(session)
	_check("reinforcements" in _event_types(emergency), "fallback can KO and cause emergency reinforcement")
	_equal(session.get_snapshot()["active_slots"][0], "p_mira", "emergency swaps in reserve")
	_equal(session.get_snapshot()["round"], 2, "reinforcement uses next round")
	_equal(_field(session)["break_rounds_remaining"], 1, "emergency round decrements break display")
	_equal(_gauge(session), 7, "KO retains Rowan gauge")
	# Warden is faster than Mira and has already acted in this round.
	_resolve(session, "guard")
	restored = _to_command(session)
	_check("law_break_ended" in _event_types(restored), "field restores at the same boundary with emergency reinforcement")

	f = _fixture()
	_twins(f)
	_profile(f)["stats"]["max_hp"] = 300
	f["start"]["party"][0]["hp"] = 300
	_profile(f)["art_ids"].append("pulse")
	f["rules"]["art_interference"]["pulse"]["power"] = 30
	f["rules"]["enemies"]["warden"]["field"]["break_rounds"] = 1
	_profile(f)["stats"]["physical_attack"] = 400
	session = _prepare(f)
	if session == null:
		return false
	_resolve(session, "art/pulse")
	_to_command(session)
	_resolve(session, "attack", "e1")
	restored = _to_command(session)
	_equal(_field(session)["current"], 0, "KO field is not restored")
	var end_events: Array = restored.filter(func(event: Dictionary) -> bool: return event["type"] == "law_break_ended")
	_equal(end_events.map(func(event: Dictionary) -> Variant: return event["data"]["target_id"]), ["e2"], "only living enemy restores")

	var replay := _replay(4256)
	_equal(_replay(4256), replay, "same seed and commands produce identical tagged rolls, replies and result")
	return true


func _replay(seed_value: int) -> Dictionary:
	var f := _fixture()
	_single_warden(f)
	f["start"]["party"][0]["hp"] = 250
	_profile(f)["stats"]["max_hp"] = 250
	_profile(f)["stats"]["speed"] = 40
	f["rolls"].rng = RandomNumberGenerator.new()
	f["rolls"].rng.seed = seed_value
	var session := _prepare(f)
	if session == null:
		return {}
	var history := []
	for choice in [["link_art/cinder_arc", "e1"], ["guard", null], ["guard", null], ["attack", "e1"], ["attack", "e1"]]:
		if session.get_result() != null:
			break
		history.append(_resolve(session, choice[0], choice[1]))
		history.append(_to_command(session))
	_check(session.get_result() != null, "seeded replay completes")
	return {"history": history, "rolls": f["rolls"].calls, "result": session.get_result()}


func _c05() -> bool:
	for entry in _flow["link_art_candidate_cases"]:
		var f := _fixture()
		var id: String = entry["unit_id"]
		if id == "p_mira":
			f["start"]["party"][0]["lynx_id"] = "lynx_cinder_spare"
			_profile(f)["lynx_instance_id"] = "lynx_cinder_spare"
		f["start"]["active_slots"] = [id, null, null, null]
		f["start"]["party"][0 if id == "p_rowan" else 1]["lynx_id"] = entry["lynx_instance_id"]
		var profile := _profile(f, id)
		profile["lynx_instance_id"] = entry["lynx_instance_id"]
		profile["sync"] = entry["sync"]
		profile["link_gauge"] = entry["link_gauge"]
		profile["link_art_candidate_ids"] = entry["candidate_ids"]
		var session := _prepare(f)
		if session == null:
			return false
		var options: Array = session.get_snapshot()["request"]["options"].filter(
			func(option: Dictionary) -> bool: return option["kind"] == "link_art"
		)
		_equal(options.map(func(option: Dictionary) -> String: return option["option_id"]), entry["expected_option_ids"],
			"candidate order and pair for " + id + "/" + entry["lynx_instance_id"])
		_equal(_option(session, "link_art/flare_bond").get("reason"), entry["flare_bond_reason"], "dedicated candidate reason")

	var f := _fixture()
	f["rules"]["link_arts"]["cinder_arc"]["action"] = f["catalog"]["items"]["salts"]
	f["rules"]["link_arts"]["cinder_arc"]["interference"] = null
	f["rules"]["link_arts"]["cinder_arc"]["sync_power_bonus_percent"] = 0
	for entry in [[0, 0, "insufficient_sync"], [25, 0, "no_link_gauge"], [25, 45, "no_target"]]:
		_profile(f)["sync"] = entry[0]
		_profile(f)["link_gauge"] = entry[1]
		var session := _prepare(f)
		if session == null:
			return false
		_equal(_option(session, "link_art/cinder_arc")["reason"], entry[2], "disabled reason precedence")
		var before: Dictionary = session.get_snapshot()
		var rolls: Array = f["rolls"].calls.duplicate()
		var rejected: Dictionary = session.submit(_intent(session, "link_art/cinder_arc"))
		_equal(rejected["error"]["code"], "option_disabled", "disabled candidate cannot be submitted")
		_equal(rejected["snapshot"], before, "disabled choice preserves gauges, AP and request")
		_equal(f["rolls"].calls, rolls, "disabled choice preserves roll sequence")
	return true


func _c06() -> bool:
	var ordinary := {}
	for entry in _flow["cinder_arc_sync_cases"]:
		for id in ["link_art/cinder_arc", "attack", "art/ember"]:
			var f := _fixture()
			_profile(f)["sync"] = entry["sync"]
			var session := _prepare(f)
			if session == null:
				return false
			var before: Dictionary = session.get_snapshot()
			var resolved := _resolve(session, id, "e1")
			var action: Dictionary = _actions(resolved["events"])[0]["data"]
			var target: Dictionary = action["targets"][0]
			var damage: int = target["hp_before"] - target["hp_after"]
			if id == "link_art/cinder_arc":
				_equal(damage, entry["expected_hp_damage"], "approved sync damage at %s" % entry["sync"])
				_equal(30 - _field(session)["current"], entry["expected_field_damage"], "sync does not affect interference")
				_equal(_gauge(session), 7, "sync does not affect gauge cost")
				_equal(action["ap_spent"], 0, "link action has zero AP cost")
				_equal(action["actor_ap_before"], action["actor_ap_after_cost"], "AP does not move")
				_equal(f["rolls"].calls, ["initiative", "initiative", "initiative", "hit"], "sync introduces no RNG calls")
			elif not ordinary.has(id):
				ordinary[id] = damage
			else:
				_equal(damage, ordinary[id], "sync does not affect " + id)
			_equal(before["units"]["p_rowan"]["max_hp"], 48, "sync leaves start stats unchanged")
			_equal(session.get_snapshot()["lynx"]["party"]["p_rowan"]["sync"], entry["sync"], "sync is fixed during battle")

	var f := _fixture()
	f["rules"]["link_arts"]["cinder_arc"]["action"]["effect"]["hit_rate"] = 0.1
	var session := _prepare(f)
	if session == null:
		return false
	var missed := _resolve(session, "link_art/cinder_arc", "e1")
	_equal(_event_types(missed["events"]), ["link_gauge_changed", "action_resolved"], "miss still pays gauge and resolves")
	_equal(_gauge(session), 7, "miss pays cost exactly once")
	_equal(_field(session)["current"], 30, "miss cannot interfere")
	return true
