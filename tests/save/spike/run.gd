extends SceneTree

const Fixture := preload("res://tests/save/spike/fixture.gd")
const Store := preload("res://src/data/save/slot_store.gd")
const Domain := preload("res://src/domain/lynx/growth_domain.gd")

var _fixture := Fixture.new()
var _root := "%s/spike-%d-%d" % [Store.ROOT, OS.get_process_id(), Time.get_ticks_usec()]
var _store: Store
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not _check(_fixture.error == null, "fixture initialized: %s" % _fixture.error):
		quit(1)
		return
	_store = Store.new(_fixture.snapshots, _root)
	var a := _fixture.make(1)
	var b := _fixture.make(2)
	if _check(a["status"] == "ok" and b["status"] == "ok", "capture valid committed snapshots"):
		_round_trip(a["snapshot"], b["snapshot"])
		_failures_and_recovery(a["snapshot"], b["snapshot"])
		_validate_and_return(b["snapshot"])
	_cleanup()
	print("PROTO-006A save spike: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _round_trip(a: Dictionary, b: Dictionary) -> void:
	_equal(_store.load_slot("manual")["status"], "empty", "empty manual slot")
	_equal(_store.load_slot("auto")["status"], "empty", "empty auto slot")
	_equal(_store.load_slot("../other")["status"], "invalid_slot", "slot names are allowlisted")
	_equal(_store.write_slot("manual", a), {"status": "saved", "generation": 1}, "first manual generation")
	var original := _bytes("manual.json")
	_equal(_store.write_slot("auto", b), {"status": "saved", "generation": 1}, "first auto generation")
	_equal(_bytes("manual.json"), original, "auto write leaves manual bytes")
	_equal(_store.write_slot("auto", a), {"status": "saved", "generation": 2}, "auto generation increments independently")
	_equal(_bytes("manual.json"), original, "auto rotation leaves manual primary")
	_check(not FileAccess.file_exists(_path("manual.bak.json")), "auto rotation leaves manual backup absent")
	_check(FileAccess.file_exists(_path("auto.bak.json")), "auto rotation keeps its own backup")
	var loaded := _store.load_slot("manual", 91)
	if _check(loaded["status"] == "ok", "manual loads"):
		var candidate: Dictionary = loaded["candidate"]
		_equal(candidate["state"].progress(), a["progress"], "exploration state including chest")
		_equal(candidate["spawn_id"], "landing", "normal load uses Hollow Mine landing")
		_equal(candidate["quest_stage"], a["quest_stage"], "quest stage")
		_equal(candidate["growth"], a["growth"], "all growth v2 including equipment is preserved")
		_equal(candidate["encounter_number"], 91, "live encounter issuance never rolls back")
		_equal(_store.load_slot("manual")["candidate"]["encounter_number"], 17, "cold load resumes saved issuance")
		_check(candidate["state"].pending_battle().is_empty(), "no battle in restored exploration")
		candidate["state"].visit("ashford", "square")
		candidate["growth"]["members"]["p_rowan"]["exp"] = 0
		_equal(_store.load_slot("manual")["candidate"]["growth"], a["growth"], "candidate is detached")


func _failures_and_recovery(a: Dictionary, b: Dictionary) -> void:
	var primary := _bytes("manual.json")
	var blocker := _path("manual.bak.json.stage")
	_equal(DirAccess.make_dir_absolute(blocker), OK, "block backup stage with a directory")
	_equal(_store.write_slot("manual", b)["status"], "save_unavailable", "real file open failure refuses save")
	_equal(_bytes("manual.json"), primary, "failed save leaves the old primary bytes")
	_equal(_store.load_slot("manual")["generation"], 1, "old primary still loads")
	_equal(DirAccess.remove_absolute(blocker), OK, "remove failure fixture")
	_equal(_store.write_slot("manual", b), {"status": "saved", "generation": 2}, "retry saves generation two")
	_equal(_bytes("manual.bak.json"), primary, "backup contains the exact old primary")

	var generation_two := _bytes("manual.json")
	blocker = _path("manual.json.stage")
	_equal(DirAccess.make_dir_absolute(blocker), OK, "block the primary stage with two existing generations")
	_equal(_store.write_slot("manual", a)["status"], "save_unavailable", "primary staging failure refuses save")
	_equal(_bytes("manual.json"), generation_two, "staging failure retains the current primary")
	_equal(_bytes("manual.bak.json"), primary, "staging failure retains the previous generation")
	_equal(DirAccess.remove_absolute(blocker), OK, "remove the primary failure fixture")

	_put("manual.json", "{broken")
	var recovered := _store.load_slot("manual")
	_equal(recovered["status"], "recovered", "invalid primary recovers from same slot backup")
	_equal(recovered.get("generation"), 1, "backup generation")
	_equal(recovered.get("recovery_reason"), "json", "recovery reason")
	if recovered.has("candidate"):
		_equal(recovered["candidate"]["growth"], a["growth"], "backup growth matches old primary")
	_equal(_bytes("manual.json"), "{broken".to_utf8_buffer(), "recovery leaves the primary bytes")
	_equal(_store.write_slot("manual", b), {"status": "saved", "generation": 2}, "explicit save succeeds after recovery")
	_equal(_bytes("manual.bak.json"), primary, "save after recovery keeps the valid backup")

	_put("manual.json", "{broken")
	_put("manual.bak.json", "broken backup")
	_equal(_store.load_slot("manual")["status"], "corrupt", "both generations corrupt")
	_equal(_store.write_slot("manual", b)["status"], "corrupt", "save refuses loss of both generations")
	_equal(_bytes("manual.json"), "{broken".to_utf8_buffer(), "corrupt primary retained")
	_equal(_bytes("manual.bak.json"), "broken backup".to_utf8_buffer(), "corrupt backup retained")
	var future := '{"format_version":2}'
	_put("manual.json", future)
	_put("manual.bak.json", primary.get_string_from_utf8())
	_equal(_store.load_slot("manual")["status"], "unsupported_version", "future primary is rejected despite valid backup")
	_equal(_store.write_slot("manual", b)["status"], "unsupported_version", "future primary protected from save")
	_equal(_bytes("manual.json"), future.to_utf8_buffer(), "future primary retained")
	_equal(_bytes("manual.bak.json"), primary, "older backup retained beside future primary")
	_put("manual.json", generation_two.get_string_from_utf8())
	_put("manual.bak.json", future)
	_equal(_store.load_slot("manual")["status"], "unsupported_version", "future backup is protected too")
	_equal(_store.write_slot("manual", b)["status"], "unsupported_version", "save cannot overwrite future backup")
	_equal(_bytes("manual.bak.json"), future.to_utf8_buffer(), "future backup retained")
	_put("manual.bak.json", primary.get_string_from_utf8())


func _validate_and_return(saved: Dictionary) -> void:
	for test in [
		["spawn_id", "mine_trail"], ["progress", {"map_id": "hollow_mine", "unlocked": {}, "opened": {}}],
		["growth", {"version": 1}], ["growth", {"version": 2}], ["quest_stage", "invented"],
		["encounter_number", -1], ["encounter_number", 1.5], ["encounter_number", "17"],
		["generation", -1], ["format_version", 1.5],
	]:
		var invalid := saved.duplicate(true)
		invalid[test[0]] = test[1]
		var result := _fixture.snapshots.prepare_restore(invalid)
		_equal(result["status"], "corrupt", "invalid field is rejected: %s" % [test])
		_check(not result.has("candidate"), "invalid field has no candidate: %s" % [test])

	var invalid := saved.duplicate(true)
	invalid["progress"]["map_id"] = "reedmarch"
	invalid["spawn_id"] = "mine_trail"
	_equal(_fixture.snapshots.prepare_restore(invalid)["reason"], "spawn_id", "valid map exit is not a safe load spawn")
	invalid["spawn_id"] = "road"
	_equal(_fixture.snapshots.prepare_restore(invalid)["status"], "ok", "Reedmarch road is a safe load spawn")
	invalid["progress"]["unlocked"].erase("ashford")
	_equal(_fixture.snapshots.prepare_restore(invalid)["reason"], "progress.unlocked", "Ashford must remain reachable")
	invalid = saved.duplicate(true)
	invalid["growth"]["members"]["p_rowan"]["equipment_slots"]["weapon"] = "missing_instance"
	_equal(_fixture.snapshots.prepare_restore(invalid)["reason"], "growth", "growth validator rejects an unowned weapon")

	var state := _fixture.state_in_mine()
	state.begin_battle("fixed", "gate_warden", Vector2.ZERO)
	_equal(_fixture.snapshots.capture(state, saved["growth"], "investigating", 35)["status"],
		"save_unavailable", "capture during pending battle is rejected")
	var before := saved.duplicate(true)
	var primary := _bytes("manual.json")
	var backup := _bytes("manual.bak.json")
	var auto := _bytes("auto.json")
	var auto_backup := _bytes("auto.bak.json")
	var loaded := _store.load_slot("manual", 65, true)
	var committed := _fixture.snapshots.prepare_restore(saved, 65, true)
	if _check(loaded["status"] == "ok" and committed["status"] == "ok", "town load and committed town return have candidates"):
		var candidate: Dictionary = loaded["candidate"]
		var progress: Dictionary = candidate["state"].progress()
		var expected: Dictionary = saved["progress"].duplicate(true)
		expected["map_id"] = "ashford"
		_equal(progress, expected, "town retains unlocked regions and opened chests")
		_equal(candidate["spawn_id"], "square", "town resumes at Ashford square")
		_equal(candidate["quest_stage"], "defeated", "town retains quest stage")
		_check(candidate["boss_defeated"], "town retains boss defeat")
		_equal(candidate["encounter_number"], 65, "town keeps the higher live issuance")
		_check(candidate["await_movement_release"], "town requires movement release")
		_equal(candidate["encounter_grace"], float(_fixture.world["entry_grace"]), "town keeps entry encounter grace")
		var expected_growth: Dictionary = saved["growth"].duplicate(true)
		var profiles := Domain.build_profiles(expected_growth, _fixture.growth_catalog, _fixture.battle)
		for unit_id: String in expected_growth["roster"]:
			var stats: Dictionary = profiles["context"]["party_by_unit"][unit_id]["stats"]
			expected_growth["members"][unit_id]["hp"] = stats["max_hp"]
			expected_growth["members"][unit_id]["ap"] = stats["max_ap"]
		_equal(candidate["growth"], expected_growth, "only HP/AP change, including the knocked-out member")
		_equal(committed["candidate"]["growth"], expected_growth, "committed return uses the same recovery policy")
	_equal(saved, before, "town candidate leaves committed snapshot untouched")
	_equal(_bytes("manual.json"), primary, "town does not save manual primary")
	_equal(_bytes("manual.bak.json"), backup, "town does not save manual backup")
	_equal(_bytes("auto.json"), auto, "town does not save auto primary")
	_equal(_bytes("auto.bak.json"), auto_backup, "town does not save auto backup")


func _cleanup() -> void:
	for name: String in DirAccess.get_files_at(_root):
		DirAccess.remove_absolute(_path(name))
	if DirAccess.dir_exists_absolute(_root):
		DirAccess.remove_absolute(_root)


func _path(name: String) -> String:
	return _root.path_join(name)


func _put(name: String, value: String) -> void:
	var err := FileAccess.open(_path(name), FileAccess.WRITE)
	err.store_string(value)


func _bytes(name: String) -> PackedByteArray:
	return FileAccess.get_file_as_bytes(_path(name))


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_check(actual == expected, "%s | expected %s, got %s" % [label, expected, actual])


func _check(condition: bool, label: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		printerr(label)
	return condition
