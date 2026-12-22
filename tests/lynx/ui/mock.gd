extends Control

const GROWTH := preload("res://scenes/lynx/growth.tscn")
const BATTLE := preload("res://scenes/battle/battle.tscn")
const GrowthPort := preload("res://tests/lynx/ui/mock_growth_port.gd")
const BattleSession := preload("res://tests/lynx/ui/mock_battle_session.gd")
const Style := preload("res://src/view/battle/battle_style.gd")

var _screen: Control
var _port := GrowthPort.new()


func _ready() -> void:
	_menu()


func _menu() -> void:
	var menu := Panel.new()
	menu.theme = Style.theme()
	menu.add_theme_stylebox_override("panel", Style.surface(Style.PANEL, Style.EDGE))
	_show_screen(menu)
	menu.set_anchors_and_offsets_preset(PRESET_CENTER)
	menu.offset_left = -246
	menu.offset_top = -129
	menu.offset_right = 246
	menu.offset_bottom = 129
	Style.place(Style.label("PROTO-004D  /  UI Mock", 28, Style.MINT), menu, Rect2(28, 22, 436, 44))
	var growth := _entry(menu, "Growth & Formation", 86, _open_growth)
	_entry(menu, "Gate Warden battle", 140, _open_battle)
	Style.place(Style.label("Arrows / Tab  ·  Enter  ·  Mouse", 13, Style.MUTED),
		menu, Rect2(28, 210, 436, 24))
	growth.grab_focus()


func _entry(menu: Control, title: String, y: int, action: Callable) -> Button:
	var button := Style.button(title)
	Style.place(button, menu, Rect2(28, y, 436, 43))
	button.pressed.connect(action)
	return button


func _open_growth() -> void:
	var screen := GROWTH.instantiate()
	screen.bind_growth_port(_port)
	screen.close_requested.connect(_menu)
	_show_screen(screen)


func _open_battle() -> void:
	var screen := BATTLE.instantiate()
	screen.bind_session(BattleSession.new())
	screen.exit_requested.connect(_return_from_battle.bind(screen))
	_show_screen(screen)


func _return_from_battle(request: Dictionary, screen: Control) -> void:
	var reply := request.duplicate()
	reply["ok"] = true
	reply["error"] = null
	screen.receive_exit_reply(reply)
	_menu.call_deferred()


func _show_screen(screen: Control) -> void:
	if _screen != null:
		remove_child(_screen)
		_screen.queue_free()
	_screen = screen
	add_child(screen)
