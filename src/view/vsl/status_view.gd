extends Control
## Temporary presentation surface. The port owns the step and its completion.

signal action_requested(action: String)
signal cue_finished

@onready var dialogue := $Dialogue
@onready var cg := $CG
@onready var effect: Sprite2D = $Effect
@onready var audio: AudioStreamPlayer = $SE
@onready var timer: Timer = $CueTimer

var _owner := 0
var _leaving := false
var _armed: InputEvent
var _armed_action := ""
var _drop_mouse_release := false
var _target := Callable()
var _clip: Array = []
var _clip_length_ms := 0
var _clip_loops := false
var _frame_index := -1


func _ready() -> void:
	dialogue.advance_requested.connect(_request.bind("ui_accept"))
	dialogue.cancel_requested.connect(_request.bind("ui_cancel"))
	cg.advance_requested.connect(_request.bind("ui_accept"))
	cg.cancel_requested.connect(_request.bind("ui_cancel"))
	timer.timeout.connect(cue_finished.emit)
	if AudioServer.get_bus_index(&"SFX") >= 0:
		audio.bus = &"SFX"
	set_process(false)
	set_process_input(false)


func _enter_tree() -> void:
	_leaving = false


func _exit_tree() -> void:
	_leaving = true


func claim(owner: int) -> bool:
	if _owner != 0 or _leaving or is_queued_for_deletion():
		return false
	_owner = owner
	show()
	set_process_input(true)
	return true


func release(owner: int) -> void:
	if _owner != owner:
		return
	_owner = 0
	_armed = null
	_armed_action = ""
	_drop_mouse_release = false
	set_process_input(false)
	set_process(false)
	timer.stop()
	stop_se()
	dialogue.clear()
	cg.clear()
	effect.hide()
	effect.texture = null
	_clip.clear()
	_clip_length_ms = 0
	_frame_index = -1
	_target = Callable()
	hide()


func discard_pending_action() -> void:
	_armed = null
	_armed_action = ""
	# Do not deliver a pointer release to a page other than the one it started on.
	_drop_mouse_release = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)


func play_se(stream: AudioStream) -> void:
	stop_se()
	if stream != null:
		audio.stream = stream
		audio.play()


func stop_se() -> void:
	audio.stop()
	audio.stream = null


func show_cue(duration_ms: int, texture: Texture2D, frames: Array, loops: bool, target: Callable) -> void:
	_target = target
	_clip = frames
	_clip_loops = loops
	for frame: Dictionary in frames:
		_clip_length_ms += frame["duration_ms"]
	effect.texture = texture
	effect.visible = texture != null
	timer.start(duration_ms / 1000.0)
	if texture != null:
		_update_effect(0)
		set_process(true)


func _process(_delta: float) -> void:
	_update_effect(roundi((timer.wait_time - timer.time_left) * 1000.0))


func _update_effect(elapsed_ms: int) -> void:
	var anchor := effect.texture.get_size() * 0.5
	if not _clip.is_empty():
		var remaining := elapsed_ms % _clip_length_ms if _clip_loops else mini(elapsed_ms, _clip_length_ms - 1)
		for i in range(_clip.size()):
			var frame: Dictionary = _clip[i]
			remaining -= frame["duration_ms"]
			if remaining < 0:
				if i != _frame_index:
					_frame_index = i
					effect.texture = frame["texture"]
				anchor = frame["anchor"]
				break
	var point: Variant = size * 0.5
	if not _target.is_null():
		point = _target.call() if _target.is_valid() else null
		if point is Vector2:
			point = get_global_transform_with_canvas().affine_inverse() * point
	effect.visible = point is Vector2 and point.is_finite()
	if effect.visible:
		effect.position = point - anchor


func _input(event: InputEvent) -> void:
	# The modal owns keyboard/joypad dispatch. The host lock covers Input polling.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_drop_mouse_release = event.double_click
		if _drop_mouse_release:
			get_viewport().set_input_as_handled()
			return
	if not (event is InputEventKey or event is InputEventJoypadButton or event is InputEventAction
			or event is InputEventJoypadMotion):
		return
	get_viewport().set_input_as_handled()
	if event.is_echo():
		return
	for action in ["ui_accept", "ui_cancel"]:
		if not event.is_action(action):
			continue
		if event.is_action_pressed(action):
			if _armed == null:
				_armed = event
				_armed_action = action
		elif event.is_action_released(action) and _armed != null and _armed_action == action and event.is_match(_armed):
			_armed = null
			_armed_action = ""
			_request(action)
		return


func _request(action: String) -> void:
	# Switching pages via mouse invalidates any key which was held on that page.
	_armed = null
	_armed_action = ""
	action_requested.emit(action)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_armed = null
		_armed_action = ""
