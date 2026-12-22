extends RefCounted

const FIELD_SIZE := Vector2(718, 412)
const PLAYABLE_AREA := Rect2(Vector2(24, 24), FIELD_SIZE - Vector2(48, 48))

var position: Vector2
var speed: float


func _init(spawn: Vector2, units_per_second: float) -> void:
	position = spawn.clamp(PLAYABLE_AREA.position, PLAYABLE_AREA.end)
	speed = units_per_second


func advance(direction: Vector2, delta: float) -> void:
	if delta <= 0.0:
		return

	var heading := direction.limit_length()
	var minimum := PLAYABLE_AREA.position
	var maximum := PLAYABLE_AREA.end
	position = Vector2(
		clampf(position.x + heading.x * speed * delta, minimum.x, maximum.x),
		clampf(position.y + heading.y * speed * delta, minimum.y, maximum.y)
	)
