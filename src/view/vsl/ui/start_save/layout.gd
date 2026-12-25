extends RefCounted

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")


static func heading(text: String, style: StringName = &"HorizonSection") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", Tokens.GAP_SMALL)
	var accent := ColorRect.new()
	accent.color = Tokens.BORDER
	accent.custom_minimum_size = Vector2(5, 24)
	accent.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(accent)
	row.add_child(Parts.label(text, style))
	return row


static func rule(vertical := false) -> ColorRect:
	var line := ColorRect.new()
	line.color = Color(Tokens.BORDER, 0.64)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.custom_minimum_size = Vector2(1, 0) if vertical else Vector2(0, 1)
	return line


static func auto_text(state: Dictionary) -> String:
	var reason: String = state.get("reason", "")
	if state.get("waiting", false):
		return "処理中 · オートセーブの結果を確認しています。"
	match state["status"]:
		"enabled":
			return "有効 · 対象チェックポイントで自動更新します。"
		"protected":
			return "保護中 · 既存データを保持しています。この枠から再開すると自動更新が有効になります。"
		"unconfirmed":
			if reason == "retry_retired":
				return "未確認 · 現在再照合できる保存処理はありません。"
			return "未確認 · 書き込みの確定を確認できません。"
		"concurrent_write":
			return "競合 · 別の書き込みを検出しました。保存枠を確認してください。"
		"failed":
			if reason == "retry_retired":
				return "失敗 · 再試行できる保存処理はありません。"
			if reason == "retryable":
				return "失敗 · 書き込みは反映されていません。再試行できます。"
			return "失敗 · チェックポイントの保存を確定できませんでした。"
		"unavailable":
			if reason == "corrupt":
				return "利用不可 · 保存データが破損しています。"
			if reason in ["unsupported_version", "incompatible_content", "wrong_build"]:
				return "利用不可 · このビルドに対応しない保存データです。"
			return "利用不可 · 保存先にアクセスできません。"
	return "自動更新はゲーム開始後に判定します。"


static func auto_style(state: Dictionary) -> StringName:
	if state.get("waiting", false):
		return &"HorizonMuted"
	match state["status"]:
		"enabled":
			return &"HorizonPositive"
		"failed", "concurrent_write":
			return &"HorizonErrorText"
		"protected", "unavailable", "unconfirmed":
			return &"HorizonWarningText"
	return &"HorizonMuted"
