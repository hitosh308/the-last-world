extends "res://src/view/vsl/status_view.gd"
## Keep StatusView's modal input, cue, audio and ownership lifecycle.

const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")


func _ready() -> void:
	super()
	resized.connect(_apply_theme)
	_apply_theme()


func _apply_theme() -> void:
	theme = Tokens.shared(size.x < 1400.0)


func _input(event: InputEvent) -> void:
	if cg.consume_playback_input(event):
		get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.button_index in [JOY_BUTTON_A, JOY_BUTTON_B]:
		var action := InputEventAction.new()
		action.action = &"ui_accept" if event.button_index == JOY_BUTTON_A else &"ui_cancel"
		action.pressed = event.pressed
		action.device = event.device
		if _armed is InputEventAction and _armed.device != action.device:
			get_viewport().set_input_as_handled()
			return
		super(action)
		return
	super(event)


func _request(action: String) -> void:
	if cg.playback_active and not cg.accepts_confirmation():
		discard_pending_action()
		return
	# A wrapped authored page can occupy several screenfuls. The port sees one
	# advance only after all of them are reachable with the same input.
	if action == "ui_accept" and dialogue.visible and dialogue.advance_body():
		# StatusView drops any key armed before this mouse request.
		_armed = null
		_armed_action = ""
		return
	super(action)


func _notification(what: int) -> void:
	super(what)
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		discard_pending_action()
