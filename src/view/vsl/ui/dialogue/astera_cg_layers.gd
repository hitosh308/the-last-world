extends "res://src/view/vsl/ui/dialogue/astera_cg_motion.gd"
## Layered staging for the window and harbor shots. With no registered layers,
## the original plates and receiver timing remain available.

const WINDOW_LAYERS := [
    "cg01_glass_base", "cg01_glove", "cg01_fog_privacy", "cg01_shutter",
    "cg01_receiver_hd_off_r002", "cg01_receiver_hd_emission_r002",
]
const WIND_LAYERS := [
    "cg02_calm_plate", "cg02_wall_repaired", "cg02_hull", "cg02_harbor_foreground",
    "cg02_original_clothless", "cg02_white_cloth", "cg02_window_lights",
]

var _layers: Dictionary
var _glow := TextureRect.new()

func _ready() -> void:
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = additive
	_glow.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_glow.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_glow.hide()
	add_child(_glow)
	resized.connect(_place_glow)

func install_layers(layers: Dictionary) -> void:
	_layers = layers


func begin(shot: String, plate: Texture2D, receiver_off: Texture2D, receiver_on: Texture2D) -> void:
	var uses_window := shot == WINDOW and not _layers.is_empty()
	_glow.texture = _layers.get("cg01_receiver_hd_emission_r002") if uses_window else null
	if uses_window:
		super(shot, plate, _layers["cg01_receiver_hd_off_r002"], _glow.texture)
	else:
		super(shot, plate, receiver_off, receiver_on)


func clear() -> void:
	_layers = {}
	super()


func render_at(seconds: float) -> void:
	super(seconds)
	if not _layers.is_empty() and _plate != null and _shot == WINDOW and seconds < 5.0:
		show()
	if not _layers.is_empty() and _plate != null and _shot == WIND and seconds < 8.5:
		show()
	_glow.visible = _glow.texture != null and phase == "receiver" and receiver_light > 0.0
	_place_glow()

func _place_glow() -> void:
	if not _glow.visible or _plate == null:
		return
	var box := _receiver_box(_image_frame(_plate.get_size(), size))
	_glow.position = box.position
	_glow.size = box.size
	_glow.modulate.a = receiver_light

func _draw() -> void:
	if _plate == null:
		return
	var frame := _image_frame(_plate.get_size(), size)
	if not frame.has_area():
		return
	if not _layers.is_empty() and _shot == WINDOW and _seconds < 5.0:
		_draw_window(frame)
	elif not _layers.is_empty() and _shot == WIND and _seconds < 8.5:
		_draw_wind(frame)
	else:
		super()

func _draw_window(frame: Rect2) -> void:
	var reach := smoothstep(1.2, 2.5, _seconds) - smoothstep(2.6, 3.8, _seconds)
	var native := _plate.get_size()
	draw_texture_rect(_layers["cg01_glass_base"], frame, false)
	var glove := frame
	glove.position += Vector2(2.67, -2.67) * frame.size / native * reach
	draw_texture_rect(_layers["cg01_glove"], glove, false)
	draw_texture_rect(_plate, frame, false, Color(1, 1, 1, 1.0 - 0.55 * minf(1.0, reach * 2.0)))
	draw_texture_rect(_layers["cg01_fog_privacy"], frame, false, Color(1, 1, 1, 0.85 + 0.12 * sin(_seconds * 1.6)))
	var cover := smoothstep(3.8, 5.0, _seconds)
	if cover > 0.0:
		_draw_band(_layers["cg01_shutter"], frame, 1.0 - cover, 1.0, 0.0, cover, 1.0)

func _draw_wind(frame: Rect2) -> void:
	draw_texture_rect(_layers["cg02_calm_plate"], frame, false)
	var reveal := smoothstep(0.0, 2.6, _seconds)
	var crest := clampf((470.0 - 490.0 * reveal) / 563.0, -0.08, 1.0)
	if reveal > 0.0:
		_draw_band(_layers["cg02_wall_repaired"], frame, maxf(crest + 0.08, 0.0), 1.0,
			maxf(crest + 0.08, 0.0), 1.0, 1.0)
		for segment in range(10):
			var lower := (crest - 0.045) + float(segment) * 0.0125
			var top := clampf(lower, 0.0, 1.0)
			var bottom := clampf(lower + 0.0125, 0.0, 1.0)
			_draw_band(_layers["cg02_wall_repaired"], frame, top, bottom, top, bottom,
				(float(segment) + 0.5) / 10.0)
	var ship := smoothstep(2.0, 5.5, _seconds)
	if ship > 0.0:
		var offset := 20.0 * (1.0 - ship) / 941.0
		_draw_band(_layers["cg02_hull"], frame, offset, 1.0, 0.0, 1.0 - offset, ship)
	draw_texture_rect(_layers["cg02_harbor_foreground"], frame, false)
	var restore := smoothstep(4.7, 5.5, _seconds)
	if restore > 0.0:
		draw_texture_rect(_layers["cg02_original_clothless"], frame, false, Color(1, 1, 1, restore))
	if _seconds >= 5.5:
		var elapsed := _seconds - 5.5
		var lift := sin(elapsed * PI / 3.0) * 10.0 * clampf((8.5 - _seconds) * 2.0, 0.0, 1.0)
		var attachment := frame.position + frame.size * Vector2(1060.0 / 1672.0, 425.0 / 941.0)
		var shear := -lift * frame.size.y / (941.0 * frame.size.x * (174.0 / 1672.0))
		var transform := Transform2D(Vector2(1, shear), Vector2(0, 1), Vector2(0, -attachment.x * shear))
		draw_set_transform_matrix(transform)
		draw_texture_rect(_layers["cg02_white_cloth"], frame, false)
		draw_set_transform_matrix(Transform2D.IDENTITY)
		draw_texture_rect(_layers["cg02_window_lights"], frame, false, Color(1, 1, 1, 0.32 + 0.28 * sin(elapsed * 4.0)))

func _draw_band(texture: Texture2D, frame: Rect2, source_top: float, source_bottom: float,
		dest_top: float, dest_bottom: float, alpha: float) -> void:
	if source_bottom <= source_top or dest_bottom <= dest_top:
		return
	var from := Rect2(0, source_top * texture.get_height(), texture.get_width(),
		(source_bottom - source_top) * texture.get_height())
	var to := Rect2(frame.position + Vector2(0, dest_top * frame.size.y),
		Vector2(frame.size.x, (dest_bottom - dest_top) * frame.size.y))
	draw_texture_rect_region(texture, to, from, Color(1, 1, 1, alpha))

func _draw_receiver(frame: Rect2) -> void:
	if _glow.texture == null:
		super(frame)
		return
	var fade := 1.0 - smoothstep(8.7, 9.7, _seconds)
	draw_rect(frame, Color.BLACK.lerp(SHUTTER, fade))
	draw_texture_rect(_receiver_off, _receiver_box(frame), false, Color(1, 1, 1, fade))

func _receiver_box(frame: Rect2) -> Rect2:
	var center := frame.position + frame.size * RECEIVER_CENTER
	var pulse := sin(_seconds * 96.0) * receiver_light * frame.size.x * 0.0017
	var extent := Vector2.ONE * frame.size.x * (266.0 / 1672.0)
	return Rect2(center - extent * 0.5 + Vector2(pulse, 0), extent)
