extends RefCounted
## Plays a fixed 004A-style sequence. Output values are staged UI fixtures.

const ROWAN := "p_rowan"
const WARDEN := "e1"
const FIELD_ID := "field/e1"
const PARTY := {
	"p_rowan": ["Rowan", "Cinder", 44, 48, 10, 10, 52, 42, "vanguard", "lynx_rowan"],
	"p_mira": ["Mira", "Dew", 32, 35, 16, 20, 12, 96, "mender", "lynx_mira"],
	"p_lena": ["Lena", "Dew", 36, 36, 6, 8, 15, 3, "mender", "lynx_lena"],
	"p_toma": ["Toma", "Flint", 40, 40, 3, 7, 30, 4, "sentinel", "lynx_toma"],
	"p_sera": ["Sera", "Dew", 24, 28, 11, 15, 23, 8, "mender", "lynx_sera"],
	"p_nilo": ["Nilo", "Flint", 30, 30, 0, 10, 6, 12, "sentinel", "lynx_nilo"],
}
const ENEMIES := {"e2": "Mire Fox", "e3": "Reed Wisp", "e4": "Shale Bat",
	"e5": "Cave Wisp", WARDEN: "Gate Warden"}
const ENEMY_ORDER := ["e2", "e3", "e4", "e5", WARDEN]
var submit_calls := 0
var last_intent: Dictionary
var reject_next := false
var inject_late_reply := false
var _state: Dictionary
var _previous: Dictionary
var _previous_event: Dictionary
var _seq := 0
var _choice := ""
var _target: Variant
var _restoration := []
var _finished := false


func _init() -> void:
	var units := {}
	var party_lynx := {}
	for id: String in PARTY:
		var row: Array = PARTY[id]
		units[id] = _unit(row[0], "party", row[1], row[2], row[3], row[4], row[5])
		party_lynx[id] = {"link_gauge": row[6], "link_gauge_max": 100, "sync": row[7], "job_id": row[8]}
	for id: String in ENEMIES:
		var hp := 64 if id == WARDEN else 24
		units[id] = _unit(ENEMIES[id], "enemy", null, hp, hp, 0, 0)
	_state = {"battle_id": "encounter-004d-mock", "attempt": 1, "revision": 0,
		"encounter_name": "Gate Warden [Mock]", "encounter_kind": "fixed",
		"phase": "turn_start", "round": 1, "actor_id": null, "units": units,
		"active_slots": ["p_rowan", "p_mira", "p_lena", "p_toma"],
		"reserve_ids": ["p_sera", "p_nilo"], "enemy_order": ENEMY_ORDER.duplicate(),
		"turn_order": ["p_mira", "p_lena", "p_toma", WARDEN], "request": null, "outcome": null,
		"lynx": {"version": 1, "party": party_lynx, "field_id_by_enemy": {WARDEN: FIELD_ID},
			"fields": {FIELD_ID: {"current": 30, "maximum": 30, "state": "active", "break_rounds_remaining": 0}}}}


func get_snapshot() -> Dictionary:
	return _state.duplicate(true)


func submit(intent: Dictionary) -> Dictionary:
	submit_calls += 1
	last_intent = intent.duplicate(true)
	var request: Variant = _state["request"]
	if reject_next or request == null or intent["request_id"] != request["request_id"] \
			or intent["battle_id"] != _state["battle_id"] or intent["attempt"] != _state["attempt"] \
			or intent["actor_id"] != request["actor_id"]:
		reject_next = false
		return _error("stale_request")
	for option: Dictionary in request["options"]:
		if option["option_id"] != intent["option_id"]:
			continue
		if not option["enabled"]:
			return _error("option_disabled")
		_target = intent["selected_target_id"]
		if (option["target_mode"] == "choose_one" and _target not in option["target_ids"]) \
				or (option["target_mode"] != "choose_one" and _target != null):
			return _error("invalid_target")
		_choice = option["option_id"]
		_state["phase"] = "resolve"
		_state["request"] = null
		return _reply([])
	return _error("unknown_option")


func advance() -> Dictionary:
	_previous = get_snapshot()
	var events: Array
	match _state["phase"]:
		"turn_start":
			var actor: String = _state["active_slots"][0]
			_state["actor_id"] = actor
			_state["phase"] = "awaiting_command"
			_state["request"] = _request(actor)
			events = [_event("turn_started", actor)]
		"resolve":
			events = _resolve()
		"after_action":
			if _finished:
				_state["phase"] = "finished"
				_state["outcome"] = "victory"
				_state["actor_id"] = null
				_state["turn_order"] = []
				events = [_event("battle_ended", null, {"outcome": "victory"})]
			else:
				_state["actor_id"] = null
				_state["phase"] = "round_start"
		"round_start":
			_state["round"] += 1
			_state["phase"] = "turn_start"
			events = [_event("round_started", null, {"order": _state["turn_order"]})]
			if not _restoration.is_empty():
				var remaining: int = _restoration.pop_front()
				var field := _field()
				field["break_rounds_remaining"] = remaining
				if remaining == 0:
					field["current"] = 30
					field["state"] = "active"
					events.append(_field_event(0, 30, "restore"))
					events.append(_event("law_break_ended", null, {"field_id": FIELD_ID, "target_id": WARDEN}))
		_:
			return _error("invalid_phase")
	var reply := _reply(events)
	if inject_late_reply:
		inject_late_reply = false
		# The authoritative session advanced before this old reply was delivered.
		reply["snapshot"] = _previous
	return reply


func get_result() -> Variant:
	if not _finished:
		return null
	var vitals := {}
	var exp := {}
	var gauges := {}
	for id: String in PARTY:
		var unit: Dictionary = _state["units"][id]
		vitals[id] = {"hp": unit["hp"], "ap": unit["ap"]}
		exp[id] = 28
		gauges[id] = _state["lynx"]["party"][id]["link_gauge"]
	return {"battle_id": _state["battle_id"], "attempt": 1, "outcome": "victory",
		"party_vitals": vitals, "inventory": {"tonic": 2, "salts": 1},
		"rewards": {"character_exp": exp}, "available_actions": ["return"],
		"lynx": {"version": 1, "link_gauge_by_unit": gauges, "learning_per_owned": 12,
			"sync_per_pair": 6, "experienced_unit_ids": [ROWAN]}}


func _request(actor: String) -> Dictionary:
	var options := [
		_option("guard", "guard", "Guard", "none", []),
		_option("swap", "swap", "Swap", "choose_one", _state["reserve_ids"].duplicate()),
	]
	if actor == ROWAN:
		var used: bool = _state["lynx"]["party"][ROWAN]["link_gauge"] < 45
		var opening_targets := ["e2", WARDEN]
		options.push_front(_option("attack", "attack", "Finish encounter", "choose_one", [WARDEN], null,
			"no_target" if not used or _field()["state"] == "broken" else null))
		options.append(_option("link_art/cinder_arc", "link_art", "炎の弧", "choose_one", opening_targets,
			45, "no_link_gauge" if used else null))
		options.append(_option("link_art/flare_bond", "link_art", "双炎", "choose_one", opening_targets,
			65, "insufficient_sync"))
	return {"request_id": "%s:1:%d" % [_state["battle_id"], _state["revision"] + 1],
		"actor_id": actor, "options": options}


func _resolve() -> Array:
	_state["phase"] = "after_action"
	var actor: String = _state["actor_id"]
	var ap: int = _state["units"][actor]["ap"]
	var action := {"kind": "guard", "label": "Guard", "ap_spent": 0,
		"actor_ap_before": ap, "actor_ap_after_cost": ap, "item_id": null, "item_spent": 0,
		"targets": [], "guard_applied": false, "swap_in_id": null, "escape_succeeded": null}
	var events := []
	match _choice:
		"link_art/cinder_arc":
			events.append(_gauge_change(45, "cost"))
			action["kind"] = "link_art"
			action["label"] = "炎の弧"
			action["targets"].append(_hit(_target, 29 if _target == WARDEN else 12))
			events.append(_event("action_resolved", ROWAN, action))
			if _target == WARDEN:
				events.append(_field_event(30, 0, "interference"))
				events.append(_event("law_break_started", ROWAN, {"field_id": FIELD_ID,
					"target_id": WARDEN, "restore_round": _state["round"] + 3}))
				var field := _field()
				field["current"] = 0
				field["state"] = "broken"
				field["break_rounds_remaining"] = 3
				_restoration = [2, 1, 0]
		"guard":
			action["guard_applied"] = true
			_state["units"][actor]["guarding"] = true
			events.append(_event("action_resolved", actor, action))
			if actor == ROWAN:
				events.append(_event("lynx_support_triggered", ROWAN,
					{"support_id": "guard_resonance", "lynx_instance_id": PARTY[ROWAN][9]}))
				events.append(_gauge_change(-3, "support"))
		"swap":
			_state["active_slots"][0] = _target
			_state["reserve_ids"] = PARTY.keys().filter(func(id: String) -> bool:
				return id not in _state["active_slots"])
			action["kind"] = "swap"
			action["label"] = "Swap"
			action["swap_in_id"] = _target
			events.append(_event("action_resolved", actor, action))
		"attack":
			action["kind"] = "attack"
			action["label"] = "Finish encounter"
			for id: String in ENEMY_ORDER:
				action["targets"].append(_hit(id, 0))
			events.append(_event("action_resolved", ROWAN, action))
			_finished = true
	# Deliver one unknown event and an already-seen event around a valid snapshot.
	if not _previous_event.is_empty():
		events.push_front(_previous_event)
	events.append(_event("future_notice", null))
	return events


func _gauge_change(cost: int, cause: String) -> Dictionary:
	var profile: Dictionary = _state["lynx"]["party"][ROWAN]
	var before: int = profile["link_gauge"]
	profile["link_gauge"] = before - cost
	return _event("link_gauge_changed", ROWAN, {"before": before, "after": profile["link_gauge"], "cause": cause})


func _field_event(before: int, after: int, cause: String) -> Dictionary:
	return _event("field_changed", ROWAN if cause == "interference" else null,
		{"field_id": FIELD_ID, "target_id": WARDEN, "before": before, "after": after, "cause": cause})


func _field() -> Dictionary:
	return _state["lynx"]["fields"][FIELD_ID]


func _hit(id: String, hp: int) -> Dictionary:
	var unit: Dictionary = _state["units"][id]
	var before: int = unit["hp"]
	unit["hp"] = hp
	unit["ko"] = hp == 0
	return {"target_id": id, "hit": true, "critical": false, "hp_before": before, "hp_after": hp,
		"ap_before": unit["ap"], "ap_after": unit["ap"]}


func _unit(enemy_name: String, side: String, lynx: Variant, hp: int, max_hp: int, ap: int, max_ap: int) -> Dictionary:
	return {"name": enemy_name, "side": side, "lynx_name": lynx, "hp": hp, "max_hp": max_hp,
		"ap": ap, "max_ap": max_ap, "ko": false, "guarding": false}


func _option(id: String, kind: String, label: String, mode: String, ids: Array,
		cost: Variant = null, reason: Variant = null) -> Dictionary:
	return {"option_id": id, "kind": kind, "label": label, "ap_cost": 0, "item_count": null,
		"enabled": reason == null, "reason": reason, "target_mode": mode, "target_ids": ids,
		"link_gauge_cost": cost}


func _event(kind: String, actor: Variant, data := {}) -> Dictionary:
	_seq += 1
	return {"seq": _seq, "round": _state["round"], "type": kind, "actor_id": actor, "data": data}


func _reply(events: Array) -> Dictionary:
	_state["revision"] += 1
	if not events.is_empty():
		_previous_event = events.back()
	return {"ok": true, "snapshot": get_snapshot(), "events": events.duplicate(true), "error": null}


func _error(code: String) -> Dictionary:
	return {"ok": false, "snapshot": get_snapshot(), "events": [],
		"error": {"code": code, "message": code, "path": null}}
