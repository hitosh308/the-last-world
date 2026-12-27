extends ScrollContainer
## A read-only region that can be reached by Tab or directional focus.

const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")


func _ready() -> void:
	focus_mode = FOCUS_ALL
	accessibility_description = "上下でスクロール。取消で結果の操作へ戻る。"
	horizontal_scroll_mode = SCROLL_MODE_DISABLED
	vertical_scroll_mode = SCROLL_MODE_RESERVE
	size_flags_vertical = SIZE_EXPAND_FILL
	focus_entered.connect(queue_redraw)
	focus_exited.connect(queue_redraw)


func _gui_input(event: InputEvent) -> void:
	if not has_focus():
		return
	var scroll := get_v_scroll_bar()
	if event.is_action_pressed("ui_down", true):
		scroll_vertical += 32
	elif event.is_action_pressed("ui_up", true):
		scroll_vertical -= 32
	elif event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_PAGEDOWN: scroll_vertical += maxi(32, int(scroll.page) - 32)
			KEY_PAGEUP: scroll_vertical -= maxi(32, int(scroll.page) - 32)
			KEY_HOME: scroll_vertical = 0
			KEY_END: scroll_vertical = ceili(scroll.max_value - scroll.page)
			_: return
	else:
		return
	accept_event()


func _draw() -> void:
	if has_focus():
		draw_rect(Rect2(Vector2.ONE, size - Vector2.ONE * 2), Tokens.FOCUS, false, 2.0)
