extends Control

signal level_changed(channel: String, level: int)
signal closed

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Layout := preload("res://src/view/vsl/ui/start_save/layout.gd")
const LABELS := {"music": "BGM", "effects": "効果音"}
const VOLUME_STEP := 10

var initial_focus: Button
var _status: Label
var _levels: Dictionary


func build(levels: Dictionary) -> void:
	_levels = levels.duplicate()
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	page.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var heading := Layout.heading("設定", &"HorizonTitle")
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(heading)
	var back := Parts.button("戻る")
	back.name = "SettingsBack"
	back.pressed.connect(closed.emit)
	header.add_child(back)
	body.add_child(Layout.rule())

	var columns := HBoxContainer.new()
	body.add_child(columns)
	var category := Layout.heading("音量")
	category.custom_minimum_size.x = 160
	columns.add_child(category)
	columns.add_child(Layout.rule(true))
	var options := VBoxContainer.new()
	options.size_flags_horizontal = SIZE_EXPAND_FILL
	columns.add_child(options)
	for channel: String in LABELS:
		_build_level(options, channel, LABELS[channel])
	_status = Parts.label("", &"HorizonMuted", true)
	options.add_child(_status)


func _build_level(parent: Container, channel: String, caption: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var title := Layout.heading(caption)
	title.size_flags_horizontal = SIZE_EXPAND_FILL
	row.add_child(title)
	var quieter := Parts.button(caption + "を下げる")
	quieter.name = channel.capitalize() + "Down"
	row.add_child(quieter)
	var value := Parts.label("", &"HorizonValue")
	value.name = channel.capitalize() + "Volume"
	value.custom_minimum_size.x = 84
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(value)
	var louder := Parts.button(caption + "を上げる")
	louder.name = channel.capitalize() + "Up"
	row.add_child(louder)
	var redraw := func() -> void: value.text = "%d%%" % _levels[channel]
	redraw.call()
	for button: Button in [quieter, louder]:
		var change := -VOLUME_STEP if button == quieter else VOLUME_STEP
		button.pressed.connect(func() -> void:
			var next := clampi(_levels[channel] + change, 0, 100)
			if next != _levels[channel]:
				_levels[channel] = next
				redraw.call()
				level_changed.emit(channel, next))
	if initial_focus == null:
		initial_focus = quieter


func show_saved(saved: bool) -> void:
	_status.text = "設定を保存しました。" if saved else "この起動中は反映されます。設定を保存できませんでした。"
