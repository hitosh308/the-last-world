extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Layout := preload("res://src/view/vsl/ui/start_save/layout.gd")

var save: Button
var load_game: Button
var back: Button
var active: GridContainer
var standby: GridContainer
var auto_status: Label


func build(party: Dictionary) -> void:
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	page.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	var heading := Layout.heading("メインメニュー", &"HorizonTitle")
	heading.size_flags_horizontal = SIZE_EXPAND_FILL
	header.add_child(heading)
	back = Parts.button("戻る")
	header.add_child(back)
	body.add_child(Layout.rule())

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	var actions := VBoxContainer.new()
	actions.custom_minimum_size.x = 168
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = 17
	actions.add_theme_constant_override("separation", 8)
	columns.add_child(actions)
	for text: String in ["ステータス", "装備", "リンクス", "アーツ"]:
		var button := _nav_button(text)
		button.disabled = true
		actions.add_child(button)
	actions.add_child(Layout.rule())
	save = _nav_button("セーブ")
	load_game = _nav_button("ロード")
	actions.add_child(save)
	actions.add_child(load_game)
	columns.add_child(Layout.rule(true))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 83
	columns.add_child(scroll)
	var groups := VBoxContainer.new()
	groups.size_flags_horizontal = SIZE_EXPAND_FILL
	groups.add_theme_constant_override("separation", 10)
	scroll.add_child(groups)
	active = _group(groups, "アクティブ  %d / 4" % party["active"].size(), party["active"], false)
	standby = _group(groups, "スタンバイ  %d人" % party["standby"].size(), party["standby"], true)

	auto_status = Parts.label("", &"HorizonMuted", true)
	body.add_child(Layout.rule())
	body.add_child(auto_status)


func set_autosave(state: Dictionary) -> void:
	auto_status.text = "オートセーブ  %s" % Layout.auto_text(state)
	auto_status.theme_type_variation = Layout.auto_style(state)


static func _nav_button(text: String) -> Button:
	var button := Parts.button(text)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.focus_entered.connect(func() -> void: button.theme_type_variation = &"HorizonPrimary")
	button.focus_exited.connect(func() -> void: button.theme_type_variation = &"")
	return button


func _group(parent: VBoxContainer, title: String, members: Array, compact: bool) -> GridContainer:
	parent.add_child(Layout.heading(title))
	parent.add_child(Layout.rule())
	var grid := GridContainer.new()
	grid.columns = 2 if members.size() > 1 else 1
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	parent.add_child(grid)
	if members.is_empty():
		parent.add_child(Parts.label("同行者はいません", &"HorizonMuted"))
	for member: Dictionary in members:
		grid.add_child(_pair(member, compact))
	return grid


static func _pair(member: Dictionary, compact: bool) -> PanelContainer:
	var card := Parts.panel(&"HorizonStandby" if compact else &"")
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 5)
	card.add_child(content)
	var heading := HBoxContainer.new()
	heading.add_child(Parts.label("%s  ＆  %s" % [member["name"], member["lynx_name"]],
		&"HorizonMuted" if compact else &"HorizonSection", true))
	var level := Parts.label("Lv. %d" % member["level"], &"HorizonMuted")
	heading.add_child(level)
	content.add_child(heading)
	if not compact:
		var job := str(member["job_name"]) if member["job_name"] != null else "なし"
		content.add_child(Parts.label("ジョブ  %s" % job, &"HorizonMuted", true))
	for i in 2:
		var key: String = ["hp", "ap"][i]
		var gauge := Parts.gauge(i as Parts.GaugeKind, member[key], member["stats"]["max_" + key])
		gauge.track.custom_minimum_size.y = 7 if compact else 10
		content.add_child(gauge)
	return card
