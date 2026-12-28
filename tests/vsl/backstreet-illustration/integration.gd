extends SceneTree

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Projector := preload("res://src/game/vsl/world_projection.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const H2 := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const ALLEY := "astera_backstreet"
const HARBOR := "astera_harbor"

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
	var state := {"map_deltas": {},
		"location": {"map_id": HARBOR, "position_cell": [22.5, 10.5], "facing": "west"}}
	var harbor := projector.project(HARBOR, state, bundle)
	view.show_world(harbor)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	_check(not view._astera_floor.visible, "The alley layer stays hidden in the harbor")
	if catalog_released:
		_check(view._illustration.visible and "cargo_cart" in view._world._illustrated_ids,
			"The harbor first presents its own R3 replacements")

	var frame := projector.project(ALLEY, state, bundle)
	var original := frame.duplicate(true)
	var layer = view._astera_floor
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(not layer.visible, "A pending map frame does not activate the alley on a harbor position")
	for entry: Array in [["west_entry", Vector2i(2, 7)], ["east_entry", Vector2i(16, 5)]]:
		var arrived := Projector.landing(frame, entry[0])
		_check(arrived.error == null, "A walkable authored landing exists at %s" % entry[0])
		view.show_position(arrived.location, 4.0, true)
		await process_frame
		await process_frame
		_check(layer.visible == catalog_released, "The alley layer follows the catalog and the arriving position")
		_check(not view.get_node("WorldPixels").transparent_bg or view._world._illustrated_ids.is_empty(),
			"The actor and both door props remain in WorldCanvas")
		var point := Vector2(entry[1]) + Vector2(0.5, 0.5)
		_check(view.viewport_to_cell(view.cell_to_viewport(point)) == entry[1],
			"The landing position round-trips through H2 at %s" % entry[0])
	for gate: Array in [["west_exit", "west_wooden_gate", Vector2i(1, 7)], ["east_exit", "wooden_gate", Vector2i(16, 3)]]:
		var target: Dictionary = frame.interaction_targets[gate[0]]
		var visual: Dictionary = frame.placements[gate[1]]
		_check(Vector2i(int(target.cell[0]), int(target.cell[1])) == gate[2]
			and Vector2i(int(visual.cell[0]), int(visual.cell[1])) == gate[2] + Vector2i.UP
			and visual.enabled, "The wooden gate frames the actual %s activation cell" % gate[0])
		var point := Vector2(gate[2]) + Vector2(0.5, 0.5)
		_check(view.viewport_to_cell(view.cell_to_viewport(point)) == gate[2],
			"The %s pointer reaches its activation cell" % gate[0])
	_check(layer._landings.size() == 5, "The two thresholds cover exactly their authored approach cells")
	_check(layer._landings.keys().all(func(cell: Vector2i) -> bool: return Projector.walkable(frame, cell)),
		"All threshold cells are actually walkable")
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(-0.4, 5.0))) == null,
		"Side padding at the small map cannot be selected as an alley cell")
	_check(frame == original, "The illustration never changes the projection")

	view.set_world_tone(Color("#dfc0aa"))
	await process_frame
	await process_frame
	_check(not layer.visible and not view.get_node("WorldPixels").transparent_bg,
		"A scripted tone uses the existing stock compositing path")
	view.set_world_tone(Color.WHITE)
	await process_frame
	await process_frame
	_check(layer.visible == catalog_released, "Normal tone restores the alley renderer")
	view.show_world(harbor)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	_check(not layer.visible, "Returning to the harbor hides the alley drawing")
	if catalog_released:
		_check(view._illustration.visible and "cargo_cart" in view._world._illustrated_ids,
			"The harbor replaces its own objects again when the alley closes")

	view.queue_free()
	await process_frame
	print("BACKSTREET INTEGRATION: %d passed, %d failed" % [_checks - _failures, _failures])
	quit(1 if _failures else 0)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
	print("PASS: " if condition else "FAIL: ", description)
