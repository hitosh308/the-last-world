extends Control

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var new_game: Button
var resume: Button
var settings: Button
var quit: Button
var status: Label


func build(art: Texture2D, can_settings: bool, can_quit: bool, logo: Texture2D = null) -> void:
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 0)
	add_child(split)
	split.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var left := Parts.panel(&"HorizonPage")
	left.size_flags_horizontal = SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 2
	split.add_child(left)
	var center := CenterContainer.new()
	left.add_child(center)
	var column := VBoxContainer.new()
	column.custom_minimum_size.x = 330
	center.add_child(column)
	if logo != null:
		var wordmark := TextureRect.new()
		wordmark.texture = logo
		wordmark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		wordmark.custom_minimum_size.y = 110
		wordmark.accessibility_name = "THE LAST WORLD ― 終焉の彼方 ―"
		column.add_child(wordmark)
	else:
		var wordmark := Parts.label("THE LAST WORLD", &"HorizonTitle")
		wordmark.add_theme_font_size_override("font_size", 36)
		column.add_child(wordmark)
		column.add_child(Parts.label("― 終焉の彼方 ―", &"HorizonSection"))
	var gap := Control.new()
	gap.custom_minimum_size.y = 24
	column.add_child(gap)
	new_game = Parts.button("はじめから", true)
	resume = Parts.button("つづきから")
	settings = Parts.button("設定")
	quit = Parts.button("終了")
	settings.disabled = not can_settings
	quit.disabled = not can_quit
	settings.tooltip_text = "設定は利用できません。" if settings.disabled else ""
	quit.tooltip_text = "この環境ではゲームから終了できません。" if quit.disabled else ""
	for button: Button in [new_game, resume, settings, quit]:
		column.add_child(button)
	status = Parts.label("", &"HorizonMuted", true)
	status.custom_minimum_size.y = 50
	column.add_child(status)

	var picture := TextureRect.new()
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.texture = art
	picture.mouse_filter = MOUSE_FILTER_IGNORE
	var backing := StyleBoxFlat.new()
	backing.bg_color = ThemeTokens.INK_NAVY
	var right := PanelContainer.new()
	right.add_theme_stylebox_override("panel", backing)
	right.size_flags_horizontal = SIZE_EXPAND_FILL
	right.size_flags_stretch_ratio = 3
	right.add_child(picture)
	split.add_child(right)
