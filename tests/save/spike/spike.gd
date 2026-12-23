extends Control

const Fixture := preload("res://tests/save/spike/fixture.gd")
const Store := preload("res://src/data/save/slot_store.gd")

@onready var _actions: HBoxContainer = $Layout/Actions
@onready var _status: Label = $Layout/Status
@onready var _details: Label = $Layout/Details

var _fixture := Fixture.new()
var _store: Store
var _web: JavaScriptObject
var _commit_callback: JavaScriptObject
var _pending: Dictionary
var _storage_failed := false


func _ready() -> void:
	if _fixture.error != null:
		_show({"status": "fixture_error", "reason": str(_fixture.error)})
		_set_busy(true)
		return
	_store = Store.new(_fixture.snapshots)
	if OS.has_feature("web"):
		_web = JavaScriptBridge.get_interface("proto006Storage")
		_commit_callback = JavaScriptBridge.create_callback(_commit_finished)
	$Layout/Actions/SaveA.pressed.connect(_save.bind(1))
	$Layout/Actions/SaveB.pressed.connect(_save.bind(2))
	$Layout/Actions/Load.pressed.connect(_load.bind(false))
	$Layout/Actions/Town.pressed.connect(_load.bind(true))
	_show({"status": "ready"})


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo or _store == null:
		return
	match event.keycode:
		KEY_1: _save(1)
		KEY_2: _save(2)
		KEY_L: _load(false)
		KEY_T: _load(true)


func _save(which: int) -> void:
	if not _pending.is_empty() or not _storage_available():
		return
	var captured := _fixture.make(which)
	if captured["status"] != "ok":
		_show(captured)
		return
	var snapshot: Dictionary = captured["snapshot"]
	var reply := _store.write_slot("manual", snapshot)
	if reply["status"] not in ["saved", "staged"]:
		if OS.has_feature("web") and reply["status"] == "save_unavailable":
			_storage_failed = true
		_show(reply)
		return
	reply["snapshot"] = snapshot
	snapshot["generation"] = reply["generation"]
	if reply["status"] == "saved":
		_show(reply)
		return
	_pending = reply
	_set_busy(true)
	_show({"status": "saving"})
	_web.commit(ProjectSettings.globalize_path(Store.ROOT), "manual", _commit_callback)


func _commit_finished(args: Array) -> void:
	var reason: String = args[0]
	var reply := _pending
	_pending = {}
	_set_busy(false)
	if not reason.is_empty():
		_storage_failed = true
		_show({"status": "save_unavailable", "reason": reason})
		return
	reply["status"] = "saved"
	_show(reply)


func _load(to_town: bool) -> void:
	if not _pending.is_empty() or not _storage_available():
		return
	var reply := _store.load_slot("manual", 0, to_town)
	if reply.has("candidate"):
		var candidate: Dictionary = reply["candidate"]
		reply.erase("candidate")
		reply["snapshot"] = {
			"format_version": 1, "generation": reply["generation"],
			"progress": candidate["state"].progress(), "spawn_id": candidate["spawn_id"],
			"growth": candidate["growth"], "quest_stage": candidate["quest_stage"],
			"encounter_number": candidate["encounter_number"],
		}
		# Render the detached candidate in this scene. Integration will replace the live state.
		reply["status"] = "loaded" if reply["status"] == "ok" else "recovered"
	_show(reply)


func _storage_available() -> bool:
	var reason := ""
	if _storage_failed:
		reason = "reload_required"
	elif OS.has_feature("web"):
		reason = "missing_web_bridge" if _web == null else str(_web.reason())
	if reason.is_empty():
		return true
	_show({"status": "save_unavailable", "reason": reason})
	return false


func _set_busy(busy: bool) -> void:
	for button: Button in _actions.get_children():
		button.disabled = busy


func _show(reply: Dictionary) -> void:
	var message: String = reply["status"]
	if reply.has("reason"):
		message += " | " + str(reply["reason"])
	_status.text = message
	_details.text = ""
	if reply.has("snapshot"):
		var snapshot: Dictionary = reply["snapshot"]
		var rowan: Dictionary = snapshot["growth"]["members"]["p_rowan"]
		var mira: Dictionary = snapshot["growth"]["members"]["p_mira"]
		_details.text = "Generation %d   ·   %s / %s   ·   %s\nRowan EXP %d   ·   weapon %s\nRowan HP/AP %d/%d   ·   Mira HP/AP %d/%d" % [
			snapshot["generation"], snapshot["progress"]["map_id"], snapshot["spawn_id"],
			snapshot["quest_stage"], rowan["exp"], rowan["equipment_slots"]["weapon"],
			rowan["hp"], rowan["ap"], mira["hp"], mira["ap"],
		]
	if _web != null:
		_web.report(JSON.stringify(reply), _status.text)
