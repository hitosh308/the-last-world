extends RefCounted
## Shared visual tokens. The review values live here so every component uses the same palette.

const IVORY := Color("#eee3cc")
const INK_NAVY := Color("#233649")
const OCEAN_BLUE := Color("#2f6378")
const SURFACE := Color("#f8f1e3")
const BORDER := Color("#b48754")
const MUTED := Color("#536579")
const HOVER := Color("#e7eef0")
const DISABLED := Color("#e3e2da")
const DISABLED_TEXT := Color("#576066")
const FOCUS := OCEAN_BLUE
const WARNING := Color("#78451b")
const WARNING_SURFACE := Color("#f9ebd3")
const ERROR := Color("#a43a41")
const ERROR_SURFACE := Color("#f8e4e5")
const HP := Color("#3b8c66")
const AP := Color("#2e748a")
const LINK := Color("#a56a22")
const ACCENT := Color("#4d8491")
const OTHERWORLD := Color("#7553a2")
const POSITIVE := Color("#286b4e")
const ON_SELECTION := Color.WHITE
const SCRIM := Color("#111f2bb8")

const GAP_SMALL := 8
const GAP := 16
const PAD := 16
const PAGE_PAD := 24
const CONTROL_HEIGHT := 44
const BODY_SIZE := 24
const SMALL_SIZE := 22
const SECTION_SIZE := 26
const TITLE_SIZE := 36

const JAPANESE_FONT := preload("res://src/view/vsl/ui/common/fonts/NotoSansJP.woff2")

static var _themes: Dictionary[bool, Theme] = {}


static func shared(compact := false) -> Theme:
	if not _themes.has(compact):
		_themes[compact] = _build(compact)
	return _themes[compact]


static func _build(compact: bool) -> Theme:
	var result := Theme.new()
	var regular := FontVariation.new()
	regular.base_font = JAPANESE_FONT
	regular.variation_opentype = {"weight": 400}
	result.default_font = regular
	var body_size := 18 if compact else BODY_SIZE
	var small_size := 16 if compact else SMALL_SIZE
	var section_size := 22 if compact else SECTION_SIZE
	var title_size := 32 if compact else TITLE_SIZE
	result.default_font_size = body_size
	result.set_color(&"font_color", &"Label", INK_NAVY)
	_label(result, &"HorizonMuted", MUTED, small_size)
	_label(result, &"HorizonSection", INK_NAVY, section_size, 600)
	_label(result, &"HorizonTitle", INK_NAVY, title_size, 650)
	_label(result, &"HorizonPositive", POSITIVE, body_size, 600)
	_label(result, &"HorizonNegative", ERROR, body_size, 600)
	_label(result, &"HorizonWarningText", WARNING, body_size)
	_label(result, &"HorizonErrorText", ERROR, body_size)

	result.set_stylebox(&"panel", &"PanelContainer", _box(SURFACE, BORDER, PAD, 8))
	_panel(result, &"HorizonPage", _box(IVORY, IVORY, PAGE_PAD, 0, 0))
	_panel(result, &"HorizonWarning", _box(WARNING_SURFACE, WARNING, GAP, 6))
	_panel(result, &"HorizonError", _box(ERROR_SURFACE, ERROR, GAP, 6))
	_panel(result, &"HorizonStandby", _box(DISABLED, BORDER, PAD, 8))
	for container in [&"VBoxContainer", &"HBoxContainer"]:
		result.set_constant(&"separation", container, GAP)

	var outline := _box(Color.TRANSPARENT, FOCUS, 0, 7, 3)
	outline.set_expand_margin_all(2)
	_buttons(result, &"Button", SURFACE, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonPrimary", OCEAN_BLUE, ON_SELECTION, OCEAN_BLUE, outline)
	_buttons(result, &"HorizonRow", SURFACE, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonTab", IVORY, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonPair", SURFACE, INK_NAVY, BORDER, outline)
	result.set_stylebox(&"pressed", &"HorizonPair", _box(HOVER, OCEAN_BLUE, GAP, 6, 2))
	result.set_stylebox(&"background", &"ProgressBar", _box(DISABLED, BORDER, 0, 4))
	for token in [[&"HorizonHP", HP], [&"HorizonAP", AP], [&"HorizonLINK", LINK]]:
		result.set_type_variation(token[0], &"ProgressBar")
		result.set_stylebox(&"fill", token[0], _box(token[1], token[1], 0, 4, 0))

	result.set_stylebox(&"scroll", &"VScrollBar", _box(IVORY, IVORY, 4, 4))
	result.set_stylebox(&"grabber", &"VScrollBar", _box(BORDER, BORDER, 4, 4))
	result.set_stylebox(&"grabber_highlight", &"VScrollBar", _box(MUTED, MUTED, 4, 4))
	result.set_stylebox(&"grabber_pressed", &"VScrollBar", _box(OCEAN_BLUE, OCEAN_BLUE, 4, 4))
	return result


static func _label(result: Theme, style: StringName, color: Color, size: int, weight := 400) -> void:
	result.set_type_variation(style, &"Label")
	result.set_color(&"font_color", style, color)
	result.set_font_size(&"font_size", style, size)
	if weight != 400:
		var font := FontVariation.new()
		font.base_font = JAPANESE_FONT
		font.variation_opentype = {"weight": weight}
		result.set_font(&"font", style, font)


static func _panel(result: Theme, style: StringName, box: StyleBoxFlat) -> void:
	result.set_type_variation(style, &"PanelContainer")
	result.set_stylebox(&"panel", style, box)


static func _buttons(result: Theme, style: StringName, normal: Color, text: Color, border: Color,
		outline: StyleBoxFlat) -> void:
	if style != &"Button":
		result.set_type_variation(style, &"Button")
	result.set_stylebox(&"normal", style, _box(normal, border, GAP, 6))
	result.set_stylebox(&"hover", style, _box(HOVER, OCEAN_BLUE, GAP, 6))
	var pressed := _box(OCEAN_BLUE, OCEAN_BLUE, GAP, 6)
	var hover_pressed := _box(INK_NAVY, OCEAN_BLUE, GAP, 6)
	if style in [&"HorizonTab", &"HorizonRow"]:
		for box in [pressed, hover_pressed]:
			box.border_color = ON_SELECTION
			box.set_border_width_all(0)
			box.border_width_bottom = 4
	result.set_stylebox(&"pressed", style, pressed)
	result.set_stylebox(&"hover_pressed", style, hover_pressed)
	result.set_stylebox(&"disabled", style, _box(DISABLED, BORDER, GAP, 6))
	result.set_stylebox(&"focus", style, outline)
	result.set_color(&"font_color", style, text)
	result.set_color(&"font_focus_color", style, text)
	result.set_color(&"font_hover_color", style, INK_NAVY)
	result.set_color(&"font_pressed_color", style, ON_SELECTION)
	result.set_color(&"font_hover_pressed_color", style, ON_SELECTION)
	result.set_color(&"font_disabled_color", style, DISABLED_TEXT)
	result.set_constant(&"align_to_largest_stylebox", style, 1)


static func _box(bg: Color, border: Color, inset: int, radius: int, width := 1) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(width)
	box.set_corner_radius_all(radius)
	box.content_margin_left = inset
	box.content_margin_right = inset
	box.content_margin_top = mini(inset, 8) if inset == GAP else inset
	box.content_margin_bottom = box.content_margin_top
	return box
