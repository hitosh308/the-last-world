extends SceneTree

const Fixture := preload("res://tests/save/spike/fixture.gd")
const Service := preload("res://src/data/save/save_service.gd")
const Store := preload("res://src/data/save/slot_store.gd")

var _root := "%s/runtime-%d-%d" % [Store.ROOT, OS.get_process_id(), Time.get_ticks_usec()]
var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := Fixture.new()
	_equal(fixture.error, null, "fixture initialized")
	if fixture.error == null:
		await _exercise(fixture)
	print("PROTO-006B native save service: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _exercise(fixture: Fixture) -> void:
	var a: Dictionary = fixture.make(1)["snapshot"]
	var b: Dictionary = fixture.make(2)["snapshot"]
	var legacy := Store.new(fixture.snapshots, _root)
	var service := Service.new(fixture.snapshots, _root)

	_equal(await service.load("manual", 0), {"status": "empty", "reason": "missing"}, "empty manual")
	_equal(await service.save("../other", a), {"status": "invalid_slot"}, "reject invalid save slot")
	_equal(await service.load("../other", 0), {"status": "invalid_slot"}, "reject invalid load slot")
	_equal(legacy.write_slot("manual", a), {"status": "saved", "generation": 1}, "006A native data")
	var original := _read("manual.json")
	_equal(await service.save("auto", b), {"status": "saved", "generation": 1}, "auto starts independently")
	_equal(_read("manual.json"), original, "auto preserves the manual primary")
	_equal(await service.save("manual", b), {"status": "saved", "generation": 2}, "manual rotates")
	_equal(a["generation"], 0, "first capture remains reusable")
	_equal(b["generation"], 0, "second capture remains reusable")
	_equal(_read("manual.bak.json"), original, "006A primary becomes backup")
	var loaded := await service.load("manual", 91)
	var expected := legacy.load_slot("manual", 91)
	for result: Dictionary in [loaded, expected]:
		if result.has("candidate"):
			var restore: Dictionary = result["candidate"]
			restore["state"] = restore["state"].progress()
	_equal(loaded, expected, "native service candidate envelope")

	var primary := _read("manual.json")
	var auto := _read("auto.json")
	var town := await service.load("manual", 0, true)
	_equal(town.get("status"), "ok", "town candidate status")
	var candidate: Dictionary = town.get("candidate", {})
	if not candidate.is_empty():
		_equal(candidate["state"].progress()["map_id"], "ashford", "town candidate map")
		_equal(candidate["spawn_id"], "square", "town candidate spawn")
		_equal(candidate["boss_defeated"], true, "town preserves boss defeat")
		_equal(candidate["await_movement_release"], true, "town waits for movement release")
		_equal(candidate["encounter_grace"], float(fixture.world["entry_grace"]), "town keeps entry grace")
		_equal(candidate["growth"]["members"]["p_mira"]["hp"] > 0, true, "town revives member")
	_equal(_read("manual.json"), primary, "town keeps manual primary")
	_equal(_read("manual.bak.json"), original, "town keeps manual backup")
	_equal(_read("auto.json"), auto, "town keeps auto primary")
	var blocker := _root.path_join("manual.json.stage")
	_equal(DirAccess.make_dir_absolute(blocker), OK, "block primary staging")
	var failed := await service.save("manual", a)
	_equal(failed.get("status"), "save_unavailable", "native I/O error is reported")
	_equal(failed.get("reason"), "stage_primary", "I/O stage is retained")
	_equal(_read("manual.json"), primary, "failed stage keeps primary")
	_equal(_read("manual.bak.json"), original, "failed stage keeps backup")
	_equal(DirAccess.remove_absolute(blocker), OK, "remove stage blocker")

	var file := FileAccess.open(_root.path_join("manual.json"), FileAccess.WRITE)
	file.store_string("{broken")
	file.close()
	var recovered := await Service.new(fixture.snapshots, _root).load("manual", 91)
	_equal(recovered.get("status"), "recovered", "service recovers from backup")
	_equal(recovered.get("generation"), 1, "service reports backup generation")
	_equal(recovered.get("recovery_reason"), "json", "service reports reason")
	_equal(recovered.get("candidate", {}).get("encounter_number"), 91, "recovery preserves live issuance")
	_equal(_read("manual.json"), "{broken", "recovery keeps damaged primary")
	_equal(await service.save("manual", b), {"status": "saved", "generation": 2}, "save after recovery")
	_equal(_read("manual.bak.json"), original, "save after recovery keeps valid backup")
	_equal(_read("auto.json"), auto, "manual operations leave auto primary")
	_equal(FileAccess.file_exists(_root.path_join("auto.bak.json")), false, "auto has no backup")

	for name in DirAccess.get_files_at(_root):
		DirAccess.remove_absolute(_root.path_join(name))
	DirAccess.remove_absolute(_root)


func _read(name: String) -> String:
	return FileAccess.get_file_as_string(_root.path_join(name))


func _equal(actual: Variant, expected: Variant, label: String) -> void:
	_checks += 1
	if actual != expected:
		_failures += 1
		printerr("FAIL ", label, ": got ", actual, ", expected ", expected)
