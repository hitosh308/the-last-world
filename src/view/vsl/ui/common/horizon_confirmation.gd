extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

signal decided(accepted: bool)

var cancel_button: Button
var confirm_button: Button


func configure(heading: String, description: String, confirm_label: String = "確認",
		warning := false) -> void:
	assert(cancel_button == null)
	var backdrop := ColorRect.new()
	backdrop.color = Tokens.SCRIM
	backdrop.mouse_filter = MOUSE_FILTER_STOP
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var center := CenterContainer.new()
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var card := Parts.panel(&"HorizonPaper")
	card.custom_minimum_size.x = 520
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)
	var content := VBoxContainer.new()
	card.add_child(content)
	content.add_child(Parts.label(heading, &"HorizonSection", true))
	if warning:
		content.add_child(Parts.message(description, true))
	else:
		content.add_child(Parts.label(description, &"", true))
	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(actions)
	cancel_button = Parts.button("取消")
	confirm_button = Parts.button(confirm_label, true)
	actions.add_child(cancel_button)
	actions.add_child(confirm_button)
	cancel_button.pressed.connect(_decide.bind(false))
	confirm_button.pressed.connect(_decide.bind(true))


func _decide(accepted: bool) -> void:
	if confirm_button.disabled:
		return
	cancel_button.disabled = true
	confirm_button.disabled = true
	decided.emit(accepted)
