extends Node
## Observations and the native contract test seed for Playwright. Installed only in the staged project.

const Launch := preload("res://src/game/vsl/launch.gd")

var _window: JavaScriptObject
var _callback: JavaScriptObject


func _ready() -> void:
	if OS.has_feature("web"):
		_window = JavaScriptBridge.get_interface("window")
		_callback = JavaScriptBridge.create_callback(_observe)
		_window.vslContractObserve = _callback
		get_tree().scene_changed.connect(_seed_battle)


func _seed_battle() -> void:
	var game := get_tree().current_scene as Launch
	# Match launch_integration.gd. Manual play of the verification build keeps its normal RNG.
	if game != null and game.startup_error == null and _window.vslContractSeed == 17:
		game._runner._rng.seed = 17


func _observe(_args: Array) -> void:
	_window.vslContractFrame = JSON.stringify(_frame())


func _frame() -> Dictionary:
	var scene := get_tree().current_scene
	if scene == null:
		return {}
	var buttons: Array[Dictionary] = []
	_buttons(scene, buttons)
	var frame := {"scene": scene.scene_file_path, "buttons": buttons}
	if scene.scene_file_path == "res://scenes/exploration.tscn":
		frame["legacy_ready"] = scene._mode == scene.Mode.EXPLORE
		frame["legacy_trial"] = scene._trial != null
	if scene is not Launch:
		return frame

	var game: Launch = scene
	var surface := game.get_node("PresentationLayer/Presentation")
	var battle := game._battle_scene
	var state := game.host.snapshot() if game.host != null else {}
	var projection := game.host.projection() if not state.is_empty() else {}
	frame.merge({
		"status": game.get_node("%Status").text,
		"auto": game.get_node("%AutoStatus").text,
		"location": game.get_node("%Location").text,
		"locked": game._busy or (not state.is_empty() and game.host.locked()),
		"input_ready": game._controller.automatic_input,
		"audio_available": game._audio_available,
		"dialogue": surface.dialogue.body.text,
		"portrait": surface.dialogue.portrait.texture != null,
		"cg": surface.cg.picture.texture != null,
		"effect": surface.effect.visible,
		"battle": is_instance_valid(battle),
		"state": state,
		"guard": projection.get("placements", {}).get("guard", {}).get("enabled"),
		"goal_blocked": projection["collision"][1][3] if state.get("location", {}).get("map_id") == "lookout" else null,
	})
	return frame


func _buttons(node: Node, result: Array[Dictionary]) -> void:
	if node is Button and node.is_visible_in_tree() and not node.disabled:
		var window_size := Vector2(DisplayServer.window_get_size())
		var viewport_point: Vector2 = node.get_global_transform_with_canvas() * (node.size / 2.0)
		# Apply the same viewport stretch and letterboxing that Godot inverts for mouse input.
		var canvas_point := get_viewport().get_final_transform() * viewport_point
		var center := canvas_point / window_size
		result.append({"id": str(node.name), "text": node.text, "x": center.x, "y": center.y})
	for child in node.get_children():
		_buttons(child, result)
