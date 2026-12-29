extends RefCounted
## One adapter per run host. The integration owner suspends exploration while its UI is open.

const Host := preload("res://src/game/vsl/run_host.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Codec := preload("res://src/data/vsl/save_codec.gd")
const SLOTS := ["auto", "manual"]
const LOADABLE := ["ok", "recovered"]
const WRITABLE := ["empty", "ok", "recovered"]

signal autosave_changed(state: Dictionary)

var busy := false
var _bundle: Dictionary
var _host: Host
var _party: Host.PartyService
var _runner: Runner
var _save: Save
var _reader: Save
var _auto_expected: Variant
var _auto_status := "unknown"
var _auto_reason := ""
var _auto_retry := false
var _auto_retrying := false
var _auto_results := 0
var _auto_confirmed_at := 0
var _pending := {}
var _sequence := 0
var _initial_state_staged := false
var _disposed := false


func _init(bundle: Dictionary, host: Host, party: Host.PartyService, runner: Runner,
		save: Save, reader: Save = null) -> void:
	_bundle = bundle
	_host = host
	_party = party
	_runner = runner
	_save = save
	# SaveService.load retires earlier write attempts on its own instance.
	_reader = reader if reader != null else Save.new(bundle, host)
	_runner.save_finished.connect(_on_autosave)


## Retire replies before releasing the ports with their owning scene.
func dispose() -> void:
	_disposed = true
	_runner.save_finished.disconnect(_on_autosave)
	_reader.invalidate_pending()
	_save.invalidate_pending()


func can_open_menu() -> bool:
	return not _disposed and not busy and not _initial_state_staged and not _host.locked() and not _host.snapshot().is_empty()


func chapter_growth() -> Host.PartyService:
	if can_open_menu() and _host.snapshot()["completed_event_ids"].has("vs_s04_leave_harbor"):
		return _party
	return null


func party_view() -> Dictionary:
	var view := _party.get_view()
	if view.is_empty():
		return {"active": [], "standby": []}
	var joined: Array = _host.snapshot()["growth"]["roster"]
	var active := []
	var standby := []
	var members := {}
	var lynxes := {}
	for lynx: Dictionary in view["lynxes"]:
		lynxes[lynx["lynx_instance_id"]] = lynx["species_name"]
	for member: Dictionary in view["members"]:
		if member["unit_id"] in joined:
			member["lynx_name"] = lynxes.get(member["lynx_instance_id"], "未リンク")
			members[member["unit_id"]] = member
	for unit_id in view["slots"]:
		if members.has(unit_id):
			active.append(members[unit_id])
	for unit_id in joined:
		if members.has(unit_id) and unit_id not in view["slots"]:
			standby.append(members[unit_id])
	return {"active": active, "standby": standby}


func read_slots() -> Dictionary:
	if _disposed or busy or _host.locked():
		var blocked := _blocked()
		return {"auto": blocked, "manual": blocked}
	busy = true
	var slots := {}
	for slot: String in SLOTS:
		slots[slot] = await _reader.load(slot)
		if _disposed:
			return {"auto": _blocked(), "manual": _blocked()}
	busy = false
	return slots


func slot_summary(receipt: Dictionary) -> Dictionary:
	var candidate: Dictionary = receipt.get("candidate", {})
	if candidate.is_empty():
		return {}
	var tables: Dictionary = _bundle["tables"]
	return {
		"map": tables["maps"][candidate["location"]["map_id"]]["label"],
		"progress": tables["scenario_nodes"][candidate["scenario_node_id"]].get("label", ""),
	}


func start_new() -> Dictionary:
	if _disposed or busy or _host.locked() or (not _host.snapshot().is_empty() and not _initial_state_staged):
		return _blocked()
	busy = true
	var auto := await _reader.load("auto")
	if _disposed:
		return _blocked()
	var started := {"error": null} if _initial_state_staged else _host.initialize(_party)
	if started["error"] == null:
		_initial_state_staged = false
		_configure_auto(auto, false)
		_runner.remember_recovery(_host.snapshot())
	busy = false
	return {"status": "started" if started["error"] == null else "failed", "error": started["error"]}


func load_slot(slot: String, expected: Dictionary) -> Dictionary:
	if _disposed or busy or _host.locked() or slot not in SLOTS:
		return _blocked()
	busy = true
	var lock := {}
	if not _host.snapshot().is_empty():
		lock = _host.acquire("load", _host.snapshot()["revision"], self)
		if lock["error"] != null:
			busy = false
			return _blocked()
	var reply := await _reader.load(slot)
	if not _disposed and reply["status"] in LOADABLE:
		if reply["expected"] != expected:
			reply = Codec.failure("concurrent_write", "slot_changed")
		else:
			var auto := reply if slot == "auto" else await _reader.load("auto")
			reply = _blocked() if _disposed else _adopt(reply, lock)
			if reply["status"] in LOADABLE:
				_initial_state_staged = false
				var preserve: bool = _auto_expected != null and _auto_expected == auto.get("expected")
				_configure_auto(auto, slot == "auto" or preserve)
				_runner.remember_recovery(_host.snapshot())
				_pending = {}
	if not lock.is_empty() and (_disposed or reply["status"] not in LOADABLE):
		_host.release(lock["base_revision"], lock["run_token"])
	busy = false
	return _blocked() if _disposed else reply


func _adopt(reply: Dictionary, lock: Dictionary) -> Dictionary:
	if lock.is_empty():
		var started := _host.initialize(_party)
		if started["error"] != null:
			return {"status": "failed", "error": started["error"]}
		_initial_state_staged = true
		lock = _host.acquire("load", _host.snapshot()["revision"], self)
		if lock["error"] != null:
			return _blocked()
		var result := _commit_load(reply, lock)
		if result["status"] == "failed":
			_host.release(lock["base_revision"], lock["run_token"])
		return result
	return _commit_load(reply, lock)


func _commit_load(reply: Dictionary, lock: Dictionary) -> Dictionary:
	var result := _host.commit(lock["base_revision"], lock["run_token"], reply["candidate"], true)
	return reply if result["error"] == null else {"status": "failed", "error": result["error"]}


func capture_manual() -> Dictionary:
	return _blocked() if _disposed or busy or not _pending.is_empty() else _save.capture_manual()


func pending_manual() -> String:
	return _pending.get("status", "")


func write_manual(receipt: Dictionary, candidate: Dictionary) -> Dictionary:
	if _disposed or busy or _host.locked() or not _pending.is_empty() or receipt.get("status") not in WRITABLE:
		return _blocked()
	_pending = {"candidate": candidate, "expected": receipt["expected"],
		"status": "retryable", "auto_results": _auto_results}
	return await retry_manual()


func retry_manual() -> Dictionary:
	if _disposed or busy or _host.locked() or _pending.is_empty():
		return _blocked()
	busy = true
	var reply: Dictionary
	if pending_manual() == "unconfirmed":
		var lock := _host.acquire("save", _host.snapshot()["revision"], self)
		if lock["error"] != null:
			busy = false
			return _blocked()
		reply = await _save.reconcile("manual", _pending["token"])
		_host.release(lock["base_revision"], lock["run_token"])
	else:
		_sequence += 1
		_pending["token"] = "horizon-manual-%d-%d" % [get_instance_id(), _sequence]
		reply = await _save.save("manual", _pending["candidate"], _pending["expected"], _pending["token"])
	if _disposed:
		return _blocked()
	match reply["status"]:
		"saved":
			# Readback verifies the old write, not a new checkpoint. In particular,
			# remember_recovery() would overwrite a newer recovery and clear a retry.
			var captured_before: int = _pending["auto_results"]
			var newer_confirmation := _auto_confirmed_at > captured_before
			var newer_retry := _auto_retry and _auto_results > captured_before
			if not newer_confirmation and not newer_retry:
				_runner.remember_recovery(_pending["candidate"])
				if _auto_retry:
					_auto_retry = false
					_auto_reason = "retry_retired"
					autosave_changed.emit(autosave_state())
			_pending = {}
		"unconfirmed", "retryable":
			_pending["status"] = reply["status"]
		_:
			_pending = {}
	busy = false
	return reply


func autosave_state() -> Dictionary:
	return {"status": _auto_status, "reason": _auto_reason, "retry": _auto_retry, "waiting": _auto_retrying}


func retry_autosave() -> void:
	if _disposed or busy or _host.locked() or not _auto_retry or _auto_retrying:
		return
	_auto_retrying = true
	autosave_changed.emit(autosave_state())
	_runner.retry_autosave()
	# The runner can retire its pending image on a map-owner change. A no-op
	# returns without acquiring the host or emitting a result.
	if _auto_retrying and not _host.locked():
		_auto_retrying = false
		_auto_retry = false
		_auto_reason = "retry_retired"
		autosave_changed.emit(autosave_state())


func _configure_auto(receipt: Dictionary, allow_existing: bool) -> void:
	var status: String = receipt["status"]
	var enabled := status == "empty" or (allow_existing and status in LOADABLE)
	_auto_expected = receipt.get("expected") if enabled else null
	_auto_retry = false
	_auto_retrying = false
	_auto_reason = status
	if enabled:
		_auto_status = "enabled"
	elif status in LOADABLE:
		_auto_status = "protected"
	elif status in ["unconfirmed", "concurrent_write"]:
		_auto_status = status
	else:
		_auto_status = "unavailable"
	_runner.configure_autosave("auto" if enabled else "", _auto_expected, _save.reconcile)
	autosave_changed.emit(autosave_state())


func _on_autosave(reply: Dictionary) -> void:
	# The runner can report an unavailable write at a checkpoint even while
	# the slot is deliberately protected; retain the original policy and reason.
	if _auto_expected == null:
		return
	var status: String = reply["status"]
	_auto_results += 1
	_auto_retrying = false
	_auto_retry = status in ["retryable", "unconfirmed", "save_unavailable", "invalid_slot",
		"corrupt", "unsupported_version", "incompatible_content", "wrong_build"]
	_auto_reason = status
	match status:
		"saved":
			_auto_confirmed_at = _auto_results
			_auto_status = "enabled"
			_auto_expected = reply["expected"]
		"concurrent_write", "unconfirmed":
			_auto_status = status
		_:
			_auto_status = "failed"
	autosave_changed.emit(autosave_state())


static func _blocked() -> Dictionary:
	return Codec.failure("busy", "operation_locked")
