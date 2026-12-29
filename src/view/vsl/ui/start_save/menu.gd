extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Layout := preload("res://src/view/vsl/ui/start_save/layout.gd")
const KAI_ART := "res://assets/vsl/astera/portrait/kai_neutral.png"
const LUX_ART := "res://assets/vsl/astera/actor/lux.png"

var save: Button
var load_game: Button
var settings: Button
var back: Button
var growth_entries: Array[Button] = []
var active: GridContainer
var standby: GridContainer
var auto_status: Label
var _groups: VBoxContainer


func build(party: Dictionary, growth_enabled := false, settings_enabled := false) -> void:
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
	header.add_child(Layout.chart_mark())
	back = Parts.button("戻る")
	header.add_child(back)
	body.add_child(Layout.rule())

	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	var actions := VBoxContainer.new()
	actions.custom_minimum_size.x = 168
	actions.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.size_flags_stretch_ratio = 22
	actions.add_theme_constant_override("separation", 8)
	columns.add_child(actions)
	for text: String in ["ステータス", "装備", "リンクス", "アーツ"]:
		var button := Parts.nav_button(text)
		button.disabled = not growth_enabled
		growth_entries.append(button)
		actions.add_child(button)
	actions.add_child(Layout.rule())
	save = Parts.nav_button("セーブ")
	load_game = Parts.nav_button("ロード")
	actions.add_child(save)
	actions.add_child(load_game)
	if settings_enabled:
		settings = Parts.nav_button("設定")
		actions.add_child(settings)
	columns.add_child(Layout.rule(true))

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = SIZE_EXPAND_FILL
	scroll.size_flags_stretch_ratio = 78
	columns.add_child(scroll)
	_groups = VBoxContainer.new()
	_groups.size_flags_horizontal = SIZE_EXPAND_FILL
	_groups.add_theme_constant_override("separation", 10)
	scroll.add_child(_groups)
	set_party(party)

	auto_status = Parts.label("", &"HorizonMuted", true)
	body.add_child(Layout.rule())
	body.add_child(auto_status)


func set_party(party: Dictionary) -> void:
	for item: Node in _groups.get_children():
		_groups.remove_child(item)
		item.queue_free()
	active = _group(_groups, "アクティブ  %d / 4" % party["active"].size(), party["active"], false)
	standby = _group(_groups, "スタンバイ  %d人" % party["standby"].size(), party["standby"], true)


func set_autosave(state: Dictionary) -> void:
	auto_status.text = "オートセーブ  %s" % Layout.auto_text(state)
	auto_status.theme_type_variation = Layout.auto_style(state)


func _group(parent: VBoxContainer, title: String, members: Array, compact: bool) -> GridContainer:
	parent.add_child(Layout.heading(title))
	parent.add_child(Layout.rule())
	var grid := GridContainer.new()
	grid.columns = 2 if members.size() > 1 else 1
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 10)
	parent.add_child(grid)
	if members.size() == 1 and not compact:
		grid.size_flags_horizontal = SIZE_SHRINK_BEGIN
		var fit_single := func() -> void:
			grid.custom_minimum_size.x = minf(parent.size.x, clampf(parent.size.x * 0.61, 420, 820))
		parent.resized.connect(fit_single)
		fit_single.call()
	if members.is_empty():
		parent.add_child(Parts.label("同行者はいません", &"HorizonMuted"))
	for member: Dictionary in members:
		grid.add_child(_pair(member, compact))
	return grid


static func _pair(member: Dictionary, compact: bool) -> PanelContainer:
	var card := Parts.panel(&"HorizonStandby" if compact else &"HorizonPaper")
	card.size_flags_horizontal = SIZE_EXPAND_FILL
	var split := HBoxContainer.new()
	split.add_theme_constant_override(&"separation", 12)
	card.add_child(split)
	if member["unit_id"] == "astera_kai":
		split.add_child(_pair_art(compact, member["lynx_instance_id"] == "kai_lux"))
	var content := VBoxContainer.new()
	content.size_flags_horizontal = SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 7)
	split.add_child(content)
	var heading := HBoxContainer.new()
	heading.add_child(Parts.label("%s  ＆  %s" % [member["name"], member["lynx_name"]],
		&"HorizonMuted" if compact else &"HorizonSection", true))
	var level := Parts.label("Lv. %d" % member["level"], &"HorizonValue")
	heading.add_child(level)
	content.add_child(heading)
	if not compact:
		var job := str(member["job_name"]) if member["job_name"] != null else "なし"
		content.add_child(Parts.label("ジョブ  %s" % job, &"HorizonMuted", true))
		content.add_child(Layout.rule())
	for i in 2:
		var key: String = ["hp", "ap"][i]
		var gauge := Parts.gauge(i as Parts.GaugeKind, member[key], member["stats"]["max_" + key])
		gauge.caption.theme_type_variation = &"HorizonValue"
		gauge.value_label.theme_type_variation = &"HorizonValue"
		gauge.track.custom_minimum_size.y = 8 if compact else 11
		content.add_child(gauge)
	return card


static func _pair_art(compact: bool, linked: bool) -> Control:
	var frame := Control.new()
	frame.mouse_filter = MOUSE_FILTER_IGNORE
	frame.custom_minimum_size = Vector2(72, 58) if compact else Vector2(142, 145)
	frame.clip_contents = true
	var portrait := TextureRect.new()
	portrait.texture = Parts.trim_art(load(KAI_ART) as Texture2D)
	portrait.mouse_filter = MOUSE_FILTER_IGNORE
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(portrait)
	portrait.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	if linked:
		var sprite := TextureRect.new()
		var tile := AtlasTexture.new()
		tile.atlas = load(LUX_ART) as Texture2D
		# Visible bounds inside the approved south_0 cell. Keep its nearest filtering.
		tile.region = Rect2(14, 12, 20, 21)
		tile.filter_clip = true
		sprite.texture = tile
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		sprite.mouse_filter = MOUSE_FILTER_IGNORE
		frame.add_child(sprite)
		sprite.set_anchors_and_offsets_preset(PRESET_BOTTOM_RIGHT)
		var extent := 28.0 if compact else 49.0
		sprite.offset_left = -extent
		sprite.offset_top = -extent
	return frame
