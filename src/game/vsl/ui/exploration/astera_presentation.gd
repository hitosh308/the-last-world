extends "res://src/game/vsl/presentation_port.gd"
## Draw pose cues in H2's native pixel canvas. The existing port owns the timer and receipt.

const H2 := preload("res://src/view/vsl/ui/exploration/exploration_h2.gd")
const CgView := preload("res://src/view/vsl/ui/dialogue/cg.gd")
const CgLayers := preload("res://src/view/vsl/ui/dialogue/astera_cg_layers.gd")
const BakeryReturn := preload("res://src/game/vsl/ui/exploration/astera_bakery_return.gd")
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const ArmorDemonstration := preload("res://src/view/vsl/ui/dialogue/armor_demonstration.gd")
const AsteraMotion := preload("res://src/view/vsl/ui/dialogue/astera_cg_motion.gd")
const PROTECTED_CGS := [AsteraMotion.WINDOW, AsteraMotion.WIND]
const LOCATION_BACKDROPS := {
	"vs_s04_meet_researcher": ["eden_observatory", "vs_s04_eden_arrived", "observatory"],
	"vs_s06_observe_prisoner": ["novapolis_clinic", "vs_s06_clinic_arrived", "clinic"],
}
const POSE_ASSETS := [
	"astera_cue_art_abduction", "astera_cue_art_rescue",
	"astera_cue_art_mina_rescue_reach", "astera_cue_art_mina_throw",
]
const EMERGENCY_CUT := "astera_emergency_lever_cut"
const SEA_FALL := "astera_sea_wall_falls"
const DAWN_LIGHT := Color("#f8dfd5")
const CLINIC_NIGHT := Color("#a4b2d5")
const DAWN_CREW_CELL := Vector2i(7, 10)
const World := preload("res://src/game/vsl/world_projection.gd")
const RATE := 22050

var _world: WeakRef
var _replacements: Dictionary
var _showing_pose := false
var _showing_lift := false
var _bridge_shot := ""
var _blackout: ColorRect
var _bundle: Dictionary
var _return_shot := ""
var _scene_motion: Tween
var _scene_label: PanelContainer
var _rescue_shot := ""
var _sea_fade: Tween
var _first_light: Tween
var _dawn_crew_visible := false
var _location_backdrop: TextureRect
var _armor_demonstration: ArmorDemonstration


func _init(bundle: Dictionary, surface: View, host: Host, world: H2, replacements: Dictionary) -> void:
	super(bundle, surface, host, world.cell_to_viewport)
	_bundle = bundle
	_world = weakref(world)
	_replacements = replacements.duplicate(true)


func _show_cg(view: View, step: Dictionary) -> void:
	var epoch := _epoch
	super(view, step)
	var id: Variant = step.get("asset_id")
	if _kind != "show_cg" or _token.is_empty() or _epoch != epoch or id not in PROTECTED_CGS:
		return
	var cg := view.cg as CgView
	if cg == null:
		return
	if id == AsteraMotion.WINDOW:
		var off := _assets.resolve("astera_opening_receiver_off", "map_object")
		var on := _assets.resolve("astera_opening_receiver_on", "map_object")
		cg.start_playback(id, off["resource"] as Texture2D, on["resource"] as Texture2D,
			_load_cg_layers(CgLayers.WINDOW_LAYERS))
	else:
		cg.start_playback(id, null, null, _load_cg_layers(CgLayers.WIND_LAYERS))


func _load_cg_layers(names: Array) -> Dictionary:
	var layers := {}
	for key: String in names:
		var result := _assets.resolve("astera_chapter1_" + key, "cg")
		var texture := result["resource"] as Texture2D
		if result["error"] != null or texture == null:
			return {}
		layers[key] = texture
	return layers


func _show_page(view: View) -> void:
	if _page == 0:
		_show_location_backdrop(view)
	# The worker's line is the cut from the retreating beast to the closed lift.
	_show_lift(_dialogue_id == "beast_withdraws" and _page == 1)
	var bridge := ""
	match _dialogue_id:
		"bridge_reach": bridge = "reach"
		"bridge_stake": bridge = "stake" if _page == 0 else "planks"
		"map_tube_throw": bridge = "caught"
		"abduction": bridge = "departed"
	if not bridge.is_empty() and _at_main_bridge() and not _show_bridge_shot(bridge):
		return
	if _dialogue_id == BakeryReturn.DIALOGUE and _return_shot.is_empty():
		if not _show_return_shot(BakeryReturn.DIALOGUE, view):
			return
	if (_dialogue_id == "clinic_night" and _page == _pages.size() - 1
			and _at_story_point("astera_clinic", "vs_s03_back_at_bakery")):
		_show_first_light()
	if (_dialogue_id == "dawn_wrench" and _page == 0
			and _at_story_point("astera_harbor", "vs_s03_dawn_ready")):
		_show_dawn_crew()
	var shot := ""
	match _dialogue_id:
		"two_hands":
			shot = "skiff" if _page == 0 else "child_trapped"
			if _page == _pages.size() - 1:
				shot = "prepare_tool"
		"skiff_leaves": shot = "carry"
		"return_under_rubble": shot = "return_hold" if _page == 0 else "return_party"
	if not shot.is_empty() and not _show_rescue_shot(shot):
		_fail("invalid_projection", "astera_rescue_shot", "救助の場面を表示できません。")
		return
	super(view)
	if not _token.is_empty() and _page == 0:
		if _dialogue_id == "vs_s06_test_empty_armor" and _at_story_point("novapolis_clinic", "vs_s06_test_armor_ready"):
			_show_armor_demo(view, false)
		elif _dialogue_id == "vs_s06_lift_exterior_clasp" and _at_story_point("novapolis_clinic", "vs_s06_clasp_identified"):
			_show_armor_demo(view, true)


func _show_location_backdrop(view: View) -> void:
	var scene: Array = LOCATION_BACKDROPS.get(_dialogue_id, [])
	if scene.is_empty() or not _at_story_point(scene[0], scene[1]):
		return
	var result := _assets.resolve("astera_chapter1_" + scene[2], "cg")
	if result["error"] != null or not result["resource"] is Texture2D:
		return
	_location_backdrop = TextureRect.new()
	_location_backdrop.texture = result["resource"]
	_location_backdrop.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_location_backdrop.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_location_backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	view.add_child(_location_backdrop)
	view.move_child(_location_backdrop, 0)
	_location_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _show_armor_demo(view: View, cut: bool) -> void:
	_armor_demonstration = ArmorDemonstration.new()
	_armor_demonstration.cut = cut
	view.add_child(_armor_demonstration)
	_armor_demonstration.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_armor_demonstration.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	_armor_demonstration.position.y = 28


func _show_lift(active: bool) -> void:
	if not active and not _showing_lift:
		return
	var world: H2 = _world.get_ref()
	_showing_lift = world != null and world.is_node_ready() and world.show_lift_shot(active)


func _show_rescue_shot(shot: String, timer: Timer = null) -> bool:
	if _rescue_shot == shot:
		return true
	var world: H2 = _world.get_ref()
	if world == null or not world.is_node_ready() or not world.show_rescue_shot(shot, timer):
		return false
	_rescue_shot = shot
	return true


func _at_main_bridge() -> bool:
	return _at_story_point("astera_harbor", "vs_s02_beast_cleared")


func _at_story_point(map_id: String, node_id: String) -> bool:
	if _host == null:
		return false
	var state := _host.snapshot()
	return state.get("scenario_node_id") == node_id and state.get("location", {}).get("map_id") == map_id


func _show_first_light() -> void:
	var world := _world.get_ref() as H2
	if world == null or not world.is_node_ready():
		return
	_first_light = world.create_tween()
	_first_light.tween_method(world.show_first_light.bind(DAWN_LIGHT), 0.0, 1.0, 1.35)


func _show_dawn_crew() -> void:
	var world := _world.get_ref() as H2
	if world == null or not world.is_node_ready():
		return
	var frame := _host.projection()
	var worker: Dictionary = frame.get("placements", {}).get("port_worker", {})
	if not worker.get("enabled", false) or not World.walkable(frame, DAWN_CREW_CELL):
		return
	worker["cell"] = [DAWN_CREW_CELL.x, DAWN_CREW_CELL.y]
	worker["facing"] = "west"
	_dawn_crew_visible = true
	world.show_presentation_scene(frame, _host.snapshot()["location"])


func _show_bridge_shot(shot: String) -> bool:
	if _bridge_shot == shot:
		return true
	var world: H2 = _world.get_ref()
	if world == null or not world.is_node_ready() or not world.show_bridge_shot(shot):
		if not shot.is_empty():
			_fail("invalid_projection", "astera_bridge_shot", "橋の演出を表示できません。")
		return false
	_bridge_shot = shot
	return true


func awaits_player(run_token: String, step_index: int) -> bool:
	var view := _view()
	if _kind != "show_cg" or not _matches(run_token, step_index, _epoch) or view == null:
		return false
	var cg := view.cg as CgView
	return cg != null and cg.playback_active and cg.is_visible_in_tree()


func _show_cue(view: View, step: Dictionary) -> void:
	var cue: Dictionary = _tables["cues"].get(step.get("cue_id"), {})
	if cue.get("id") in [BakeryReturn.ARRIVAL_CUE, BakeryReturn.ENTRANCE_CUE]:
		if _show_return_shot(cue["id"], view, cue["duration_ms"]):
			view.show_cue(cue["duration_ms"], null, [], false, Callable())
		return
	if cue.get("id") == SEA_FALL:
		if not _show_rescue_shot("sea_fall", view.timer):
			_fail("invalid_projection", "cue.target_placement_id", "小艇と救助の場面を表示できません。")
			return
		super(view, step)
		if not _token.is_empty():
			view.effect.modulate.a = 0.0
			_sea_fade = view.create_tween()
			_sea_fade.tween_interval(0.38)
			_sea_fade.tween_property(view.effect, "modulate:a", 1.0, 0.18)
			_sea_fade.tween_property(view.effect, "modulate:a", 0.0, 0.48)
		return
	if cue.get("id") == "astera_glow":
		var harbor: H2 = _world.get_ref()
		if harbor == null or not harbor.show_guidance(view.timer):
			_fail("invalid_projection", "cue.target_placement_id", "誘導灯を表示できませんでした。")
			return
		view.show_cue(cue["duration_ms"], null, [], false, Callable())
		_showing_pose = true
		return
	if cue.get("id") in ["astera_bakery_bell", EMERGENCY_CUT]:
		_blackout = ColorRect.new()
		_blackout.color = Color("#080a0c")
		_blackout.mouse_filter = Control.MOUSE_FILTER_IGNORE
		view.add_child(_blackout)
		_blackout.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		view.show_cue(cue["duration_ms"], null, [], false, Callable())
		if _audio_available and cue["id"] == "astera_bakery_bell":
			view.play_se(_opening_sound(true))
		return
	if cue.get("visual_asset_id") not in POSE_ASSETS:
		super(view, step)
		if cue.get("id") == "astera_receive_pulse" and _audio_available and not _token.is_empty():
			view.play_se(_opening_sound(false))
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
			if _at_main_bridge():
				if cue["id"] == "astera_cue_mina_reach" and not _show_bridge_shot("reach"):
					return
				if cue["id"] == "astera_cue_mina_throw" and not _show_bridge_shot("flight"):
					return
				if cue["id"] == "astera_cue_abduction_east" and not _show_bridge_shot("caught"):
					return
			view.show_cue(cue["duration_ms"], null, [], false, Callable())
			return
	_fail("invalid_reference", "cue.clip_id", "The approved pose clip is absent.")


func _show_return_shot(shot: String, view: View, duration_ms := 0) -> bool:
	var world: H2 = _world.get_ref()
	if world == null or not world.is_inside_tree():
		_fail("presentation_unavailable", "astera_bakery_return", "到着場面を表示できません。")
		return false
	var staged := BakeryReturn.project(_bundle, _host.snapshot(), shot)
	if staged["error"] != null:
		_finish("failed", staged["error"])
		return false
	_return_shot = shot
	var location: Dictionary = staged["location"]
	world.show_presentation_scene(staged["frame"], location)
	if shot == BakeryReturn.ENTRANCE_CUE:
		_scene_label = Components.panel(&"HorizonPaper")
		_scene_label.add_child(Components.label("診療所", &"HorizonSection"))
		view.add_child(_scene_label)
		_scene_label.position = Vector2(32, 26)
	if staged.has("threshold"):
		var from := Vector2(location["position_cell"][0], location["position_cell"][1])
		_scene_motion = view.create_tween()
		_scene_motion.tween_interval(0.30)
		_scene_motion.tween_method(_move_return_actor.bind(world, location), from, staged["threshold"],
			maxf(0.0, float(duration_ms) / 1000.0 - 0.52))
	return true


func _move_return_actor(feet: Vector2, world: H2, location: Dictionary) -> void:
	if is_instance_valid(world):
		world.move_presentation_actor(location.merged({"position_cell": [feet.x, feet.y]}, true), 2.0)


# Short, synthesized Foley. The bell's onset follows the blackout.
static func _opening_sound(bell: bool) -> AudioStreamWAV:
	var pcm := PackedByteArray()
	var count := roundi(RATE * (0.92 if bell else 0.18))
	pcm.resize(count * 2)
	for i in count:
		var time := float(i) / RATE - (0.13 if bell else 0.0)
		if time < 0.0:
			continue
		var attack := minf(time * 900.0, 1.0)
		var wave := (sin(TAU * 834.0 * time) + 0.45 * sin(TAU * 2138.0 * time)) * exp(-6.0 * time) if bell 			else (sin(TAU * 128.0 * time) + 0.5 * sin(TAU * 313.0 * time)) * exp(-34.0 * time)
		pcm.encode_s16(i * 2, roundi(wave * attack * 6800.0))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.data = pcm
	return stream


func _clear() -> void:
	if is_instance_valid(_location_backdrop):
		_location_backdrop.hide()
		_location_backdrop.queue_free()
		_location_backdrop = null
	if is_instance_valid(_armor_demonstration):
		_armor_demonstration.hide()
		_armor_demonstration.queue_free()
		_armor_demonstration = null
	_show_lift(false)
	_show_bridge_shot("")
	_bridge_shot = ""
	if not _return_shot.is_empty():
		if is_instance_valid(_scene_motion):
			_scene_motion.kill()
		_scene_motion = null
		if is_instance_valid(_scene_label):
			_scene_label.hide()
			_scene_label.queue_free()
		_scene_label = null
	if not _return_shot.is_empty() or _dawn_crew_visible:
		var scene_world: H2 = _world.get_ref()
		if scene_world != null:
			scene_world.clear_presentation_scene()
		_return_shot = ""
		_dawn_crew_visible = false
	if is_instance_valid(_first_light):
		_first_light.kill()
		_first_light = null
		var world: H2 = _world.get_ref()
		if world != null:
			world.clear_first_light()
	if is_instance_valid(_sea_fade):
		_sea_fade.kill()
		_sea_fade = null
		var view := _view()
		if view != null:
			view.effect.modulate.a = 1.0
	if not _rescue_shot.is_empty():
		_show_rescue_shot("")
		_rescue_shot = ""
	if is_instance_valid(_blackout):
		_blackout.hide()
		_blackout.queue_free()
		_blackout = null
	if _showing_pose:
		var world: H2 = _world.get_ref()
		if world != null:
			world.clear_pose()
			world.clear_guidance()
		_showing_pose = false
	super()
