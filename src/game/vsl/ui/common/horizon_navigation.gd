extends Control
## The owning scene calls consume_input() before forwarding input to other listeners.

signal depth_changed(depth: int)
signal route_closed(view: Control, reason: StringName)

const GUARDED_ACTIONS := [&"ui_accept", &"ui_cancel", &"ui_focus_next", &"ui_focus_prev",
	&"ui_left", &"ui_right", &"ui_up", &"ui_down"]
const DIRECTIONS := {&"ui_left": SIDE_LEFT, &"ui_right": SIDE_RIGHT,
	&"ui_up": SIDE_TOP, &"ui_down": SIDE_BOTTOM}
const POINTER_BUTTONS := [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT, MOUSE_BUTTON_MIDDLE]


class Route extends RefCounted:
	var layer: Control
	var view: Control
	var initial_focus: WeakRef
	var return_focus: WeakRef
	var modal: bool
	var cancel_allowed: bool


var _routes: Array[Route] = []
var _blocked_actions: Dictionary[StringName, bool] = {}
var _blocked_buttons: Dictionary[int, bool] = {}
var _notices: Dictionary[StringName, int] = {}
var _next_notice := 0


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE


func _exit_tree() -> void:
	_notices.clear()


func depth() -> int:
	return _routes.size()


func top() -> Control:
	return _routes.back().view if not _routes.is_empty() else null


## Takes ownership of a detached scene/control. Set the initial focus after building its children.
func push(view: Control, initial_focus: Control = null, modal := false, cancel_allowed := true,
		return_focus: Control = null) -> bool:
	if not is_inside_tree() or not is_instance_valid(view) or view.get_parent() != null:
		return false
	var route := Route.new()
	route.view = view
	route.initial_focus = weakref(initial_focus)
	var entry := return_focus if return_focus != null else get_viewport().gui_get_focus_owner()
	route.return_focus = weakref(entry)
	route.modal = modal
	route.cancel_allowed = cancel_allowed
	route.layer = Control.new()
	route.layer.mouse_filter = MOUSE_FILTER_STOP
	route.layer.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_routes.append(route)
	_prepare_transition()
	add_child(route.layer)
	route.layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_update_layers()
	_restore_focus(route, initial_focus)
	depth_changed.emit(depth())
	return true


## Returning to a covered screen restores the exact focus if it is still available.
func pop(reason: StringName = &"closed") -> bool:
	if _routes.is_empty():
		return false
	var route: Route = _routes.pop_back()
	_prepare_transition()
	_deactivate(route)
	_update_layers()
	if _routes.is_empty():
		_restore_external_focus(_focus_target(route.return_focus))
	else:
		_restore_focus(_routes.back(), _focus_target(route.return_focus))
	depth_changed.emit(depth())
	route_closed.emit(route.view, reason)
	return true


## Preemption drops every UI route and invalidates all pending view notifications.
func close_all(reason: StringName = &"preempted") -> void:
	if _routes.is_empty():
		return
	var closed := _routes.duplicate()
	_routes.clear()
	_prepare_transition()
	for route: Route in closed:
		_deactivate(route)
	_restore_external_focus(_focus_target(closed.front().return_focus))
	depth_changed.emit(0)
	closed.reverse()
	for route: Route in closed:
		route_closed.emit(route.view, reason)


func request_cancel() -> bool:
	return not _routes.is_empty() and _routes.back().cancel_allowed and pop(&"cancelled")


## The owner may wait for these controls to be released before resuming its own input.
func input_is_released() -> bool:
	for action in GUARDED_ACTIONS:
		if Input.is_action_pressed(action, true):
			return false
	for button in POINTER_BUTTONS:
		if Input.is_mouse_button_pressed(button):
			return false
	return true


## Return true to stop this event before GUI dispatch. First presses still reach the active GUI.
func consume_input(event: InputEvent) -> bool:
	if _routes.is_empty():
		return false
	if event is InputEventMouseButton:
		var button: int = event.button_index
		if event.double_click:
			_blocked_buttons[button] = true
			return true
		if _blocked_buttons.has(button):
			if event.is_released():
				_blocked_buttons.erase(button)
			return true
	# A modifier may be released before the blocked key. Clear every released mapping.
	var released := false
	for action in _blocked_actions.keys():
		if event.is_action_released(action) and not Input.is_action_pressed(action, true):
			_blocked_actions.erase(action)
			released = true
	if released:
		return true
	for action in GUARDED_ACTIONS:
		if not event.is_action(action, true):
			continue
		if _blocked_actions.has(action):
			return true
		if action == &"ui_cancel":
			if event.is_action_pressed(action, false, true):
				request_cancel()
			return true
		if action == &"ui_accept":
			return event.is_echo() or not _can_focus(get_viewport().gui_get_focus_owner(), top())
		if event.is_action_pressed(action, true, true):
			_move_focus(action)
		return true
	return false


## Each channel holds one pending reply for the current activation of the top view.
func expect_notice(view: Variant, channel: StringName) -> int:
	if not _accepts_notices(view):
		return 0
	_next_notice += 1
	_notices[channel] = _next_notice
	return _next_notice


## A reply can still hold a freed Object. Validate it before any typed call.
func consume_notice(view: Variant, channel: StringName, ticket: int) -> bool:
	if ticket <= 0 or _notices.get(channel, 0) != ticket or not _accepts_notices(view):
		return false
	_notices.erase(channel)
	return true


func _accepts_notices(view: Variant) -> bool:
	if not is_instance_valid(view) or _routes.is_empty() or view != _routes.back().view:
		return false
	if not view.is_inside_tree() or view.get_parent() != _routes.back().layer:
		return false
	var node: Node = view
	while node != null:
		if node.is_queued_for_deletion():
			return false
		node = node.get_parent()
	return true


func _prepare_transition() -> void:
	_notices.clear()
	_blocked_actions.clear()
	_blocked_buttons.clear()
	for action in GUARDED_ACTIONS:
		if Input.is_action_pressed(action, true):
			_blocked_actions[action] = true
	for button in POINTER_BUTTONS:
		if Input.is_mouse_button_pressed(button):
			_blocked_buttons[button] = true
	var focused := get_viewport().gui_get_focus_owner()
	if is_instance_valid(focused):
		focused.release_focus()


func _deactivate(route: Route) -> void:
	route.layer.hide()
	route.layer.process_mode = Node.PROCESS_MODE_DISABLED
	route.layer.queue_free()


func _update_layers() -> void:
	var visible_below := true
	for index in range(_routes.size() - 1, -1, -1):
		var route := _routes[index]
		var active := index == _routes.size() - 1
		route.layer.visible = visible_below
		route.layer.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
		route.layer.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_INHERITED if active else Control.MOUSE_BEHAVIOR_DISABLED
		route.layer.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED if active else Control.FOCUS_BEHAVIOR_DISABLED
		visible_below = visible_below and route.modal


func _restore_external_focus(candidate: Control) -> void:
	if _can_focus(candidate):
		candidate.grab_focus()


func _restore_focus(route: Route, candidate: Control) -> void:
	if _can_focus(candidate, route.view):
		candidate.grab_focus()
		return
	var initial := _focus_target(route.initial_focus)
	if _can_focus(initial, route.view):
		initial.grab_focus()
		return
	var controls: Array[Control] = []
	_collect_focusable(route.view, controls)
	if not controls.is_empty():
		controls.front().grab_focus()


func _move_focus(action: StringName) -> void:
	var focused := get_viewport().gui_get_focus_owner()
	var route: Route = _routes.back()
	if not _can_focus(focused, route.view):
		_restore_focus(route, _focus_target(route.initial_focus))
		return
	if DIRECTIONS.has(action):
		var neighbor := focused.find_valid_focus_neighbor(DIRECTIONS[action])
		if _can_focus(neighbor, route.view):
			neighbor.grab_focus()
		return
	var controls: Array[Control] = []
	_collect_focusable(route.view, controls)
	if controls.is_empty():
		return
	var step := 1 if action == &"ui_focus_next" else -1
	controls[posmod(controls.find(focused) + step, controls.size())].grab_focus()


func _collect_focusable(node: Node, controls: Array[Control]) -> void:
	if node is Control and _can_focus(node):
		controls.append(node)
	for child in node.get_children():
		_collect_focusable(child, controls)


func _focus_target(reference: WeakRef) -> Control:
	return reference.get_ref() as Control if reference != null else null


func _can_focus(control: Control, scope: Control = null) -> bool:
	return is_instance_valid(control) and not control.is_queued_for_deletion() \
		and control.is_visible_in_tree() and control.can_process() \
		and (scope == null or control == scope or scope.is_ancestor_of(control)) \
		and control.get_focus_mode_with_override() == Control.FOCUS_ALL \
		and (not control is BaseButton or not (control as BaseButton).disabled)
