extends "res://src/view/exploration_map.gd"


func restore_opened_chests(opened: Dictionary) -> void:
	_opened = opened.duplicate()
	queue_redraw()
