extends Sprite2D

const WALK := preload("res://assets/exploration/design/player_walk.png")
const CELL := 32
const STEP_LENGTH := 17.0
const MIN_MOTION_SQUARED := 0.01

enum Facing { DOWN, LEFT, RIGHT, UP }

var _facing := Facing.DOWN
var _stride := 0.0


func enable_walk() -> void:
	texture = WALK
	# The planted sole at (16, 26) sits on the existing world position.
	offset = Vector2(0, -10)
	region_filter_clip_enabled = true
	_facing = Facing.DOWN
	rest()


func rest() -> void:
	_stride = 0.0
	_show_frame(0)


func show_motion(direction: Vector2, displacement: Vector2) -> void:
	var moving := displacement.length_squared() >= MIN_MOTION_SQUARED
	var heading := displacement if moving else direction
	var facing := _facing
	if not heading.is_zero_approx():
		if absf(heading.x) > absf(heading.y):
			facing = Facing.LEFT if heading.x < 0.0 else Facing.RIGHT
		else:
			facing = Facing.UP if heading.y < 0.0 else Facing.DOWN
	if facing != _facing:
		_facing = facing
		_stride = 0.0
	if moving:
		_stride = fmod(_stride + displacement.length(), 4 * STEP_LENGTH)
		_show_frame(1 + floori(_stride / STEP_LENGTH))
	else:
		rest()


func _show_frame(column: int) -> void:
	region_rect = Rect2(column * CELL, _facing * CELL, CELL, CELL)
