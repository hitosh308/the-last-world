extends Node2D

const FieldLoader := preload("res://src/data/field_loader.gd")
const Movement := preload("res://src/domain/movement.gd")

@onready var _field := $Field
@onready var _hud := $UI/HUD

var _movement: Movement


func _ready() -> void:
	var result := FieldLoader.load_field()
	if result.has("error"):
		_hud.show_error(result["error"])
		set_physics_process(false)
		return

	var data: Dictionary = result["data"]
	_movement = Movement.new(data["spawn"], data["movement_speed"])
	_hud.show_field(data["field_name"], data["field_description"])
	_present(false)


func _physics_process(delta: float) -> void:
	var previous := _movement.position
	var direction := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	_movement.advance(direction, delta)
	_present(_movement.position != previous)


func _present(moving: bool) -> void:
	_field.show_position(_movement.position)
	_hud.show_position(_movement.position, moving)
