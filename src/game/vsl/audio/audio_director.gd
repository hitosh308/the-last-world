extends Node
## Owns VSL playback. Async game notifications must carry their original scope.

const AssetResolver := preload("res://src/game/vsl/audio/asset_resolver.gd")

enum Channel { MUSIC, AMBIENCE, SFX, UI }
enum Result { STARTED, QUEUED, DUPLICATE, LOCKED, STALE, UNAVAILABLE, VOICE_LIMIT, COOLDOWN }

const DEFAULT_FADE_SECONDS := 0.35

class Voice:
	var serial: int
	var id: StringName
	var channel: Channel
	var player: AudioStreamPlayer
	var gain := 1.0
	var from_gain := 1.0
	var to_gain := 1.0
	var fade_elapsed := 0.0
	var fade_seconds := 0.0


class LoopRequest:
	var id: StringName
	var stream: AudioStream
	var fade_seconds: float

	func _init(asset_id: StringName, audio: AudioStream, seconds: float) -> void:
		id = asset_id
		stream = audio
		fade_seconds = seconds


var _resolver: AssetResolver
var _scope := 0
var _waiting_for_gesture: bool
var _pending: Dictionary[Channel, LoopRequest] = {}
var _levels: Dictionary[Channel, float] = {
	Channel.MUSIC: 1.0, Channel.AMBIENCE: 1.0, Channel.SFX: 1.0, Channel.UI: 1.0,
}
var _voices: Dictionary[int, Voice] = {}
var _serial := 0
var _one_shot_limit: int
var _cooldown_msec: int
var _last_started: Dictionary[StringName, int] = {}


func _init(
	resolver: AssetResolver = null, one_shot_limit := 8, cooldown_msec := 75,
	require_gesture := false
) -> void:
	_resolver = resolver if resolver != null else AssetResolver.new()
	_one_shot_limit = maxi(1, one_shot_limit)
	_cooldown_msec = maxi(0, cooldown_msec)
	_waiting_for_gesture = OS.has_feature("web") or require_gesture


## Call at a committed transition, load, retry, or cancellation. Optionally keep
## the current BGM playing across that boundary for the next scope to adopt.
func begin_scope(preserve_music := false) -> int:
	_scope += 1
	_pending.clear()
	_last_started.clear()
	var carried: Voice = _current_loop(Channel.MUSIC) if preserve_music else null
	for voice: Voice in _voices.values():
		if voice != carried:
			_release(voice)
	return _scope


func is_playback_locked() -> bool:
	return _waiting_for_gesture


## Call synchronously from a trusted user gesture. Godot resumes Web Audio on
## browser input. Only the latest requested loop per channel is queued.
func unlock_from_gesture() -> void:
	if not is_inside_tree() or not _waiting_for_gesture:
		return
	if OS.has_feature("web") and JavaScriptBridge.eval(
		"navigator.userActivation?.isActive === false ? 1 : 0", true
	) == 1:
		return
	_waiting_for_gesture = false
	for channel: Channel in _pending:
		_start_loop(channel, _pending[channel])
	_pending.clear()


func set_volume(channel: Channel, linear: float) -> void:
	if not _levels.has(channel) or not is_finite(linear):
		return
	_levels[channel] = clampf(linear, 0.0, 1.0)
	for voice: Voice in _voices.values():
		if voice.channel == channel:
			_apply_volume(voice)


func get_volume(channel: Channel) -> float:
	return _levels.get(channel, 0.0)


func play_music(id: StringName, scope: int, fade_seconds := DEFAULT_FADE_SECONDS) -> Result:
	return _play_loop(Channel.MUSIC, id, scope, fade_seconds)


func stop_music(scope: int, fade_seconds := DEFAULT_FADE_SECONDS) -> bool:
	return _stop_loop(Channel.MUSIC, scope, fade_seconds)


func play_ambience(id: StringName, scope: int, fade_seconds := DEFAULT_FADE_SECONDS) -> Result:
	return _play_loop(Channel.AMBIENCE, id, scope, fade_seconds)


func stop_ambience(scope: int, fade_seconds := DEFAULT_FADE_SECONDS) -> bool:
	return _stop_loop(Channel.AMBIENCE, scope, fade_seconds)


func play_sfx(id: StringName, scope: int) -> Result:
	return _play_one_shot(Channel.SFX, id, scope)


func play_ui(id: StringName, scope: int) -> Result:
	return _play_one_shot(Channel.UI, id, scope)


func _play_loop(channel: Channel, id: StringName, scope: int, seconds: float) -> Result:
	if scope <= 0 or scope != _scope:
		return Result.STALE
	if not is_inside_tree():
		return Result.UNAVAILABLE
	var current := _current_loop(channel)
	var pending: LoopRequest = _pending.get(channel)
	if (current != null and current.id == id) or (pending != null and pending.id == id):
		return Result.DUPLICATE

	# A request for a fading-out voice can bring it back without restarting.
	var existing := _find_voice(channel, id)
	var stream := existing.player.stream if existing != null else _resolver.resolve(id, true)
	if stream == null:
		return Result.UNAVAILABLE
	var request := LoopRequest.new(id, stream, _fade_duration(seconds))
	if _waiting_for_gesture:
		_pending[channel] = request
		return Result.QUEUED
	_start_loop(channel, request)
	return Result.STARTED


func _start_loop(channel: Channel, request: LoopRequest) -> void:
	var next := _find_voice(channel, request.id)
	# During a rapid switch, keep fading the louder of the previous voices.
	var outgoing: Voice
	for voice: Voice in _voices.values():
		if voice.channel == channel and voice != next and (
			outgoing == null or voice.gain > outgoing.gain
		):
			outgoing = voice
	for voice: Voice in _voices.values():
		if voice.channel == channel and voice != outgoing and voice != next:
			_release(voice)
	if outgoing != null:
		_fade(outgoing, 0.0, request.fade_seconds)
	if next == null:
		var initial_gain := 0.0 if request.fade_seconds > 0.0 else 1.0
		next = _start_voice(channel, request.id, request.stream, initial_gain)
	_fade(next, 1.0, request.fade_seconds)


func _stop_loop(channel: Channel, scope: int, seconds: float) -> bool:
	if scope <= 0 or scope != _scope:
		return false
	var stopped := _pending.erase(channel)
	var duration := _fade_duration(seconds)
	for voice: Voice in _voices.values():
		if voice.channel == channel:
			if voice.to_gain != 0.0 or duration == 0.0:
				_fade(voice, 0.0, duration)
			stopped = true
	return stopped


func _play_one_shot(channel: Channel, id: StringName, scope: int) -> Result:
	if scope <= 0 or scope != _scope:
		return Result.STALE
	if not is_inside_tree():
		return Result.UNAVAILABLE
	if _waiting_for_gesture:
		return Result.LOCKED

	var active := 0
	for voice: Voice in _voices.values():
		if voice.channel in [Channel.SFX, Channel.UI]:
			if voice.id == id:
				return Result.DUPLICATE
			active += 1
	var now := _now_msec()
	for recent_id: StringName in _last_started.keys():
		if now - _last_started[recent_id] >= _cooldown_msec:
			_last_started.erase(recent_id)
	if _last_started.has(id):
		return Result.COOLDOWN
	if active >= _one_shot_limit:
		return Result.VOICE_LIMIT

	var stream := _resolver.resolve(id, false)
	if stream == null:
		return Result.UNAVAILABLE
	_start_voice(channel, id, stream, 1.0)
	if _cooldown_msec > 0:
		_last_started[id] = now
	return Result.STARTED


func _current_loop(channel: Channel) -> Voice:
	for voice: Voice in _voices.values():
		if voice.channel == channel and voice.to_gain == 1.0:
			return voice
	return null


func _find_voice(channel: Channel, id: StringName) -> Voice:
	for voice: Voice in _voices.values():
		if voice.channel == channel and voice.id == id:
			return voice
	return null


func _start_voice(channel: Channel, id: StringName, stream: AudioStream, gain: float) -> Voice:
	var voice := Voice.new()
	_serial += 1
	voice.serial = _serial
	voice.id = id
	voice.channel = channel
	voice.gain = gain
	voice.player = AudioStreamPlayer.new()
	voice.player.playback_type = AudioServer.PLAYBACK_TYPE_STREAM
	voice.player.stream = stream
	voice.player.finished.connect(_on_finished.bind(voice.serial), CONNECT_ONE_SHOT)
	_voices[voice.serial] = voice
	add_child(voice.player)
	_apply_volume(voice)
	voice.player.play()
	return voice


func _on_finished(serial: int) -> void:
	var voice: Voice = _voices.get(serial)
	if voice != null:
		_release(voice)


func _release(voice: Voice) -> void:
	_voices.erase(voice.serial)
	voice.player.stop()
	voice.player.stream = null
	voice.player.queue_free()


func _fade(voice: Voice, gain: float, seconds: float) -> void:
	voice.from_gain = voice.gain
	voice.to_gain = gain
	voice.fade_elapsed = 0.0
	voice.fade_seconds = seconds
	if seconds == 0.0 or voice.gain == gain:
		_finish_fade(voice)


func _finish_fade(voice: Voice) -> void:
	voice.fade_seconds = 0.0
	voice.gain = voice.to_gain
	if voice.gain == 0.0:
		_release(voice)
	else:
		_apply_volume(voice)


func _process(delta: float) -> void:
	for voice: Voice in _voices.values():
		if voice.fade_seconds <= 0.0:
			continue
		voice.fade_elapsed += delta
		if voice.fade_elapsed >= voice.fade_seconds:
			_finish_fade(voice)
		else:
			voice.gain = lerpf(
				voice.from_gain, voice.to_gain, voice.fade_elapsed / voice.fade_seconds
			)
			_apply_volume(voice)


func _apply_volume(voice: Voice) -> void:
	voice.player.volume_linear = voice.gain * _levels[voice.channel]


func _fade_duration(seconds: float) -> float:
	return maxf(0.0, seconds) if is_finite(seconds) else 0.0


func _now_msec() -> int:
	return Time.get_ticks_msec()


func _exit_tree() -> void:
	begin_scope()
