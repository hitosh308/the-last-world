extends Node2D


var _fixture: GDScript
var _session: RefCounted
var _presentation_index := 0
var _request_id := 0
var _battle_active := false

@onready var _controller := $ExplorationController
@onready var _world := $WorldView
@onready var _info: Label = %Location
@onready var _status: Label = %Status


func _ready() -> void:
	if not OS.has_feature("editor"):
		_status.text = "This fixture runs from the Godot source project."
		return
	_fixture = load("res://tests/vsl/events/fixture.gd")
	var loaded: Dictionary = _fixture.Loader.load(_fixture.MANIFEST)
	if loaded["error"] != null:
		_status.text = str(loaded["error"])
		return
	_session = _fixture.Session.new(loaded["bundle"])
	_controller.world_changed.connect(_world.show_world)
	_controller.position_changed.connect(_show_position)
	_session.runner.finished.connect(_event_finished)
	_session.runner.battle_started.connect(_battle_started)
	_session.runner.save_finished.connect(_save_finished)
	_session.runner.step_failed.connect(_step_failed)
	_controller.configure(_session.host, _session.runner, _session.bundle)


func _process(_delta: float) -> void:
	if _session == null or _presentation_index >= _session.presentation.calls.size():
		return
	var call: Dictionary = _session.presentation.calls[_presentation_index]
	_presentation_index += 1
	if call.has("step"):
		var step: Dictionary = call["step"]
		var id: String = step.get("dialogue_id", step.get("asset_id", step.get("cue_id", "")))
		_status.text = "%s · %s\nEnter confirms the mock presentation." % [step["kind"], id]


func _unhandled_key_input(event: InputEvent) -> void:
	if _session == null or not event is InputEventKey or not event.pressed or event.echo or not _session.host.locked():
		return
	if event.keycode == KEY_ESCAPE:
		_session.runner.cancel()
	elif _battle_active:
		_handle_battle(event.keycode)
	elif event.is_action_pressed("ui_accept") and _presentation_index > 0 and _session.failures.is_empty():
		_session.accept_presentation()
	elif event.keycode == KEY_R and not _session.failures.is_empty():
		var replacement: RefCounted = _fixture.Ports.Presentation.new()
		if _session.runner.retry_step(replacement):
			_session.presentation = replacement
			_session.failures.clear()
			_presentation_index = 0


func _handle_battle(keycode: int) -> void:
	_request_id += 1
	match keycode:
		KEY_V:
			if _session.battle_reply("victory", "return", _request_id)["error"] == null:
				_battle_active = false
		KEY_E:
			var result: Dictionary = _session.battle_reply("escaped", "return", _request_id)
			if result["error"] != null:
				_status.text += "\n" + str(result["error"]["message"])
		KEY_R: _session.battle_reply("defeat", "retry", _request_id)
		KEY_L: _session.battle_reply("defeat", "load_checkpoint", _request_id)


func _show_position(location: Dictionary, target: String) -> void:
	_world.show_position(location, target)
	var cell: Array = location["position_cell"]
	_info.text = "%s  ·  %.2f, %.2f  ·  %s" % [location["map_id"], cell[0], cell[1], location["facing"]]
	if not target.is_empty():
		_info.text += "  ·  Enter: " + target


func _battle_started(request: Dictionary, _attempt: Variant) -> void:
	_battle_active = true
	_request_id = 0
	_status.text = "%s  ·  %s  ·  Attempt %d\nV Victory   E Escape   R Retry   L Recover" % [
		request["encounter_id"], request["battle_id"], request["attempt"]]


func _step_failed(error: Dictionary) -> void:
	_status.text = "%s\nR Retry   Esc Cancel" % error["message"]


func _event_finished(reply: Dictionary) -> void:
	_battle_active = false
	_session.failures.clear()
	_status.text = "Event: " + reply["status"]
	if reply["error"] != null:
		_status.text += " · " + str(reply["error"]["message"])
	if not _session.saves.is_empty():
		_status.text += "  ·  Autosave: " + str(_session.saves.back()["status"])


func _save_finished(reply: Dictionary) -> void:
	_status.text = "Autosave: " + reply["status"]
