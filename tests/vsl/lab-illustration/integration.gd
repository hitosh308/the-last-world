extends SceneTree

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Projector := preload("res://src/game/vsl/world_projection.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const H2 := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const LAB := "astera_lab"

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_test.call_deferred()


func _test() -> void:
	var loaded := Loader.load()
	if loaded.error != null:
		printerr(loaded.error)
		quit(1)
		return
	var bundle: Dictionary = loaded.bundle
	var projector := Projector.new()
	var view := H2.instantiate()
	root.add_child(view)
	view.configure_art(bundle)
	var catalog_released := Catalog.release() != null
	var state := {"map_deltas": {}, "location": {"map_id": LAB,
		"position_cell": [4.5, 7.5], "facing": "north"}}
	var frame := projector.project(LAB, state, bundle)
	var original := frame.duplicate(true)
	view.show_world(frame)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	var floor = view._astera_floor
	_check(floor.visible == catalog_released, "The laboratory uses the registered scenery or the stock renderer")
	_check(not view.get_node("WorldPixels").transparent_bg or view._world._illustrated_ids.is_empty(),
		"The window, receiver, door and actor keep their original world drawing")
	_check(floor._window == Vector2i(3, 2) and floor._receiver == Vector2i(6, 3),
		"The backdrop accents use the window and receiver's projected cells")
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(3.5, 2.5))) == Vector2i(3, 2),
		"The fogged window uses its existing click position")
	_check(frame.placements.receiver.asset_id == "astera_opening_receiver_off"
		and frame.placements.lab_door.asset_id == "astera_opening_lab_door_closed"
		and not Projector.walkable(frame, Vector2i(11, 5)) and floor._landings.is_empty(),
		"Opening start has an unlit receiver and a blocked door without an open threshold")
	_check(frame == original, "The scenery does not rewrite the committed laboratory projection")

	state.map_deltas[LAB] = {"receiver_power": "on"}
	frame = projector.project(LAB, state, bundle)
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(frame.placements.receiver.asset_id == "astera_opening_receiver_on"
		and not Projector.walkable(frame, Vector2i(11, 5)) and floor._landings.is_empty(),
		"Looking through the window turns on the receiver while the exit stays closed")

	state.map_deltas[LAB]["lab_exit"] = "open"
	frame = projector.project(LAB, state, bundle)
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(frame.placements.lab_door.asset_id == "astera_opening_lab_door_open"
		and floor._landings.has(Vector2i(11, 5))
		and floor._landings.has(Vector2i(11, 6))
		and floor._landings.keys().all(func(cell: Vector2i) -> bool: return Projector.walkable(frame, cell)),
		"Only the walkable open threshold and approach are highlighted after the receiver sequence")
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(11.5, 5.5))) == Vector2i(11, 5),
		"The open threshold aligns with the corridor's enter-cell trigger")

	view.set_world_tone(Color("#d0b6a9"))
	await process_frame
	await process_frame
	_check(not floor.visible and not view.get_node("WorldPixels").transparent_bg,
		"Scripted tint uses the stock compositing path")
	view.set_world_tone(Color.WHITE)
	view.show_world(original)
	await process_frame
	await process_frame
	_check(floor.visible == catalog_released and floor._landings.is_empty(),
		"Reapplying the opening state clears the opened threshold")

	view.queue_free()
	await process_frame
	print("LAB INTEGRATION: %d passed, %d failed" % [_checks - _failures, _failures])
	quit(1 if _failures else 0)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
	print("PASS: " if condition else "FAIL: ", description)
