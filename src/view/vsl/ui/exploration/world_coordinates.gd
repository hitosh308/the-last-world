extends RefCounted
## Logical positions use cell corners as integers. A placement's feet are at cell + 0.5.

const SIZE := Vector2i(480, 270)
const TILE := 24
const ACTOR := 48
const CENTER := Vector2(0.5, 0.5)

var fitted_rect := Rect2()
var camera_origin := Vector2.ZERO
var map_cells := Vector2i.ZERO
var _focus := Vector2.ZERO
var _focus_right := float(SIZE.x)
var _protected_right := 0.0


## Fit in drawable pixels, then express the result in the presentation Control's space.
## The Control and the embedder are axis-aligned in this scene.
func fit(area: Vector2, local_to_pixels: Transform2D) -> void:
	var pixels := local_to_pixels * Rect2(Vector2.ZERO, area)
	# The window transform can turn a whole-pixel bound into a value like 640.00006.
	# Ignore this float residue before taking inward bounds for the drawable area.
	var residue := Vector2.ONE * 0.00025
	var first := (pixels.position - residue).ceil()
	var extent := ((pixels.end + residue).floor() - first).max(Vector2.ZERO)
	var available := minf(extent.x / SIZE.x, extent.y / SIZE.y)
	var factor := floorf(available) if available >= 1.0 else available
	var draw_size := Vector2(SIZE) * factor
	var start := first + ((extent - draw_size) / 2.0).floor()
	fitted_rect = local_to_pixels.affine_inverse() * Rect2(start, draw_size)


func follow(cells: Vector2i, feet: Vector2, protected_right := 0.0) -> void:
	map_cells = cells
	_focus = feet
	_protected_right = protected_right
	var map_px := Vector2(cells * TILE)
	var view_px := Vector2(SIZE)
	var focus_px := logical_to_world(feet)
	var wanted := focus_px - view_px / 2.0
	for axis in range(2):
		var travel := map_px[axis] - view_px[axis]
		camera_origin[axis] = roundf(travel / 2.0 if travel <= 0.0 else clampf(wanted[axis], 0.0, travel))
	# Small maps may leave world padding behind a HUD panel to keep the actor clear of it.
	camera_origin.x = maxf(camera_origin.x, ceilf(focus_px.x - _focus_right))
	if protected_right > 0.0 and _focus_right < SIZE.x:
		var wanted_shift := ceilf(protected_right - _focus_right)
		var actor_left := floorf(focus_px.x - ACTOR / 2.0)
		camera_origin.x = maxf(camera_origin.x, minf(wanted_shift, actor_left))


func limit_focus_right(limit: float) -> bool:
	if _focus_right == limit:
		return false
	_focus_right = limit
	if map_cells != Vector2i.ZERO:
		follow(map_cells, _focus, _protected_right)
	return true


static func logical_to_world(point: Vector2) -> Vector2:
	return point * TILE


func logical_to_local(point: Vector2) -> Vector2:
	var internal := logical_to_world(point) - camera_origin
	return fitted_rect.position + internal * fitted_rect.size / Vector2(SIZE)


## A null result denotes letterbox, small-map padding or the edge beyond the final cell.
func local_to_cell(point: Vector2) -> Variant:
	if not fitted_rect.has_point(point):
		return null
	var internal := (point - fitted_rect.position) * Vector2(SIZE) / fitted_rect.size
	var cell := Vector2i(((internal + camera_origin) / TILE).floor())
	return cell if Rect2i(Vector2i.ZERO, map_cells).has_point(cell) else null
