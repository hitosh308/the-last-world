extends RefCounted
## Chooses optional audio for committed presentation boundaries.
## The game may retain its existing audio while the integration is evaluated independently.

const Director := preload("res://src/game/vsl/audio/audio_director.gd")
const Result := Director.Result
const Channel := Director.Channel

var _director: Director
var _routes: Dictionary
var _fade_seconds: float
var _boundary: Array = []
var _generation := 0
var _scope := 0
var _battle_attempt := ""
var _battle_encounter := ""


func _init(director: Director, routes: Dictionary, fade_seconds := Director.DEFAULT_FADE_SECONDS) -> void:
	_director = director
	_routes = routes.duplicate(true)
	_fade_seconds = maxf(fade_seconds, 0.0) if is_finite(fade_seconds) else Director.DEFAULT_FADE_SECONDS


## The publisher logo starts a fresh, silent boundary, including on relaunch.
func show_logo() -> int:
	_reset()
	return _apply(["logo"], {})


func show_title() -> int:
	_battle_attempt = ""
	_battle_encounter = ""
	return _apply(["title"], _entry(_routes, "title"))


## Pass restored on a committed load, even if the save returns to the same tile.
func show_world(map_id: String, node_id: String, restored := false) -> int:
	if restored:
		_reset()
	_battle_attempt = ""
	_battle_encounter = ""
	var area := _entry(_entry(_routes, "maps"), map_id)
	var states := _entry(_entry(_routes, "states"), map_id)
	var selected := area.merged(_entry(states, node_id), true)
	return _apply(["world", map_id, node_id], selected)


## attempt_id is unique for each battle start and retry, as seen by the caller.
func show_battle(encounter_id: String, attempt_id: String) -> int:
	if encounter_id.is_empty() or attempt_id.is_empty():
		return _generation
	if _boundary == ["victory", encounter_id, attempt_id]:
		return _generation
	_battle_encounter = encounter_id
	_battle_attempt = attempt_id
	return _apply(["battle", encounter_id, attempt_id], _entry(_entry(_routes, "encounters"), encounter_id))


## Win notifications carry their battle's attempt ID. The jingle is never replayed for the same result.
func show_victory(attempt_id: String) -> int:
	if _battle_attempt.is_empty() or attempt_id != _battle_attempt:
		return _generation
	var next := ["victory", _battle_encounter, _battle_attempt]
	if _boundary == next:
		return _generation
	var result := _entry(_entry(_routes, "victories"), _battle_encounter)
	var generation := _apply(next, result)
	var jingle := _clip(result, "jingle")
	if not jingle.is_empty():
		_director.play_sfx(jingle, _scope)
	return generation


## Delayed presentation events carry the generation returned by their originating boundary.
func play_effect(asset_id: StringName, generation: int) -> Result:
	if generation <= 0 or generation != _generation:
		return Result.STALE
	return _director.play_sfx(asset_id, _scope)


func set_preferences(music_level: float, effects_level: float) -> void:
	_director.set_volume(Channel.MUSIC, music_level)
	_director.set_volume(Channel.AMBIENCE, effects_level)
	_director.set_volume(Channel.SFX, effects_level)
	_director.set_volume(Channel.UI, effects_level)


func unlock_from_gesture() -> void:
	_director.unlock_from_gesture()


func _reset() -> void:
	_scope = _director.begin_scope()
	_boundary = []
	_battle_attempt = ""
	_battle_encounter = ""


func _apply(boundary: Array, profile: Dictionary) -> int:
	if boundary == _boundary:
		return _generation
	if _scope == 0:
		_scope = _director.begin_scope()
	_boundary = boundary
	_generation += 1
	var music := _clip(profile, "music")
	var ambience := _clip(profile, "ambience")
	if music.is_empty() or _director.play_music(music, _scope, _fade_seconds) == Result.UNAVAILABLE:
		_director.stop_music(_scope, _fade_seconds)
	if ambience.is_empty() or _director.play_ambience(ambience, _scope, _fade_seconds) == Result.UNAVAILABLE:
		_director.stop_ambience(_scope, _fade_seconds)
	return _generation


static func _entry(group: Dictionary, key: String) -> Dictionary:
	var value: Variant = group.get(key)
	return value if value is Dictionary else {}


static func _clip(group: Dictionary, key: String) -> StringName:
	var value: Variant = group.get(key)
	return StringName(value) if value is String or value is StringName else &""
