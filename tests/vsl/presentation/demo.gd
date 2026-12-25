extends SceneTree
## Native fixture preview. With --capture, save four rendered states and exit.

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const WorldView := preload("res://src/view/vsl/world_view.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Port := preload("res://src/game/vsl/presentation_port.gd")
const Surface := preload("res://scenes/vsl/presentation/presentation.tscn")
const MANIFEST := "res://tests/vsl/presentation/fixtures/manifest.json"
const CAPTURE_DIR := "res://build/vsl-presentation"

var _port: Port
var _world_view: WorldView


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var loaded := Loader.load(MANIFEST)
	if loaded["error"] != null:
		printerr(loaded["error"])
		quit(1)
		return
	var bundle: Dictionary = loaded["bundle"].duplicate(true)
	bundle["tables"]["dialogues"]["hello"]["pages"][0]["text"] = (
		"見張り台を確認してください。森を抜けると、古い見張り台が見えます。"
		+ "話を聞いたら、道に戻って仲間と進みましょう。")
	var host := Host.new(bundle, World.new())
	if host.initialize(Party.new(host, bundle))["error"] != null:
		quit(1)
		return

	_world_view = WorldView.new()
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	_world_view.add_child(camera)
	root.add_child(_world_view)
	_world_view.show_world(host.projection())
	_world_view.show_position(host.snapshot()["location"], "guide")
	var layer := CanvasLayer.new()
	root.add_child(layer)
	var view := Surface.instantiate()
	layer.add_child(view)
	_port = Port.new(bundle, view, host, _cell_to_viewport)
	_port.set_audio_available(false)

	var capture := "--capture" in OS.get_cmdline_user_args()
	_port.finished.connect(_next)
	_port.play({"kind": "dialogue", "dialogue_id": "hello"}, "preview", 0)
	if capture:
		DirAccess.make_dir_recursive_absolute(CAPTURE_DIR)
		await _capture("01-npc")
		_accept()
		await _capture("02-companion")
		_accept()
		await _capture("03-cg")
		_accept()
		await _capture("04-cue")
		_port.cancel("preview")
		quit()


func _next(reply: Dictionary) -> void:
	match reply["step_index"]:
		0:
			_port.play({"kind": "show_cg", "asset_id": "memory"}, "preview", 1)
		1:
			_port.play({"kind": "play_effect", "cue_id": "pulse", "target_placement_id": "guide"}, "preview", 2)


func _cell_to_viewport(cell: Vector2) -> Vector2:
	return _world_view.get_global_transform_with_canvas() * (cell * _world_view.pixels_per_cell)


func _capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var path := "%s/%dx%d-%s.png" % [CAPTURE_DIR, root.size.x, root.size.y, label]
	var result := root.get_texture().get_image().save_png(path)
	if result != OK:
		printerr("Screenshot failed: ", path, " (", result, ")")
		quit(1)
	print(path)


func _accept() -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ENTER
		event.pressed = pressed
		root.push_input(event)
