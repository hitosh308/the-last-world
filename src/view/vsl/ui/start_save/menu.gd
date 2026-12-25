extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")

var save: Button
var load_game: Button
var back: Button
var active: GridContainer
var standby: GridContainer


func build(party: Dictionary) -> void:
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	page.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(Parts.label("メインメニュー", &"HorizonTitle", true))
	back = Parts.button("戻る")
	header.add_child(back)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	var actions := VBoxContainer.new()
	actions.custom_minimum_size.x = 200
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = 22
	columns.add_child(actions)
	save = Parts.button("セーブ", true)
	load_game = Parts.button("ロード")
	actions.add_child(save)
	actions.add_child(load_game)
	for text: String in ["ステータス", "装備", "リンクス", "アーツ"]:
		var button := Parts.button(text)
		button.disabled = true
		actions.add_child(button)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 78
	columns.add_child(scroll)
	var groups := VBoxContainer.new()
	groups.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.add_child(groups)
	active = _group(groups, "アクティブ", party["active"], false)
	standby = _group(groups, "スタンバイ", party["standby"], true)


func _group(parent: VBoxContainer, title: String, members: Array, compact: bool) -> GridContainer:
	parent.add_child(Parts.label(title, &"HorizonSection"))
	var grid := GridContainer.new()
	grid.columns = 2 if members.size() > 1 and not compact else 1
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	parent.add_child(grid)
	if members.is_empty():
		parent.add_child(Parts.label("該当する同行者はいません", &"HorizonMuted"))
	for member: Dictionary in members:
		var gauges: Array[Vector2i] = [
			Vector2i(member["hp"], member["stats"]["max_hp"]),
			Vector2i(member["ap"], member["stats"]["max_ap"]),
			Vector2i(member["link_gauge"], member["link_gauge_max"]),
		]
		var job := str(member["job_name"]) if member["job_name"] != null else "なし"
		if compact:
			var row := Parts.panel(&"HorizonStandby")
			row.add_child(Parts.label("%s   Lv %d   ·   %s   ·   %s   ·   HP %d/%d   AP %d/%d" % [
				member["name"], member["level"], member["lynx_name"], job,
				gauges[0].x, gauges[0].y, gauges[1].x, gauges[1].y], &"HorizonMuted", true))
			grid.add_child(row)
			continue
		var card := Parts.pair_card(member["name"], member["lynx_name"], job, gauges,
			"Lv %d" % member["level"], false)
		card.size_flags_horizontal = SIZE_EXPAND_FILL
		grid.add_child(card)
	return grid
