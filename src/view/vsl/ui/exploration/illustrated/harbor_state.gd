extends RefCounted
## Presentation snapshot. Movement and world state remain owned by the controller and RunHost.

const World := preload("res://src/game/vsl/world_projection.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")

const MAP_ID := "astera_harbor"
const CELL := Coordinates.TILE
const EXTENT := Rect2i(10, 0, 24, 19)
const LIVE_EXTENT := Rect2i(0, 0, 34, 19)
const BRIDGE_APPROACH := [Vector2i(25, 12), Vector2i(26, 12)]
const START := Vector2(17.5, 7.5)
const SPEED := 4.0
const TARGETS := ["white_lever", "keeper_terminal"]

var feet := START
var facing := "north"
var guidance := false
var closed := false
var frame: Dictionary
var target := ""
var trial := false


func adopt_projection(projection: Dictionary) -> void:
	frame = projection
	var placements: Dictionary = projection["placements"]
	closed = placements["stair_rail"]["enabled"]
	guidance = placements["guide_middle"]["asset_id"] == "astera_event_guidance_white"


func adopt_position(location: Dictionary) -> void:
	var cell: Array = location["position_cell"]
	feet = Vector2(cell[0], cell[1])
	facing = location["facing"]


func walkable(cell: Vector2i) -> bool:
	var extent := EXTENT if trial else LIVE_EXTENT
	return extent.has_point(cell) and World.walkable(frame, cell)


func bridge_deck_visible() -> bool:
	return not trial and not frame["placements"]["bridge_gate"]["enabled"]


func nearby() -> String:
	return target
