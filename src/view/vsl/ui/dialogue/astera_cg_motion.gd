extends Control
## Transitional composition using the two registered CG plates and the map receiver pair.

const WINDOW := "astera_cg01_opening_r1"
const WIND := "astera_cg02_wind_r1"
const STRIKES := [5.5, 6.5, 7.5]
const SHUTTER := Color("#151e2d")
const RECEIVER_CENTER := Vector2(0.5, 448.0 / 941.0)
# Below the ship, on Kai, the flags and the edge of the port.
const WIND_START := Rect2(0.04, 0.40, 0.58, 0.58)

var phase := ""
var receiver_light := 0.0

var _shot := ""
var _plate: Texture2D
var _receiver_off: Texture2D
var _receiver_on: Texture2D
var _seconds := 0.0


func begin(shot: String, plate: Texture2D, receiver_off: Texture2D, receiver_on: Texture2D) -> void:
	_shot = shot
	_plate = plate
	_receiver_off = receiver_off
	_receiver_on = receiver_on
	render_at(0.0)


func render_at(seconds: float) -> void:
	_seconds = seconds
	receiver_light = 0.0
	phase = ""
	if _plate != null:
		match _shot:
			WINDOW:
				phase = "window"
				if seconds >= 9.7:
					phase = "dark"
				elif seconds >= 5.0:
					phase = "receiver"
					if _receiver_off != null and _receiver_on != null:
						receiver_light = _strike_light(seconds)
				elif seconds >= 3.8:
					phase = "shutter"
			WIND:
				phase = "port" if seconds < 2.0 else ("reveal" if seconds < 5.5 else "plate")
	visible = phase in ["shutter", "receiver", "dark", "port", "reveal"]
	queue_redraw()


func clear() -> void:
	begin("", null, null, null)


func _draw() -> void:
	if _plate == null:
		return
	var frame := _image_frame(_plate.get_size(), size)
	if frame.has_area():
		match phase:
			"shutter":
				var height := frame.size.y * smoothstep(3.8, 5.0, _seconds)
				draw_rect(Rect2(frame.position, Vector2(frame.size.x, height)), SHUTTER)
			"receiver":
				_draw_receiver(frame)
			"dark":
				draw_rect(frame, Color.BLACK)
			"port", "reveal":
				var region := _wind_region(_seconds)
				var native := _plate.get_size()
				var source := Rect2(region.position * native, region.size * native)
				draw_texture_rect_region(_plate, frame, source)


func _draw_receiver(frame: Rect2) -> void:
	var fade := 1.0 - smoothstep(8.7, 9.7, _seconds)
	draw_rect(frame, Color.BLACK.lerp(SHUTTER, fade))
	if _receiver_off == null or _receiver_on == null:
		return
	var center := frame.position + frame.size * RECEIVER_CENTER
	var extent := frame.size.x * 0.12
	var box := Rect2(center - Vector2.ONE * extent * 0.5, Vector2.ONE * extent)
	draw_texture_rect(_receiver_off, box, false, Color(1, 1, 1, fade))
	if receiver_light > 0.0:
		draw_texture_rect(_receiver_on, box, false, Color(1, 1, 1, fade * receiver_light))


static func _strike_light(seconds: float) -> float:
	for peak: float in STRIKES:
		var offset := seconds - peak
		if offset >= -0.14 and offset < 0.34:
			return smoothstep(-0.14, 0.0, offset) * (1.0 - smoothstep(0.07, 0.34, offset))
	return 0.0


static func _wind_region(seconds: float) -> Rect2:
	var reveal := smoothstep(2.0, 5.5, seconds)
	return Rect2(WIND_START.position.lerp(Vector2.ZERO, reveal), WIND_START.size.lerp(Vector2.ONE, reveal))


static func _image_frame(texture_size: Vector2, view_size: Vector2) -> Rect2:
	var scale_factor := minf(view_size.x / texture_size.x, view_size.y / texture_size.y)
	var extent := texture_size * scale_factor
	return Rect2((view_size - extent) * 0.5, extent)
