extends Control

const Battle := preload("res://scenes/battle/battle.tscn")
const Mock := preload("res://tests/battle/ui/mock_session.gd")
const Style := preload("res://src/view/battle/battle_style.gd")

const SCENARIOS := {"patrol": "2-person patrol", "formation": "4-person formation", "last_stand": "Last stand"}
const FAILURES := {"return": ["result_apply_failed"], "retry": ["retry_failed"],
	"load_checkpoint": ["checkpoint_unavailable", "checkpoint_restore_failed"]}

var battle: Control
var session: RefCounted
var scenario := ""
var _destination: Control
var _destination_title: Label
var _last_exit_number := 0
var _pending := false
var _counts: Dictionary


func _ready() -> void:
	theme = Style.theme()
	var backdrop := ColorRect.new()
	backdrop.color = Style.BG
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_destination = Control.new()
	add_child(_destination)
	_destination.set_anchors_and_offsets_preset(PRESET_CENTER)
	_destination_title = Style.label("", 34)
	Style.place(_destination_title, _destination, Rect2(-320, -64, 640, 68))
	Style.place(Style.label("Choose a mock scenario to start another encounter.", 17, Style.MUTED),
		_destination, Rect2(-320, 8, 640, 40))
	var toolbar := HBoxContainer.new()
	toolbar.name = "Scenarios"
	add_child(toolbar)
	toolbar.set_anchors_and_offsets_preset(PRESET_CENTER)
	toolbar.offset_left = 6
	toolbar.offset_right = 539
	toolbar.offset_top = 317
	toolbar.offset_bottom = 348
	toolbar.alignment = BoxContainer.ALIGNMENT_END
	for id: String in SCENARIOS:
		var button := Style.button(SCENARIOS[id])
		button.name = id.capitalize().replace(" ", "")
		button.add_theme_font_size_override("font_size", 12)
		button.custom_minimum_size.x = 124 if id != "last_stand" else 89
		button.custom_minimum_size.y = 29
		button.focus_mode = Control.FOCUS_NONE
		button.pressed.connect(_start_for_demo.bind(id))
		toolbar.add_child(button)
	var initial := "patrol"
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario=") and arg.get_slice("=", 1) in SCENARIOS:
			initial = arg.get_slice("=", 1)
	start(initial)


func _start_for_demo(id: String) -> void:
	start(id)


func start(id: String, attempt := 1) -> void:
	scenario = id
	_pending = false
	_last_exit_number = 0
	_counts = {}
	_destination.hide()
	_remove_battle()
	session = Mock.new(id, attempt)
	battle = Battle.instantiate()
	battle.bind_session(session)
	battle.exit_requested.connect(_handle_exit.bind(battle))
	add_child(battle)
	move_child(battle, $Scenarios.get_index())


func _handle_exit(request: Dictionary, source: Control) -> void:
	var result: Variant = session.get_result()
	if source != battle or _pending or result == null:
		return
	if request["battle_id"] != result["battle_id"] or request["attempt"] != result["attempt"]:
		return
	if request["request_id"] <= _last_exit_number:
		return
	_pending = true
	_last_exit_number = request["request_id"]
	var action: String = request["action"]
	var code := "invalid_exit_action"
	if action in result["available_actions"]:
		var failures: Array = FAILURES[action]
		var index: int = _counts.get(action, 0)
		_counts[action] = index + 1
		code = failures[index] if index < failures.size() else ""
	await get_tree().create_timer(0.45).timeout
	if not is_instance_valid(source) or source != battle:
		return
	_pending = false
	var reply := request.duplicate(true)
	reply["ok"] = code.is_empty()
	reply["error"] = null if code.is_empty() else {"code": code, "message": code, "path": null}
	source.receive_exit_reply(reply)
	if not code.is_empty():
		return
	if action == "retry":
		start(scenario, request["attempt"] + 1)
	else:
		_remove_battle()
		_destination_title.text = "Returned to exploration" if action == "return" else "Checkpoint restored"
		_destination.show()


func _remove_battle() -> void:
	if is_instance_valid(battle):
		remove_child(battle)
		battle.queue_free()
	battle = null
