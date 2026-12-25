extends RefCounted
## One adapter per run host. The integration owner suspends exploration while its UI is open.

const Host := preload("res://src/game/vsl/run_host.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Codec := preload("res://src/data/vsl/save_codec.gd")
const SLOTS := ["auto", "manual"]
const LOADABLE := ["ok", "recovered"]
const WRITABLE := ["empty", "ok", "recovered"]

var busy := false
var _bundle: Dictionary
var _host: Host
var _party: Host.PartyService
var _runner: Runner
var _save: Save
var _reader: Save
var _auto_expected: Variant
var _pending := {}
var _sequence := 0
var _initial_state_staged := false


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


func can_open_menu() -> bool:
	return not busy and not _initial_state_staged and not _host.locked() and not _host.snapshot().is_empty()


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
	if busy or _host.locked():
		var blocked := _blocked()
		return {"auto": blocked, "manual": blocked}
	busy = true
	var slots := {}
	for slot: String in SLOTS:
		slots[slot] = await _reader.load(slot)
	busy = false
	return slots


func map_label(receipt: Dictionary) -> String:
	var candidate: Dictionary = receipt.get("candidate", {})
	if candidate.is_empty():
		return ""
	var id: String = candidate["location"]["map_id"]
	return _bundle["tables"]["maps"][id]["label"]


func start_new() -> Dictionary:
	if busy or _host.locked() or (not _host.snapshot().is_empty() and not _initial_state_staged):
		return _blocked()
	busy = true
	var auto := await _reader.load("auto")
	var started := {"error": null} if _initial_state_staged else _host.initialize(_party)
	if started["error"] == null:
		_initial_state_staged = false
		_configure_auto(auto, false)
		_runner.remember_recovery(_host.snapshot())
	busy = false
	return {"status": "started" if started["error"] == null else "failed", "error": started["error"]}


func load_slot(slot: String, expected: Dictionary) -> Dictionary:
	if busy or _host.locked() or slot not in SLOTS:
		return _blocked()
	busy = true
	var lock := {}
	if not _host.snapshot().is_empty():
		lock = _host.acquire("load", _host.snapshot()["revision"], self)
		if lock["error"] != null:
			busy = false
			return _blocked()
	var reply := await _reader.load(slot)
	if reply["status"] in LOADABLE:
		if reply["expected"] != expected:
			reply = Codec.failure("concurrent_write", "slot_changed")
		else:
			var auto := reply if slot == "auto" else await _reader.load("auto")
			reply = _adopt(reply, lock)
			if reply["status"] in LOADABLE:
				_initial_state_staged = false
				var preserve: bool = _auto_expected != null and _auto_expected == auto.get("expected")
				_configure_auto(auto, slot == "auto" or preserve)
				_runner.remember_recovery(_host.snapshot())
				_pending = {}
	if not lock.is_empty() and reply["status"] not in LOADABLE:
		_host.release(lock["base_revision"], lock["run_token"])
	busy = false
	return reply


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
	return _blocked() if busy or not _pending.is_empty() else _save.capture_manual()


func pending_manual() -> String:
	return _pending.get("status", "")


func write_manual(receipt: Dictionary, candidate: Dictionary) -> Dictionary:
	if busy or _host.locked() or not _pending.is_empty() or receipt.get("status") not in WRITABLE:
		return _blocked()
	_pending = {"candidate": candidate, "expected": receipt["expected"], "status": "retryable"}
	return await retry_manual()


func retry_manual() -> Dictionary:
	if busy or _host.locked() or _pending.is_empty():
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
	match reply["status"]:
		"saved":
			_runner.remember_recovery(_pending["candidate"])
			_pending = {}
		"unconfirmed", "retryable":
			_pending["status"] = reply["status"]
		_:
			_pending = {}
	busy = false
	return reply


func _configure_auto(receipt: Dictionary, allow_existing: bool) -> void:
	var status: String = receipt["status"]
	var enabled := status == "empty" or (allow_existing and status in LOADABLE)
	_auto_expected = receipt.get("expected") if enabled else null
	_runner.configure_autosave("auto" if enabled else "", _auto_expected, _save.reconcile)


func _on_autosave(reply: Dictionary) -> void:
	if _auto_expected != null and reply["status"] == "saved":
		_auto_expected = reply.get("expected")


static func _blocked() -> Dictionary:
	return Codec.failure("busy", "operation_locked")
