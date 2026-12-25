extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const NAMES := {"auto": "オートセーブ", "manual": "手動セーブ"}
const STATES := {
	"empty": "空き", "ok": "正常", "saved": "正常", "corrupt": "破損",
	"unsupported_version": "非互換", "incompatible_content": "非互換", "wrong_build": "非互換",
	"recovered": "復旧可能", "busy": "処理中", "unconfirmed": "未確認",
	"concurrent_write": "競合", "retryable": "再試行可能", "save_unavailable": "失敗",
	"failed": "失敗",
}

signal selected(slot: String)

var action: Button
var refresh: Button
var back: Button
var status: Label
var rows: Dictionary[String, Button] = {}
var _heading: Label
var _state: Label
var _details: Label


func build(save_mode: bool) -> void:
	var page := Parts.panel(&"HorizonPage")
	add_child(page)
	page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	page.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(Parts.label("セーブ" if save_mode else "ロード", &"HorizonTitle", true))
	back = Parts.button("戻る")
	header.add_child(back)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = SIZE_EXPAND_FILL
	body.add_child(columns)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 45
	columns.add_child(left)
	left.add_child(Parts.label("保存枠", &"HorizonSection"))
	var group := ButtonGroup.new()
	for slot: String in ["auto", "manual"]:
		var row := Parts.row(NAMES[slot])
		row.custom_minimum_size.y = 64
		row.button_group = group
		row.pressed.connect(func() -> void: selected.emit(slot))
		left.add_child(row)
		rows[slot] = row
	refresh = Parts.button("保存枠を確認")
	left.add_child(refresh)
	var details_panel := Parts.panel()
	details_panel.size_flags_horizontal = SIZE_EXPAND_FILL
	details_panel.size_flags_stretch_ratio = 55
	columns.add_child(details_panel)
	var details := VBoxContainer.new()
	details_panel.add_child(details)
	_heading = Parts.label("", &"HorizonSection", true)
	_state = Parts.label("", &"", true)
	_details = Parts.label("", &"HorizonMuted", true)
	_details.size_flags_vertical = SIZE_EXPAND_FILL
	details.add_child(_heading)
	details.add_child(_state)
	details.add_child(_details)
	action = Parts.button("保存する" if save_mode else "ロードする", true)
	details.add_child(action)
	status = Parts.label("", &"", true)
	status.custom_minimum_size.y = 44
	body.add_child(status)


func render(slot: String, receipts: Dictionary, map: String, busy: bool, available: bool,
		action_text: String, operation_status: String) -> void:
	for key: String in rows:
		var row := rows[key]
		var receipt: Dictionary = receipts.get(key, {})
		row.text = "%s  ·  %s" % [NAMES[key], state_name(receipt.get("status", "unconfirmed"))]
		row.tooltip_text = row.text
		row.set_pressed_no_signal(key == slot)
		row.disabled = busy
	var selected_receipt: Dictionary = receipts.get(slot, {})
	_heading.text = NAMES[slot]
	var code: String = selected_receipt.get("status", "unconfirmed")
	_state.text = state_name(code)
	_state.theme_type_variation = _style(code)
	_details.text = "再開地点　%s\n保存世代　%d" % [map, selected_receipt.get("generation", 0)] if selected_receipt.has("candidate") else ""
	if code == "recovered":
		_details.text += "\nバックアップから再開できます。"
	if code == "corrupt":
		_details.text = "保存データを読み取れません。"
	if code in ["unsupported_version", "incompatible_content", "wrong_build"]:
		_details.text = "このビルドでは読み込めません。"
	action.text = action_text
	action.disabled = busy or not available
	refresh.disabled = busy
	back.disabled = busy
	status.theme_type_variation = _style(operation_status)


static func state_name(code: String) -> String:
	return STATES.get(code, "失敗")


static func _style(code: String) -> StringName:
	if code in ["ok", "saved"]:
		return &"HorizonPositive"
	if code in ["corrupt", "failed", "save_unavailable", "concurrent_write"]:
		return &"HorizonErrorText"
	if code in ["unconfirmed", "retryable", "recovered", "unsupported_version", "incompatible_content", "wrong_build"]:
		return &"HorizonWarningText"
	return &"HorizonMuted"
