extends "res://src/game/vsl/run_host.gd".PartyService

const Host := preload("res://src/game/vsl/run_host.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Growth := preload("res://src/domain/lynx/growth_domain.gd")
const Join := preload("res://src/domain/vsl/party_join.gd")

var _host: Host
var _catalogs: Dictionary
var _view_id := ""
var _view_number := 0
var _view_run_revision := -1
var _submitting := false


func _init(host: Host, bundle: Dictionary) -> void:
	_host = host
	_catalogs = bundle["catalogs"]


func prepare_initial(preset_id: String, bundle: Dictionary) -> Dictionary:
	return Join.initial(preset_id, bundle)


func prepare_join(growth: Dictionary, preset_id: String, bundle: Dictionary) -> Dictionary:
	return Join.join(growth, preset_id, bundle)


func get_view() -> Dictionary:
	var state := _host.snapshot()
	if state.is_empty():
		return {}
	if _view_run_revision != state["revision"] or _view_id.is_empty():
		_view_number += 1
		_view_id = "vsl-growth-%d-%d" % [get_instance_id(), _view_number]
		_view_run_revision = state["revision"]
	return _build_view(state["growth"], not _host.locked() and not _submitting)


func close_view() -> void:
	_view_id = ""


func submit(command: Dictionary) -> Dictionary:
	var state := _host.snapshot()
	if (_view_id.is_empty() or command.get("view_id") != _view_id
			or state.get("revision") != _view_run_revision):
		return _reply(Data.error("stale_view", "command.view_id", "The growth view has changed."))
	if _submitting or _host.locked():
		return _reply(Data.error("operation_locked", "growth", "Another operation owns the host."))
	var op := _host.acquire("growth", state["revision"], self)
	if op["error"] != null:
		return _reply(op["error"])

	_submitting = true
	var source_view := _view_id
	var revision: int = op["base_revision"]
	var token: String = op["run_token"]
	var current: Dictionary = state["growth"]
	var prepared := Growth.prepare_growth_change(current, _catalogs["growth"], _catalogs["battle"],
		_build_view(current, true), command)
	var error: Variant = prepared["error"]
	if error == null and prepared["state"] != current:
		state["growth"] = prepared["state"]
		error = _host.commit(revision, token, state)["error"]
		if error == null:
			if _view_id == source_view:
				_view_run_revision = revision + 1
		else:
			_host.release(revision, token)
	else:
		_host.release(revision, token)
	_submitting = false
	return _reply(error)


func _build_view(growth: Dictionary, editable: bool) -> Dictionary:
	var built := Growth.build_growth_view(growth, _catalogs["growth"], _catalogs["battle"], _view_id, editable)
	return built["view"] if built["error"] == null else {}


func _reply(error: Variant) -> Dictionary:
	return {"ok": error == null, "view": get_view(), "error": error}
