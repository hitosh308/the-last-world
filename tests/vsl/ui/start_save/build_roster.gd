extends SceneTree
## Generates an isolated, test-only Web fixture from the existing five-person roster.

const Fixture := preload("res://tests/vsl/battle/fixture.gd")
const Demo := preload("res://tests/vsl/ui/start_save/demo.gd")


func _initialize() -> void:
	var loaded := Fixture.load_bundle("five")
	if loaded["error"] != null:
		printerr(loaded["error"])
		quit(1)
		return
	var file := FileAccess.open(Demo.FULL_ROSTER, FileAccess.WRITE)
	if file == null:
		quit(1)
		return
	file.store_var(loaded["bundle"])
	file.close()
	quit()
