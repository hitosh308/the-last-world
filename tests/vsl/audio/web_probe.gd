extends Node

const Director := preload("res://src/game/vsl/audio/audio_director.gd")
const Resolver := preload("res://src/game/vsl/audio/asset_resolver.gd")
const Silence := preload("res://tests/vsl/audio/silent_stream.gd")
const Channel := Director.Channel

var _director: Director
var _initial_results: Array[int]
var _pressed_inputs := 0


func _ready() -> void:
	var assets := Resolver.new()
	for id: StringName in [&"old", &"previous", &"current", &"wind", &"hit"]:
		assets.register_stream(id, Silence.wav())
	_director = Director.new(assets)
	add_child(_director)
	var old_scope := _director.begin_scope()
	_initial_results.append(_director.play_music(&"old", old_scope, 0.0))
	var scope := _director.begin_scope()
	_initial_results.append(_director.play_music(&"old", old_scope, 0.0))
	_initial_results.append(_director.play_music(&"previous", scope, 0.0))
	_initial_results.append(_director.play_music(&"current", scope, 0.0))
	_initial_results.append(_director.play_ambience(&"wind", scope, 0.0))
	_initial_results.append(_director.play_sfx(&"hit", scope))


func _input(event: InputEvent) -> void:
	if event.is_pressed() and (event is InputEventMouseButton or event is InputEventKey):
		_pressed_inputs += 1
		_director.unlock_from_gesture()


func _process(_delta: float) -> void:
	var voices := {}
	for voice: Director.Voice in _director._voices.values():
		voices[voice.id] = voice.player.get_playback_position()
	var result := {
		"locked": _director.is_playback_locked(),
		"results": _initial_results.map(func(code: int) -> String: return Director.Result.keys()[code]),
		"voices": voices,
		"pressed": _pressed_inputs,
	}
	JavaScriptBridge.eval("window.vslAudioProbe = " + JSON.stringify(result), true)
