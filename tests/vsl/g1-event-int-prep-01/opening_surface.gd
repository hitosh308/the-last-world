extends "res://src/view/vsl/ui/dialogue/presentation.gd"
## Independent prototype surface. Existing D2 continues to own ordinary dialogue and cues.

signal intro_finished
signal cg_time_changed(asset_id: String, elapsed_seconds: float)
signal cg_closed(asset_id: String)

const INTRO_PAGES := [
	"地球から、月へ。人は、かつて見上げるだけだった空に、暮らしの道を伸ばしてきた。",
	"そんな時代、人のそばには、リンクスと呼ばれる相棒AIがいる。仕事を手伝い、知恵を貸し、ときには冗談を交わす。",
	"地球の海沿いの町、アステラ。そこに、二人で月へ行くことを夢見る兄妹がいた。",
]
const INTRO_START := [0.0, 7.0, 17.0]
const INTRO_END := 24.0
const CG_END := 10.0
const SKIP_LOCKOUT := 0.8
const SKIP_HOLD := 1.5
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")

enum Mode { ORDINARY, INTRO, CG }

var automatic_clock := true
var elapsed := 0.0
var _mode := Mode.ORDINARY
var _page := 0
var _waiting_for_release := false
var _focused := true
var _skip_input: InputEvent
var _skip_start := 0.0
var _cg_asset_id := ""
var _skip: Button
var _progress: ProgressBar
var _intro_backdrop: ColorRect


func _ready() -> void:
	super()
	_intro_backdrop = ColorRect.new()
	_intro_backdrop.color = Tokens.INK_NAVY.darkened(0.72)
	_intro_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_intro_backdrop)
	move_child(_intro_backdrop, 0)
	_intro_backdrop.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	_intro_backdrop.hide()
	var actions: Container = cg.advance.get_parent()
	_skip = Components.button("S / Y　長押しでスキップ")
	_skip.name = "OpeningCgSkip"
	_skip.focus_mode = Control.FOCUS_NONE
	actions.add_child(_skip)
	_skip.hide()
	_progress = ProgressBar.new()
	_progress.name = "OpeningCgSkipProgress"
	_progress.custom_minimum_size.x = 96
	_progress.show_percentage = false
	_progress.max_value = SKIP_HOLD
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	actions.add_child(_progress)
	_progress.hide()
	Input.joy_connection_changed.connect(_joy_connection_changed)
	visibility_changed.connect(_visibility_changed)


## Test-only entry for the production Flow.run_ready(restored) transition.
func before_exploration(restored: bool, enter: Callable) -> void:
	if _mode == Mode.INTRO:
		return
	if start_intro(restored):
		intro_finished.connect(enter.bind(restored), CONNECT_ONE_SHOT)
	else:
		enter.call(restored)


func start_intro(restored: bool) -> bool:
	if restored or _mode != Mode.ORDINARY or not claim(get_instance_id()):
		return false
	_begin(Mode.INTRO)
	_intro_backdrop.show()
	_show_intro_page(0)
	return true


func protect_cg(asset_id: String) -> void:
	_cg_asset_id = asset_id
	_begin(Mode.CG)
	cg.advance.text = "次へ"
	_refresh_cg_controls()
	cg_time_changed.emit(_cg_asset_id, 0.0)


func release(owner: int) -> void:
	var ended_cg := ""
	if owner == _owner and _mode != Mode.ORDINARY:
		var was_cg := _mode == Mode.CG
		ended_cg = _cg_asset_id
		_cg_asset_id = ""
		_mode = Mode.ORDINARY
		_skip_input = null
		_intro_backdrop.hide()
		_skip.hide()
		_progress.hide()
		if was_cg:
			cg.advance.text = "確認"
			cg.advance.show()
			cg.advance.disabled = false
	super(owner)
	if not ended_cg.is_empty():
		cg_closed.emit(ended_cg)


func _begin(mode: Mode) -> void:
	_mode = mode
	elapsed = 0.0
	_waiting_for_release = true
	_skip_input = null
	set_process(automatic_clock)


func _process(delta: float) -> void:
	if _mode == Mode.ORDINARY:
		super(delta)
	else:
		tick_opening(delta, not Input.is_anything_pressed())


## Explicit clock and neutral-input observation let the fixture exercise thresholds without wall-time sleeps.
func tick_opening(delta: float, controls_neutral: bool) -> void:
	if _mode == Mode.ORDINARY or not _focused or not is_visible_in_tree():
		return
	if controls_neutral:
		_waiting_for_release = false
	elapsed += maxf(delta, 0.0)
	if _mode == Mode.INTRO:
		var page := 2 if elapsed >= INTRO_START[2] else (1 if elapsed >= INTRO_START[1] else 0)
		if page != _page:
			_armed = null
			_show_intro_page(page)
	else:
		_refresh_cg_controls()
		cg_time_changed.emit(_cg_asset_id, minf(elapsed, CG_END))


func _show_intro_page(page: int) -> void:
	_page = page
	dialogue.show_page("", INTRO_PAGES[page], null, page == INTRO_PAGES.size() - 1, false)


func _refresh_cg_controls() -> void:
	var ready := _accepts_control()
	cg.advance.visible = elapsed >= CG_END
	cg.advance.disabled = not ready or _skip_input != null
	_skip.visible = elapsed < CG_END or _skip_input != null
	_skip.disabled = not _skip.visible or not _focused or _waiting_for_release or elapsed < SKIP_LOCKOUT
	_progress.visible = _skip_input != null
	_progress.value = clampf(elapsed - _skip_start, 0.0, SKIP_HOLD) if _skip_input != null else 0.0


func _accepts_control() -> bool:
	return _focused and not _waiting_for_release and (_mode != Mode.CG or elapsed >= CG_END)


func _input(event: InputEvent) -> void:
	if _mode == Mode.ORDINARY:
		super(event)
		return
	if not is_visible_in_tree():
		return
	if _mode == Mode.CG and _handle_skip(event):
		get_viewport().set_input_as_handled()
		return
	if not _accepts_control() or _skip_input != null:
		get_viewport().set_input_as_handled()
		return
	super(event)


func _handle_skip(event: InputEvent) -> bool:
	if _skip_input is InputEventMouseButton and event is InputEventMouseMotion:
		if not _skip.get_global_rect().has_point(event.position):
			_reset_input()
		return true
	var pointer_inside: bool = (event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT
		and _skip.get_global_rect().has_point(event.position))
	var held_release := _skip_input != null and event.device == _skip_input.device and event.is_match(_skip_input)
	var dedicated: bool = ((event is InputEventKey and event.physical_keycode == KEY_S)
		or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_Y))
	if not pointer_inside and not held_release and not dedicated:
		return false
	if event.is_echo():
		return true
	if event.is_pressed():
		if (not _skip.disabled and _skip_input == null
				and not (event is InputEventMouseButton and event.double_click)):
			_armed = null
			_skip_input = event
			_skip_start = elapsed
	elif held_release:
		var complete: bool = (elapsed >= _skip_start + SKIP_HOLD and _focused and not _waiting_for_release
			and (not event is InputEventMouseButton or pointer_inside))
		_skip_input = null
		if complete:
			super._request("ui_accept")
	if _mode == Mode.CG:
		_refresh_cg_controls()
	return true


func _request(action: String) -> void:
	if _mode == Mode.ORDINARY:
		super(action)
	elif action == "ui_accept" and _accepts_control() and _skip_input == null:
		if _mode == Mode.CG:
			super(action)
		else:
			_advance_intro()


func _advance_intro() -> void:
	_armed = null
	_armed_action = ""
	if dialogue.advance_body():
		return
	if _page < INTRO_PAGES.size() - 1:
		elapsed = INTRO_START[_page + 1]
		_show_intro_page(_page + 1)
	else:
		release(get_instance_id())
		intro_finished.emit()


func _notification(what: int) -> void:
	super(what)
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_focused = false
		_reset_input()
	elif what == NOTIFICATION_WM_WINDOW_FOCUS_IN or what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_focused = true
		_reset_input()


func _joy_connection_changed(device: int, connected: bool) -> void:
	if not connected and _skip_input is InputEventJoypadButton and _skip_input.device == device:
		_reset_input()


func _visibility_changed() -> void:
	if _mode != Mode.ORDINARY and not is_visible_in_tree():
		_reset_input()


func _reset_input() -> void:
	_armed = null
	_armed_action = ""
	_skip_input = null
	_waiting_for_release = true
	if _mode == Mode.CG:
		_refresh_cg_controls()
