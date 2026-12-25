extends Control

signal advance_requested
signal cancel_requested

const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var picture := TextureRect.new()
var caption := Components.label("", &"HorizonMuted", true)
var scroll := ScrollContainer.new()
var advance := Components.button("確認", true)
var back := Components.button("取消")


func _ready() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Tokens.INK_NAVY.darkened(0.65)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(backdrop)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	var content := VBoxContainer.new()
	add_child(content)
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.offset_left = 24.0
	content.offset_top = 20.0
	content.offset_right = -24.0
	content.offset_bottom = -14.0

	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	picture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(picture)

	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size.y = 48.0
	scroll.mouse_force_pass_scroll_events = false
	content.add_child(scroll)
	scroll.add_child(caption)
	caption.add_theme_color_override(&"font_color", Tokens.SURFACE)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.language = "ja"

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	content.add_child(actions)
	actions.add_child(back)
	actions.add_child(advance)
	back.pressed.connect(cancel_requested.emit)
	advance.pressed.connect(advance_requested.emit)


func show_picture(texture: Texture2D, caption_text: String, cancellable: bool) -> void:
	picture.texture = texture
	caption.text = caption_text
	scroll.visible = not caption_text.is_empty()
	caption.visible = scroll.visible
	scroll.scroll_vertical = 0
	back.visible = cancellable
	show()


func clear() -> void:
	hide()
	picture.texture = null
	caption.text = ""
	scroll.scroll_vertical = 0
