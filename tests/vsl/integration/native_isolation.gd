extends "res://tests/vsl/contracts/launch_integration.gd"

const Legacy := preload("res://scenes/exploration.tscn")
const Slots := preload("res://src/data/save/slot_store.gd")
const VslSlots := preload("res://src/data/vsl/slot_store.gd")


func _run() -> void:
	var profile := OS.get_environment("VSL_TEST_PROFILE").replace("\\", "/").simplify_path()
	if profile.is_empty() or not ProjectSettings.globalize_path("user://").begins_with(profile + "/"):
		printerr("VSL_TEST_PROFILE must be a dedicated Godot data directory.")
		quit(2)
		return
	for directory in [Slots.ROOT, VslSlots.ROOT]:
		if DirAccess.dir_exists_absolute(directory) or FileAccess.file_exists(directory):
			printerr("The native isolation test requires empty save directories.")
			quit(2)
			return

	var legacy := Legacy.instantiate()
	legacy.prototype_override = "006"
	root.add_child(legacy)
	for slot in ["manual", "auto"]:
		for generation in [1, 2]:
			var result: Dictionary = await legacy._trial.save(slot)
			_check(result.get("generation") == generation, "PROTO-006 %s generation %d" % [slot, generation])
	var legacy_pairs := _read_pairs(Slots.ROOT)
	_check(legacy_pairs.size() == 4 and _read_pairs(VslSlots.ROOT).is_empty(), "PROTO-006 starts independently")
	legacy.queue_free()
	await process_frame

	var game := await _open()
	_press(game, "New")
	_interact(game)
	for page in range(3):
		_tap(KEY_ENTER)
	if not _lookout(game) or not _check_outcome(_resolve(game._battle_scene, "attack"), "victory", "Fixed battle"):
		quit(1)
		return
	game._battle_scene._request_exit("return")
	await create_timer(0.35).timeout

	var service := game._storage.service
	var first_auto := await service.load("auto")
	_check(first_auto.get("generation") == 1, "VSL checkpoint writes its first autosave")
	for slot in ["manual", "auto"]:
		var initial: int = 1 if slot == "auto" else 0
		for previous in range(initial, 2):
			var before := await service.load(slot)
			var reply := await service.save(slot, game.host.snapshot(), before["expected"],
				"isolation-%s-%d" % [slot, previous + 1])
			_check(reply.get("generation") == previous + 1, "VSL %s generation %d" % [slot, previous + 1])
	var vsl_pairs := _read_pairs(VslSlots.ROOT)
	_check(vsl_pairs.size() == 4 and _read_pairs(Slots.ROOT) == legacy_pairs, "VSL preserves both PROTO-006 pairs")
	game.queue_free()
	await process_frame

	var reopened := Legacy.instantiate()
	reopened.prototype_override = "006"
	root.add_child(reopened)
	for slot in ["manual", "auto"]:
		var loaded: Dictionary = await reopened._trial.load_slot(slot, 0, false)
		_check(loaded.get("generation") == 2, "PROTO-006 reloads " + slot)
		var saved: Dictionary = await reopened._trial.save(slot)
		_check(saved.get("generation") == 3, "PROTO-006 updates " + slot)
	_check(_read_pairs(Slots.ROOT) != legacy_pairs and _read_pairs(VslSlots.ROOT) == vsl_pairs,
		"PROTO-006 preserves both VSL pairs")
	reopened.queue_free()
	await process_frame
	print("VSL NATIVE ISOLATION: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _read_pairs(directory: String) -> Dictionary:
	var files := {}
	for slot in ["manual", "auto"]:
		for suffix in [".json", ".bak.json"]:
			var file: String = slot + suffix
			var path := directory.path_join(file)
			if FileAccess.file_exists(path):
				files[file] = FileAccess.get_file_as_bytes(path)
	return files
