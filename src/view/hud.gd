extends Control

@onready var _field_name: Label = %FieldName
@onready var _field_description: Label = %FieldDescription
@onready var _coordinates: Label = %Coordinates
@onready var _movement_status: Label = %MovementStatus


func show_field(field_name: String, description: String) -> void:
	_field_name.text = field_name
	_field_description.text = description


func show_error(message: String) -> void:
	_field_name.text = "Data unavailable"
	_field_description.text = message
	_coordinates.text = "—"
	_movement_status.text = "Unavailable"


func show_position(position: Vector2, moving: bool) -> void:
	_coordinates.text = "X %03d  /  Y %03d" % [roundi(position.x), roundi(position.y)]
	_movement_status.text = "Moving" if moving else "Idle"
