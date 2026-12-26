extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var new_game: Button
var resume: Button
var settings: Button
var quit: Button
var status: Label
var _logo: TextureRect
var _fallback: VBoxContainer
var _actions: VBoxContainer


func build(art: Texture2D, can_settings: bool, can_quit: bool, logo: Texture2D = null) -> void:
	var backing := ColorRect.new()
	backing.color = ThemeTokens.INK_NAVY
	backing.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(backing)
	backing.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.texture = art
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(picture)
	picture.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	# Keep the logo and navigation readable when the full-bleed art is supplied.
	var light := Gradient.new()
	light.offsets = PackedFloat32Array([0.0, 0.23, 0.39, 0.58, 1.0])
	light.colors = PackedColorArray([Color(ThemeTokens.SURFACE, 0.84), Color(ThemeTokens.SURFACE, 0.71),
		Color(ThemeTokens.SURFACE, 0.42), Color(ThemeTokens.SURFACE, 0.0), Color(ThemeTokens.SURFACE, 0.0)])
	var wash := GradientTexture2D.new()
	wash.gradient = light
	wash.width = 1024
	wash.height = 2
	var overlay := TextureRect.new()
	overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	overlay.texture = wash
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	if logo != null:
		_logo = TextureRect.new()
		_logo.texture = Parts.trim_art(logo)
		_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		_logo.mouse_filter = MOUSE_FILTER_IGNORE
		_logo.accessibility_name = "THE LAST WORLD ― 終焉の彼方 ―"
		add_child(_logo)
	else:
		_fallback = VBoxContainer.new()
		_fallback.mouse_filter = MOUSE_FILTER_IGNORE
		_fallback.add_child(Parts.label("THE", &"HorizonSection"))
		_fallback.add_child(Parts.label("LAST WORLD", &"HorizonTitle"))
		_fallback.add_child(Parts.label("― 終焉の彼方 ―", &"HorizonSection"))
		add_child(_fallback)

	_actions = VBoxContainer.new()
	_actions.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_actions)
	new_game = Parts.nav_button("はじめから")
	resume = Parts.nav_button("つづきから")
	settings = Parts.nav_button("設定")
	quit = Parts.nav_button("終了")
	settings.disabled = not can_settings
	quit.disabled = not can_quit
	settings.tooltip_text = "設定は利用できません。" if settings.disabled else ""
	quit.tooltip_text = "この環境ではゲームから終了できません。" if quit.disabled else ""
	for button: Button in [new_game, resume, settings, quit]:
		_actions.add_child(button)
	status = Parts.label("", &"HorizonMuted", true)
	add_child(status)
	_actions.resized.connect(_place_status)
	resized.connect(_layout)
	_layout()


func _layout() -> void:
	var left := size.x * 0.084
	var brand := Rect2(size.x * 0.034, size.y * 0.102,
		minf(size.x * 0.409, size.y * 0.73), size.y * 0.279)
	if _logo != null:
		_logo.position = brand.position
		_logo.size = brand.size
	elif _fallback != null:
		_fallback.position = Vector2(left, brand.position.y)
		_fallback.get_child(1).add_theme_font_size_override(&"font_size", clampi(int(size.x * 0.045), 38, 76))
	_actions.position = Vector2(left, size.y * 0.442)
	_actions.custom_minimum_size.x = clampf(size.x * 0.226, 224.0, 446.0)
	_actions.size.x = _actions.custom_minimum_size.x
	_actions.add_theme_constant_override(&"separation", clampi(roundi(size.y * 0.011), 7, 12))
	for button: Button in [new_game, resume, settings, quit]:
		button.custom_minimum_size.y = clampf(size.y * 0.066, 46.0, 72.0)
		button.add_theme_font_size_override(&"font_size", clampi(roundi(size.y * 0.031), 23, 34))
	_place_status()


func _place_status() -> void:
	status.position = _actions.position + Vector2(0, _actions.size.y + 12)
	status.size.x = maxf(_actions.size.x, minf(size.x * 0.315, 490))
