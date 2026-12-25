extends "res://src/game/vsl/run_host.gd".SavePort

const Host := preload("res://src/game/vsl/run_host.gd")
const Codec := preload("res://src/data/vsl/save_codec.gd")
const Store := preload("res://src/data/vsl/slot_store.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const WEB_TIMEOUT_MS := 10000


class WebReply:
	signal finished

	var payload: Variant
	var done := false
	var callback: JavaScriptObject

	func receive(args: Array) -> void:
		finish(args[0] if args.size() == 1 else null)

	func finish(value: Variant = null) -> void:
		if done:
			return
		done = true
		payload = value
		finished.emit()


var _codec: Codec
var _store: Store
var _host: Host
var _timeout_ms: int
var _active := {}
var _attempts := {}


func _init(bundle: Dictionary, host: Host, timeout_ms: int = WEB_TIMEOUT_MS) -> void:
	_codec = Codec.new(bundle)
	_store = Store.new(_codec)
	_host = host
	_timeout_ms = maxi(1, timeout_ms)


## Capture only when exploration owns no pending operation. save() rechecks and locks.
func capture_manual() -> Dictionary:
	if _host == null or _host.locked():
		return Codec.failure("save_unavailable", "operation_locked")
	var live := _host.snapshot()
	if live.is_empty():
		return Codec.failure("save_unavailable", "run_uninitialized")
	live["encounter_serial"] = _host.encounter_high_water()
	return _codec.capture("manual", live)


## The auto image is EventRunner's detached, already committed checkpoint capture.
## Replaying it may be valid even after exploration has moved away from the checkpoint.
func save(slot: String, captured: Dictionary, expected: Variant, save_token: String) -> Dictionary:
	if slot not in Store.SLOTS:
		return Codec.failure("invalid_slot", "invalid_slot")
	if not _active.is_empty():
		return Codec.failure("save_unavailable", "save_busy")
	var old: Dictionary = _attempts.get(slot, {})
	if save_token.is_empty() or old.get("token") == save_token:
		return Codec.failure("save_unavailable", "invalid_save_token")
	var confirmed := _expected_pair(expected)
	if confirmed.is_empty():
		return Codec.failure("save_unavailable", "invalid_expected")
	var pair: Dictionary = confirmed["pair"]
	var prior := _codec.select(pair)
	if prior["status"] not in ["ok", "recovered", "empty"]:
		return prior
	var generation: int = prior.get("generation", 0)
	if confirmed["generation"] != prior.get("generation"):
		return Codec.failure("save_unavailable", "invalid_expected_generation")
	if generation >= Data.MAX_INT:
		return Codec.failure("save_unavailable", "generation_exhausted")
	var image := _codec.capture(slot, captured)
	if image["status"] != "ok":
		return image
	var candidate: Dictionary = image["candidate"]
	var encoded := _codec.encode(candidate, generation + 1)
	if encoded["status"] != "ok":
		return encoded

	var manual_lock := {}
	if slot == "manual":
		var live := capture_manual()
		if live["status"] != "ok":
			return live
		if candidate != live["candidate"]:
			return Codec.failure("save_unavailable", "stale_manual_capture")
		manual_lock = _host.acquire("save", candidate["revision"], self)
		if manual_lock["error"] != null:
			return Codec.failure("save_unavailable", "operation_locked")

	var replacement := {"primary": encoded["text"],
		"backup": pair["primary"] if prior["status"] == "ok" else pair["backup"]}
	var attempt := {"token": save_token, "original": pair, "replacement": replacement,
		"generation": generation + 1, "retryable": false}
	_attempts[slot] = attempt
	var op := _begin(slot, save_token)
	var reply := await _request("commit", slot, op, pair, replacement)
	if not is_same(op, _active):
		reply = Codec.failure("unconfirmed", "stale_save_reply")
	elif (reply["status"] == "concurrent_write" and old.get("retryable", false)
			and old.get("original") == pair and old.get("replacement") == replacement):
		# A delayed first commit may have finished between readback and the resend.
		# The resend still executes CAS. Only an exact replacement readback confirms it.
		var readback := await _request("read", slot, op)
		if not is_same(op, _active) or readback["status"] != "ok":
			reply = Codec.failure("unconfirmed", "retry_readback_failed")
		elif readback["pair"] == replacement:
			reply = {"status": "ok", "error": null}
	if is_same(op, _active):
		_active = {}
	if not manual_lock.is_empty():
		_host.release(manual_lock["base_revision"], manual_lock["run_token"])
	if reply["status"] == "ok":
		var saved := _saved(attempt)
		saved["candidate"] = candidate
		return saved
	return reply


## Returns the checkpoint candidate and receipt. RunHost alone applies the candidate.
func load(slot: String) -> Dictionary:
	if slot not in Store.SLOTS:
		return Codec.failure("invalid_slot", "invalid_slot")
	if not _active.is_empty():
		return Codec.failure("save_unavailable", "save_busy")
	_attempts.erase(slot)
	var op := _begin(slot)
	var reply := await _request("read", slot, op)
	if not is_same(op, _active):
		return Codec.failure("unconfirmed", "stale_load_reply")
	_active = {}
	if reply["status"] != "ok":
		return reply
	var result := _codec.select(reply["pair"])
	if result["status"] in ["ok", "recovered", "empty"]:
		result["expected"] = _receipt(result.get("generation"), reply["pair"])
	return result


## Arg 2 is the original SavePort.save token, even after EventRunner times out.
func reconcile(slot: String, write_token: String) -> Dictionary:
	if slot not in Store.SLOTS:
		return Codec.failure("invalid_slot", "invalid_slot")
	var attempt: Dictionary = _attempts.get(slot, {})
	if attempt.get("token") != write_token:
		return Codec.failure("unconfirmed", "unknown_write_token")
	var previous := _active
	if not previous.is_empty() and (previous["slot"] != slot or previous["token"] != write_token):
		return Codec.failure("unconfirmed", "save_busy")
	var op := _begin(slot, write_token)
	_retire(previous)
	var reply := await _request("read", slot, op)
	if not is_same(op, _active):
		return Codec.failure("unconfirmed", "stale_reconcile_reply")
	_active = {}
	if reply["status"] != "ok":
		return Codec.failure("unconfirmed", reply["reason"])
	var pair: Dictionary = reply["pair"]
	attempt["retryable"] = pair == attempt["original"]
	if pair == attempt["replacement"]:
		return _saved(attempt)
	if attempt["retryable"]:
		return {"status": "retryable", "error": null}
	return Codec.failure("concurrent_write", "concurrent_write")


## Use on new run/disposal. A browser transaction already submitted may still commit.
func invalidate_pending() -> void:
	var previous := _active
	_active = {}
	_attempts.clear()
	_retire(previous)


func _begin(slot: String, token := "") -> Dictionary:
	_active = {"slot": slot, "token": token}
	return _active


static func _retire(operation: Dictionary) -> void:
	var waiting: WebReply = operation.get("reply")
	if waiting != null:
		waiting.finish()


func _request(action: String, slot: String, op: Dictionary,
		expected: Dictionary = {}, replacement: Dictionary = {}) -> Dictionary:
	if not _uses_web():
		return _store.read(slot) if action == "read" else _store.commit(slot, expected, replacement)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return Codec.failure("save_unavailable", "missing_scene_tree")
	var waiting := WebReply.new()
	op["reply"] = waiting
	var issue := _dispatch_web(action, slot, expected, replacement, waiting)
	if not issue.is_empty():
		op.erase("reply")
		return issue
	if not waiting.done:
		var deadline := tree.create_timer(_timeout_ms / 1000.0, true, false, true)
		deadline.timeout.connect(waiting.finish)
		await waiting.finished
		deadline.timeout.disconnect(waiting.finish)
	op.erase("reply")
	waiting.callback = null
	var json := JSON.new()
	var raw: Variant = json.data if waiting.payload is String and json.parse(waiting.payload) == OK else null
	if raw is Dictionary:
		match raw.get("status"):
			"ok":
				if action == "commit" or _valid_pair(raw.get("pair"), false):
					raw["error"] = null
					return raw
			"concurrent_write":
				if action == "commit":
					return Codec.failure("concurrent_write", "concurrent_write")
			"corrupt", "save_unavailable":
				return Codec.failure(raw["status"], str(raw.get("reason", "indexeddb_unavailable")))
	var reason := "web_reply_timeout" if waiting.payload == null else "invalid_web_reply"
	return Codec.failure("unconfirmed", reason)


func _uses_web() -> bool:
	return OS.has_feature("web")


func _dispatch_web(action: String, slot: String, expected: Dictionary, replacement: Dictionary,
		waiting: WebReply) -> Dictionary:
	var window := JavaScriptBridge.get_interface("window")
	var bridge: Variant = window.theLastWorldVslSave
	if bridge == null or bridge.version != 1 or bridge.request == null:
		return Codec.failure("save_unavailable", "missing_web_bridge")
	waiting.callback = JavaScriptBridge.create_callback(waiting.receive)
	bridge.request(action, slot, JSON.stringify(expected), JSON.stringify(replacement), waiting.callback)
	return {}


func _expected_pair(expected: Variant) -> Dictionary:
	if expected == null:
		return {"generation": null, "pair": Store.EMPTY.duplicate()}
	if (not expected is Dictionary or not expected.has_all(["generation", "primary", "backup"])
			or expected.size() != 3
			or (expected["generation"] != null and not Data.integer(expected["generation"], 1))):
		return {}
	var pair := {"primary": expected["primary"], "backup": expected["backup"]}
	if not _valid_pair(pair, not _uses_web()):
		return {}
	return {"generation": expected["generation"], "pair": pair.duplicate(true)}


static func _valid_pair(pair: Variant, allow_native_damage: bool) -> bool:
	if not pair is Dictionary or pair.size() != 2 or not pair.has_all(["primary", "backup"]):
		return false
	for value in pair.values():
		if value == null or value is String:
			continue
		if not allow_native_damage:
			return false
		if value is PackedByteArray:
			continue
		if not value is Dictionary or not value.has_all(["bytes", "sha256"]) or value.size() != 2:
			return false
		if not Data.integer(value["bytes"], Codec.MAX_BYTES + 1) or not value["sha256"] is String:
			return false
	return true


static func _receipt(generation: Variant, pair: Dictionary) -> Dictionary:
	var receipt := pair.duplicate(true)
	receipt["generation"] = generation
	return receipt


static func _saved(attempt: Dictionary) -> Dictionary:
	return {"status": "saved", "error": null, "generation": attempt["generation"],
		"expected": _receipt(attempt["generation"], attempt["replacement"])}
