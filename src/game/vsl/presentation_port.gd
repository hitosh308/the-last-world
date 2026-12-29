extends "res://src/game/vsl/run_host.gd".PresentationPort

const Data := preload("res://src/data/vsl/content_validation.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const View := preload("res://src/view/vsl/status_view.gd")

var _tables: Dictionary
var _assets: Resolver
var _view_ref: WeakRef
var _host: Host
var _cell_to_viewport: Callable
var _audio_available := not OS.has_feature("web")

var _token := ""
var _index := -1
var _epoch := 0
var _kind := ""
var _allow_cancel := false
var _dialogue_id := ""
var _pages: Array = []
var _page := 0
var _action_callback: Callable
var _cue_callback: Callable
var _exit_callback: Callable


## The surface must be inside the tree before play(). For targeted cues, the host
## supplies the committed placement, and the renderer converts cell centers to viewport pixels.
func _init(bundle: Dictionary, surface: View, host: Host = null, cell_to_viewport := Callable()) -> void:
	_tables = bundle["tables"]
	_assets = Resolver.new(bundle)
	_view_ref = weakref(surface)
	_host = host
	_cell_to_viewport = cell_to_viewport
	if host != null:
		host.operation_closed.connect(cancel)


## Enable after a trusted Web gesture. Disabling immediately silences any current SE.
func set_audio_available(available: bool) -> void:
	_audio_available = available
	var view := _view()
	if not available and _action_callback.is_valid() and view != null:
		view.stop_se()


func play(step: Dictionary, run_token: String, step_index: int) -> void:
	if not _token.is_empty() or run_token.is_empty() or step_index < 0:
		return
	_epoch += 1
	_token = run_token
	_index = step_index
	_kind = step.get("kind", "")
	_allow_cancel = _kind in ["dialogue", "show_cg"] and step.get("allow_cancel", false) == true

	var view := _view()
	if view == null or not view.is_inside_tree() or not view.is_node_ready() or not view.claim(get_instance_id()):
		_fail("presentation_unavailable", "presentation", "The presentation surface is unavailable.")
		return
	_action_callback = _on_action.bind(run_token, step_index, _epoch)
	_cue_callback = _on_cue_finished.bind(run_token, step_index, _epoch)
	_exit_callback = _on_view_exit.bind(run_token, step_index, _epoch)
	view.action_requested.connect(_action_callback)
	view.cue_finished.connect(_cue_callback)
	view.tree_exiting.connect(_exit_callback)

	match _kind:
		"dialogue":
			_dialogue_id = step.get("dialogue_id", "")
			var dialogue: Variant = _tables["dialogues"].get(_dialogue_id)
			if dialogue == null:
				_fail("invalid_reference", "dialogue.dialogue_id", "Unknown dialogue.")
				return
			_pages = dialogue["pages"]
			_page = 0
			_show_page(view)
		"show_cg":
			_show_cg(view, step)
		"play_effect":
			_show_cue(view, step)
		_:
			_fail("invalid_step", "presentation.kind", "Unsupported presentation step.")


## The host invalidates its expectation before forcing teardown.
func cancel(run_token: String) -> void:
	if not _token.is_empty() and run_token == _token:
		_clear()


func _show_cg(view: View, step: Dictionary) -> void:
	var asset := _assets.resolve(step.get("asset_id") if Data.valid_id(step.get("asset_id")) else "", "cg")
	if asset["error"] != null:
		_finish("failed", asset["error"])
		return
	view.cg.show_picture(asset["resource"], asset["definition"].get("caption", ""), _allow_cancel)


func _show_page(view: View) -> void:
	var page: Dictionary = _pages[_page]
	var portrait_error: Variant = Data.dialogue_portrait_override_error(
		page, _tables["assets"], "dialogue.pages[%d].portrait_asset_id" % _page)
	if portrait_error != null:
		_finish("failed", portrait_error)
		return
	var speaker := ""
	var portrait_id: Variant = null
	match page["speaker_kind"]:
		"npc":
			speaker = _tables["npcs"][page["speaker_id"]]["name"]
		"companion":
			var character: Dictionary = _tables["characters"][page["speaker_id"]]
			speaker = character["name"]
			portrait_id = page.get("portrait_asset_id", character.get("portrait_asset_id", ""))
	var portrait := _assets.resolve(portrait_id, "portrait")
	var se := _assets.resolve(page.get("se_asset_id"), "se")
	for result in [portrait, se]:
		if result["error"] != null:
			_finish("failed", result["error"])
			return
	view.dialogue.show_page(speaker, page["text"], portrait["resource"], _page == _pages.size() - 1, _allow_cancel)
	view.play_se(se["resource"] if _audio_available else null)


func _show_cue(view: View, step: Dictionary) -> void:
	var cue: Variant = _tables["cues"].get(step.get("cue_id"))
	if cue == null:
		_fail("invalid_reference", "cue.cue_id", "Unknown cue.")
		return
	var visual := _assets.resolve(cue.get("visual_asset_id", "") if cue["kind"] != "audio" else null, "effect_texture")
	var se := _assets.resolve(cue.get("se_asset_id", "") if cue["kind"] != "visual" else null, "se")
	for result in [visual, se]:
		if result["error"] != null:
			_finish("failed", result["error"])
			return

	var target := Callable()
	if step.has("target_placement_id"):
		var placement: Dictionary = {} if _host == null else _host.projection().get("placements", {}).get(
			step["target_placement_id"], {})
		if not placement.get("enabled", false):
			_fail("invalid_reference", "cue.target_placement_id", "The target is absent from the active projection.")
			return
		if visual["resource"] != null:
			var cell: Array = placement["cell"]
			var center := Vector2(cell[0] + 0.5, cell[1] + 0.5)
			var convert := _cell_to_viewport
			var point: Variant = convert.call(center) if convert.is_valid() else null
			if not point is Vector2 or not point.is_finite():
				_fail("invalid_projection", "cue.target_placement_id", "The renderer cannot project the target.")
				return
			target = func() -> Variant: return convert.call(center) if convert.is_valid() else null

	var frames := []
	var loops := false
	if cue.has("clip_id"):
		var clip: Dictionary = {}
		for candidate: Dictionary in visual["definition"].get("clips", []):
			if candidate["id"] == cue["clip_id"]:
				clip = candidate
				break
		if clip.is_empty():
			_fail("invalid_reference", "cue.clip_id", "The clip is not registered on the visual asset.")
			return
		frames = _clip_frames(visual["resource"], visual["definition"]["frames"], clip["frames"])
		loops = clip["loop"]
	view.show_cue(cue["duration_ms"], visual["resource"], frames, loops, target)
	view.play_se(se["resource"] if _audio_available else null)


static func _clip_frames(texture: Texture2D, definitions: Array, playback: Array) -> Array:
	var indexed := {}
	for frame: Dictionary in definitions:
		var rect: Array = frame["rect_px"]
		var slice := AtlasTexture.new()
		slice.atlas = texture
		slice.region = Rect2(rect[0], rect[1], rect[2], rect[3])
		slice.filter_clip = true
		var anchor := slice.get_size() * 0.5
		if frame.has("anchor_px"):
			anchor = Vector2(frame["anchor_px"][0], frame["anchor_px"][1])
		indexed[frame["id"]] = {"texture": slice, "anchor": anchor}
	var frames := []
	for frame: Dictionary in playback:
		frames.append(indexed[frame["frame_id"]].merged({"duration_ms": int(frame["duration_ms"])}))
	return frames


func _on_action(action: String, token: String, index: int, epoch: int) -> void:
	if not _matches(token, index, epoch):
		return
	if action == "ui_cancel" and _allow_cancel:
		_finish("cancelled")
	elif action == "ui_accept" and _kind == "show_cg":
		_finish("done")
	elif action == "ui_accept" and _kind == "dialogue":
		if _page + 1 == _pages.size():
			_finish("done")
		else:
			_page += 1
			_show_page(_view())


func _on_cue_finished(token: String, index: int, epoch: int) -> void:
	if _matches(token, index, epoch) and _kind == "play_effect":
		_finish("done")


func _on_view_exit(token: String, index: int, epoch: int) -> void:
	if _matches(token, index, epoch):
		_fail("presentation_view_lost", "presentation", "The presentation surface left the tree.")


func _matches(token: String, index: int, epoch: int) -> bool:
	return not _token.is_empty() and _token == token and _index == index and _epoch == epoch


func _fail(code: String, path: String, message: String) -> void:
	_finish("failed", Data.error(code, path, message))


func _finish(status: String, error: Variant = null) -> void:
	var reply := {"status": status, "run_token": _token, "step_index": _index}
	if error != null:
		reply["error"] = error
	_clear()
	finished.emit(reply)


func _clear() -> void:
	var view := _view()
	_token = ""
	_index = -1
	_dialogue_id = ""
	_pages = []
	if view != null and _action_callback.is_valid():
		view.action_requested.disconnect(_action_callback)
		view.cue_finished.disconnect(_cue_callback)
		view.tree_exiting.disconnect(_exit_callback)
		view.release(get_instance_id())
	_action_callback = Callable()
	_cue_callback = Callable()
	_exit_callback = Callable()


func _view() -> View:
	return _view_ref.get_ref()
