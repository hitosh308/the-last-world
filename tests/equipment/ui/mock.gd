extends Control

const Growth := preload("res://scenes/lynx/growth.tscn")
const Port := preload("res://tests/equipment/ui/mock_growth_port.gd")


func _ready() -> void:
	var screen := Growth.instantiate()
	screen.bind_growth_port(Port.new())
	screen.close_requested.connect(get_tree().quit)
	add_child(screen)
