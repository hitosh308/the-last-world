extends PanelContainer

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")

signal person_changed(person_id: StringName)
signal tab_changed(tab_id: StringName)
signal back_requested

const TAB_IDS := [&"status", &"equipment", &"lynx", &"arts"]
const TAB_LABELS := ["ステータス", "装備", "リンクス", "アーツ"]

var person_id: StringName:
	get: return _person_id
var selected_tab: StringName:
	get: return _selected_tab
var origin_id: StringName:
	get: return _origin_id

var back_button: Button
var header_actions: HBoxContainer
var _person_id: StringName
var _selected_tab: StringName
var _origin_id: StringName
var _name_label: Label
var _lynx_label: Label
var _job_label: Label
var _buttons: Dictionary[StringName, Button] = {}
var _scrollers: Dictionary[StringName, ScrollContainer] = {}
var _slots: Dictionary[StringName, VBoxContainer] = {}


func configure(id: StringName, person: String, lynx: String, job: String,
		origin: StringName, initial_tab: StringName = &"status") -> void:
	assert(back_button == null)
	_origin_id = origin
	_build()
	set_person(id, person, lynx, job)
	select_tab(initial_tab if initial_tab in TAB_IDS else TAB_IDS[0])


func set_person(id: StringName, person: String, lynx: String, job: String) -> void:
	_name_label.text = person
	_lynx_label.text = "リンクス  %s" % lynx
	_job_label.text = "ジョブ  %s" % job
	if id != _person_id:
		_person_id = id
		person_changed.emit(id)


func select_tab(id: StringName) -> bool:
	if id not in TAB_IDS or _selected_tab == id:
		return false
	_selected_tab = id
	_buttons[id].set_pressed_no_signal(true)
	for tab_id: StringName in TAB_IDS:
		_scrollers[tab_id].visible = tab_id == id
	tab_changed.emit(id)
	return true


func tab_button(id: StringName) -> Button:
	return _buttons.get(id)


func tab_slot(id: StringName) -> VBoxContainer:
	return _slots.get(id)


func _build() -> void:
	theme_type_variation = &"HorizonPage"
	var column := VBoxContainer.new()
	add_child(column)

	header_actions = HBoxContainer.new()
	column.add_child(header_actions)
	back_button = Parts.button("戻る")
	back_button.pressed.connect(func() -> void: back_requested.emit())
	header_actions.add_child(back_button)
	var space := Control.new()
	space.mouse_filter = Control.MOUSE_FILTER_IGNORE
	space.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header_actions.add_child(space)

	var panel := Parts.panel()
	column.add_child(panel)
	var header := VBoxContainer.new()
	panel.add_child(header)
	_name_label = Parts.label("", &"HorizonTitle", true)
	header.add_child(_name_label)
	var metadata := HBoxContainer.new()
	header.add_child(metadata)
	_lynx_label = Parts.label("", &"HorizonMuted", true)
	_job_label = Parts.label("", &"HorizonMuted", true)
	metadata.add_child(_lynx_label)
	metadata.add_child(_job_label)

	var tabs := HBoxContainer.new()
	column.add_child(tabs)
	var group := ButtonGroup.new()
	var contents := PanelContainer.new()
	contents.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(contents)
	for index in TAB_IDS.size():
		var id: StringName = TAB_IDS[index]
		var button := Parts.tab(TAB_LABELS[index], group)
		button.pressed.connect(select_tab.bind(id))
		tabs.add_child(button)
		_buttons[id] = button
		var scroll := ScrollContainer.new()
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.follow_focus = true
		scroll.hide()
		contents.add_child(scroll)
		_scrollers[id] = scroll
		var slot := VBoxContainer.new()
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		scroll.add_child(slot)
		_slots[id] = slot
