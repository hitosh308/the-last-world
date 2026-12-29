extends Node2D
## Renders an adopted WorldProjection using physical pixel units inside the SubViewport.

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Art := preload("res://src/view/vsl/ui/exploration/world_art.gd")

const BACKDROP := Color("#14232a")
const MISSING_TERRAIN := Color("#30474a")
const TARGET := Color("#f3d18b")

var coordinates: Coordinates
var art: Art
var player_asset_id: Variant

var _frame := {}
var _illustrated := false
var _illustrated_ids: Array
var _location := {}
var _target := ""
var _walking := false
var _milliseconds := 0.0
var _pose := {}
var _lift_shot := false
var _bridge_shot := ""
var _lab_door_bounds := Rect2()
var _guidance_timer: WeakRef
var _rescue_shot := ""
var _rescue_timer: WeakRef
const GUIDANCE_LIGHTS := ["guide_outer", "guide_middle", "guide_inner"]


func show_guidance(timer: Timer) -> bool:
	if not GUIDANCE_LIGHTS.all(func(id: String) -> bool: return _frame["placements"].has(id)):
		return false
	_guidance_timer = weakref(timer)
	_follow()
	set_process(true)
	queue_redraw()
	return true


func clear_guidance() -> void:
	if _guidance_timer == null:
		return
	_guidance_timer = null
	set_process(not _pose.is_empty() or _rescue_timer != null)
	_follow()
	queue_redraw()


func show_pose(map_id: String, placement_id: String, hidden: Array, frames: Array, timer: Timer) -> void:
	_pose = {"map_id": map_id, "target": placement_id, "hidden": hidden, "frames": frames, "timer": weakref(timer)}
	set_process(true)
	queue_redraw()


func clear_pose() -> void:
	_pose.clear()
	set_process(_guidance_timer != null or _rescue_timer != null)
	queue_redraw()


func show_lift_shot(active: bool) -> bool:
	var lift: Dictionary = _frame.get("placements", {}).get("lift", {})
	_lift_shot = active and _frame.get("map", {}).get("id") == "astera_harbor" and lift.get("enabled", false)
	_follow()
	queue_redraw()
	return _lift_shot


func show_rescue_shot(shot: String, timer: Timer = null) -> bool:
	var subject := "skiff" if shot in ["skiff", "sea_fall"] else "child_trapped"
	var placement: Dictionary = _frame.get("placements", {}).get(subject, {})
	if not shot.is_empty() and (_frame.get("map", {}).get("id") != "astera_harbor"
			or not placement.get("enabled", false)
			or (shot == "return_hold" and not _frame["placements"].has("rubble"))):
		return false
	_rescue_shot = shot
	_rescue_timer = weakref(timer) if timer != null else null
	set_process(not _pose.is_empty() or _guidance_timer != null or _rescue_timer != null)
	_follow()
	queue_redraw()
	return true


func show_bridge_shot(shot: String) -> bool:
	if not shot.is_empty() and (_frame.get("map", {}).get("id") != "astera_harbor"
			or not _frame["placements"].has_all(["bridge_edge", "bridge_far_plank",
				"stake", "mina", "child_trapped", "map_tube", "skiff"])):
		return false
	_bridge_shot = shot
	queue_redraw()
	return true


func _ready() -> void:
	set_process(false)


func _process(_delta: float) -> void:
	queue_redraw()


func show_world(frame: Dictionary) -> void:
	_frame = frame
	if frame["map"]["id"] != "astera_harbor":
		_lift_shot = false
		_rescue_shot = ""
		_rescue_timer = null
		_bridge_shot = ""
	_lab_door_bounds = _object_bounds(frame["placements"].get("lab_door", {})) if frame["map"]["id"] == "astera_lab" else Rect2()
	_follow()
	queue_redraw()


func show_position(location: Dictionary, speed: float, reset: bool) -> void:
	var travelled := 0.0
	if not reset and location["map_id"] == _location.get("map_id"):
		travelled = _feet(location).distance_to(_feet(_location))
	var walking := travelled > 0.0 and speed > 0.0
	if reset or walking != _walking or location["facing"] != _location.get("facing"):
		_milliseconds = 0.0
	if walking:
		_milliseconds += travelled / speed * 1000.0
	_walking = walking
	_location = location
	_follow()
	queue_redraw()


func idle() -> void:
	if _walking:
		_walking = false
		_milliseconds = 0.0
		queue_redraw()


func show_target(id: String) -> void:
	if _target != id:
		_target = id
		queue_redraw()


func _follow() -> void:
	if _frame.is_empty() or _location.get("map_id") != _frame["map"]["id"]:
		return
	var map: Dictionary = _frame["map"]
	var focus := _feet(_location)
	if _guidance_timer != null:
		var cell: Array = _frame["placements"]["guide_middle"]["cell"]
		focus = Vector2(cell[0], cell[1]) + Coordinates.CENTER
	elif _lift_shot:
		var cell: Array = _frame["placements"]["lift"]["cell"]
		focus = Vector2(cell[0], cell[1]) + Coordinates.CENTER
	elif _rescue_shot in ["skiff", "child_trapped", "prepare_tool", "sea_fall"]:
		var subject := "child_trapped" if _rescue_shot in ["child_trapped", "prepare_tool"] else "skiff"
		var cell: Array = _frame["placements"][subject]["cell"]
		focus = Vector2(cell[0], cell[1]) + Coordinates.CENTER
		if subject == "skiff":
			focus.y += 1.5
	elif _rescue_shot == "return_hold":
		var cell: Array = _frame["placements"]["rubble"]["cell"]
		focus = Vector2(cell[0], cell[1]) + Coordinates.CENTER
	coordinates.follow(Vector2i(map["width_cells"], map["height_cells"]), focus, _lab_door_bounds.end.x)


func _object_bounds(placement: Dictionary) -> Rect2:
	if art == null or not placement.get("enabled", false):
		return Rect2()
	var asset := art.get_asset(placement["asset_id"], "map_object")
	var frame: Dictionary = asset.get("frames", {}).get(asset.get("default_frame_id"), {})
	if frame.is_empty():
		return Rect2()
	var cell: Array = placement["cell"]
	var feet := Coordinates.logical_to_world(Vector2(cell[0], cell[1]) + Coordinates.CENTER).round()
	return Rect2(feet - frame["anchor"], frame["rect"].size)


func set_illustration(active: bool, replaced: Array) -> void:
	_illustrated = active
	_illustrated_ids = replaced if active else []
	queue_redraw()


func _draw() -> void:
	if not _illustrated:
		draw_rect(Rect2(Vector2.ZERO, Vector2(Coordinates.SIZE)), BACKDROP)
	if _frame.is_empty() or art == null or _location.get("map_id") != _frame["map"]["id"]:
		return

	var origin := coordinates.camera_origin
	draw_set_transform(-origin)
	if not _illustrated:
		var tile := Vector2.ONE * Coordinates.TILE
		var first := Vector2i((origin / tile).floor()).max(Vector2i.ZERO)
		var last := Vector2i(((origin + Vector2(Coordinates.SIZE)) / tile).ceil()).min(coordinates.map_cells)
		for layer: Dictionary in _frame["terrain_layers"]:
			var asset := art.get_asset(layer["tileset_asset_id"], "tileset")
			for y in range(first.y, last.y):
				for x in range(first.x, last.x):
					var id: Variant = layer["tiles"][y][x]
					if id == null:
						continue
					var top_left := Vector2(x, y) * tile
					if not _draw_frame(asset, id, top_left):
						draw_rect(Rect2(top_left, tile), MISSING_TERRAIN)

	var lights := 0
	if _guidance_timer != null:
		var timer: Timer = _guidance_timer.get_ref()
		if timer != null:
			lights = clampi(1 + floori((timer.wait_time - timer.time_left) / 0.40), 0, GUIDANCE_LIGHTS.size())
	var actors: Array[Dictionary] = []
	var pose := _active_pose()
	var hidden: Array = pose.get("hidden", [])
	if not pose.is_empty():
		actors.append(pose)
	for placement: Dictionary in _frame["placements"].values():
		var preview_rubble: bool = placement["id"] == "rubble" and _rescue_shot == "return_hold"
		if (not _show_placement(placement) or placement["kind"] == "activation" or placement["id"] in hidden
				or (placement["id"] in _illustrated_ids and not preview_rubble)):
			continue
		var cell: Array = placement["cell"]
		var kind := "actor_sprite" if placement["kind"] == "npc" else "map_object"
		var asset: Variant = _placement_asset(placement)
		var light := GUIDANCE_LIGHTS.find(placement["id"])
		if light >= 0 and light < lights:
			asset = "astera_event_guidance_white"
		var feet := Vector2(cell[0], cell[1]) + Coordinates.CENTER
		if _rescue_shot == "sea_fall" and placement["id"] == "skiff":
			feet.x += 3.0 * _skiff_departure()
		if placement["id"] == "child_trapped" and _bridge_shot in ["reach", "stake", "planks"]:
			feet += Vector2(0.46, 0.18)
		actors.append({"id": placement["id"], "feet": feet,
			"asset": asset, "kind": kind, "clip": "idle_" + placement["facing"], "ms": 0.0})
	if _location.get("map_id") == _frame["map"]["id"] and "" not in hidden:
		var rescue_asset := _rescue_player_asset()
		if not rescue_asset.is_empty():
			actors.append({"id": "", "feet": _feet(_location), "asset": rescue_asset, "kind": "map_object"})
		else:
			actors.append({"id": "", "feet": _feet(_location), "asset": player_asset_id, "kind": "actor_sprite",
				"clip": ("walk_" if _walking else "idle_") + _location["facing"], "ms": _milliseconds})
	actors.sort_custom(_feet_order)
	var foreground_target: bool = _frame["map"]["id"] == "astera_harbor" and _target in ["child_trapped", "upper_alley"]
	if not foreground_target:
		_draw_target()
	for actor: Dictionary in actors:
		var feet := Coordinates.logical_to_world(actor["feet"]).round()
		if actor.has("texture"):
			draw_texture(actor["texture"], feet - Vector2(actor["anchor"]))
			continue
		var asset := art.get_asset(actor["asset"], actor["kind"])
		var frame_id: Variant = asset.get("default_frame_id") if actor["kind"] == "map_object" else (
			Art.clip_frame(asset, actor["clip"], actor["ms"]))
		if not _draw_frame(asset, frame_id, feet):
			# Small diagnostic silhouettes also make absent optional art legible in a fixture.
			draw_rect(Rect2(feet - Vector2(4, 10), Vector2(8, 10)), Color("#94b8ae"))
			draw_rect(Rect2(feet - Vector2(2, 14), Vector2(4, 4)), Color("#e5d4b3"))
	_draw_bridge_tube()
	if foreground_target:
		_draw_target()


func _placement_asset(placement: Dictionary) -> Variant:
	if _lift_shot and placement["id"] == "lift":
		return "astera_event_lift_closed"
	if not _bridge_shot.is_empty():
		match placement["id"]:
			"bridge_far_plank":
				if _bridge_shot != "reach" and _bridge_shot != "stake":
					return "astera_event_bridge_lifted"
			"bridge_edge":
				if _bridge_shot in ["flight", "caught", "departed"]:
					return "astera_event_bridge_broken"
			"child_trapped":
				if _bridge_shot in ["reach", "stake", "planks"]:
					return "astera_pose_child_reach"
	return placement.get("asset_id")


func _carrying_child() -> bool:
	return _rescue_shot in ["carry", "sea_fall", "return_hold", "return_party"]


func _rescue_player_asset() -> String:
	if _rescue_shot == "prepare_tool":
		return "astera_pose_kai_twohand_tool"
	return "astera_pose_kai_carry_rescue_r2" if _carrying_child() else ""


func _show_placement(placement: Dictionary) -> bool:
	if not _bridge_shot.is_empty():
		return _bridge_visible(placement)
	match placement["id"]:
		"child_trapped":
			return placement["enabled"] and not _carrying_child()
		"skiff":
			return placement["enabled"] and _rescue_shot not in ["return_hold", "return_party"] and _skiff_departure() < 1.0
		"rubble":
			return placement["enabled"] or _rescue_shot == "return_hold"
	return placement["enabled"]


func _skiff_departure() -> float:
	var timer: Timer = _rescue_timer.get_ref() if _rescue_timer != null else null
	return clampf((timer.wait_time - timer.time_left) / 0.38, 0.0, 1.0) if timer != null else 0.0


func _bridge_visible(placement: Dictionary) -> bool:
	if not _bridge_shot.is_empty():
		match placement["id"]:
			"stake": return _bridge_shot != "reach"
			"mina": return placement["enabled"] and _bridge_shot != "departed"
			"bridge_far_plank": return placement["enabled"] and _bridge_shot != "departed"
			"child_trapped": return true
			"skiff": return _bridge_shot == "departed"
			"map_tube": return false
	return placement["enabled"]


func _draw_bridge_tube() -> void:
	if _bridge_shot not in ["flight", "caught", "departed"]:
		return
	var hand := _feet(_location) + Vector2(0.30, -0.62)
	var point := hand
	if _bridge_shot == "flight" and not _pose.is_empty():
		var timer: Timer = _pose["timer"].get_ref()
		if timer != null:
			var elapsed := timer.wait_time - timer.time_left
			var travel := clampf((elapsed - 0.22) / 0.47, 0.0, 1.0)
			var cell: Array = _frame["placements"]["mina"]["cell"]
			var from := Vector2(cell[0] + 0.25, cell[1] - 0.20)
			point = from.lerp(hand, travel) - Vector2(0.0, 0.81 * sin(PI * travel))
	var asset := art.get_asset("astera_event_map_tube", "map_object")
	_draw_frame(asset, asset.get("default_frame_id"), Coordinates.logical_to_world(point).round())


func _active_pose() -> Dictionary:
	if _frame.is_empty() or _pose.get("map_id") != _frame["map"]["id"]:
		return {}
	var timer: Timer = _pose["timer"].get_ref()
	var target: Dictionary = _frame["placements"].get(_pose["target"], {})
	if timer == null or not target.get("enabled", false):
		return {}
	var elapsed := (timer.wait_time - timer.time_left) * 1000.0
	var cell: Array = target["cell"]
	var frames: Array = _pose["frames"]
	for index in frames.size():
		var frame: Dictionary = frames[index]
		elapsed -= frame["duration_ms"]
		if elapsed < 0.0 or index == frames.size() - 1:
			return frame.merged({"id": target["id"], "feet": Vector2(cell[0], cell[1]) + Coordinates.CENTER,
				"hidden": _pose["hidden"]})
	return {}


func _draw_target() -> void:
	var target: Dictionary = _frame["interaction_targets"].get(_target, {})
	if target.is_empty():
		return
	var cell: Array = target["cell"]
	var top_left := Coordinates.logical_to_world(Vector2(cell[0], cell[1]))
	var width := float(Coordinates.TILE)
	for corner: Vector2 in [Vector2.ZERO, Vector2(width - 1, 0), Vector2(0, width - 1), Vector2.ONE * (width - 1)]:
		var point := top_left + corner
		var dx := 5.0 if corner.x == 0.0 else -4.0
		var dy := 5.0 if corner.y == 0.0 else -4.0
		draw_rect(Rect2(point + Vector2(minf(dx, 0), 0), Vector2(absf(dx), 1)), TARGET)
		draw_rect(Rect2(point + Vector2(0, minf(dy, 0)), Vector2(1, absf(dy))), TARGET)


func _draw_frame(asset: Dictionary, id: Variant, anchor: Vector2) -> bool:
	var frame: Dictionary = asset.get("frames", {}).get(id, {})
	if frame.is_empty():
		return false
	var source: Rect2 = frame["rect"]
	draw_texture_rect_region(asset["texture"], Rect2(anchor - frame["anchor"], source.size), source)
	return true


static func _feet_order(a: Dictionary, b: Dictionary) -> bool:
	if a["feet"].y == b["feet"].y:
		return a["id"] < b["id"]
	return a["feet"].y < b["feet"].y


static func _feet(location: Dictionary) -> Vector2:
	var xy: Array = location["position_cell"]
	return Vector2(xy[0], xy[1])
