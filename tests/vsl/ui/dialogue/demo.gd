extends Node
## Browser/native review fixture using the shipped presentation contract and existing test art.

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const WorldView := preload("res://src/view/vsl/world_view.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Port := preload("res://src/game/vsl/presentation_port.gd")
const Surface := preload("res://scenes/vsl/ui/dialogue/presentation.tscn")
const MANIFEST := "res://tests/vsl/presentation/fixtures/manifest.json"
const LONG_TEXT := "「向こうに見えるのが、見張り台です。」海からの風が強くなった。案内人の言葉を思い出しながら、崖沿いの細い道を進んだ。"
const STEPS := [
	{"kind": "dialogue", "dialogue_id": "expressions"},
	{"kind": "dialogue", "dialogue_id": "long"},
	{"kind": "show_cg", "asset_id": "memory", "allow_cancel": true},
	{"kind": "show_cg", "asset_id": "memory"},
	{"kind": "play_effect", "cue_id": "sound"},
]

var _port: Port
var _view: Control
var _step := 0
var _replies: Array[String] = []
var _quiet_cue_seen := false


func _ready() -> void:
	var loaded := Loader.load(MANIFEST)
	if loaded["error"] != null:
		push_error(str(loaded["error"]))
		return
	var bundle: Dictionary = loaded["bundle"].duplicate(true)
	bundle["tables"]["dialogues"]["long"] = {
		"pages": [{"speaker_kind": "npc", "speaker_id": "guide", "text": LONG_TEXT.repeat(16)}],
	}
	var host := Host.new(bundle, World.new())
	if host.initialize(Party.new(host, bundle))["error"] != null:
		push_error("Cannot initialize the fictional D2 preview")
		return

	var world := WorldView.new()
	var camera := Camera2D.new()
	camera.name = "Camera2D"
	world.add_child(camera)
	add_child(world)
	world.show_world(host.projection())
	world.show_position(host.snapshot()["location"], "guide")
	var layer := CanvasLayer.new()
	add_child(layer)
	_view = Surface.instantiate()
	layer.add_child(_view)
	_port = Port.new(bundle, _view, host)
	_port.set_audio_available(false)
	_port.finished.connect(_next)
	_port.play(STEPS[0], "d2-demo", 0)
	set_process(OS.has_feature("web"))


func _next(reply: Dictionary) -> void:
	_replies.append(reply["status"])
	_step += 1
	if _step < STEPS.size():
		_port.play(STEPS[_step], "d2-demo", _step)


func _process(_delta: float) -> void:
	if _step == 4 and _view.timer.time_left > 0.0 and _view.audio.stream == null:
		_quiet_cue_seen = true
	var dialogue = _view.dialogue
	var cg = _view.cg
	var bar: VScrollBar = dialogue.scroll.get_v_scroll_bar()
	var portrait_size := Vector2.ZERO if dialogue.portrait.texture == null else dialogue.portrait.texture.get_size() as Vector2
	var picture_size := Vector2.ZERO if cg.picture.texture == null else cg.picture.texture.get_size() as Vector2
	var state := {
		"step": _step, "replies": _replies,
		"body": dialogue.body.text, "speaker": dialogue.speaker.text, "portrait": portrait_size.x,
		"scroll_y": bar.value, "scroll_end": maxf(0.0, bar.max_value - bar.page),
		"cg_visible": cg.visible, "cg_cancel": cg.back.is_visible_in_tree(),
		"picture_ratio": picture_size.aspect() if picture_size.y > 0 else 0.0,
		"cg_confirm_at": _center_fraction(cg.advance), "cg_cancel_at": _center_fraction(cg.back),
		"dialogue_advance_at": _center_fraction(dialogue.advance),
		"quiet_cue_seen": _quiet_cue_seen,
	}
	JavaScriptBridge.get_interface("window").d2State = JSON.stringify(state)


func _center_fraction(control: Control) -> Array[float]:
	var local_center := control.get_global_rect().get_center()
	var canvas_center := get_viewport().get_final_transform() * local_center
	var window_size := Vector2(get_window().size)
	return [canvas_center.x / window_size.x, canvas_center.y / window_size.y]
