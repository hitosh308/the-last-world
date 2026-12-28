extends Control
## An optional direct-rendered map layer clipped to the same fitted area as HORIZON.

const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const Harbor := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_state.gd")
const Canvas := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_canvas.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const World := preload("res://src/game/vsl/world_projection.gd")

const REPLACED := ["bakery", "lighthouse", "white_lever", "keeper_terminal", "hatch", "cargo_cart", "quay_crates",
	"mooring_post", "south_bollard", "stair_rail", "bridge_gate", "guide_inner", "guide_middle", "guide_outer"]

var _catalog: Catalog
var _state := Harbor.new()
var _canvas: Canvas
var _frame: Dictionary
var _location: Dictionary
var _dirty := false
var _usable := true
var _fits_projection := true


static func open() -> Control:
	var catalog := Catalog.release() as Catalog
	if (catalog == null and OS.has_feature("editor") and "--harbor-illustrated-local" in OS.get_cmdline_user_args()):
		catalog = Catalog.preview() as Catalog
	if catalog == null:
		return null
	var layer := new()
	layer._catalog = catalog
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.clip_contents = true
	layer.hide()
	return layer


func show_world(frame: Dictionary) -> void:
	_frame = frame
	_dirty = true


func show_position(location: Dictionary) -> void:
	_location = location


func present(coordinates: Coordinates, suspended: bool, delta: float) -> bool:
	var map_region := Rect2(Harbor.LIVE_EXTENT.position * Coordinates.TILE, Harbor.LIVE_EXTENT.size * Coordinates.TILE)
	var camera_rect := Rect2(coordinates.camera_origin, Vector2(Coordinates.SIZE))
	visible = (not suspended and _usable and coordinates.fitted_rect.has_area()
		and _location.get("map_id") == Harbor.MAP_ID and map_region.encloses(camera_rect)
		and _supported(_frame))
	if not visible:
		return false
	_state.adopt_position(_location)
	if _dirty or _canvas == null:
		_state.adopt_projection(_frame)
		_dirty = false
		if _canvas == null:
			_canvas = Canvas.new()
			add_child(_canvas)
			_usable = _canvas.setup(_state, _catalog)
		else:
			_fits_projection = _canvas.verify_layout()
			if _fits_projection:
				_canvas.refresh()
	if not _usable or not _fits_projection:
		hide()
		return false
	var region := coordinates.fitted_rect
	position = region.position
	size = region.size
	_canvas.scale = region.size / Vector2(Coordinates.SIZE)
	_canvas.position = -coordinates.camera_origin * _canvas.scale
	_canvas.sync_water_transform()
	_canvas.animate(delta, 0.0, false)
	return true


static func _supported(frame: Dictionary) -> bool:
	if frame.is_empty() or frame["map"]["id"] != Harbor.MAP_ID:
		return false
	var placements: Dictionary = frame["placements"]
	if not REPLACED.all(func(id: String) -> bool: return placements.has(id)):
		return false
	# The representative shoreline depicts a closed bridge and an unobstructed road.
	# Keep the original camera and actors for the later bridge and evacuation variants.
	return (placements["bridge_gate"]["enabled"] and World.walkable(frame, Vector2i(13, 10))
		and placements["cargo_cart"]["enabled"]
		and placements["cargo_cart"]["asset_id"] == "astera_object_cargo_cart")
