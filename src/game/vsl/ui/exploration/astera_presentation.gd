extends "res://src/game/vsl/presentation_port.gd"
## Draw pose cues in H2's native pixel canvas. The existing port owns the timer and receipt.

const H2 := preload("res://src/view/vsl/ui/exploration/exploration_h2.gd")
const CgView := preload("res://src/view/vsl/ui/dialogue/cg.gd")
const PROTECTED_CGS := ["astera_cg01_opening_r1", "astera_cg02_wind_r1"]
const POSE_ASSETS := [
	"astera_cue_art_abduction", "astera_cue_art_rescue",
	"astera_cue_art_mina_rescue_reach", "astera_cue_art_mina_throw",
]
const EMERGENCY_CUT := "astera_emergency_lever_cut"
const SEA_FALL := "astera_sea_wall_falls"
const RATE := 22050

var _world: WeakRef
var _replacements: Dictionary
var _showing_pose := false
var _showing_lift := false
var _blackout: ColorRect
var _rescue_shot := ""
var _sea_fade: Tween


func _init(bundle: Dictionary, surface: View, host: Host, world: H2, replacements: Dictionary) -> void:
	super(bundle, surface, host, world.cell_to_viewport)
	_world = weakref(world)
	_replacements = replacements.duplicate(true)


func _show_cg(view: View, step: Dictionary) -> void:
	var epoch := _epoch
	super(view, step)
	if _kind == "show_cg" and not _token.is_empty() and _epoch == epoch and step.get("asset_id") in PROTECTED_CGS:
		var cg := view.cg as CgView
		if cg != null:
			cg.start_playback()


func _show_page(view: View) -> void:
	# The worker's line is the cut from the retreating beast to the closed lift.
	_show_lift(_dialogue_id == "beast_withdraws" and _page == 1)
	var shot := ""
	match _dialogue_id:
		"two_hands": shot = "skiff" if _page == 0 else "child_trapped"
		"skiff_leaves": shot = "carry"
		"return_under_rubble": shot = "return_hold"
	if not shot.is_empty() and not _show_rescue_shot(shot):
		_fail("invalid_projection", "astera_rescue_shot", "救助の場面を表示できません。")
		return
	super(view)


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


func awaits_player(run_token: String, step_index: int) -> bool:
	var view := _view()
	if _kind != "show_cg" or not _matches(run_token, step_index, _epoch) or view == null:
		return false
	var cg := view.cg as CgView
	return cg != null and cg.playback_active and cg.is_visible_in_tree()


func _show_cue(view: View, step: Dictionary) -> void:
	var cue: Dictionary = _tables["cues"].get(step.get("cue_id"), {})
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
			view.show_cue(cue["duration_ms"], null, [], false, Callable())
			return
	_fail("invalid_reference", "cue.clip_id", "The approved pose clip is absent.")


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
	_show_lift(false)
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
