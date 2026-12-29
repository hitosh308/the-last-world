extends RefCounted
## Temporary harbor views for the single, atomic alley-to-clinic event.

const World := preload("res://src/game/vsl/world_projection.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const HARBOR := "astera_harbor"
const BAKERY := "bakery_arrival"
const MEETING_CELL := Vector2i(4, 9)
const ARRIVAL_CUE := "astera_bakery_return"
const ENTRANCE_CUE := "astera_clinic_front_entrance"
const DIALOGUE := "toko_return"


static func project(bundle: Dictionary, state: Dictionary, shot: String) -> Dictionary:
	var frame := World.new().project(HARBOR, state, bundle)
	if frame["error"] != null:
		return frame
	var placements: Dictionary = frame["placements"]
	for id in ["toko", "port_worker", "child_red", "lux"]:
		if not placements.get(id, {}).get("enabled", false):
			return _error("パン屋前の会話に必要な人物が見つかりません。")
	if not placements.has("morning_child"):
		return _error("パン屋前の子どもの位置を確認できません。")
	# Reuse the child's bakery-side anchor. Each actor appears once in this view.
	placements["child_red"]["cell"] = placements["morning_child"]["cell"]
	placements["child_red"]["facing"] = "west"
	placements["morning_child"]["enabled"] = false
	placements["port_worker"]["cell"] = [7, 10]
	placements["port_worker"]["facing"] = "west"
	placements["lux"]["cell"] = [6, 10]
	placements["lux"]["facing"] = "west"
	var toko: Dictionary = placements["toko"]
	toko["facing"] = "south"
	if shot == ARRIVAL_CUE:
		toko["asset_id"] = "astera_pose_toko_ladle"
		toko["kind"] = "object"
	if shot == ENTRANCE_CUE:
		return _entrance(frame)
	var landing := World.landing(frame, BAKERY)
	if landing["error"] != null:
		return landing
	if not World.walkable(frame, MEETING_CELL):
		return _error("パン屋の前に近づけません。")
	if shot == ARRIVAL_CUE:
		return {"frame": frame, "location": landing["location"],
			"threshold": Vector2(MEETING_CELL) + Vector2(0.5, 0.5), "error": null}
	return {"frame": frame, "location": _location(MEETING_CELL, "north"), "error": null}


static func _entrance(frame: Dictionary) -> Dictionary:
	var front: Dictionary = frame["placements"].get("gable_house", {})
	if not front.get("enabled", false):
		return _error("診療所の入口を表示できません。")
	var threshold := Data.cell_key(front["cell"]) + Vector2i.DOWN
	var approach := threshold + Vector2i.DOWN
	if not World.walkable(frame, approach) or not World.walkable(frame, threshold):
		return _error("診療所の入口へ近づけません。")
	return {"frame": frame, "location": _location(approach, "north"),
		"threshold": Vector2(threshold) + Vector2(0.5, 0.5), "error": null}


static func _location(cell: Vector2i, facing: String) -> Dictionary:
	return {"map_id": HARBOR, "position_cell": [cell.x + 0.5, cell.y + 0.5], "facing": facing}


static func _error(message: String) -> Dictionary:
	return {"error": Data.error("invalid_projection", "astera_bakery_return", message)}
