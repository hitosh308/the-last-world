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
const BRASS_LIGHT := Color("#d8ba87")
const BRASS_DEEP := Color("#795532")
const BLUE_DEEP := Color("#164052")
const PAPER_HIGHLIGHT := Color("#fff9ed")
const PAPER_EDGE := Color("#e7d5b7")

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
static var _faces: Dictionary = {}
static var _cursor: Texture2D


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
	_label(result, &"HorizonDialogueText", INK_NAVY, body_size, 530)
	_label(result, &"HorizonValue", INK_NAVY, small_size, 620)
	_label(result, &"HorizonTitle", INK_NAVY, title_size, 650)
	_label(result, &"HorizonPositive", POSITIVE, body_size, 600)
	_label(result, &"HorizonNegative", ERROR, body_size, 600)
	_label(result, &"HorizonWarningText", WARNING, body_size)
	_label(result, &"HorizonErrorText", ERROR, body_size)

	# Battle and result panels duplicate this base box as StyleBoxFlat and
	# adjust its padding at runtime. Decorative panels opt into a variation.
	result.set_stylebox(&"panel", &"PanelContainer", _box(SURFACE, BORDER, PAD, 8))
	_panel(result, &"HorizonPage", _box(IVORY, IVORY, PAGE_PAD, 0, 0))
	_panel(result, &"HorizonPaper", plaque(PAPER_HIGHLIGHT, IVORY, BORDER, Vector4(PAD, PAD, PAD, PAD)))
	_panel(result, &"HorizonBadge", plaque(OCEAN_BLUE, BLUE_DEEP, BRASS_LIGHT, Vector4(14, 2, 14, 3)))
	_panel(result, &"HorizonWarning", plaque(WARNING_SURFACE, Color("#f2ddba"), WARNING, Vector4(GAP, GAP, GAP, GAP)))
	_panel(result, &"HorizonError", plaque(ERROR_SURFACE, Color("#eed1d3"), ERROR, Vector4(GAP, GAP, GAP, GAP)))
	_panel(result, &"HorizonStandby", plaque(DISABLED, Color("#dfd7c8"), BORDER, Vector4(PAD, PAD, PAD, PAD)))
	for container in [&"VBoxContainer", &"HBoxContainer"]:
		result.set_constant(&"separation", container, GAP)

	var outline := _box(Color.TRANSPARENT, FOCUS, 0, 7, 3)
	outline.set_expand_margin_all(2)
	_buttons(result, &"Button", SURFACE, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonPrimary", OCEAN_BLUE, ON_SELECTION, OCEAN_BLUE, outline)
	_buttons(result, &"HorizonRow", SURFACE, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonTab", IVORY, INK_NAVY, BORDER, outline)
	_buttons(result, &"HorizonPair", SURFACE, INK_NAVY, BORDER, outline)
	result.set_stylebox(&"pressed", &"HorizonPair", plaque(HOVER, Color("#c8dde3"), OCEAN_BLUE, Vector4(GAP, 8, GAP, 8)))
	_buttons(result, &"HorizonNav", SURFACE, INK_NAVY, BRASS_DEEP, outline)
	_buttons(result, &"HorizonNavActive", OCEAN_BLUE, ON_SELECTION, BRASS_DEEP, outline)
	result.set_stylebox(&"background", &"ProgressBar", _box(Color("#ded5c2"), BRASS_DEEP, 0, 3))
	for token in [[&"HorizonHP", HP], [&"HorizonAP", AP], [&"HorizonLINK", LINK]]:
		result.set_type_variation(token[0], &"ProgressBar")
		var fill: Color = token[1]
		var style := _box(fill, fill.lightened(0.24), 0, 3)
		style.border_width_bottom = 0
		result.set_stylebox(&"fill", token[0], style)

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


static func _panel(result: Theme, style: StringName, box: StyleBox) -> void:
	result.set_type_variation(style, &"PanelContainer")
	result.set_stylebox(&"panel", style, box)


static func _buttons(result: Theme, style: StringName, normal: Color, text: Color, border: Color,
		outline: StyleBoxFlat) -> void:
	if style != &"Button":
		result.set_type_variation(style, &"Button")
	var inset := Vector4(GAP, 8, GAP, 8)
	var active := text == ON_SELECTION
	var top := OCEAN_BLUE.lightened(0.12) if active else PAPER_HIGHLIGHT
	var bottom := BLUE_DEEP if active else PAPER_EDGE
	result.set_stylebox(&"normal", style, plaque(top, bottom, border, inset))
	var hover_top := Color("#427f96") if active else Color("#f6f7ee")
	var hover_bottom := OCEAN_BLUE if active else Color("#d5e4e4")
	result.set_stylebox(&"hover", style, plaque(hover_top, hover_bottom, OCEAN_BLUE, inset))
	result.set_stylebox(&"pressed", style, plaque(OCEAN_BLUE, BLUE_DEEP, BRASS_DEEP, inset))
	result.set_stylebox(&"hover_pressed", style, plaque(Color("#36758b"), BLUE_DEEP, FOCUS, inset))
	result.set_stylebox(&"disabled", style, plaque(Color("#ede8dc"), Color("#dcd6c8"), Color("#a6977e"), inset))
	result.set_stylebox(&"focus", style, outline)
	result.set_color(&"font_color", style, text)
	result.set_color(&"font_focus_color", style, text)
	result.set_color(&"font_hover_color", style, text)
	result.set_color(&"font_pressed_color", style, ON_SELECTION)
	result.set_color(&"font_hover_pressed_color", style, ON_SELECTION)
	result.set_color(&"font_disabled_color", style, DISABLED_TEXT)
	result.set_constant(&"align_to_largest_stylebox", style, 1)
	if style in [&"HorizonNav", &"HorizonNavActive"]:
		result.set_constant(&"h_separation", style, 9)
		result.set_constant(&"icon_max_width", style, 14)


## An eight-sided nine-patch with an inner keyline. The corner geometry keeps
## its logical size as panels resize and is rasterized at twice that density.
static func plaque(top: Color, bottom: Color, edge: Color, content: Vector4) -> StyleBoxTexture:
	var key := [top, bottom, edge]
	if not _faces.has(key):
		var source := '<svg xmlns="http://www.w3.org/2000/svg" width="48" height="48" viewBox="0 0 48 48">' \
			+ '<defs><linearGradient id="face" x2="0%%" y2="100%%"><stop stop-color="#%s"/><stop offset="1" stop-color="#%s"/></linearGradient></defs>' % [top.to_html(false), bottom.to_html(false)] \
			+ '<path fill="#%s" d="M8 0H40L48 8V40L40 48H8L0 40V8Z"/>' % edge.to_html(false) \
			+ '<path fill="#%s" d="M9 2H39L46 9V39L39 46H9L2 39V9Z"/>' % BRASS_LIGHT.to_html(false) \
			+ '<path fill="url(#face)" d="M10 3H38L45 10V38L38 45H10L3 38V10Z"/>' \
			+ '<path fill="none" stroke="#ffffff" stroke-opacity="0.32" d="M5.5 12V10L10 5.5H38L42.5 10V12"/></svg>'
		var image := Image.new()
		image.load_svg_from_string(source, 2.0)
		image.resize(48, 48, Image.INTERPOLATE_LANCZOS)
		_faces[key] = ImageTexture.create_from_image(image)
	var style := StyleBoxTexture.new()
	style.texture = _faces[key]
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		style.set_texture_margin(side, 11)
	style.set_content_margin(SIDE_LEFT, content.x)
	style.set_content_margin(SIDE_TOP, content.y)
	style.set_content_margin(SIDE_RIGHT, content.z)
	style.set_content_margin(SIDE_BOTTOM, content.w)
	return style


static func nav_cursor() -> Texture2D:
	if _cursor == null:
		var image := Image.new()
		image.load_svg_from_string('<svg xmlns="http://www.w3.org/2000/svg" width="14" height="16"><path fill="#fff9ed" d="M3 2l8 6-8 6z"/></svg>')
		_cursor = ImageTexture.create_from_image(image)
	return _cursor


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
