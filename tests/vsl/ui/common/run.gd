extends SceneTree

const Demo := preload("res://scenes/vsl/ui/common/horizon_demo.tscn")
const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Personal := preload("res://src/view/vsl/ui/common/horizon_personal_shell.gd")
const Confirmation := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")

var _viewport: SubViewport
var _demo: Control
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(1120, 704)
	root.add_child(_viewport)
	_demo = Demo.instantiate()
	_viewport.add_child(_demo)
	await _layout()
	_check_components()
	await _check_sizes_and_roster()
	await _check_personal()
	await _check_modal_and_input()
	await _check_removed_focus_target()
	await _check_notifications()
	print("UI-IMP-01: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _check_components() -> void:
	var theme := Tokens.shared()
	_check(theme == Tokens.shared() and theme != Tokens.shared(true), "cached normal and compact themes")
	_check(theme.default_font.has_char("界".unicode_at(0)), "packaged font covers Japanese")
	_check(theme.default_font.has_char("→".unicode_at(0)), "packaged font covers numeric arrow")
	_check(theme.get_stylebox(&"pressed", &"HorizonTab") != theme.get_stylebox(&"normal", &"HorizonTab"),
		"selected tab has its own style")
	_check(theme.get_stylebox(&"focus", &"Button").get_border_width(SIDE_TOP) == 3, "visible focus outline")
	var normal := Parts.row("通常")
	var selected := Parts.row("選択", true)
	var disabled := Parts.row("条件未達", false, false)
	_check(not normal.button_pressed and selected.button_pressed and disabled.disabled, "row states")
	_check(disabled.tooltip_text == "条件未達", "disabled reason survives")
	normal.free()
	selected.free()
	disabled.free()
	var warning := Parts.message("長い注意事項", true)
	_check(warning.get_child(0).text.begins_with("警告") and warning.theme_type_variation == &"HorizonWarning",
		"warning includes text and visual state")
	var error := Parts.message("選択できません")
	_check(error.get_child(0).text.begins_with("エラー"), "error includes state text")
	warning.free()
	error.free()

	var gauge := Parts.gauge(Parts.GaugeKind.HP, 99, 50)
	_check(gauge.track.value == 50 and gauge.value_label.text == "99 / 50", "gauge clamps only the drawing")
	gauge.set_value(-4, 50)
	_check(gauge.track.value == 0, "negative gauge drawing is empty")
	gauge.set_value(0, 0)
	_check(gauge.track.value == 0 and gauge.value_label.text == "0 / —", "missing gauge maximum")
	gauge.free()
	var comparison := Parts.comparison("負の差分", 9_999_999_999, -1_000_000)
	_check(comparison.get_child(1).text == "9999999999  →  -1000000  ↓", "signed wide comparison")
	comparison.free()


func _check_sizes_and_roster() -> void:
	for extent in [Vector2i(1920, 1080), Vector2i(1120, 704), Vector2i(1024, 768)]:
		_viewport.size = extent
		await _layout()
		_check(_demo.overview.size.is_equal_approx(Vector2(extent)), "%s fills the viewport" % extent)
		_check(_demo.confirmation_button.get_global_rect().end.x <= extent.x, "%s fits the actions" % extent)
		for count in range(1, 5):
			await _click(_demo.count_buttons[count - 1])
			_check(_demo.cards.get_child_count() == count, "%s displays %d people" % [extent, count])
			_check(_demo.standby_button.is_visible_in_tree(), "%s keeps standby with %d people" % [extent, count])
			var first: Button = _demo.cards.get_child(0)
			var margin: Control = first.get_child(0)
			_check(first.size.y >= margin.get_combined_minimum_size().y and first.get_global_rect().end.x <= extent.x,
				"%s fits the first card and its text at %d people" % [extent, count])
	_viewport.size = Vector2i(1120, 704)
	await _layout()


func _check_personal() -> void:
	var pair: Button = _demo.cards.get_child(0)
	await _click(pair)
	var personal := _demo.navigation.top() as Personal
	_check(personal != null, "right pair card opens personal shell")
	if personal == null:
		return
	_check(personal.person_id == &"asagi" and personal.selected_tab == &"status"
		and personal.origin_id == &"pair_card", "right card enters status for the person")
	var status_slot := personal.tab_slot(&"status")
	var scroll := status_slot.get_parent() as ScrollContainer
	_check(scroll.get_v_scroll_bar().max_value > scroll.size.y, "long Japanese causes vertical scrolling")
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.position = scroll.get_global_rect().get_center()
	_viewport.push_input(wheel, true)
	wheel = wheel.duplicate()
	wheel.pressed = false
	_viewport.push_input(wheel, true)
	await _layout()
	_check(scroll.scroll_vertical > 0, "mouse wheel scrolls the body")
	await _click(personal.tab_button(&"arts"))
	_check(personal.selected_tab == &"arts" and personal.person_id == &"asagi", "tab preserves the person")
	await _click(personal.header_actions.get_child(-1))
	_check(personal.selected_tab == &"arts" and personal.person_id == &"minato", "person change preserves tab")
	await _key(KEY_ESCAPE)
	_check(_demo.navigation.top() == _demo.overview and _viewport.gui_get_focus_owner() == pair,
		"cancel restores the right card")

	var equipment: Button = _demo.function_buttons[1]
	await _click(equipment)
	_check(_demo.navigation.depth() == 2 and not _demo.navigation.top() is Personal, "left function opens picker")
	await _key(KEY_ESCAPE)
	_check(_viewport.gui_get_focus_owner() == equipment, "picker cancellation restores left function")
	await _key(KEY_ENTER)
	await _key(KEY_ENTER)
	personal = _demo.navigation.top() as Personal
	_check(personal != null and personal.selected_tab == &"equipment" and personal.person_id == &"asagi"
		and personal.origin_id == &"function_menu", "left route opens chosen person on requested tab by keyboard")
	await _key(KEY_ESCAPE)
	_check(_viewport.gui_get_focus_owner() == equipment, "return restores left function")
	var overview_scroll := _demo.overview.get_child(0).get_child(1) as ScrollContainer
	overview_scroll.ensure_control_visible(_demo.standby_button)
	await _layout()
	await _click(_demo.standby_button)
	personal = _demo.navigation.top() as Personal
	_check(personal != null and personal.person_id == &"chikage", "standby is a valid person")
	await _key(KEY_ESCAPE)


func _check_modal_and_input() -> void:
	var underlying: Button = _demo.count_buttons[0]
	var selected: Button = _demo.count_buttons[3]
	_check(selected.button_pressed, "four members selected before modal")
	await _click(_demo.confirmation_button)
	var modal := _demo.navigation.top() as Confirmation
	_check(modal != null and _viewport.gui_get_focus_owner() == modal.cancel_button, "modal defaults to cancel")
	if modal == null:
		return
	_check(_demo.overview.is_visible_in_tree() and not _demo.overview.can_process(), "modal suspends visible route")
	await _click(underlying)
	_check(_demo.navigation.top() == modal and selected.button_pressed, "modal blocks mouse behind it")
	await _key(KEY_TAB, true)
	_check(_viewport.gui_get_focus_owner() == modal.confirm_button, "Shift+Tab stays inside modal")
	await _key(KEY_TAB)
	_check(_viewport.gui_get_focus_owner() == modal.cancel_button, "Tab wraps inside modal")
	await _key(KEY_RIGHT)
	_check(_viewport.gui_get_focus_owner() == modal.confirm_button, "arrow focus stays inside modal")
	await _key(KEY_ENTER)
	_check(_demo.result_label.text == "変更を確認しました。" and _viewport.gui_get_focus_owner() == _demo.confirmation_button,
		"keyboard confirmation closes once and restores exact focus")

	Input.action_press(&"ui_accept")
	await _click(_demo.confirmation_button)
	modal = _demo.navigation.top() as Confirmation
	_check(_demo.navigation.consume_input(_action(&"ui_accept", true)), "held accept cannot cross a transition")
	Input.action_release(&"ui_accept")
	_check(_demo.navigation.consume_input(_action(&"ui_accept", false)), "release of held accept is consumed")
	_check(not _demo.navigation.consume_input(_action(&"ui_accept", true)), "fresh accept can reach GUI")
	var double_click := InputEventMouseButton.new()
	double_click.button_index = MOUSE_BUTTON_LEFT
	double_click.pressed = true
	double_click.double_click = true
	_check(_demo.navigation.consume_input(double_click), "double click cannot re-trigger the new route")
	double_click.pressed = false
	double_click.double_click = false
	_check(_demo.navigation.consume_input(double_click), "double click release is consumed too")
	await _key(KEY_ESCAPE)
	_check(_demo.result_label.text == "変更を取り消しました。" and _demo.navigation.depth() == 1,
		"Escape only cancels the top modal")


func _check_removed_focus_target() -> void:
	var nav: Control = _demo.navigation
	for queued in [false, true]:
		var page := Parts.panel()
		var buttons := VBoxContainer.new()
		page.add_child(buttons)
		var original := Parts.button("元の項目")
		buttons.add_child(original)
		var fallback := Parts.button("次の有効な項目")
		buttons.add_child(fallback)
		nav.push(page, original)
		nav.push(Parts.panel(), null, true)
		if queued:
			original.queue_free()
		else:
			original.free()
		nav.pop()
		_check(nav.top() == page and _viewport.gui_get_focus_owner() == fallback,
			"return falls back when both entry refs disappear (deferred=%s)" % queued)
		nav.pop()
		await _layout()

func _check_notifications() -> void:
	var nav: Control = _demo.navigation
	var current: Control = nav.top()
	var older: int = nav.expect_notice(current, &"data")
	var latest: int = nav.expect_notice(current, &"data")
	var separate: int = nav.expect_notice(current, &"message")
	_check(not nav.consume_notice(current, &"data", older), "replacement invalidates earlier reply")
	_check(nav.consume_notice(current, &"data", latest) and not nav.consume_notice(current, &"data", latest),
		"reply is accepted exactly once")
	_check(nav.consume_notice(current, &"message", separate), "channels are independent")
	older = nav.expect_notice(current, &"data")
	await _click(_demo.confirmation_button)
	_check(nav.expect_notice(current, &"data") == 0, "covered route cannot register a reply")
	await _key(KEY_ESCAPE)
	_check(not nav.consume_notice(current, &"data", older), "re-exposed route rejects its old reply")
	var external := Button.new()
	external.text = "Owner"
	external.position = Vector2(990, 640)
	_viewport.add_child(external)
	external.grab_focus()
	var added := Parts.panel()
	nav.push(added)
	var pending: int = nav.expect_notice(added, &"data")
	nav.close_all()
	_check(not nav.consume_notice(added, &"data", pending) and nav.top() == null, "preemption drops routes and replies")
	_check(_viewport.gui_get_focus_owner() == null, "preemption never restores focus to a closed layer")
	external.grab_focus()
	nav.push(Parts.panel())
	nav.pop()
	_check(_viewport.gui_get_focus_owner() == external, "leaving UI restores the external owner focus")
	await _layout()


func _click(control: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = control.get_global_rect().get_center()
	_viewport.push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = control.get_global_rect().get_center()
	click.pressed = true
	_viewport.push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	_viewport.push_input(click, true)
	await _layout()


func _key(code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.shift_pressed = shift
	event.pressed = true
	_viewport.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	_viewport.push_input(event, true)
	await _layout()


func _action(action: StringName, pressed: bool) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = pressed
	return event


func _layout() -> void:
	await process_frame
	await process_frame
	await process_frame


func _check(ok: bool, detail: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: ", detail)
