extends Node
## Presents N01 before the new Astera run hands input over to the laboratory.

signal finished

const Surface := preload("res://src/view/vsl/ui/dialogue/presentation.gd")
const PAGES := [
	"地球から、月へ。人は、かつて見上げるだけだった空に、暮らしの道を伸ばしてきた。",
	"そんな時代、人のそばには、リンクスと呼ばれる相棒AIがいる。仕事を手伝い、知恵を貸し、ときには冗談を交わす。",
	"地球の海沿いの町、アステラ。そこに、二人で月へ行くことを夢見る兄妹がいた。",
]
const PAGE_START := [0.0, 7.0, 17.0]
const FADE_SECONDS := 0.65

var _surface: Surface
var _backdrop: Backdrop
var _fade: ColorRect
var _input_released: Callable
var _seconds := 0.0
var _page := 0
var _focused := true
var _accepting := false
var _closing := false


func start(surface: Surface, projection: Texture2D, input_released: Callable) -> bool:
	if not surface.claim(get_instance_id()):
		return false
	_surface = surface
	_input_released = input_released
	_backdrop = Backdrop.new()
	_backdrop.projection = projection
	_add_overlay(_backdrop)
	_surface.move_child(_backdrop, 0)
	_fade = ColorRect.new()
	_fade.color = Color(0, 0, 0, 0)
	_add_overlay(_fade)
	_surface.action_requested.connect(_on_action)
	_show_page(0)
	return true


func _add_overlay(control: Control) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_surface.add_child(control)
	control.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _process(delta: float) -> void:
	if _surface == null or not _focused or not _surface.is_visible_in_tree():
		return
	if _closing:
		_fade.color.a = minf(1.0, _fade.color.a + delta / FADE_SECONDS)
		if _fade.color.a >= 1.0:
			_finish()
		return
	_seconds += delta
	if _page + 1 < PAGES.size() and _seconds >= PAGE_START[_page + 1]:
		_show_page(_page + 1)
	elif not _accepting and _input_released.call():
		_accepting = true
		_surface.dialogue.advance.disabled = false
	_backdrop.projection_visible = _page == 1 and _seconds < PAGE_START[1] + 3.0


func _show_page(index: int) -> void:
	_page = index
	_backdrop.page = index
	_wait_for_release()
	_surface.dialogue.show_page("", PAGES[index], null, index == PAGES.size() - 1, false)


func _wait_for_release() -> void:
	_accepting = false
	_surface.discard_pending_action()
	_surface.dialogue.advance.disabled = true


func _on_action(action: String) -> void:
	if action != "ui_accept" or not _accepting or not _focused:
		return
	if _page + 1 < PAGES.size():
		_seconds = PAGE_START[_page + 1]
		_show_page(_page + 1)
	else:
		_closing = true
		_wait_for_release()


func _finish() -> void:
	set_process(false)
	_surface.action_requested.disconnect(_on_action)
	_surface.dialogue.advance.disabled = false
	_backdrop.queue_free()
	_fade.queue_free()
	_surface.release(get_instance_id())
	finished.emit()


func _notification(what: int) -> void:
	if _surface == null:
		return
	match what:
		NOTIFICATION_WM_WINDOW_FOCUS_OUT, NOTIFICATION_APPLICATION_FOCUS_OUT:
			_focused = false
			_wait_for_release()
		NOTIFICATION_WM_WINDOW_FOCUS_IN, NOTIFICATION_APPLICATION_FOCUS_IN:
			_focused = true
			_wait_for_release()


class Backdrop extends Control:
	const STARS := [
		Vector2(0.12, 0.19), Vector2(0.23, 0.15), Vector2(0.33, 0.14), Vector2(0.4, 0.26),
		Vector2(0.63, 0.11), Vector2(0.74, 0.23), Vector2(0.88, 0.18), Vector2(0.91, 0.43),
		Vector2(0.1, 0.47), Vector2(0.28, 0.47), Vector2(0.64, 0.46), Vector2(0.79, 0.52),
	]

	var projection: Texture2D
	var page := 0:
		set(value):
			page = value
			queue_redraw()
	var projection_visible := false:
		set(value):
			if projection_visible != value:
				projection_visible = value
				queue_redraw()

	func _ready() -> void:
		texture_filter = TEXTURE_FILTER_NEAREST
		resized.connect(queue_redraw)

	func _draw() -> void:
		draw_rect(Rect2(Vector2.ZERO, size), Color("#0a1322"))
		for point: Vector2 in STARS:
			draw_circle(point * size, 1.5, Color("#93acc8"), true, -1.0, true)
		var scale_factor := minf(size.x, size.y)
		if page == 0:
			var earth := size * Vector2(0.29, 0.36)
			var moon := size * Vector2(0.71, 0.25)
			draw_line(earth, moon, Color("#819db8"), 1.5, true)
			draw_circle(earth, scale_factor * 0.064, Color("#356482"), true, -1.0, true)
			draw_circle(moon, scale_factor * 0.027, Color("#a5b1bf"), true, -1.0, true)
		elif projection_visible and projection != null:
			var center := size * Vector2(0.5, 0.33)
			var extent := Vector2.ONE * scale_factor * 0.20
			draw_arc(center, extent.x * 0.6, 0.0, TAU, 48, Color("#5588a5"), 1.0, true)
			draw_texture_rect(projection, Rect2(center - extent / 2.0, extent), false,
				Color(0.64, 0.87, 1.0, 0.66))
