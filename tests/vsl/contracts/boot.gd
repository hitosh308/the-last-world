extends SceneTree

const Launch := preload("res://src/game/vsl/launch.gd")


func _initialize() -> void:
	_probe.call_deferred()


func _probe() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty() or not args[0].begins_with("--probe="):
		printerr("Set --probe=vsl|invalid|001-direct|001|default|004|005|006.")
		quit(2)
		return
	var expected := args[0].get_slice("=", 1)
	var path := "res://scenes/prototype.tscn" if expected == "001-direct" else "res://scenes/exploration.tscn"
	if change_scene_to_file(path) != OK:
		quit(1)
		return
	for frame in range(5):
		await process_frame
	var ok := false
	if current_scene != null:
		match expected:
			"vsl", "astera":
				var game := current_scene as Launch
				var deadline := Time.get_ticks_msec() + 10000
				while game != null and game._publisher.visible and Time.get_ticks_msec() < deadline:
					await process_frame
				ok = current_scene.scene_file_path == Launch.SCENE and current_scene.startup_error == null \
					and game != null and not game._publisher.visible \
					and current_scene.host != null and current_scene.host.snapshot().is_empty() \
					and current_scene._flow.navigation.top() is Launch.Flow.Title \
					and current_scene._flow.navigation.top().new_game.is_visible_in_tree() \
					and not current_scene._flow.navigation.top().new_game.disabled
				if ok:
					current_scene._flow.navigation.top().new_game.pressed.emit()
					ok = current_scene.host.snapshot().get("location", {}).get("map_id") == ("astera_lab" if expected == "astera" else "glade")
			"invalid":
				ok = current_scene.scene_file_path == path and current_scene._mode == current_scene.Mode.LOADING \
					and current_scene._world.is_empty()
			"001", "001-direct":
				ok = current_scene.scene_file_path == "res://scenes/prototype.tscn"
			"default", "004", "005", "006":
				if current_scene.scene_file_path == path:
					ok = current_scene._mode == current_scene.Mode.EXPLORE and (
						(expected == "default" and not current_scene._lynx_enabled)
						or (expected == "004" and current_scene._lynx_enabled and not current_scene._equipment_enabled)
						or (expected == "005" and current_scene._equipment_enabled and current_scene._demo_enabled)
						or (expected == "006" and current_scene._trial != null and current_scene._exploration_art_enabled
							and current_scene._battle_fx_enabled))
	print("%s: native boot %s" % ["PASS" if ok else "FAIL", expected])
	quit(0 if ok else 1)
