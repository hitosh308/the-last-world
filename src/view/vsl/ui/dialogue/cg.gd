extends Control

signal advance_requested
signal cancel_requested

const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const AsteraMotion := preload("res://src/view/vsl/ui/dialogue/astera_cg_layers.gd")
const PLAYBACK_SECONDS := 10.0
const LOCKOUT_SECONDS := 0.8
const HOLD_MS := 1500

var picture := TextureRect.new()
var caption := Components.label("", &"HorizonMuted", true)
var scroll := ScrollContainer.new()
var advance := Components.button("確認", true)
var back := Components.button("取消")
var playback_active := false
var playback_elapsed := 0.0
var motion := AsteraMotion.new()

var _skip := Components.button("S / Y　長押しでスキップ")
var _progress := ProgressBar.new()
var _skip_input: InputEvent
var _skip_started_ms := 0
var _waiting_for_release := false
var _focused := true
var _tab_hidden := false
var _document: JavaScriptObject
var _visibility_callback: JavaScriptObject


func _ready() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Tokens.INK_NAVY.darkened(0.65)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var content := VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 24.0
	content.offset_top = 20.0
	content.offset_right = -24.0
	content.offset_bottom = -14.0

	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(picture)
	picture.add_child(motion)
	motion.mouse_filter = Control.MOUSE_FILTER_IGNORE
	motion.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 48.0
	scroll.mouse_force_pass_scroll_events = false
	content.add_child(scroll)
	scroll.add_child(caption)
	caption.add_theme_color_override(&"font_color", Tokens.SURFACE)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.language = "ja"

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(actions)
	actions.add_child(back)
	_progress.max_value = HOLD_MS
	_progress.custom_minimum_size.x = 112
	_progress.show_percentage = false
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_child(_progress)
	_skip.focus_mode = Control.FOCUS_NONE
	actions.add_child(_skip)
	actions.add_child(advance)
	back.pressed.connect(cancel_requested.emit)
	advance.pressed.connect(advance_requested.emit)
	Input.joy_connection_changed.connect(_joy_connection_changed)
	visibility_changed.connect(_on_visibility_changed)
	_reset_playback()


func show_picture(texture: Texture2D, caption_text: String, cancellable: bool) -> void:
	picture.texture = texture
	caption.text = caption_text
	scroll.visible = not caption_text.is_empty()
	caption.visible = scroll.visible
	scroll.scroll_vertical = 0
	back.visible = cancellable
	show()


func clear() -> void:
	_reset_playback()
	hide()
	picture.texture = null
	caption.text = ""
	scroll.scroll_vertical = 0


func start_playback(shot := "", receiver_off: Texture2D = null, receiver_on: Texture2D = null,
		layers := {}) -> void:
	motion.install_layers(layers)
	motion.begin(shot, picture.texture, receiver_off, receiver_on)
	playback_active = true
	playback_elapsed = 0.0
	_waiting_for_release = true
	advance.text = "次へ"
	if OS.has_feature("web"):
		_document = JavaScriptBridge.get_interface("document")
		_visibility_callback = JavaScriptBridge.create_callback(_on_tab_visibility)
		_document.addEventListener("visibilitychange", _visibility_callback)
		_on_tab_visibility([])
	_refresh_playback_controls()
	set_process(true)


func accepts_confirmation() -> bool:
	return not playback_active or (playback_elapsed >= PLAYBACK_SECONDS and _skip_input == null
		and _focused and not _tab_hidden and not _waiting_for_release)


func consume_playback_input(event: InputEvent, now_ms: int = Time.get_ticks_msec()) -> bool:
	if not playback_active:
		return false
	if event is InputEventMouseMotion and _skip_input is InputEventMouseButton:
		if playback_elapsed < PLAYBACK_SECONDS and not _skip.get_global_rect().has_point(event.position):
			_reset_hold()
		return true
	var left_button: bool = event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
	var over_skip: bool = left_button and _skip.visible and _skip.get_global_rect().has_point(event.position)
	var dedicated: bool = ((event is InputEventKey and (event.physical_keycode == KEY_S
		or (event.physical_keycode == 0 and event.keycode == KEY_S)))
		or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y))
	# A modifier may be released before the skip key or mouse button.
	var matching := (_skip_input != null and event.device == _skip_input.device
		and event.is_match(_skip_input, false))
	if over_skip or dedicated or matching:
		if matching and event.is_released():
			if (not left_button or over_skip) and _focused and not _tab_hidden and now_ms - _skip_started_ms >= HOLD_MS:
				playback_elapsed = PLAYBACK_SECONDS
			_reset_hold()
		elif (event.is_pressed() and not event.is_echo() and not _skip.disabled and _skip_input == null
				and (not left_button or not event.double_click)):
			_skip_input = event
			_skip_started_ms = now_ms
			_refresh_playback_controls(now_ms)
		return true
	return not accepts_confirmation() and (left_button or event is InputEventKey or event is InputEventAction
		or event is InputEventJoypadButton or event is InputEventJoypadMotion)


func _process(delta: float) -> void:
	advance_playback(delta, Time.get_ticks_msec(), not Input.is_anything_pressed())


func advance_playback(delta: float, now_ms: int, controls_neutral: bool) -> void:
	if not playback_active or not is_visible_in_tree() or not _focused or _tab_hidden:
		return
	if controls_neutral and _skip_input == null:
		_waiting_for_release = false
	var elapsed := minf(playback_elapsed + delta, PLAYBACK_SECONDS)
	if playback_elapsed < PLAYBACK_SECONDS and elapsed >= PLAYBACK_SECONDS:
		_waiting_for_release = not controls_neutral
	playback_elapsed = elapsed
	if _skip_input != null and now_ms - _skip_started_ms >= HOLD_MS:
		playback_elapsed = PLAYBACK_SECONDS
	_refresh_playback_controls(now_ms)


func _refresh_playback_controls(now_ms: int = Time.get_ticks_msec()) -> void:
	motion.render_at(playback_elapsed)
	var at_end := playback_elapsed >= PLAYBACK_SECONDS
	advance.visible = at_end and _skip_input == null
	advance.disabled = not accepts_confirmation()
	_skip.visible = not at_end or _skip_input != null
	_skip.disabled = _waiting_for_release or not _focused or _tab_hidden or playback_elapsed < LOCKOUT_SECONDS or at_end
	_progress.visible = _skip_input != null
	_progress.value = clampi(now_ms - _skip_started_ms, 0, HOLD_MS) if _progress.visible else 0


func _reset_hold() -> void:
	_skip_input = null
	_waiting_for_release = true
	_refresh_playback_controls()


func _reset_playback() -> void:
	set_process(false)
	playback_active = false
	motion.clear()
	_skip_input = null
	_skip.hide()
	_progress.hide()
	advance.show()
	advance.disabled = false
	advance.text = "確認"
	_tab_hidden = false
	_disconnect_visibility()


func _on_tab_visibility(_args: Array) -> void:
	_tab_hidden = _document.hidden == true
	_reset_hold()


func _on_visibility_changed() -> void:
	if playback_active and not is_visible_in_tree():
		_reset_hold()


func _disconnect_visibility() -> void:
	if _visibility_callback != null:
		_document.removeEventListener("visibilitychange", _visibility_callback)
		_visibility_callback = null
		_document = null


func _exit_tree() -> void:
	_disconnect_visibility()


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
		NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
		_:
			return
	if playback_active:
		_reset_hold()


func _joy_connection_changed(device: int, connected: bool) -> void:
	if not connected and _skip_input is InputEventJoypadButton and _skip_input.device == device:
		_reset_hold()
