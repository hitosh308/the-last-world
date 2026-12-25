extends "res://src/game/vsl/presentation_port.gd"
## Draw pose cues in H2's native pixel canvas. The existing port owns the timer and receipt.

const H2 := preload("res://src/view/vsl/ui/exploration/exploration_h2.gd")
const POSE_ASSETS := ["astera_cue_art_abduction", "astera_cue_art_rescue"]

var _world: WeakRef
var _replacements: Dictionary
var _showing_pose := false


func _init(bundle: Dictionary, surface: View, host: Host, world: H2, replacements: Dictionary) -> void:
	super(bundle, surface, host, world.cell_to_viewport)
	_world = weakref(world)
	_replacements = replacements.duplicate(true)


func _show_cue(view: View, step: Dictionary) -> void:
	var cue: Dictionary = _tables["cues"].get(step.get("cue_id"), {})
	if cue.get("visual_asset_id") not in POSE_ASSETS:
		super(view, step)
		return

	var pose := _assets.resolve(cue["visual_asset_id"], "effect_texture")
	if pose["error"] != null:
		_finish("failed", pose["error"])
		return
	var world: H2 = _world.get_ref()
	var projection := _host.projection()
	var placement_id: String = step.get("target_placement_id", "")
	var placement: Dictionary = projection.get("placements", {}).get(placement_id, {})
	# Bind the actual actor/placement IDs in the composition root. An empty ID denotes the player.
	var hidden: Array = _replacements.get(cue["id"], {}).get(placement_id, [])
	if world == null or not placement.get("enabled", false) or hidden.is_empty():
		_fail("invalid_projection", "cue.target_placement_id", "The pose needs an active target and replacement bindings.")
		return
	for id: String in hidden:
		if not id.is_empty() and not projection["placements"].has(id):
			_fail("invalid_projection", "cue.target_placement_id", "The replacement placement is absent.")
			return
	for clip: Dictionary in pose["definition"]["clips"]:
		if clip["id"] == cue["clip_id"]:
			var frames := _clip_frames(pose["resource"], pose["definition"]["frames"], clip["frames"])
			_showing_pose = true
			world.show_pose(projection["map"]["id"], placement_id, hidden, frames, view.timer)
			view.show_cue(cue["duration_ms"], null, [], false, Callable())
			return
	_fail("invalid_reference", "cue.clip_id", "The approved pose clip is absent.")


func _clear() -> void:
	if _showing_pose:
		var world: H2 = _world.get_ref()
		if world != null:
			world.clear_pose()
		_showing_pose = false
	super()
