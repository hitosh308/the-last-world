extends PanelContainer

signal advance_requested
signal cancel_requested

@onready var picture: TextureRect = %Picture
@onready var caption: Label = %Caption
@onready var scroll: ScrollContainer = %CaptionScroll
@onready var advance: Button = %Advance
@onready var back: Button = %Back


func _ready() -> void:
	advance.pressed.connect(advance_requested.emit)
	back.pressed.connect(cancel_requested.emit)


func show_picture(texture: Texture2D, caption_text: String, cancellable: bool) -> void:
	picture.texture = texture
	caption.text = caption_text
	caption.visible = not caption_text.is_empty()
	scroll.visible = caption.visible
	scroll.scroll_vertical = 0
	back.visible = cancellable
	show()


func clear() -> void:
	hide()
	picture.texture = null
	caption.text = ""
