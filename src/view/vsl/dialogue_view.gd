extends PanelContainer

signal advance_requested
signal cancel_requested

@onready var portrait: TextureRect = %Portrait
@onready var speaker: Label = %Speaker
@onready var body: Label = %Body
@onready var scroll: ScrollContainer = %BodyScroll
@onready var advance: Button = %Advance
@onready var back: Button = %Back


func _ready() -> void:
	advance.pressed.connect(advance_requested.emit)
	back.pressed.connect(cancel_requested.emit)


func show_page(name_text: String, body_text: String, texture: Texture2D, last: bool, cancellable: bool) -> void:
	speaker.text = name_text
	speaker.visible = not name_text.is_empty()
	body.text = body_text
	portrait.texture = texture
	portrait.visible = texture != null
	advance.text = "閉じる" if last else "次へ"
	back.visible = cancellable
	scroll.scroll_vertical = 0
	show()


func clear() -> void:
	hide()
	portrait.texture = null
	speaker.text = ""
	body.text = ""
