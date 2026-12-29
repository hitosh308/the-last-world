extends Control
## The root input owner forwards events via consume_input(). The UI retains focus until closed.

const Ports := preload("res://src/game/vsl/ui/start_save/ports.gd")
const Nav := preload("res://src/game/vsl/ui/common/horizon_navigation.gd")
const Confirm := preload("res://src/view/vsl/ui/common/horizon_confirmation.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Title := preload("res://src/view/vsl/ui/start_save/title.gd")
const Menu := preload("res://src/view/vsl/ui/start_save/menu.gd")
const Slots := preload("res://src/view/vsl/ui/start_save/slots.gd")
const Growth := preload("res://src/game/lynx_ui/growth.gd")
const TITLE_SCENE := preload("res://scenes/vsl/ui/start_save/title.tscn")
const MENU_SCENE := preload("res://scenes/vsl/ui/start_save/menu.tscn")
const SLOTS_SCENE := preload("res://scenes/vsl/ui/start_save/slots.tscn")
const GROWTH_SCENE := preload("res://scenes/lynx/growth.tscn")

signal run_ready(restored: bool)

var navigation: Nav
var _ports: Ports
var _busy := false


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	navigation = Nav.new()
	add_child(navigation)
	navigation.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	resized.connect(_update_theme)
	_update_theme()


func bind(ports: Ports) -> void:
	_ports = ports


func _update_theme() -> void:
	theme = ThemeTokens.shared(size.x < 1400)


func consume_input(event: InputEvent) -> bool:
	if navigation.depth() == 0:
		return false
	if _busy and event.is_action("ui_cancel", true):
		return true
	var growth := navigation.top() as Growth
	if growth != null and event.is_action_pressed("ui_cancel") and growth.cancel_detail():
		return true
	return navigation.consume_input(event)


func open_title(art: Texture2D = null, settings := Callable(), quit := Callable(),
		logo: Texture2D = null) -> bool:
	if _ports == null or _ports.busy or navigation.depth() != 0:
		return false
	var title: Title = TITLE_SCENE.instantiate()
	title.build(art, settings.is_valid(), quit.is_valid() and not OS.has_feature("web"), logo)
	title.resume.disabled = true
	title.new_game.pressed.connect(_start_new.bind(title))
	title.resume.pressed.connect(func() -> void: _open_slots(false, title.resume, true))
	if not title.settings.disabled:
		title.settings.pressed.connect(func() -> void:
			if not _busy and navigation.top() == title:
				settings.call(title.settings))
	if not title.quit.disabled:
		title.quit.pressed.connect(func() -> void:
			if not _busy and navigation.top() == title:
				quit.call())
	navigation.push(title, title.new_game, false, false)
	navigation.route_closed.connect(_restore_title.bind(title))
	_refresh_title(title)
	return true


func _restore_title(closed: Control, _reason: StringName, title: Title) -> void:
	if closed == title:
		navigation.route_closed.disconnect(_restore_title.bind(title))
	elif navigation.top() == title:
		_refresh_title(title)


func _refresh_title(title: Title) -> void:
	var focus_new := title.new_game.has_focus()
	title.new_game.disabled = true
	title.status.text = "保存枠を確認中…"
	var ticket := navigation.expect_notice(title, &"read_slots")
	var receipts := await _ports.read_slots()
	if not navigation.consume_notice(title, &"read_slots", ticket):
		return
	title.new_game.disabled = false
	if focus_new and get_viewport().gui_get_focus_owner() == null:
		title.new_game.grab_focus()
	var focused_resume := title.resume.has_focus()
	var statuses := [receipts["auto"]["status"], receipts["manual"]["status"]]
	title.resume.disabled = statuses[0] not in Ports.LOADABLE and statuses[1] not in Ports.LOADABLE
	if title.resume.disabled and focused_resume:
		title.new_game.grab_focus()
	if not title.resume.disabled:
		title.status.text = ""
	elif statuses == ["empty", "empty"]:
		title.status.text = "再開できる保存データがありません。"
	else:
		title.status.text = "再開できません（自動 %s／手動 %s）" % [
			Slots.state_name(statuses[0]), Slots.state_name(statuses[1])]


func _start_new(title: Title) -> void:
	if _busy or _ports.busy or navigation.top() != title:
		return
	_busy = true
	title.status.text = "開始準備中…"
	var ticket := navigation.expect_notice(title, &"start")
	var result := await _ports.start_new()
	_busy = false
	if not navigation.consume_notice(title, &"start", ticket):
		return
	if result["status"] == "started":
		navigation.close_all(&"started")
		run_ready.emit(false)
	else:
		title.status.text = "ゲームを開始できませんでした。"


func open_menu(entry: Control = null, settings := Callable()) -> bool:
	if _ports == null or not _ports.can_open_menu() or navigation.depth() != 0:
		return false
	var party := _ports.party_view()
	if party["active"].is_empty():
		return false
	var menu: Menu = MENU_SCENE.instantiate()
	var growth := _ports.chapter_growth()
	menu.build(party, growth != null, settings.is_valid())
	if menu.settings != null:
		menu.settings.pressed.connect(func() -> void:
			if not _busy and navigation.top() == menu:
				settings.call(menu.settings))
	if growth != null:
		var tabs := [0, 4, 1, 2]
		for index in tabs.size():
			var button: Button = menu.growth_entries[index]
			button.pressed.connect(_open_growth.bind(menu, button, tabs[index]))
	menu.set_autosave(_ports.autosave_state())
	_ports.autosave_changed.connect(menu.set_autosave)
	menu.save.disabled = (_ports.pending_manual().is_empty()
		and _ports.capture_manual()["status"] != "ok")
	if menu.save.disabled:
		menu.save.text = "セーブ（利用不可）"
	menu.save.pressed.connect(func() -> void: _open_slots(true, menu.save, false))
	menu.load_game.pressed.connect(func() -> void: _open_slots(false, menu.load_game, false))
	menu.back.pressed.connect(navigation.request_cancel)
	return navigation.push(menu, menu.load_game if menu.save.disabled else menu.save, false, true, entry)


func _open_growth(menu: Menu, entry: Button, tab: int) -> void:
	var port := _ports.chapter_growth()
	if navigation.top() != menu or port == null:
		return
	var growth: Growth = GROWTH_SCENE.instantiate()
	growth.bind_growth_port(port, tab)
	growth.close_requested.connect(navigation.request_cancel)
	if not navigation.push(growth, null, false, true, entry):
		growth.free()
		return
	navigation.route_closed.connect(func(_view: Control, _reason: StringName) -> void:
		port.close_view()
		if navigation.top() == menu:
			menu.set_party(_ports.party_view()), CONNECT_ONE_SHOT)


class SlotRoute extends RefCounted:
	var view: Slots
	var saving: bool
	var title_entry: bool
	var slot: String
	var receipts := {}
	var status := ""
	var message := ""


func _open_slots(saving: bool, entry: Control, title_entry: bool) -> void:
	if (_busy or _ports.busy or entry.disabled or navigation.top() == null
			or not navigation.top().is_ancestor_of(entry)):
		return
	var route := SlotRoute.new()
	route.view = SLOTS_SCENE.instantiate()
	route.saving = saving
	route.title_entry = title_entry
	route.slot = "manual" if saving else "auto"
	route.view.build(saving)
	route.view.set_autosave(_ports.autosave_state())
	_ports.autosave_changed.connect(route.view.set_autosave)
	route.view.auto_retry.pressed.connect(_ports.retry_autosave)
	route.view.auto_saved.connect(_queue_autosave_refresh.bind(route))
	route.view.selected.connect(_select_slot.bind(route))
	route.view.refresh.pressed.connect(_read_slots.bind(route, false))
	route.view.back.pressed.connect(navigation.request_cancel)
	route.view.action.pressed.connect(_slot_action.bind(route))
	navigation.push(route.view, route.view.rows[route.slot], false, true, entry)
	_read_slots(route, true)


func _select_slot(slot: String, route: SlotRoute) -> void:
	if not _busy and navigation.top() == route.view:
		route.slot = slot
		_render(route)


func _queue_autosave_refresh(route: SlotRoute) -> void:
	var ticket := navigation.expect_notice(route.view, &"autosave_refresh")
	if ticket != 0:
		_refresh_after_autosave.call_deferred(route, ticket)


func _refresh_after_autosave(route: SlotRoute, ticket: int) -> void:
	if navigation.consume_notice(route.view, &"autosave_refresh", ticket):
		_read_slots(route, false)


func _read_slots(route: SlotRoute, first: bool) -> bool:
	if _busy:
		return false
	var ticket := navigation.expect_notice(route.view, &"read_slots")
	if ticket == 0:
		return false
	_busy = true
	route.receipts = {"auto": {"status": "busy"}, "manual": {"status": "busy"}}
	_render(route)
	var receipts := await _ports.read_slots()
	_busy = false
	if not navigation.consume_notice(route.view, &"read_slots", ticket):
		return false
	route.receipts = receipts
	if first and not route.saving and receipts["auto"]["status"] not in Ports.LOADABLE:
		if receipts["manual"]["status"] in Ports.LOADABLE:
			route.slot = "manual"
	_render(route)
	if first or get_viewport().gui_get_focus_owner() == null:
		route.view.rows[route.slot].grab_focus()
	return true


func _render(route: SlotRoute) -> void:
	var receipt: Dictionary = route.receipts.get(route.slot, {})
	var code: String = receipt.get("status", "")
	var available := code in Ports.LOADABLE
	var pending := _ports.pending_manual()
	var action := "ロードする"
	var hint := "保存データはこのブラウザと配信元に保存されます。" if OS.has_feature("web") else ""
	if route.saving:
		available = route.slot == "manual" and (code in Ports.WRITABLE or not pending.is_empty())
		action = "保存する"
		if route.slot == "auto":
			hint = "この枠への書き込みはオートセーブが行います。"
		if route.slot == "manual" and not pending.is_empty():
			action = "書き込みを照合" if pending == "unconfirmed" else "保存を再試行"
			hint = Slots.state_name(pending)
	route.view.status.text = "処理中…" if _busy else (route.message if not route.message.is_empty() else hint)
	var summaries := {}
	for slot: String in Ports.SLOTS:
		summaries[slot] = _ports.slot_summary(route.receipts.get(slot, {}))
	route.view.render(route.slot, route.receipts, summaries, _busy, available, action,
		"busy" if _busy else route.status)


func _slot_action(route: SlotRoute) -> void:
	if _busy or route.view.action.disabled or navigation.top() != route.view or _ports.autosave_state()["waiting"]:
		return
	var receipt: Dictionary = route.receipts[route.slot]
	var slot := route.slot
	if not route.saving:
		var read := _execute.bind(route, slot, receipt, {})
		if route.title_entry:
			read.call()
		else:
			_confirm(route, "保存データをロード", "選んだ保存地点に戻ります。現在の未保存の進行は失われます。",
				"ロードする", read)
		return
	if not _ports.pending_manual().is_empty():
		_execute(route, slot, receipt, {})
		return
	var captured := _ports.capture_manual()
	if captured["status"] != "ok":
		_show_result(route, captured, "保存")
	elif receipt["status"] == "empty":
		_execute(route, slot, receipt, captured["candidate"])
	else:
		_confirm(route, "手動セーブを上書き", "現在の確定状態で手動セーブを置き換えます。",
			"上書きする", _execute.bind(route, slot, receipt, captured["candidate"]))


func _confirm(route: SlotRoute, heading: String, detail: String, button: String, accept: Callable) -> void:
	var modal := Confirm.new()
	modal.configure(heading, detail, button, true)
	modal.decided.connect(func(confirmed: bool) -> void:
		if navigation.top() != modal:
			return
		navigation.pop(&"confirmed" if confirmed else &"cancelled")
		if confirmed:
			accept.call())
	navigation.push(modal, modal.cancel_button, true, true, route.view.action)


func _execute(route: SlotRoute, slot: String, receipt: Dictionary, candidate: Dictionary) -> void:
	if _busy or navigation.top() != route.view:
		return
	_busy = true
	var ticket := navigation.expect_notice(route.view, &"operation")
	_render(route)
	var reply: Dictionary
	if not route.saving:
		reply = await _ports.load_slot(slot, receipt["expected"])
	elif candidate.is_empty():
		reply = await _ports.retry_manual()
	else:
		reply = await _ports.write_manual(receipt, candidate)
	_busy = false
	if not navigation.consume_notice(route.view, &"operation", ticket):
		return
	if not route.saving and reply["status"] in Ports.LOADABLE:
		navigation.close_all(&"loaded")
		run_ready.emit(true)
		return
	_show_result(route, reply, "保存" if route.saving else "ロード")
	if reply["status"] in ["saved", "concurrent_write", "corrupt", "incompatible_content",
			"unsupported_version", "wrong_build", "empty"]:
		if not await _read_slots(route, false):
			return
	if navigation.top() == route.view:
		var focus: Button = route.view.rows[route.slot] if route.view.action.disabled else route.view.action
		focus.grab_focus()


func _show_result(route: SlotRoute, reply: Dictionary, operation: String) -> void:
	route.status = reply["status"]
	route.message = "%s完了" % operation if route.status == "saved" else "%s  ·  %s" % [
		operation, Slots.state_name(route.status)]
	if reply.get("reason") in ["checkpoint_not_saveable", "checkpoint_blocked"]:
		route.message = "この地点では手動セーブを利用できません。"
	_render(route)
