extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var new_game: Button
var resume: Button
var settings: Button
var quit: Button
var status: Label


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
	light.offsets = PackedFloat32Array([0.0, 0.32, 0.48, 0.7, 1.0])
	light.colors = PackedColorArray([Color(ThemeTokens.SURFACE, 0.98), Color(ThemeTokens.SURFACE, 0.93),
		Color(ThemeTokens.SURFACE, 0.78), Color(ThemeTokens.SURFACE, 0), Color(ThemeTokens.SURFACE, 0)])
	var wash := GradientTexture2D.new()
	wash.gradient = light
	var overlay := TextureRect.new()
	overlay.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	overlay.texture = wash
	overlay.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(overlay)
	overlay.set_anchors_and_offsets_preset(PRESET_FULL_RECT)

	var area := CenterContainer.new()
	area.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(area)
	area.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	area.anchor_left = 0.055
	area.anchor_right = 0.445
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	area.add_child(column)
	if logo != null:
		var wordmark := TextureRect.new()
		wordmark.texture = logo
		wordmark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wordmark.custom_minimum_size.y = 118
		wordmark.accessibility_name = "THE LAST WORLD ― 終焉の彼方 ―"
		column.add_child(wordmark)
	else:
		var eyebrow := Parts.label("THE", &"HorizonSection")
		column.add_child(eyebrow)
		var wordmark := Parts.label("LAST WORLD", &"HorizonTitle")
		column.add_child(wordmark)
		column.add_child(Parts.label("― 終焉の彼方 ―", &"HorizonSection"))
		resized.connect(func() -> void:
			wordmark.add_theme_font_size_override("font_size", clampi(int(size.x * 0.045), 42, 76)))
	var gap := Control.new()
	gap.custom_minimum_size.y = 28
	column.add_child(gap)
	var actions := VBoxContainer.new()
	actions.size_flags_horizontal = SIZE_SHRINK_BEGIN
	actions.add_theme_constant_override("separation", 9)
	column.add_child(actions)
	resized.connect(func() -> void:
		actions.custom_minimum_size.x = clampf(size.x * 0.225, 224, 445))
	new_game = Parts.button("はじめから", true)
	resume = Parts.button("つづきから")
	settings = Parts.button("設定")
	quit = Parts.button("終了")
	settings.disabled = not can_settings
	quit.disabled = not can_quit
	settings.tooltip_text = "設定は利用できません。" if settings.disabled else ""
	quit.tooltip_text = "この環境ではゲームから終了できません。" if quit.disabled else ""
	for button: Button in [new_game, resume, settings, quit]:
		button.custom_minimum_size.y = 49
		button.alignment = HORIZONTAL_ALIGNMENT_LEFT
		actions.add_child(button)
		button.focus_entered.connect(func() -> void:
			button.theme_type_variation = &"HorizonPrimary")
		button.focus_exited.connect(func() -> void:
			button.theme_type_variation = &"")
	status = Parts.label("", &"HorizonMuted", true)
	status.custom_minimum_size.y = 50
	column.add_child(status)
