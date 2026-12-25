extends RefCounted

const Host := preload("res://src/game/vsl/run_host.gd")
const Save := preload("res://src/data/vsl/save_service.gd")
const Codec := preload("res://src/data/vsl/save_codec.gd")

var service: Save
var _host: Host
var _manual := {}
var _confirmation := {}
var _sequence := 0
var _disposed := false


func _init(bundle: Dictionary, host: Host) -> void:
	_host = host
	service = Save.new(bundle, host)


func begin_manual() -> Dictionary:
	var captured := service.capture_manual()
	if captured["status"] != "ok":
		return captured
	var lock := _lock()
	if lock["error"] != null:
		return {"status": "save_unavailable", "error": lock["error"]}
	var receipt := await service.load("manual")
	if _disposed:
		return receipt
	if receipt["status"] not in ["empty", "ok", "recovered"]:
		_release(lock)
		return receipt
	_manual = {"candidate": captured["candidate"], "expected": receipt["expected"], "uncertain": ""}
	if receipt["status"] != "empty":
		_confirmation = lock
		return {"status": "confirm_overwrite", "error": null}
	_release(lock)
	return await _write_manual()


func confirm_manual() -> Dictionary:
	if _confirmation.is_empty():
		return Codec.failure("save_unavailable", "missing_confirmation")
	_release(_confirmation)
	_confirmation = {}
	return await _write_manual()


func cancel_manual() -> void:
	if not _confirmation.is_empty():
		_release(_confirmation)
		_confirmation = {}
	_manual = {}


func dispose() -> void:
	_disposed = true
	cancel_manual()
	service.invalidate_pending()


func retry_manual() -> Dictionary:
	if _manual.is_empty() or not _confirmation.is_empty():
		return Codec.failure("save_unavailable", "missing_retry")
	if not String(_manual["uncertain"]).is_empty():
		return await _reconcile_manual()
	return await _write_manual()


func _write_manual() -> Dictionary:
	_sequence += 1
	var token := "manual-%d" % _sequence
	var reply := await service.save("manual", _manual["candidate"], _manual["expected"], token)
	if _disposed:
		return reply
	if reply["status"] == "unconfirmed":
		_manual["uncertain"] = token
		return await _reconcile_manual()
	_manual = {}
	return reply


func _reconcile_manual() -> Dictionary:
	var lock := _lock()
	if lock["error"] != null:
		return {"status": "unconfirmed", "error": lock["error"]}
	var reply := await service.reconcile("manual", _manual["uncertain"])
	_release(lock)
	if _disposed:
		return reply
	match reply["status"]:
		"saved":
			reply["candidate"] = _manual["candidate"]
			_manual = {}
		"retryable":
			_manual["uncertain"] = ""
		"concurrent_write":
			_manual = {}
	return reply


func _lock() -> Dictionary:
	return _host.acquire("save", _host.snapshot()["revision"], self)


func _release(lock: Dictionary) -> void:
	_host.release(lock["base_revision"], lock["run_token"])
