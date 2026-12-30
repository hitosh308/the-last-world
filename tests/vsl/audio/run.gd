extends SceneTree

const Director := preload("res://src/game/vsl/audio/audio_director.gd")
const Resolver := preload("res://src/game/vsl/audio/asset_resolver.gd")
const Silence := preload("res://tests/vsl/audio/silent_stream.gd")
const Channel := Director.Channel
const Result := Director.Result
const SceneAudio := preload("res://src/game/vsl/audio/scene_audio.gd")

class TestDirector extends Director:
	var clock := 100

	func _now_msec() -> int:
		return clock


var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		push_error("Expected a path to the generated silent Ogg fixture")
		quit(1)
		return
	var ogg := AudioStreamOggVorbis.load_from_file(args[0])
	if ogg == null:
		push_error("Could not load the silent Ogg fixture")
		quit(1)
		return
	_test_resolver(ogg)
	_test_loop_playback(ogg)
	var assets := Resolver.new()
	for id: StringName in [&"a", &"b", &"c", &"wind", &"rain", &"hit", &"click", &"bell"]:
		assets.register_stream(id, Silence.wav())
	assets.register_path(&"missing", "res://tests/vsl/audio/does-not-exist.wav")
	_test_mixer(assets)
	_test_gate_and_scope(assets)
	_test_scene_boundaries(assets)
	await _test_natural_finish(assets)
	await create_timer(0.1).timeout
	print("VSL Audio: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _test_scene_boundaries(assets: Resolver) -> void:
	var director := TestDirector.new(assets, 8, 75, true)
	root.add_child(director)
	var audio := SceneAudio.new(director, {
		"title": {"music": "a"},
		"maps": {"port": {"music": "b", "ambience": "wind"}},
		"states": {"port": {
			"alert": {"music": "", "ambience": "rain"},
			"dawn": {"music": "a"},
			"unavailable": {"music": "missing"},
		}},
		"encounters": {"beast": {"music": "c"}},
		"victories": {"beast": {"jingle": "bell"}},
	}, 0.15)
	var logo := audio.show_logo()
	_expect(director._voices.is_empty() and director._pending.is_empty(), "publisher remains silent")
	var title := audio.show_title()
	_expect(title > logo and audio.show_title() == title and director._pending.size() == 1,
		"title queues one loop before the first trusted input")
	_expect(audio.play_effect(&"hit", logo) == Result.STALE, "the logo cannot play a late effect")
	var coast := audio.show_world("port", "morning")
	_expect(audio.play_effect(&"hit", coast) == Result.LOCKED, "early effects are not replayed later")
	audio.unlock_from_gesture()
	var music := director._current_loop(Channel.MUSIC)
	var ambience := director._current_loop(Channel.AMBIENCE)
	_expect(music != null and music.id == &"b" and ambience != null and ambience.id == &"wind",
		"the first trusted input plays the latest exploration requests")
	_expect(audio.show_world("port", "morning") == coast and director._current_loop(Channel.MUSIC) == music,
		"repeated exploration frames keep the loop and its playback position")
	audio.set_preferences(0.35, 0.6)
	_expect(director.get_volume(Channel.MUSIC) == 0.35 and director.get_volume(Channel.AMBIENCE) == 0.6
		and director.get_volume(Channel.SFX) == 0.6 and director.get_volume(Channel.UI) == 0.6,
		"existing music and effects controls cover all configured channels")
	var alert := audio.show_world("port", "alert")
	_expect(alert > coast and director._current_loop(Channel.MUSIC) == null
		and director._current_loop(Channel.AMBIENCE).id == &"rain",
		"the ship trigger can leave only wind and waves")
	var battle := audio.show_battle("beast", "beast/1")
	_expect(battle > alert and director._current_loop(Channel.MUSIC).id == &"c",
		"the fixed encounter takes over the music")
	_expect(audio.show_victory("obsolete") == battle and director._find_voice(Channel.SFX, &"bell") == null,
		"an older battle cannot cause a victory jingle")
	var victory := audio.show_victory("beast/1")
	var jingle := director._find_voice(Channel.SFX, &"bell")
	_expect(jingle != null and victory > battle and audio.show_victory("beast/1") == victory
		and director._find_voice(Channel.SFX, &"bell") == jingle,
		"the victory jingle is played once for the live battle")
	_expect(audio.show_battle("beast", "beast/1") == victory, "a late start cannot reopen a completed result")
	var retry := audio.show_battle("beast", "beast/2")
	_expect(retry > victory and audio.show_victory("beast/1") == retry
		and audio.play_effect(&"hit", victory) == Result.STALE, "the new attempt invalidates the old battle and callbacks")
	var dawn := audio.show_world("port", "dawn", true)
	_expect(dawn > retry and director._find_voice(Channel.SFX, &"bell") == null
		and director._current_loop(Channel.MUSIC).id == &"a"
		and director._current_loop(Channel.AMBIENCE).id == &"wind",
		"checkpoint restore resets previous voices and applies the new state with its map ambience")
	_expect(audio.show_world("port", "dawn", true) > dawn,
		"loading the same scene still invalidates delayed sounds")
	audio.show_world("port", "unavailable")
	_expect(director._current_loop(Channel.MUSIC) == null and director._current_loop(Channel.AMBIENCE).id == &"wind",
		"missing music fades instead of carrying into the wrong scene")
	audio.show_world("new_map", "default")
	_expect(director._current_loop(Channel.MUSIC) == null and director._current_loop(Channel.AMBIENCE) == null,
		"a map with no profile remains playable in silence")
	root.remove_child(director)
	director.queue_free()


func _test_resolver(ogg: AudioStreamOggVorbis) -> void:
	var assets := Resolver.new()
	var wav := Silence.wav(1_000, true)
	wav.loop_mode = AudioStreamWAV.LOOP_PINGPONG
	_expect(not assets.register_stream(&"", wav), "empty asset ID rejected")
	_expect(not assets.register_stream(&"invalid_span", wav, 100, 100), "empty loop rejected")
	_expect(not assets.register_stream(&"invalid_span", wav, -1, 800), "partial loop rejected")
	_expect(not assets.register_path(&"mp3", "res://audio.mp3"), "unsupported path rejected")
	_expect(assets.register_stream(&"wav", wav, 0, 800), "register stereo WAV")
	_expect(not assets.register_stream(&"wav", wav), "duplicate asset ID rejected")
	var loop_wav := assets.resolve(&"wav", true) as AudioStreamWAV
	_expect(loop_wav != null and loop_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
		and loop_wav.loop_begin == 0 and loop_wav.loop_end == 800, "WAV loop uses PCM frames")
	_expect((assets.resolve(&"wav", false) as AudioStreamWAV).loop_mode ==
		AudioStreamWAV.LOOP_DISABLED, "one-shot ignores imported WAV loop")
	_expect(wav.loop_mode == AudioStreamWAV.LOOP_PINGPONG, "source WAV settings are preserved")
	assets.register_stream(&"whole", wav)
	_expect((assets.resolve(&"whole", true) as AudioStreamWAV).loop_end == 1_000,
		"default loop uses all stereo PCM frames")
	assets.register_stream(&"past_end", wav, 0, 1_001)
	_expect(assets.resolve(&"past_end", true) == null, "WAV loop past EOF rejected")
	_expect(assets.resolve(&"unknown", true) == null, "unknown asset resolved safely")
	assets.register_path(&"missing", "res://tests/vsl/audio/does-not-exist.ogg")
	_expect(assets.resolve(&"missing", true) == null, "missing import resolved safely")
	var imported := Silence.wav(1_000)
	var imported_path := "res://tests/vsl/audio/mock-import.wav"
	imported.take_over_path(imported_path)
	_expect(assets.register_path(&"registered_path", imported_path, 200, 900), "register WAV path")
	var resolved_import := assets.resolve(&"registered_path", true) as AudioStreamWAV
	_expect(resolved_import != null and resolved_import != imported and resolved_import.loop_begin == 200
		and resolved_import.loop_end == 900, "registered ID resolves a cached import by path")

	var wrong_rate := Silence.wav()
	wrong_rate.mix_rate = 44_100
	assets.register_stream(&"wrong_rate", wrong_rate)
	_expect(assets.resolve(&"wrong_rate", false) == null, "non-48 kHz WAV rejected")
	var compressed := Silence.wav()
	compressed.format = AudioStreamWAV.FORMAT_IMA_ADPCM
	assets.register_stream(&"compressed", compressed)
	_expect(assets.resolve(&"compressed", false) == null, "non-PCM WAV rejected")
	assets.register_stream(&"empty", Silence.wav(0))
	_expect(assets.resolve(&"empty", false) == null, "empty WAV rejected")
	assets.register_stream(&"generator", AudioStreamGenerator.new())
	_expect(assets.resolve(&"generator", false) == null, "unsupported stream rejected")

	ogg.loop = true
	ogg.loop_offset = 0.125
	ogg.beat_count = 3
	assets.register_stream(&"ogg", ogg, 6_146, 48_000)
	var loop_ogg := assets.resolve(&"ogg", true) as AudioStreamOggVorbis
	_expect(loop_ogg != null and loop_ogg.loop and loop_ogg.beat_count == 0
		and int(loop_ogg.loop_offset * 48_000) == 6_146,
		"Vorbis loop offset resolves to the exact PCM start frame in seconds")
	var one_shot := assets.resolve(&"ogg", false) as AudioStreamOggVorbis
	_expect(one_shot != null and not one_shot.loop, "one-shot ignores imported Vorbis loop")
	_expect(ogg.loop and is_equal_approx(ogg.loop_offset, 0.125) and ogg.beat_count == 3,
		"source Vorbis settings are preserved")
	assets.register_stream(&"ogg_interior_end", ogg, 6_146, 24_000)
	_expect(assets.resolve(&"ogg_interior_end", true) == null,
		"Vorbis must end at the exclusive loop frame")
	ogg.packet_sequence.sampling_rate = 44_100
	_expect(assets.resolve(&"ogg", true) == null, "non-48 kHz Vorbis rejected")
	ogg.packet_sequence.sampling_rate = 48_000


func _test_loop_playback(ogg: AudioStreamOggVorbis) -> void:
	var assets := Resolver.new()
	assets.register_stream(&"wav", Silence.wav(24_000), 4_800, 9_600)
	assets.register_stream(&"ogg", ogg, 4_800, 48_000)
	var wav := assets.resolve(&"wav", true).instantiate_playback()
	var vorbis := assets.resolve(&"ogg", true).instantiate_playback()
	wav.start()
	wav.mix_audio(1.0, 18_400)
	_expect(wav.is_playing() and wav.get_playback_position() >= 0.1
		and wav.get_playback_position() < 0.2, "Godot WAV mixer wraps at an interior loop end")
	wav.stop()

	vorbis.start()
	for i in 24:
		vorbis.mix_audio(1.0, 2_400)
	_expect(vorbis.is_playing() and vorbis.get_loop_count() == 1
		and vorbis.get_playback_position() >= 0.1
		and vorbis.get_playback_position() < 0.5, "Godot Vorbis mixer wraps from EOF to the offset")
	vorbis.stop()


func _test_mixer(assets: Resolver) -> void:
	var director := TestDirector.new(assets, 2, 75)
	root.add_child(director)
	director.set_process(false)
	var scope := director.begin_scope()
	_expect(director.play_music(&"a", scope, 0.0) == Result.STARTED, "starts BGM")
	var first := director._current_loop(Channel.MUSIC)
	_expect(first.player.playing, "Godot player is playing")
	_expect(director.play_music(&"a", scope) == Result.DUPLICATE
		and first == director._current_loop(Channel.MUSIC), "same BGM preserves the player")
	_expect(director.play_music(&"missing", scope) == Result.UNAVAILABLE
		and first == director._current_loop(Channel.MUSIC), "missing BGM preserves playback")
	_expect(director.play_ambience(&"wind", scope, 0.0) == Result.STARTED
		and director.play_sfx(&"hit", scope) == Result.STARTED
		and director.play_ui(&"click", scope) == Result.STARTED and director._voices.size() == 4,
		"Music, Ambience, SFX, and UI play concurrently")
	_expect(director.play_ui(&"hit", scope) == Result.DUPLICATE, "one-shot deduplicates across channels")
	_expect(director.play_sfx(&"bell", scope) == Result.VOICE_LIMIT, "one-shot voice cap is shared")

	director.set_volume(Channel.MUSIC, 0.8)
	director.set_volume(Channel.AMBIENCE, 0.3)
	director.set_volume(Channel.SFX, -0.2)
	director.set_volume(Channel.UI, 1.2)
	director.set_volume(Channel.UI, NAN)
	_expect(director.get_volume(Channel.UI) == 1.0, "volume clamps and ignores non-finite input")
	_expect(is_equal_approx(first.player.volume_linear, 0.8)
		and is_equal_approx(director._current_loop(Channel.AMBIENCE).player.volume_linear, 0.3)
		and is_zero_approx(director._find_voice(Channel.SFX, &"hit").player.volume_linear)
		and is_equal_approx(director._find_voice(Channel.UI, &"click").player.volume_linear, 1.0),
		"channel changes update only their active players")

	var hit := director._find_voice(Channel.SFX, &"hit")
	hit.player.finished.emit()
	_expect(director.play_sfx(&"hit", scope) == Result.COOLDOWN, "short one-shot retrigger is blocked")
	_expect(director.play_sfx(&"missing", scope) == Result.UNAVAILABLE, "missing SFX uses no voice")
	director.clock += 75
	_expect(director.play_sfx(&"hit", scope) == Result.STARTED, "cooldown expires and voice is reused")
	director.stop_ambience(scope, 0.0)
	_expect(director._current_loop(Channel.AMBIENCE) == null
		and director._current_loop(Channel.MUSIC) == first,
		"ambience can stop independently")

	_expect(director.play_music(&"b", scope, 1.0) == Result.STARTED, "starts a crossfade")
	var second := director._current_loop(Channel.MUSIC)
	director._process(0.25)
	_expect(is_equal_approx(first.player.volume_linear, 0.6)
		and is_equal_approx(second.player.volume_linear, 0.2), "linear crossfade scales with volume")
	director.set_volume(Channel.MUSIC, 0.5)
	_expect(is_equal_approx(first.player.volume_linear, 0.375)
		and is_equal_approx(second.player.volume_linear, 0.125), "volume applies during crossfade")
	_expect(director.play_music(&"a", scope, 1.0) == Result.STARTED
		and director._current_loop(Channel.MUSIC) == first, "reverse fade reuses outgoing BGM")
	director._process(0.25)
	_expect(director.play_music(&"c", scope, 1.0) == Result.STARTED
		and director._find_voice(Channel.MUSIC, &"b") == null
		and director._find_voice(Channel.MUSIC, &"a") == first, "rapid switch fades the louder track")
	var third := director._current_loop(Channel.MUSIC)
	second.player.finished.emit()
	director._process(1.0)
	_expect(director._current_loop(Channel.MUSIC) == third and not first.player.playing,
		"retired completion cannot stop newer BGM")
	director.stop_music(scope, 1.0)
	director._process(0.5)
	_expect(is_equal_approx(third.player.volume_linear, 0.25), "stop fades the active BGM")
	director.stop_music(scope, 1.0)
	director._process(0.5)
	_expect(not third.player.playing, "repeated stop leaves the original fade deadline")
	_expect(not director.stop_music(scope, 0.0), "stopping an idle channel is harmless")
	director.play_music(&"a", scope, 0.0)
	_expect(director.stop_music(scope, 0.0) and director._current_loop(Channel.MUSIC) == null,
		"zero-duration stop is immediate")
	director.queue_free()


func _test_gate_and_scope(assets: Resolver) -> void:
	var director := Director.new(assets, 8, 75, true)
	root.add_child(director)
	var old_scope := director.begin_scope()
	_expect(director.is_playback_locked(), "waits for Web-style gesture")
	_expect(director.play_music(&"a", old_scope, 0.0) == Result.QUEUED
		and director.play_music(&"a", old_scope) == Result.DUPLICATE
		and director.play_ambience(&"wind", old_scope, 0.0) == Result.QUEUED,
		"pending loops are deduplicated independently")
	_expect(director.play_sfx(&"hit", old_scope) == Result.LOCKED
		and director.play_ui(&"click", old_scope) == Result.LOCKED
		and director._voices.is_empty(), "pre-gesture one-shots are discarded")
	var scope := director.begin_scope()
	_expect(director.play_music(&"a", old_scope) == Result.STALE
		and director.play_ui(&"click", old_scope) == Result.STALE
		and not director.stop_music(old_scope), "old transition requests have no side effects")
	director.play_music(&"b", scope, 0.0)
	_expect(director.stop_music(scope), "stops queued BGM")
	director.play_music(&"b", scope, 0.0)
	director.play_music(&"c", scope, 0.0)
	_expect(director.play_music(&"missing", scope) == Result.UNAVAILABLE,
		"invalid request leaves the latest queued BGM intact")
	director.unlock_from_gesture()
	director.unlock_from_gesture()
	var current := director._current_loop(Channel.MUSIC)
	_expect(not director.is_playback_locked() and director._voices.size() == 1
		and current.id == &"c", "unlock starts only the latest valid loop")
	director.play_ambience(&"rain", scope, 0.0)
	director.play_sfx(&"hit", scope)
	var carried_scope := director.begin_scope(true)
	_expect(director._voices.size() == 1 and director._current_loop(Channel.MUSIC) == current
		and director.play_music(&"c", carried_scope) == Result.DUPLICATE,
		"retains the current BGM only when the next scope opts in")
	var retry_scope := director.begin_scope()
	_expect(director._voices.is_empty() and not current.player.playing
		and director.play_sfx(&"hit", retry_scope) == Result.STARTED,
		"retry clears active voices and cooldown")
	current.player.finished.emit()
	_expect(director._voices.size() == 1 and not director.stop_ambience(scope),
		"late completion and old stop cannot affect the new scope")
	root.remove_child(director)
	_expect(director._voices.is_empty() and director.play_sfx(&"hit", retry_scope) == Result.STALE,
		"tree exit invalidates playback")
	director.free()


func _test_natural_finish(assets: Resolver) -> void:
	assets.register_stream(&"short", Silence.wav(2_400))
	var director := Director.new(assets, 1, 0)
	root.add_child(director)
	var scope := director.begin_scope()
	director.play_sfx(&"short", scope)
	await create_timer(0.5).timeout
	_expect(director._find_voice(Channel.SFX, &"short") == null
		and director.play_ui(&"click", scope) == Result.STARTED,
		"Godot finished signal frees a real one-shot slot")
	director.queue_free()


func _expect(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
