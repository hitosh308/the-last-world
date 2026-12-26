extends "res://src/game/vsl/run_host.gd".BattlePort

const Host := preload("res://src/game/vsl/run_host.gd")
const RunState := preload("res://src/domain/vsl/run_state.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const BattleCatalog := preload("res://src/data/battle/battle_catalog.gd")
const Loot := preload("res://src/domain/equipment/loot.gd")
const Growth := preload("res://src/domain/lynx/growth_domain.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const BattleAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const Session := preload("res://src/domain/battle/battle_session.gd")
const ResultProjection := preload("res://src/game/vsl/battle_result_projection.gd")
const CHANNEL := "battle"
const EXIT_FIELDS := ["battle_id", "attempt", "request_id", "action"]

signal interrupted(run_token: String)
signal result_ready(view: Dictionary, source: Control)


# BattleAttempt's session factory lets VSL observe the terminal advance before playback.
class ObservedSession extends RefCounted:
	var _session: Session
	var _on_victory: Callable

	func _init(session: Session, on_victory: Callable) -> void:
		_session = session
		_on_victory = on_victory

	func get_snapshot() -> Dictionary:
		return _session.get_snapshot()

	func get_result() -> Variant:
		return _session.get_result()

	func submit(intent: Dictionary) -> Dictionary:
		return _session.submit(intent)

	func advance() -> Dictionary:
		var reply := _session.advance()
		if reply["ok"] and reply["snapshot"]["outcome"] == "victory" and _on_victory.is_valid():
			_on_victory.call(self, _session.get_result())
		return reply


var prepare_view: Callable

var _host: Host
var _bundle: Dictionary
var _recover_on_victory: bool
var _reservation := {}
var _request := {}
var _growth := {}
var _start := {}
var _extension := {}
var _recipients := {}
var _loot := {}
var _scene: Control
var _session: RefCounted
var _victory := {}
var _pending_exit := {}
var _encounter_serial := 0
var _entry_token := ""
var _notice_index := 0
var _last_exit_id := 0
var _processing := false


func _init(host: Host, bundle: Dictionary, recover_on_victory := false) -> void:
	_host = host
	_bundle = bundle
	_recover_on_victory = recover_on_victory
	_host.operation_closed.connect(_on_operation_closed)


## RunHost allocates the ID. Keep the receipt here so it cannot be borrowed by another operation.
func reserve_encounter(base_revision: int, run_token: String) -> Dictionary:
	if not _request.is_empty() or not _reservation.is_empty():
		return _error("operation_locked", "battle", "This port already has an encounter.")
	var issued := _host.reserve_encounter(base_revision, run_token)
	if issued["error"] == null:
		_reservation = {"base_revision": base_revision, "run_token": run_token,
			"battle_id": issued["battle_id"], "serial": issued["encounter_serial"], "used": false}
	return issued


func begin(request: Dictionary, frozen_growth: Dictionary, bundle: Dictionary) -> Dictionary:
	var live := _host.snapshot()
	var error: Variant = _validate_request(request, frozen_growth, bundle, live)
	if error != null:
		return {"attempt": null, "error": error}

	var catalogs: Dictionary = _bundle["catalogs"]
	var checked := Growth.validate_state(frozen_growth, catalogs["growth"], catalogs["battle"])
	if checked["error"] != null:
		return {"attempt": null, "error": _normalize_error(checked["error"])}
	var growth: Dictionary = checked["state"]
	if request["kind"] == "random" and growth != live["growth"]:
		return _begin_error("revision_mismatch", "frozen_growth", "Random encounters must use live growth.")
	if not Data.has_living_member(growth):
		return _begin_error("invalid_start", "growth.active_slots", "At least one active member must be alive.")

	var party := LynxParty.prepare_start(growth, catalogs["growth"], catalogs["battle"], Growth,
		request["formation_id"], request["battle_id"])
	if party["error"] != null:
		return {"attempt": null, "error": _normalize_error(party["error"])}
	var extension := {"context": party["context"], "rules": catalogs["lynx_rules"]}
	var loot := {"map_id": request["origin"]["map_id"], "loot_seed": int(request["loot_seed"])}
	var prepared := _prepare_attempt(party["start"], request["battle_seed"], extension, loot)
	if prepared["error"] != null:
		return prepared
	var attempt: BattleAttempt = prepared["attempt"]
	var issue: Variant = _prepare_view(request, attempt, growth)
	if issue != null:
		attempt.scene.free()
		return {"attempt": null, "error": issue}
	var expected := _expect(request, attempt.scene)
	if expected["error"] != null:
		attempt.scene.free()
		return {"attempt": null, "error": expected["error"]}

	_reservation["used"] = true
	_encounter_serial = _reservation["serial"]
	_entry_token = _host.map_entry_token()
	_request = request.duplicate(true)
	_growth = growth
	_start = party["start"]
	_extension = extension
	_recipients = party["recipients"]
	_loot = loot
	_bind(attempt)
	return {"attempt": _attempt_view(attempt), "error": null}


func finish(exit_request: Dictionary, source: Object) -> Dictionary:
	if (not is_instance_valid(source) or source != _scene or source.is_queued_for_deletion()
			or _request.is_empty()):
		return _error("stale_notification", "battle.source", "The exit is from an inactive battle screen.")
	if _processing or not _pending_exit.is_empty():
		return _error("operation_locked", "battle.exit", "A battle exit is already being processed.")
	if (exit_request.get("battle_id") != _request["battle_id"]
			or not exit_request.get("attempt") is int or exit_request["attempt"] != _request["attempt"]
			or not _matches_exit_owner(exit_request)
			or not exit_request.get("request_id") is int or exit_request["request_id"] <= _last_exit_id):
		return _error("stale_notification", "battle.exit", "The exit identity or request number is stale.")

	_processing = true
	var accepted := _host.accept_notification(_request["base_revision"], _request["run_token"],
		CHANNEL, _notice_index, source)
	if accepted["error"] != null:
		_processing = false
		_reply_screen(source, exit_request, accepted["error"])
		return accepted
	_last_exit_id = exit_request["request_id"]
	var result: Variant = _session.get_result()
	var transition := _prepare_exit(exit_request.get("action"), result)
	if transition["error"] != null:
		transition = _reject_current(exit_request, source, transition["error"])
	_processing = false
	return transition


## Read the active victory projection. The caller supplies all four identity fields.
func get_result_view(identity: Dictionary, source: Object) -> Dictionary:
	if _victory.is_empty() or not is_instance_valid(source) or source != _scene or source.is_queued_for_deletion():
		return {}
	var expected: Dictionary = _victory["identity"]
	if not _matches_result_identity(identity, expected) or _host.snapshot()["revision"] != expected["base_revision"]:
		return {}
	return _victory["view"]


## Acknowledge fixed victory after staging it. Terminal returns and restores require a host commit.
## If a restore failed after changing ownership, pass the replacement battle/event token.
func complete_exit(exit_request: Dictionary, source: Control, error: Variant = null, resume_token := "") -> Dictionary:
	if (_processing or not is_instance_valid(source) or source != _scene or source.is_queued_for_deletion()
			or _pending_exit.is_empty()
			or not _matches_exit_owner(exit_request)
			or not _same_exit(exit_request, _pending_exit["exit"])):
		return _error("stale_notification", "battle.exit", "There is no matching exit awaiting a reply.")
	var status: String = _pending_exit["status"]
	var live := _host.snapshot()
	if error == null:
		if (status == "restore_requested" and (live["revision"] <= _request["base_revision"]
				or _host.map_entry_token() == _entry_token or not RunState.at_checkpoint(live, _bundle))):
			return _error("invalid_restore", "battle.exit", "The host has not committed a restore.")
		if status == "victory" and _request["kind"] == "fixed":
			var access := _host.cancel_notification(_request["base_revision"], _request["run_token"], CHANNEL)
			if access["error"] != null:
				return access
		elif status in ["victory", "escaped"] and (live["revision"] != _request["base_revision"] + 1
				or live["encounter_serial"] < _encounter_serial or live["growth"] != _pending_exit["growth"]):
			return _error("invalid_commit", "battle.exit", "The host has not adopted this return candidate.")
		_reply_screen(source, exit_request, null)
		_clear_battle()
		return {"error": null}

	var owner_request := _request
	if not resume_token.is_empty():
		if (status != "restore_requested" or resume_token == _request["run_token"]
				or not _token_matches_kind(resume_token, _request["kind"])
				or live["revision"] != _request["base_revision"]):
			return _error("owner_token_mismatch", "run_token", "Cannot resume this battle with that owner.")
		owner_request = _request.merged({"run_token": resume_token}, true)
	var registered := _expect(owner_request, source)
	if registered["error"] != null:
		return registered
	if not resume_token.is_empty():
		_request = owner_request
		_reservation = {"base_revision": _request["base_revision"], "run_token": resume_token,
			"battle_id": _request["battle_id"], "serial": _encounter_serial, "used": true}
	_pending_exit.clear()
	_reply_screen(source, exit_request, _normalize_error(error))
	return {"error": null}

## Cancel the screen and invalidate its notifications. The operation owner releases its lock.
func cancel(run_token: String) -> void:
	if _request.get("run_token") == run_token:
		_host.cancel_notification(_request["base_revision"], run_token, CHANNEL)
		_clear_battle()


func _validate_request(request: Dictionary, growth: Dictionary, bundle: Dictionary, live: Dictionary) -> Variant:
	if not _request.is_empty():
		return Data.error("operation_locked", "battle", "A battle is already active.")
	if not is_same(bundle, _bundle):
		return Data.error("invalid_reference", "bundle", "Use the content bundle bound to the port.")
	if (not request.get("base_revision") is int or request["base_revision"] != live.get("revision")
			or not request.get("growth_revision") is int or request["growth_revision"] != growth.get("revision")
			or growth.get("version") != 2 or request["growth_revision"] < live["growth"]["revision"]):
		return Data.error("revision_mismatch", "battle.revision", "The run or frozen growth revision does not match.")
	var kind: Variant = request.get("kind")
	if kind not in ["random", "fixed"]:
		return Data.error("invalid_encounter_request", "kind", "Expected a random or fixed encounter.")
	if not request.get("run_token") is String or not _token_matches_kind(request["run_token"], kind):
		return Data.error("owner_token_mismatch", "run_token", "The encounter must use the appropriate operation owner.")
	if (request["run_token"] != _reservation.get("run_token")
			or request["base_revision"] != _reservation.get("base_revision")):
		return Data.error("owner_token_mismatch", "run_token", "No encounter was reserved for this operation.")
	if _reservation["used"]:
		return Data.error("stale_notification", "battle_id", "The reserved encounter has already started.")
	if not request.get("battle_id") is String or request["battle_id"] != _reservation["battle_id"]:
		return Data.error("invalid_encounter_request", "battle_id", "Use the ID reserved by RunHost.")
	if (not request.get("attempt") is int or request["attempt"] != 1
			or not request.get("battle_seed") is int
			or not request.get("loot_seed") is int or not Data.integer(request["loot_seed"], 0, Loot.MAX_SEED)):
		return Data.error("invalid_encounter_request", "attempt/seed", "Expected the first attempt and valid integer seeds.")
	var location := RunState.validate_location(request.get("origin"), live["map_deltas"], bundle)
	if location["error"] != null or location["value"] != live["location"]:
		return Data.error("invalid_encounter_request", "origin", "Use the current exploration location.")

	var tables: Dictionary = bundle["tables"]
	var encounter_id: Variant = request.get("encounter_id")
	var encounter: Dictionary = tables["encounters"].get(encounter_id, {})
	if encounter.get("kind") != kind:
		return Data.error("invalid_reference", "encounter_id", "The encounter does not match its kind.")
	if (encounter["formation_id"] != request.get("formation_id")
			or BattleCatalog.find_formation(bundle["catalogs"]["battle"], kind, encounter_id) != request["formation_id"]):
		return Data.error("invalid_reference", "formation_id", "The encounter does not match the battle formation.")
	var map_id: String = request["origin"]["map_id"]
	if kind == "random":
		if request.has("fixed_placement_id"):
			return Data.error("invalid_encounter_request", "fixed_placement_id", "Random encounters have no fixed placement.")
		var table_id: Variant = tables["maps"][map_id].get("encounter_table_id")
		var table: Dictionary = tables["encounter_tables"].get(table_id, {})
		if encounter_id in table.get("encounter_ids", []):
			return null
		return Data.error("invalid_reference", "encounter_id", "The departure map does not offer this encounter.")

	var placement: Variant = request.get("fixed_placement_id")
	if (placement == encounter["fixed_placement_id"] and not live["claimed_reward_ids"].has("fixed:" + placement)
			and _has_fixed_step(tables["events"], map_id, encounter_id, placement)):
		return null
	return Data.error("invalid_reference", "fixed_placement_id", "Expected an unclaimed fixed battle on this map.")


static func _has_fixed_step(events: Dictionary, map_id: String, encounter_id: String, placement: String) -> bool:
	for event: Dictionary in events.values():
		if event["map_id"] != map_id:
			continue
		for step: Dictionary in event["steps"]:
			if (step["kind"] == "battle" and step["encounter_id"] == encounter_id
					and step["fixed_placement_id"] == placement):
				return true
	return false


func _token_matches_kind(token: String, kind: String) -> bool:
	var owner := "battle" if kind == "random" else "event"
	return token.begins_with("vsl:%s:%d:" % [owner, _host.get_instance_id()])


func _prepare_attempt(start: Dictionary, seed_value: int, extension: Dictionary, loot: Dictionary) -> Dictionary:
	var prepared := BattleAttempt.prepare(start, _bundle["catalogs"]["battle"], seed_value, extension,
		_create_session, Callable(), loot)
	if prepared["error"] != null:
		prepared["error"] = _normalize_error(prepared["error"])
	return prepared


func _create_session(start: Dictionary, catalog: Dictionary, context: Dictionary, rules: Dictionary,
		roll: Callable) -> Dictionary:
	var created := Session.create_lynx(start, catalog, context, rules, roll)
	if created["error"] == null:
		created["session"] = ObservedSession.new(created["session"], _capture_victory)
	return created


func _expect(request: Dictionary, source: Control) -> Dictionary:
	var next := _notice_index + 1
	var expected := _host.expect_notification(request["base_revision"], request["run_token"], CHANNEL, next, source)
	if expected["error"] == null:
		_notice_index = next
	return expected


func _bind(attempt: BattleAttempt) -> void:
	_scene = attempt.scene
	_session = attempt.session
	_victory = {}
	_last_exit_id = 0
	_scene.tree_exiting.connect(_on_screen_closed.bind(_scene), CONNECT_ONE_SHOT)


func _capture_victory(session: ObservedSession, result: Dictionary) -> void:
	if (session != _session or not _victory.is_empty() or not is_instance_valid(_scene)
			or _scene.is_queued_for_deletion() or _host.snapshot()["revision"] != _request["base_revision"]
			or result.get("battle_id") != _request["battle_id"] or result.get("attempt") != _request["attempt"]):
		return
	var identity := {"battle_id": _request["battle_id"], "attempt": _request["attempt"],
		"run_token": _request["run_token"], "base_revision": _request["base_revision"]}
	var candidate := _prepare_return(result)
	Data.freeze(candidate)
	var view := {}
	if candidate["error"] == null:
		view = ResultProjection.build(identity, _request["kind"], _growth, candidate, _bundle["catalogs"])
	_victory = {"identity": identity, "result": result, "candidate": candidate, "view": view}
	if not view.is_empty():
		_publish_result.call_deferred(identity, weakref(_scene))


func _publish_result(identity: Dictionary, sender: WeakRef) -> void:
	var source: Variant = sender.get_ref()
	var view := get_result_view(identity, source)
	if not view.is_empty():
		result_ready.emit(view, source)


func _prepare_exit(action: Variant, result: Variant) -> Dictionary:
	if (not result is Dictionary or result.get("battle_id") != _request["battle_id"]
			or result.get("attempt") != _request["attempt"] or not result.get("available_actions") is Array):
		return _error("invalid_battle_result", "result", "The session has no result for this attempt.")
	if not action is String or action not in result["available_actions"]:
		return _error("invalid_exit_action", "action", "The session does not allow this exit.")
	var outcome: Variant = result.get("outcome")
	if outcome in ["victory", "escaped"] and result["available_actions"] == ["return"] and action == "return":
		var formation: Dictionary = _bundle["catalogs"]["battle"]["formations"][_request["formation_id"]]
		if outcome == "escaped" and not formation["escape_allowed"]:
			return _error("escape_forbidden", "result.outcome", "This formation does not permit escape.")
		var candidate: Dictionary
		if outcome == "victory" or not _victory.is_empty():
			if (_victory.is_empty() or not _matches_result_identity(_request, _victory["identity"])
					or result != _victory["result"]):
				return _error("result_apply_failed", "result", "The result does not match the prepared victory.")
			candidate = _victory["candidate"]
		else:
			candidate = _prepare_return(result)
		if candidate["error"] != null:
			return {"error": candidate["error"]}
		_stage_exit(outcome, action, candidate["state"])
		return _transition(outcome, outcome).merged({"candidate": candidate})
	if _victory.is_empty() and outcome == "defeat" and result["available_actions"] == ["retry", "load_checkpoint"]:
		if action == "retry":
			return _retry()
		if action == "load_checkpoint":
			_stage_exit("restore_requested", action)
			return _transition("restore_requested", "defeat")
	return _error("invalid_exit_action", "action", "The outcome and exit action do not match.")


func _prepare_return(result: Dictionary) -> Dictionary:
	var catalogs: Dictionary = _bundle["catalogs"]
	var candidate := Growth.prepare_battle_return(_growth, catalogs["growth"], catalogs["battle"], _start,
		_extension["context"], _recipients, result, _loot, _recover_on_victory)
	if candidate["error"] != null:
		return {"error": _normalize_error(candidate["error"])}
	var growth: Dictionary = candidate["state"]
	if not Data.has_living_member(growth):
		if not _promote_reserve(growth):
			return _error("result_apply_failed", "growth.active_slots", "No living reserve can replace a knocked-out front-line member.")
		var checked := Growth.validate_state(growth, catalogs["growth"], catalogs["battle"])
		if checked["error"] != null:
			return {"error": _normalize_error(checked["error"])}
	return candidate


# BD-BATTLE-RETURN-01: the caller has confirmed every occupied slot is knocked out.
static func _promote_reserve(growth: Dictionary) -> bool:
	var slots: Array = growth["active_slots"]
	var ko_slot := -1
	for index in range(slots.size()):
		if slots[index] != null:
			ko_slot = index
			break
	if ko_slot < 0:
		return false
	for unit: String in growth["roster"]:
		if unit not in slots and growth["members"][unit]["hp"] > 0:
			slots[ko_slot] = unit
			return true
	return false


func _stage_exit(status: String, action: String, growth: Variant = null) -> void:
	# Victory is already frozen. Keep a snapshot for the existing mutable escape response.
	_pending_exit = {"status": status, "exit": _exit_identity(action),
		"growth": growth.duplicate(true) if status == "escaped" else growth}


func _transition(status: String, outcome: String) -> Dictionary:
	return {"status": status, "outcome": outcome, "run_token": _request["run_token"], "base_revision": _request["base_revision"],
		"encounter_serial": _encounter_serial, "origin": _request["origin"].duplicate(true),
		"fixed_placement_id": _request.get("fixed_placement_id"), "error": null}


func _retry() -> Dictionary:
	if _request["attempt"] >= Data.MAX_INT:
		return _error("revision_exhausted", "attempt", "The attempt number cannot advance.")
	var next_start := _start.merged({"attempt": _request["attempt"] + 1}, true)
	var prepared := _prepare_attempt(next_start, _request["battle_seed"], _extension, _loot)
	if prepared["error"] != null:
		return prepared
	var next: BattleAttempt = prepared["attempt"]
	var next_request := _request.merged({"attempt": next_start["attempt"]}, true)
	var issue: Variant = _prepare_view(next_request, next, _growth)
	if issue != null:
		next.scene.free()
		return {"error": issue}
	var expected := _expect(next_request, next.scene)
	if expected["error"] != null:
		next.scene.free()
		return expected
	var old := _scene
	var exit := _exit_identity("retry")
	_start = next_start
	_request["attempt"] = next_start["attempt"]
	_bind(next)
	_reply_screen(old, exit, null)
	old.hide()
	old.queue_free()
	return _transition("retry", "defeat").merged({"attempt": _attempt_view(next)})


func _exit_identity(action: String) -> Dictionary:
	return {"battle_id": _request["battle_id"], "attempt": _request["attempt"],
		"request_id": _last_exit_id, "action": action}


func _matches_exit_owner(exit: Dictionary) -> bool:
	var revision: Variant = exit.get("base_revision", _request["base_revision"])
	return (revision is int and revision == _request["base_revision"]
		and exit.get("run_token", _request["run_token"]) == _request["run_token"])


static func _matches_result_identity(identity: Dictionary, expected: Dictionary) -> bool:
	return (identity.get("battle_id") == expected["battle_id"]
		and identity.get("attempt") is int and identity["attempt"] == expected["attempt"]
		and identity.get("run_token") == expected["run_token"]
		and identity.get("base_revision") is int and identity["base_revision"] == expected["base_revision"])


func _reject_current(exit: Dictionary, source: Control, error: Dictionary) -> Dictionary:
	var expected := _expect(_request, source)
	if expected["error"] != null:
		error = expected["error"]
	_reply_screen(source, exit, error)
	return {"error": error}


func _on_operation_closed(token: String) -> void:
	if token == _reservation.get("run_token"):
		_reservation.clear()
	if token == _request.get("run_token"):
		if _pending_exit.is_empty():
			_clear_battle()
		else:
			_victory = {}


func _on_screen_closed(source: Control) -> void:
	if source != _scene:
		return
	var token: String = _request["run_token"]
	_host.cancel_notification(_request["base_revision"], token, CHANNEL)
	_scene = null
	_clear_battle()
	interrupted.emit(token)


func _clear_battle() -> void:
	var scene := _scene
	_scene = null
	_session = null
	_request = {}
	_growth = {}
	_start = {}
	_extension = {}
	_recipients = {}
	_loot = {}
	_victory = {}
	_pending_exit.clear()
	if is_instance_valid(scene):
		scene.hide()
		scene.queue_free()


# The caller displays the scene and forwards exit_requested to finish once.
func _attempt_view(attempt: BattleAttempt) -> Dictionary:
	return {"scene": attempt.scene, "battle": attempt,
		"get_result_view": _read_attempt_result.bind(weakref(attempt.scene))}


func _prepare_view(request: Dictionary, attempt: BattleAttempt, growth: Dictionary) -> Variant:
	if prepare_view.is_valid() and not prepare_view.call(request.duplicate(true), _attempt_view(attempt), growth):
		return Data.error("battle_view_unavailable", "battle.view", "戦闘画面の素材を準備できませんでした。")
	return null


func _read_attempt_result(identity: Dictionary, sender: WeakRef) -> Dictionary:
	return get_result_view(identity, sender.get_ref())


static func _same_exit(left: Dictionary, right: Dictionary) -> bool:
	for key: String in EXIT_FIELDS:
		if left.get(key) != right[key]:
			return false
	return true


static func _reply_screen(source: Object, exit: Dictionary, error: Variant) -> void:
	if is_instance_valid(source):
		source.receive_exit_reply(exit.merged({"ok": error == null, "error": error}, true))


static func _normalize_error(error: Variant) -> Dictionary:
	if error is Dictionary:
		return Data.error(str(error.get("code", "battle_unavailable")), str(error.get("path", "battle")),
			str(error.get("message", "The battle operation failed.")))
	return Data.error("battle_unavailable", "battle", "The battle operation failed.")


static func _begin_error(code: String, path: String, message: String) -> Dictionary:
	return {"attempt": null, "error": Data.error(code, path, message)}


static func _error(code: String, path: String, message: String) -> Dictionary:
	return {"error": Data.error(code, path, message)}
