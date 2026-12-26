extends RefCounted
## Factories for reusable Controls. Apply HorizonTheme.shared() at the screen root.

const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

enum GaugeKind { HP, AP, LINK }

const GAUGE_LABELS := ["HP", "AP", "LINK"]
const GAUGE_STYLES := [&"HorizonHP", &"HorizonAP", &"HorizonLINK"]


class Gauge extends HBoxContainer:
	var caption: Label
	var value_label: Label
	var track: ProgressBar

	func set_value(current: int, maximum: int) -> void:
		value_label.text = "%d / %d" % [current, maximum] if maximum > 0 else "%d / —" % current
		track.max_value = maxi(maximum, 1)
		track.value = clampi(current, 0, maximum) if maximum > 0 else 0
		track.accessibility_name = "%s %s" % [caption.text, value_label.text]


static func panel(style: StringName = &"") -> PanelContainer:
	var control := PanelContainer.new()
	control.theme_type_variation = style
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return control


static func label(text: String, style: StringName = &"", wrap := false) -> Label:
	var control := Label.new()
	control.text = text
	control.theme_type_variation = style
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return control


static func button(text: String, primary := false) -> Button:
	var control := Button.new()
	control.text = text
	control.theme_type_variation = &"HorizonPrimary" if primary else &""
	control.custom_minimum_size.y = Tokens.CONTROL_HEIGHT
	return control


static func nav_button(text: String) -> Button:
	var control := button(text)
	control.theme_type_variation = &"HorizonNav"
	control.alignment = HORIZONTAL_ALIGNMENT_LEFT
	# Reserve the icon width in every state so no text moves when focus changes.
	var cursor := Tokens.nav_cursor()
	control.icon = cursor
	control.add_theme_color_override(&"icon_normal_color", Color.TRANSPARENT)
	control.add_theme_color_override(&"icon_hover_color", Color.TRANSPARENT)
	control.add_theme_color_override(&"icon_disabled_color", Color.TRANSPARENT)
	control.focus_entered.connect(func() -> void:
		control.theme_type_variation = &"HorizonNavActive"
		control.add_theme_color_override(&"icon_hover_color", Color.WHITE))
	control.focus_exited.connect(func() -> void:
		control.theme_type_variation = &"HorizonNav"
		control.add_theme_color_override(&"icon_hover_color", Color.TRANSPARENT))
	return control


static func trim_art(texture: Texture2D) -> Texture2D:
	if texture == null or texture is AtlasTexture:
		return texture
	var pixels := texture.get_image()
	if pixels == null or pixels.is_empty():
		return texture
	var used := pixels.get_used_rect()
	if not used.has_area() or used.size == pixels.get_size():
		return texture
	var trimmed := AtlasTexture.new()
	trimmed.atlas = texture
	trimmed.region = used
	trimmed.filter_clip = true
	return trimmed


static func row(text: String, selected := false, enabled := true) -> Button:
	var control := button(text)
	control.theme_type_variation = &"HorizonRow"
	control.alignment = HORIZONTAL_ALIGNMENT_LEFT
	control.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	control.tooltip_text = text
	control.toggle_mode = true
	control.set_pressed_no_signal(selected)
	control.disabled = not enabled
	return control


static func tab(text: String, group: ButtonGroup) -> Button:
	var control := button(text)
	control.theme_type_variation = &"HorizonTab"
	control.toggle_mode = true
	control.button_group = group
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return control


static func gauge(kind: GaugeKind, current: int, maximum: int) -> Gauge:
	var control := Gauge.new()
	control.add_theme_constant_override(&"separation", Tokens.GAP_SMALL)
	control.caption = label(GAUGE_LABELS[kind], &"HorizonMuted")
	control.caption.custom_minimum_size.x = 50
	control.add_child(control.caption)
	control.track = ProgressBar.new()
	control.track.show_percentage = false
	control.track.custom_minimum_size = Vector2(40, 8)
	control.track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	control.track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	control.track.theme_type_variation = GAUGE_STYLES[kind]
	control.add_child(control.track)
	control.value_label = label("", &"HorizonMuted")
	control.value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	control.add_child(control.value_label)
	control.set_value(current, maximum)
	return control


static func pair_card(person: String, lynx: String, job: String, gauges: Array[Vector2i],
		caption := "", interactive := true) -> Button:
	var card := button("")
	card.theme_type_variation = &"HorizonPair"
	card.accessibility_name = person
	card.accessibility_description = "リンクス %s、ジョブ %s、%s" % [lynx, job, caption]
	if not interactive:
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var margin := MarginContainer.new()
	margin.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	for side in [&"margin_left", &"margin_top", &"margin_right", &"margin_bottom"]:
		margin.add_theme_constant_override(side, Tokens.PAD)
	card.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var body := VBoxContainer.new()
	body.add_theme_constant_override(&"separation", Tokens.GAP_SMALL)
	margin.add_child(body)
	var header := HBoxContainer.new()
	body.add_child(header)
	header.add_child(label(person, &"HorizonSection", true))
	if not caption.is_empty():
		header.add_child(label(caption, &"HorizonMuted"))
	body.add_child(label("リンクス  %s  /  ジョブ  %s" % [lynx, job], &"HorizonMuted", true))
	for kind in mini(gauges.size(), GAUGE_LABELS.size()):
		body.add_child(gauge(kind as GaugeKind, gauges[kind].x, gauges[kind].y))
	margin.minimum_size_changed.connect(func() -> void:
		card.custom_minimum_size.y = maxf(Tokens.CONTROL_HEIGHT, margin.get_combined_minimum_size().y)
	)
	return card


static func comparison(caption: String, before: int, after: int) -> HBoxContainer:
	var control := HBoxContainer.new()
	var heading := label(caption, &"", true)
	control.add_child(heading)
	var direction := "↑" if after > before else "↓" if after < before else "＝"
	var style := &"HorizonPositive" if after > before else &"HorizonNegative" if after < before else &"HorizonMuted"
	var numbers := label("%d  →  %d  %s" % [before, after, direction], style, true)
	numbers.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	numbers.size_flags_stretch_ratio = 2.0
	control.add_child(numbers)
	return control


static func message(text: String, warning := false) -> PanelContainer:
	var control := panel(&"HorizonWarning" if warning else &"HorizonError")
	var prefix := "警告" if warning else "エラー"
	var style := &"HorizonWarningText" if warning else &"HorizonErrorText"
	control.add_child(label("%s  |  %s" % [prefix, text], style, true))
	return control
