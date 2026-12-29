extends Control
## Read-only view of the information disclosed by the exploration HUD.

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var close_button: Button
var _card: PanelContainer
var _scroll: ScrollContainer
var _controls: Label


func configure(region: String, objective: String, instruction: String) -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Tokens.SCRIM
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_card = Parts.panel(&"HorizonPaper")
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_card)
	var column := VBoxContainer.new()
	_card.add_child(column)
	column.add_child(Parts.label("探索の詳細", &"HorizonSection"))

	_scroll = ScrollContainer.new()
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.accessibility_name = "探索の案内"
	_scroll.get_v_scroll_bar().focus_mode = Control.FOCUS_NONE
	column.add_child(_scroll)
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override(&"separation", 10)
	_scroll.add_child(body)
	body.add_child(Parts.label("現在地", &"HorizonSection"))
	body.add_child(Parts.label(region, &"", true))
	if not objective.is_empty():
		body.add_child(Parts.label("現在の目的", &"HorizonSection"))
		body.add_child(Parts.label(objective, &"", true))
	if not instruction.is_empty():
		body.add_child(Parts.label(instruction, &"", true))
	body.add_child(Parts.label("操作", &"HorizonSection"))
	_controls = Parts.label("", &"", true)
	body.add_child(_controls)

	close_button = Parts.button("閉じる", true)
	close_button.custom_minimum_size.y = 44
	close_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	column.add_child(close_button)
	resized.connect(_fit)
	_fit()


func show_controls(controls: String) -> void:
	_controls.text = controls


func scroll_input(event: InputEvent) -> bool:
	var direction := int(event.is_action_pressed(&"ui_down", true)) - int(event.is_action_pressed(&"ui_up", true))
	if direction == 0:
		return false
	_scroll.scroll_vertical += direction * 42
	return true


func _fit() -> void:
	_card.custom_minimum_size.x = clampf(size.x - 32.0, 1.0, 560.0)
	_scroll.custom_minimum_size.y = clampf(size.y - 148.0, 1.0, 320.0)
