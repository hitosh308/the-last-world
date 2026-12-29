extends Control

signal revealing_title

const LOGO_PATH := "res://assets/publisher/lateed-games-navy.png"
const FADE_IN_MS := 350
const HOLD_UNTIL_MS := 1650
const LOGO_END_MS := 2000
const SKIP_FADE_MS := 150
const TITLE_FADE_MS := 450
const JOY_THRESHOLD := 0.5

var _document: JavaScriptObject
var _visibility_callback: JavaScriptObject
var _hidden_at := -1
var _started_at := -1
var _logo_ends_at := LOGO_END_MS
var _skip_at := -1
var _skip_alpha := 0.0
var _title_fade_at := -1
var _held: Dictionary[String, bool] = {}

@onready var _logo: TextureRect = $Logo


func _ready() -> void:
	if _logo.texture == null and ResourceLoader.exists(LOGO_PATH, "Texture2D"):
		_logo.texture = load(LOGO_PATH) as Texture2D
	if _logo.texture == null:
		_logo_ends_at = 0
		dismiss()
		return
	if OS.has_feature("web"):
		_document = JavaScriptBridge.get_interface("document")
		_visibility_callback = JavaScriptBridge.create_callback(_visibility_changed)
		_document.addEventListener("visibilitychange", _visibility_callback)
		_visibility_changed([])


func _process(_delta: float) -> void:
	_advance(Time.get_ticks_msec())


func _advance(now: int) -> void:
	if _hidden_at >= 0:
		return
	if _started_at < 0:
		_started_at = now
	var elapsed := now - _started_at
	_logo.modulate.a = _logo_alpha(elapsed)
	if elapsed < _logo_ends_at:
		return
	if _title_fade_at < 0:
		# Rendering can miss the first frame of a fade. Keep the fade on the
		# approved timeline instead of adding a fresh 450 ms after the stall.
		_title_fade_at = _started_at + _logo_ends_at
		revealing_title.emit()
	modulate.a = 1.0 - smoothstep(0.0, TITLE_FADE_MS, now - _title_fade_at)
	if modulate.a <= 0.0:
		dismiss()


func dismiss() -> void:
	hide()
	set_process(false)
	_disconnect_visibility()


func _exit_tree() -> void:
	_disconnect_visibility()


func _disconnect_visibility() -> void:
	if _visibility_callback != null:
		_document.removeEventListener("visibilitychange", _visibility_callback)
		_visibility_callback = null


func _visibility_changed(_args: Array) -> void:
	_set_tab_hidden(_document.hidden == true, Time.get_ticks_msec())


func _set_tab_hidden(hidden: bool, now: int) -> void:
	if hidden:
		if _hidden_at < 0:
			_hidden_at = now
	elif _hidden_at >= 0:
		var duration := now - _hidden_at
		if _started_at >= 0:
			_started_at += duration
		if _title_fade_at >= 0:
			_title_fade_at += duration
		_hidden_at = -1


func consume_input(event: InputEvent) -> bool:
	var key := _input_key(event)
	var owns_input := visible
	if key.is_empty():
		return owns_input
	var pressed := event.is_pressed()
	if event is InputEventJoypadMotion:
		pressed = absf(event.axis_value) >= JOY_THRESHOLD
	var held := _held.has(key)
	if not pressed:
		_held.erase(key)
		return owns_input or held
	if not owns_input:
		return held
	_held[key] = true
	if not held and not event.is_echo() and _is_skip(event):
		_try_skip(Time.get_ticks_msec())
	return true


func _try_skip(now: int) -> void:
	var elapsed := now - _started_at
	if _hidden_at >= 0 or _started_at < 0 or _skip_at >= 0 or elapsed < FADE_IN_MS or elapsed >= _logo_ends_at:
		return
	_skip_alpha = _logo_alpha(elapsed)
	_skip_at = elapsed
	_logo_ends_at = mini(_logo_ends_at, elapsed + SKIP_FADE_MS)


func _logo_alpha(elapsed: int) -> float:
	if elapsed >= _logo_ends_at:
		return 0.0
	if _skip_at >= 0:
		return _skip_alpha * (1.0 - smoothstep(_skip_at, _logo_ends_at, elapsed))
	if elapsed < FADE_IN_MS:
		return smoothstep(0.0, FADE_IN_MS, elapsed)
	return 1.0 - smoothstep(HOLD_UNTIL_MS, LOGO_END_MS, elapsed)


func _is_skip(event: InputEvent) -> bool:
	if event is InputEventMouseButton:
		return event.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]
	return event is InputEventScreenTouch or event.is_action("ui_accept", true) or event.is_action("ui_cancel", true)


func _input_key(event: InputEvent) -> String:
	var control: String
	if event is InputEventKey:
		control = "key:%d" % (event.physical_keycode if event.physical_keycode != 0 else event.keycode)
	elif event is InputEventMouseButton and event.button_index not in [
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]:
		control = "mouse:%d" % event.button_index
	elif event is InputEventScreenTouch:
		control = "touch:%d" % event.index
	elif event is InputEventJoypadButton:
		control = "pad:%d" % event.button_index
	elif event is InputEventJoypadMotion:
		control = "axis:%d" % event.axis
	elif event is InputEventAction:
		control = "action:" + event.action
	else:
		return ""
	return "%d/%s" % [event.device, control]
