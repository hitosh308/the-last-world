extends RefCounted
## Resolve only IDs from the validated bundle and cache their indexed, native-size frames.

const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")

signal issue_detected(issue: Dictionary)

var _resolver: Resolver
var _cache := {}


func _init(bundle: Dictionary) -> void:
	_resolver = Resolver.new(bundle)


func get_asset(id: Variant, kind: String) -> Dictionary:
	if id == null:
		return {}
	var key := [id, kind]
	if _cache.has(key):
		return _cache[key]
	var resolved := _resolver.resolve(id, kind)
	var issue: Variant = resolved["error"]
	if issue == null:
		var frames := {}
		var clips := {}
		var expected := Coordinates.TILE if kind == "tileset" else Coordinates.ACTOR
		for frame: Dictionary in resolved["definition"]["frames"]:
			var box: Array = frame["rect_px"]
			if kind != "map_object" and (int(box[2]) != expected or int(box[3]) != expected):
				issue = {"code": "invalid_frame_size", "path": "assets.%s.frames.%s" % [id, frame["id"]],
					"message": "Expected a %d × %d pixel frame for %s." % [expected, expected, kind]}
				break
			var anchor: Array = [0, 0] if kind == "tileset" else frame["anchor_px"]
			frames[frame["id"]] = {"rect": Rect2(box[0], box[1], box[2], box[3]),
				"anchor": Vector2(anchor[0], anchor[1])}
		if issue == null:
			for clip: Dictionary in resolved["definition"].get("clips", []):
				clips[clip["id"]] = clip
			_cache[key] = {"texture": resolved["resource"], "frames": frames, "clips": clips,
				"default_frame_id": resolved["definition"].get("default_frame_id")}
			return _cache[key]
	_cache[key] = {}
	issue_detected.emit(issue)
	return {}


static func clip_frame(asset: Dictionary, clip_id: String, milliseconds: float) -> Variant:
	var clip: Dictionary = asset.get("clips", {}).get(clip_id, {})
	if clip.is_empty():
		return null
	var length := 0
	for frame: Dictionary in clip["frames"]:
		length += frame["duration_ms"]
	var elapsed := fposmod(milliseconds, length) if clip["loop"] else minf(milliseconds, length - 1)
	for frame: Dictionary in clip["frames"]:
		if elapsed < frame["duration_ms"]:
			return frame["frame_id"]
		elapsed -= frame["duration_ms"]
	return null
