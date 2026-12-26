extends Control

signal advance_requested
signal cancel_requested

const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var portrait := TextureRect.new()
var speaker := Components.label("", &"HorizonSection")
var body := Components.label("", &"HorizonDialogueText", true)
var scroll := ScrollContainer.new()
var advance := Components.button("", true)
var back := Components.button("取消")
var _name_plate := PanelContainer.new()
var _actions := HBoxContainer.new()
var _last := false


func _ready() -> void:
	var shadow := Panel.new()
	var shadow_box := StyleBoxFlat.new()
	shadow_box.bg_color = Color("#18253570")
	shadow_box.set_corner_radius_all(9)
	shadow.add_theme_stylebox_override(&"panel", shadow_box)
	shadow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shadow)
	shadow.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shadow.offset_left = 2
	shadow.offset_top = 5
	shadow.offset_right = 2
	shadow.offset_bottom = 5
	var card := Panel.new()
	card.add_theme_stylebox_override(&"panel", Tokens.plaque(
		Tokens.PAPER_HIGHLIGHT, Tokens.IVORY, Tokens.BRASS_DEEP, Vector4.ZERO))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)
	card.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(portrait)

	_name_plate.add_theme_stylebox_override(&"panel", Tokens.plaque(
		Tokens.OCEAN_BLUE, Tokens.BLUE_DEEP, Tokens.BRASS_DEEP, Vector4(16, 3, 16, 3)))
	_name_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_name_plate)
	_name_plate.add_child(speaker)
	speaker.add_theme_color_override(&"font_color", Tokens.ON_SELECTION)
	speaker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS

	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_force_pass_scroll_events = false
	add_child(scroll)
	scroll.add_child(body)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	body.language = "ja"
	body.add_theme_constant_override(&"line_spacing", 8)
	scroll.get_v_scroll_bar().changed.connect(_update_advance)
	scroll.get_v_scroll_bar().value_changed.connect(func(_value): _update_advance())

	add_child(_actions)
	_actions.add_child(back)
	_actions.add_child(advance)
	back.pressed.connect(cancel_requested.emit)
	advance.pressed.connect(advance_requested.emit)
	_actions.minimum_size_changed.connect(_layout)
	resized.connect(_layout)
	_layout()


func show_page(name_text: String, body_text: String, texture: Texture2D, last: bool,
		cancellable: bool) -> void:
	speaker.text = name_text
	_name_plate.tooltip_text = name_text
	_name_plate.visible = not name_text.is_empty()
	speaker.visible = _name_plate.visible
	body.text = body_text
	portrait.texture = Components.trim_art(texture) if texture is CompressedTexture2D else texture
	portrait.visible = texture != null
	back.visible = cancellable
	_last = last
	scroll.scroll_vertical = 0
	_update_advance()
	_layout()
	show()


func clear() -> void:
	hide()
	portrait.texture = null
	speaker.text = ""
	body.text = ""
	scroll.scroll_vertical = 0


func advance_body() -> bool:
	if not _has_more_body():
		return false
	var bar := scroll.get_v_scroll_bar()
	# Retain one line of context when the next screenful appears.
	scroll.scroll_vertical += maxi(1, floori(bar.page) - body.get_line_height())
	return true


func _has_more_body() -> bool:
	var bar := scroll.get_v_scroll_bar()
	return bar.value + bar.page < bar.max_value - 1.0


func _update_advance() -> void:
	if _has_more_body():
		advance.text = "続きを読む  ▾"
	else:
		advance.text = "閉じる  ▶" if _last else "次へ  ▶"


func _layout() -> void:
	var inset := clampf(size.x * 0.028, 17.0, 44.0)
	var portrait_slot := 0.0
	if portrait.visible and portrait.texture != null:
		var art_size := portrait.texture.get_size()
		var fitted := minf(size.x * 0.22 / art_size.x, size.y * 1.43 / art_size.y)
		portrait.size = art_size * fitted
		portrait.position = Vector2(9, size.y - portrait.size.y - 3.0)
		portrait_slot = portrait.size.x + 9.0
	body.add_theme_font_size_override(&"font_size", clampi(roundi(size.x * 0.024), 24, 37))
	speaker.add_theme_font_size_override(&"font_size", clampi(roundi(size.x * 0.016), 20, 27))
	var text_left := portrait_slot + inset
	var right := size.x - inset
	var actions_size := _actions.get_combined_minimum_size()
	_actions.size = actions_size
	_actions.position = Vector2(right - actions_size.x, size.y - actions_size.y - 11.0)
	var name_height := _name_plate.get_combined_minimum_size().y
	_name_plate.position = Vector2(text_left, -name_height * 0.41)
	var name_font := speaker.get_theme_font(&"font")
	var title_width := name_font.get_string_size(speaker.text, HORIZONTAL_ALIGNMENT_LEFT, -1,
		speaker.get_theme_font_size(&"font_size")).x
	var name_width := clampf(title_width + 32.0, 96.0, maxf(96.0, (right - text_left) * 0.45))
	_name_plate.size = Vector2(name_width, name_height)
	var body_top := name_height * 0.59 + 7.0 if _name_plate.visible else 12.0
	scroll.position = Vector2(text_left, body_top)
	scroll.size = Vector2(maxf(0.0, right - text_left),
		maxf(0.0, _actions.position.y - body_top - 5.0))
