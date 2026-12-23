extends Control

signal exit_requested(request: Dictionary)

const Playback := preload("res://src/view/battle/battle_playback.gd")

const AUTO_PHASES := ["round_start", "turn_start", "resolve", "after_action"]
const STEP_ERRORS := {
	"invalid_intent": "The command could not be submitted.",
	"stale_request": "The turn changed. Choose a command again.",
	"unknown_option": "The command is no longer available.",
	"option_disabled": "That command is unavailable.",
	"invalid_target": "The target is no longer available.",
	"invalid_phase": "The battle cannot advance from its current state.",
}
const EXIT_ERRORS := {
	"invalid_exit_action": "That result action is unavailable.",
	"retry_failed": "The battle could not be prepared. You can retry.",
	"checkpoint_unavailable": "No checkpoint could be loaded. Choose an action again.",
	"checkpoint_restore_failed": "The checkpoint destination could not be restored. Choose an action again.",
	"result_apply_failed": "The result could not be applied. You can try returning again.",
}

var allow_town_return := false
var battle_fx_enabled := false
var design_enabled := false
var in_mine := false

var _session: RefCounted
var _connection_error: Dictionary
var _snapshot: Dictionary
var _result: Dictionary
var _playing := false
var _frames: Array[Dictionary] = []
var _last_event_seq := 0
var _exit_number := 0
var _exit_pending: Dictionary
var _exit_succeeded := false
var _stop_after_reply := false
var _submitted_option_id := ""

@onready var _view := $View
@onready var _timer: Timer = $PlaybackTimer


func bind_session(session: RefCounted) -> Variant:
	assert(not is_node_ready(), "Bind the session before adding the battle scene to the tree.")
	_snapshot = session.call("get_snapshot")
	_connection_error = {}
	if _snapshot.has("lynx") and not _supports_extension(_snapshot["lynx"]):
		_connection_error = {"code": "unsupported_version",
			"message": "Unsupported Lynx battle extension.", "path": "lynx.version"}
		_session = null
		return _connection_error.duplicate()
	_session = session
	return null


func _supports_extension(extension: Variant) -> bool:
	return extension is Dictionary and extension.get("version") == 1


func _enter_tree() -> void:
	$View.design_enabled = design_enabled
	$View.in_mine = in_mine


func _ready() -> void:
	_view.intent_selected.connect(_submit)
	_view.exit_selected.connect(_request_exit)
	_timer.timeout.connect(_play_next)
	if _session == null:
		if not _connection_error.is_empty():
			_view.show_progress("Battle unavailable")
			_view.show_notice(_connection_error["message"])
		return
	_settle()


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.is_action("ui_accept") and event.is_echo():
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("ui_cancel") and (_playing or _view.cancel_selection()):
		get_viewport().set_input_as_handled()


func _submit(request_id: String, option_id: String, target_id: Variant) -> void:
	if _playing or _snapshot.get("phase") != "awaiting_command":
		return
	var request: Dictionary = _snapshot["request"]
	if request_id != request["request_id"]:
		return
	for option: Dictionary in request["options"]:
		if option["option_id"] != option_id or not option["enabled"]:
			continue
		if option["target_mode"] == "choose_one":
			if target_id not in option["target_ids"]:
				return
		elif target_id != null:
			return
		_lock()
		_stop_after_reply = false
		_submitted_option_id = option_id
		_accept_reply(_session.call("submit", {
			"battle_id": _snapshot["battle_id"], "attempt": _snapshot["attempt"],
			"request_id": request_id, "actor_id": request["actor_id"], "option_id": option_id,
			"selected_target_id": target_id,
		}))
		return


func _lock() -> void:
	_playing = true
	_view.show_notice("")
	_view.show_progress()


func _accept_reply(reply: Dictionary) -> void:
	var after: Dictionary = reply["snapshot"]
	if not _same_attempt(after) or after["revision"] < _snapshot["revision"] \
			or (reply["ok"] and after["revision"] == _snapshot["revision"]):
		# A late reply must never roll the display or its event cursor back.
		after = _session.call("get_snapshot")
		if not _same_attempt(after) or after["revision"] <= _snapshot["revision"]:
			_stop_after_reply = true
			_submitted_option_id = ""
			_view.show_notice(STEP_ERRORS["stale_request"])
			_settle()
			return
		reply = {"ok": false, "error": {"code": "stale_request"}}
	if after.has("lynx") and not _supports_extension(after["lynx"]):
		_playing = false
		_snapshot = {}
		_view.show_progress("Battle unavailable")
		_view.show_notice("Unsupported Lynx battle extension.")
		return
	var events := []
	if reply["ok"]:
		# The bound session fixes battle_id and attempt for this scene.
		for event: Dictionary in reply["events"]:
			if event["seq"] > _last_event_seq:
				events.append(event)
				_last_event_seq = event["seq"]
	else:
		var error: Dictionary = reply["error"]
		_view.show_notice(STEP_ERRORS.get(error["code"], "The battle command could not be completed."))
	_frames = Playback.frames(_snapshot, after, events, battle_fx_enabled, _submitted_option_id, design_enabled)
	# A player submit can be acknowledged before the resolve advance emits its events.
	if after["phase"] != "resolve" or not reply["ok"]:
		_submitted_option_id = ""
	_snapshot = after
	if _frames.is_empty() and reply["ok"] and _snapshot["phase"] in AUTO_PHASES:
		# Let the accepted snapshot be visible before another session call.
		_view.show_snapshot(_snapshot)
		_timer.start(0.08)
	else:
		_play_next()


func _same_attempt(snapshot: Dictionary) -> bool:
	return snapshot.get("battle_id") == _snapshot["battle_id"] \
		and snapshot.get("attempt") == _snapshot["attempt"]


func _play_next() -> void:
	if not _frames.is_empty():
		var frame: Dictionary = _frames.pop_front()
		_view.show_snapshot(frame["snapshot"], frame["effect"], frame.get("fx", {}))
		if not frame["message"].is_empty():
			_view.add_log(frame["message"])
		_timer.start(frame["delay"])
	elif _playing and _snapshot["phase"] in AUTO_PHASES and not _stop_after_reply:
		_view.show_snapshot(_snapshot)
		_advance()
	else:
		_settle()


func _advance() -> void:
	var reply: Dictionary = _session.call("advance")
	_stop_after_reply = not reply["ok"]
	_accept_reply(reply)


func _settle() -> void:
	_view.show_snapshot(_snapshot)
	match _snapshot["phase"]:
		"awaiting_command":
			_playing = false
			_view.show_request(_snapshot["request"])
		"finished":
			_playing = false
			_view.show_progress("Encounter complete")
			_result = _session.call("get_result")
			if _result.has("lynx") and not _supports_extension(_result["lynx"]):
				_result = {}
				_view.show_notice("Unsupported Lynx battle result extension.")
				return
			if allow_town_return and _result["outcome"] == "defeat":
				# The scene offers safe return without modifying the session result.
				_result = _result.duplicate(true)
				_result["available_actions"].append("return_to_town")
			_view.show_result(_result)
		_:
			if _stop_after_reply:
				_playing = false
				_view.show_progress("Battle paused")
				return
			_lock()
			_timer.start(0.08)


func _request_exit(action: String) -> void:
	if _playing or _result.is_empty() or not _exit_pending.is_empty() or _exit_succeeded:
		return
	if action not in _result["available_actions"]:
		return
	_exit_number += 1
	_exit_pending = {
		"battle_id": _result["battle_id"], "attempt": _result["attempt"],
		"request_id": _exit_number, "action": action,
	}
	_view.set_exit_status(true, "Processing result…")
	exit_requested.emit(_exit_pending.duplicate(true))


func receive_exit_reply(reply: Dictionary) -> void:
	if _exit_pending.is_empty():
		return
	for key: String in _exit_pending:
		if reply.get(key) != _exit_pending[key]:
			return
	var action: String = _exit_pending["action"]
	_exit_pending.clear()
	_exit_succeeded = reply["ok"]
	if _exit_succeeded:
		_view.set_exit_status(true, "Result accepted.")
	else:
		var error: Dictionary = reply["error"]
		_view.set_exit_status(false, EXIT_ERRORS.get(error["code"],
			"The result could not be processed. Choose an action again."), action)
