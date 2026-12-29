extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Layout := preload("res://src/view/vsl/ui/start_save/layout.gd")
const NAMES := {"auto": "オートセーブ", "manual": "手動セーブ"}
const STATES := {
	"empty": "空き", "ok": "正常", "saved": "正常", "corrupt": "破損",
	"unsupported_version": "非互換", "incompatible_content": "非互換", "wrong_build": "非互換",
	"recovered": "復旧可能", "busy": "処理中", "unconfirmed": "未確認",
	"concurrent_write": "競合", "retryable": "再試行可能", "save_unavailable": "失敗",
	"failed": "失敗",
}

signal selected(slot: String)
signal auto_saved

var auto_retry: Button
var auto_status: Label
var _auto_waiting := false
var _auto_can_retry := false
var _busy := false
var _available := false

var action: Button
var refresh: Button
var back: Button
var status: Label
var rows: Dictionary[String, Button] = {}
var _heading: Label
var _state: Label
var _state_badge: PanelContainer
var _op_panel: PanelContainer
var _summary: GridContainer
var _place: Label
var _progress_caption: Label
var _progress: Label
var _generation: Label
var _detail_note: Label


func build(save_mode: bool) -> void:
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	page.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(Layout.heading("セーブ" if save_mode else "ロード", &"HorizonTitle"))
	header.add_child(Parts.label("保存枠を選択してください。", &"HorizonMuted", true))
	header.add_child(Layout.chart_mark())
	body.add_child(Layout.rule())
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 48
	left.add_theme_constant_override("separation", 10)
	columns.add_child(left)
	columns.add_child(Layout.rule(true))
	var group := ButtonGroup.new()
	left.add_child(Layout.heading("自動保存"))
	_add_row(left, "auto", group)
	auto_status = Parts.label("", &"HorizonMuted", true)
	left.add_child(auto_status)
	auto_retry = Parts.button("オートセーブを再試行")
	left.add_child(auto_retry)
	auto_retry.hide()
	left.add_child(Layout.rule())
	left.add_child(Layout.heading(NAMES["manual"]))
	_add_row(left, "manual", group)
	refresh = Parts.button("保存枠を確認")
	left.add_child(refresh)

	var details_panel := Parts.panel(&"HorizonPaper")
	details_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	details_panel.size_flags_stretch_ratio = 52
	columns.add_child(details_panel)
	var details := VBoxContainer.new()
	details_panel.add_child(details)
	var title := Layout.heading("")
	_heading = title.get_child(1) as Label
	details.add_child(title)
	details.add_child(Layout.rule())
	_state_badge = Parts.panel(&"HorizonPaper")
	_state_badge.size_flags_horizontal = SIZE_SHRINK_BEGIN
	_state = Parts.label("", &"HorizonValue")
	_state_badge.add_child(_state)
	details.add_child(_state_badge)
	var details_scroll := ScrollContainer.new()
	details_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	details_scroll.size_flags_vertical = SIZE_EXPAND_FILL
	var details_content := VBoxContainer.new()
	details_content.size_flags_horizontal = SIZE_EXPAND_FILL
	details_scroll.add_child(details_content)
	_summary = GridContainer.new()
	_summary.columns = 2
	_summary.add_theme_constant_override(&"h_separation", Layout.Tokens.GAP_SMALL)
	_summary.add_theme_constant_override(&"v_separation", Layout.Tokens.GAP_SMALL)
	details_content.add_child(_summary)
	_place = _add_fact(Parts.label("再開地点", &"HorizonMuted"))
	_progress_caption = Parts.label("進行", &"HorizonMuted")
	_progress = _add_fact(_progress_caption)
	_generation = _add_fact(Parts.label("保存世代", &"HorizonMuted"))
	_detail_note = Parts.label("", &"HorizonMuted", true)
	details_content.add_child(_detail_note)
	details.add_child(details_scroll)
	var actions := HBoxContainer.new()
	details.add_child(actions)
	action = Parts.button("保存する" if save_mode else "ロードする", true)
	action.size_flags_horizontal = SIZE_EXPAND_FILL
	action.size_flags_stretch_ratio = 1.65
	action.custom_minimum_size.y = 52
	actions.add_child(action)
	back = Parts.button("戻る")
	back.custom_minimum_size.x = 110
	back.size_flags_horizontal = SIZE_EXPAND_FILL
	actions.add_child(back)
	status = Parts.label("", &"", true)
	status.custom_minimum_size.y = 24
	_op_panel = Parts.panel(&"HorizonPaper")
	_op_panel.add_child(status)
	body.add_child(_op_panel)


func _add_fact(caption: Label) -> Label:
	caption.size_flags_vertical = SIZE_SHRINK_BEGIN
	_summary.add_child(caption)
	var value := Parts.label("", &"HorizonSection", true)
	_summary.add_child(value)
	return value


func _add_row(parent: VBoxContainer, slot: String, group: ButtonGroup) -> void:
	var row := Parts.row(NAMES[slot])
	row.custom_minimum_size.y = 68 if slot == "auto" else 60
	row.add_theme_font_size_override(&"font_size", 22)
	row.button_group = group
	row.pressed.connect(func() -> void: selected.emit(slot))
	parent.add_child(row)
	rows[slot] = row


func set_autosave(state: Dictionary) -> void:
	var focus_retry := auto_retry.has_focus()
	var finished: bool = _auto_waiting and not state["waiting"]
	_auto_waiting = state["waiting"]
	_auto_can_retry = state["retry"]
	auto_status.text = Layout.auto_text(state)
	auto_status.theme_type_variation = Layout.auto_style(state)
	auto_retry.visible = _auto_waiting or _auto_can_retry
	auto_retry.disabled = _busy or _auto_waiting
	refresh.disabled = _busy or _auto_waiting
	action.disabled = _busy or _auto_waiting or not _available
	auto_retry.text = "結果を照合" if state["status"] == "unconfirmed" else "オートセーブを再試行"
	if focus_retry and not auto_retry.visible:
		rows["auto"].grab_focus()
	if finished and state["status"] == "enabled":
		auto_saved.emit()


func render(slot: String, receipts: Dictionary, summaries: Dictionary, busy: bool, available: bool,
		action_text: String, operation_status: String) -> void:
	_busy = busy
	back.disabled = busy
	_available = available
	for key: String in rows:
		var row := rows[key]
		var receipt: Dictionary = receipts.get(key, {})
		var summary: Dictionary = summaries[key]
		var location: String = summary.get("map", "")
		var state := state_name(receipt.get("status", "unconfirmed"))
		row.text = "%s  ·  %s" % [NAMES[key] if key == "auto" else "01", state]
		if not location.is_empty():
			row.text += "  /  " + location
		row.tooltip_text = row.text
		var progress: String = summary.get("progress", "")
		if not progress.is_empty():
			row.tooltip_text += "\n" + progress
		row.set_pressed_no_signal(key == slot)
		row.icon = Layout.Tokens.nav_cursor() if key == slot else null
		row.disabled = busy
	var selected_receipt: Dictionary = receipts.get(slot, {})
	_heading.text = NAMES[slot] + (" 01" if slot == "manual" else "")
	var code: String = selected_receipt.get("status", "unconfirmed")
	_state.text = state_name(code)
	_state.theme_type_variation = _style(code)
	_state_badge.theme_type_variation = _panel_style(code)
	_render_summary(summaries[slot], selected_receipt, code)
	action.text = action_text
	action.disabled = busy or _auto_waiting or not available
	refresh.disabled = busy or _auto_waiting
	back.disabled = busy
	auto_retry.disabled = busy or _auto_waiting
	status.theme_type_variation = _style(operation_status)
	_op_panel.theme_type_variation = _panel_style(operation_status)


func _render_summary(info: Dictionary, receipt: Dictionary, code: String) -> void:
	_place.text = info.get("map", "")
	_progress.text = info.get("progress", "")
	_progress.visible = not _progress.text.is_empty()
	_progress_caption.visible = _progress.visible
	_generation.text = str(receipt["generation"]) if not info.is_empty() else ""
	_summary.visible = not info.is_empty() and code not in [
		"empty", "corrupt", "unsupported_version", "incompatible_content", "wrong_build"]
	_detail_note.text = ""
	match code:
		"recovered":
			_detail_note.text = "バックアップから再開できます。"
		"empty":
			_detail_note.text = "保存データはありません。"
		"corrupt":
			_detail_note.text = "保存データを読み取れません。"
		"unsupported_version", "incompatible_content", "wrong_build":
			_detail_note.text = "このビルドでは読み込めません。"
	_detail_note.visible = not _detail_note.text.is_empty()


static func state_name(code: String) -> String:
	return STATES.get(code, "失敗")


static func _panel_style(code: String) -> StringName:
	match _style(code):
		&"HorizonErrorText":
			return &"HorizonError"
		&"HorizonWarningText":
			return &"HorizonWarning"
	return &"HorizonPaper"


static func _style(code: String) -> StringName:
	if code in ["ok", "saved"]:
		return &"HorizonPositive"
	if code in ["corrupt", "failed", "save_unavailable", "concurrent_write"]:
		return &"HorizonErrorText"
	if code in ["unconfirmed", "retryable", "recovered", "unsupported_version", "incompatible_content", "wrong_build"]:
		return &"HorizonWarningText"
	return &"HorizonMuted"
