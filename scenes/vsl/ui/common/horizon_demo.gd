extends Control

const Nav := preload("res://src/game/vsl/ui/common/horizon_navigation.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Personal := preload("res://src/view/vsl/ui/common/horizon_personal_shell.gd")
const Confirmation := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")

const PEOPLE := [
	[&"asagi", "浅葱", "群青の渡り鳥", "先導士", "Lv 12", Vector2i(124, 160), Vector2i(32, 40), Vector2i(64, 100)],
	[&"minato", "湊", "潮路の灯", "見張り役", "Lv 10", Vector2i(93, 110), Vector2i(16, 32), Vector2i(30, 100)],
	[&"ibuki", "伊吹", "風待ちの舟", "探索士", "Lv 11", Vector2i(110, 110), Vector2i(33, 36), Vector2i(86, 100)],
	[&"suzu", "鈴", "宵明けの星", "記録士", "Lv 9  /  戦闘不能", Vector2i(0, 95), Vector2i(11, 28), Vector2i(47, 100)],
	[&"chikage", "千景", "星図の梟", "測量士", "Lv 8  /  スタンバイ"],
]
const LONG_TEXT := "北岸の風と潮の境界を調査するための観測記録です。長い日本語が複数行になる場合の折り返しと、スクロール位置を確認できます。"

var navigation: Nav
var overview: PanelContainer
var cards: GridContainer
var standby_button: Button
var result_label: Label
var confirmation_button: Button
var function_buttons: Array[Button] = []
var count_buttons: Array[Button] = []
var _active_count := 4
var _notice: Timer
var _notice_ticket := 0


func _ready() -> void:
	if get_tree().current_scene == self:
		get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	resized.connect(_apply_theme)
	_apply_theme()
	navigation = Nav.new()
	add_child(navigation)
	navigation.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_notice = Timer.new()
	_notice.one_shot = true
	_notice.timeout.connect(_expire_notice)
	add_child(_notice)
	navigation.route_closed.connect(_on_closed)
	_build_overview()
	navigation.push(overview, function_buttons.front(), false, false)


func _apply_theme() -> void:
	theme = Tokens.shared(size.x < 1400.0)


func _input(event: InputEvent) -> void:
	if is_instance_valid(navigation) and navigation.consume_input(event):
		get_viewport().set_input_as_handled()


func _build_overview() -> void:
	overview = Parts.panel(&"HorizonPage")
	var page := VBoxContainer.new()
	overview.add_child(page)
	var title := HBoxContainer.new()
	page.add_child(title)
	title.add_child(Parts.label("HORIZON 共通UIデモ", &"HorizonTitle", true))
	confirmation_button = Parts.button("確認モーダル")
	confirmation_button.pressed.connect(_open_confirmation)
	title.add_child(confirmation_button)

	var scroll := _scroll()
	page.add_child(scroll)
	var columns := HBoxContainer.new()
	columns.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(columns)
	var left := Parts.panel()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.0
	columns.add_child(left)
	var functions := VBoxContainer.new()
	left.add_child(functions)
	functions.add_child(Parts.label("個人メニュー", &"HorizonSection", true))
	for i in Personal.TAB_IDS.size():
		var entry := Parts.button(Personal.TAB_LABELS[i])
		entry.pressed.connect(_open_picker.bind(i, entry))
		function_buttons.append(entry)
		functions.add_child(entry)
	functions.add_child(HSeparator.new())
	var options := ButtonGroup.new()
	for i in 3:
		var states := ["通常の一覧行", "選択した一覧行", "利用不可・条件未達"]
		var row := Parts.row(states[i], i == 1, i != 2)
		row.button_group = options
		row.set_pressed_no_signal(i == 1)
		functions.add_child(row)
	functions.add_child(Parts.label("方向キーまたは Tab で移動し、Enter で決定、Esc で戻ります。",
		&"HorizonMuted", true))

	var main := VBoxContainer.new()
	main.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.size_flags_stretch_ratio = 3.1
	columns.add_child(main)
	main.add_child(_roster())
	_render_roster(_active_count)

	var samples := Parts.panel()
	main.add_child(samples)
	var sample_body := VBoxContainer.new()
	samples.add_child(sample_body)
	sample_body.add_child(Parts.label("数値比較", &"HorizonSection", true))
	sample_body.add_child(Parts.comparison("攻撃", 99999, 120000))
	sample_body.add_child(Parts.comparison("防御", 120, 94))
	sample_body.add_child(Parts.comparison("速度", 18, 18))
	sample_body.add_child(Parts.message("控えのリンクスは編成外です。", true))
	sample_body.add_child(Parts.message("選択された項目を開けませんでした。"))
	result_label = Parts.label("確認結果がここに表示されます。", &"HorizonMuted", true)
	sample_body.add_child(result_label)
	sample_body.add_child(Parts.label(LONG_TEXT, &"HorizonMuted", true))


func _roster() -> PanelContainer:
	var roster := Parts.panel()
	var body := VBoxContainer.new()
	roster.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(Parts.label("アクティブ", &"HorizonSection", true))
	var counts := ButtonGroup.new()
	for number in range(1, 5):
		var button := Parts.tab("%d人" % number, counts)
		button.pressed.connect(_render_roster.bind(number))
		header.add_child(button)
		count_buttons.append(button)
	count_buttons.back().set_pressed_no_signal(true)
	cards = _grid()
	body.add_child(cards)
	var standby: Array = PEOPLE.back()
	standby_button = Parts.pair_card(standby[1], standby[2], standby[3], [], standby[4])
	standby_button.pressed.connect(_open_person.bind(4, Personal.TAB_IDS[0], &"pair_card", standby_button))
	body.add_child(standby_button)
	return roster


func _render_roster(number: int) -> void:
	_active_count = number
	for card in cards.get_children():
		cards.remove_child(card)
		card.queue_free()
	cards.columns = mini(number, 2)
	for i in number:
		var button := _member_card(i)
		button.pressed.connect(_open_person.bind(i, Personal.TAB_IDS[0], &"pair_card", button))
		cards.add_child(button)


func _member_card(index: int) -> Button:
	var data: Array = PEOPLE[index]
	var gauges: Array[Vector2i] = []
	if index < 4:
		gauges.assign(data.slice(5))
	var button := Parts.pair_card(data[1], data[2], data[3], gauges, data[4])
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return button


func _open_picker(tab_index: int, entry: Button) -> void:
	if navigation.top() != overview:
		return
	var picker := Parts.panel(&"HorizonPage")
	var body := VBoxContainer.new()
	picker.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(Parts.label("%sを開く人物を選択" % Personal.TAB_LABELS[tab_index], &"HorizonTitle", true))
	var back := Parts.button("戻る")
	back.pressed.connect(navigation.request_cancel)
	header.add_child(back)
	var scroll := _scroll()
	body.add_child(scroll)
	var people := VBoxContainer.new()
	people.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(people)
	var grid := _grid()
	grid.columns = mini(_active_count, 2)
	people.add_child(grid)
	for index in range(_active_count):
		var card := _member_card(index)
		card.pressed.connect(_choose_person.bind(picker, index, Personal.TAB_IDS[tab_index], entry))
		grid.add_child(card)
	var standby := _member_card(4)
	standby.pressed.connect(_choose_person.bind(picker, 4, Personal.TAB_IDS[tab_index], entry))
	people.add_child(standby)
	navigation.push(picker, grid.get_child(0), false, true, entry)


func _choose_person(picker: Control, index: int, tab: StringName, entry: Button) -> void:
	if navigation.top() == picker:
		navigation.pop(&"selected")
		_open_person(index, tab, &"function_menu", entry)


func _open_person(index: int, tab: StringName, origin: StringName, entry: Button) -> void:
	if navigation.top() != overview:
		return
	var data: Array = PEOPLE[index]
	var screen := Personal.new()
	screen.configure(data[0], data[1], data[2], data[3], origin, tab)
	var next := Parts.button("次の人物")
	next.pressed.connect(_next_person.bind(screen))
	screen.header_actions.add_child(next)
	screen.back_requested.connect(func() -> void: navigation.request_cancel())
	for tab_id: StringName in Personal.TAB_IDS:
		var slot := screen.tab_slot(tab_id)
		slot.add_child(Parts.label("表示確認用のタブ", &"HorizonSection", true))
		slot.add_child(Parts.label(LONG_TEXT, &"", true))
		if tab_id == &"status":
			for i in range(15):
				slot.add_child(Parts.label(LONG_TEXT, &"HorizonMuted", true))
	navigation.push(screen, screen.tab_button(screen.selected_tab), false, true, entry)


func _next_person(screen: Personal) -> void:
	if navigation.top() != screen:
		return
	var index := 0
	for i in PEOPLE.size():
		if PEOPLE[i][0] == screen.person_id:
			index = i + 1
			break
	if index == PEOPLE.size():
		index = 0
	elif index >= _active_count:
		index = PEOPLE.size() - 1
	var data: Array = PEOPLE[index]
	screen.set_person(data[0], data[1], data[2], data[3])


func _open_confirmation() -> void:
	if navigation.top() != overview:
		return
	var modal := Confirmation.new()
	modal.configure("編成の変更を確認", "編成を変更しますか？ デモでは確認結果だけを表示します。", "変更を確認", true)
	modal.decided.connect(func(accepted: bool) -> void:
		if navigation.top() == modal:
			navigation.pop(&"confirmed" if accepted else &"cancelled")
	)
	navigation.push(modal, modal.cancel_button, true, true, confirmation_button)


func _on_closed(view: Control, reason: StringName) -> void:
	if not view is Confirmation or navigation.top() != overview:
		return
	result_label.text = "変更を確認しました。" if reason == &"confirmed" else "変更を取り消しました。"
	_notice_ticket = navigation.expect_notice(overview, &"result")
	_notice.start(8.0)


func _expire_notice() -> void:
	if navigation.consume_notice(overview, &"result", _notice_ticket):
		result_label.text = "確認結果がここに表示されます。"


func _grid() -> GridContainer:
	var grid := GridContainer.new()
	grid.add_theme_constant_override(&"h_separation", Tokens.GAP)
	grid.add_theme_constant_override(&"v_separation", Tokens.GAP)
	return grid


func _scroll() -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return scroll
