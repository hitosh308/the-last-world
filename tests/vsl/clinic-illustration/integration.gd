extends SceneTree

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Projector := preload("res://src/game/vsl/world_projection.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const H2 := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const CLINIC := "astera_clinic"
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
	var harbor_state := {"map_deltas": {},
		"location": {"map_id": HARBOR, "position_cell": [5.5, 10.5], "facing": "east"}}
	var frame := projector.project(CLINIC, harbor_state, bundle)
	var arrival := Projector.landing(frame, "entry")
	_check(arrival.error == null, "The clinic entry projects to a walkable cell")
	if arrival.error != null:
		view.queue_free()
		quit(1)
		return
	var original := frame.duplicate(true)
	view.show_world(frame)
	view.show_position(arrival.location, 4.0, true)
	view.show_target("yui", "ユイと話す")
	await process_frame
	await process_frame
	var floor = view._astera_floor
	_check(floor.visible == catalog_released, "The clinic presents the registered floor when the catalog is installed")
	_check(arrival.location["position_cell"] == [5.5, 5.5] and floor._landings.keys() == [Vector2i(5, 5)],
		"The warmer arrival tile uses the event's actual landing")
	_check(floor._clinic_furniture == {"bed": Vector2i(4, 3), "table": Vector2i(7, 3)},
		"Contact shadows use the bed and table placement cells")
	_check(not Projector.walkable(frame, Vector2i(4, 3)) and not Projector.walkable(frame, Vector2i(7, 3))
		and Projector.walkable(frame, Vector2i(4, 4)) and Projector.walkable(frame, Vector2i(6, 4)),
		"Furniture blocks its supports and keeps adjacent examination space walkable")
	_check(view._world._target == "yui" and frame.interaction_targets.has("yui")
		and view.viewport_to_cell(view.cell_to_viewport(Vector2(5.5, 4.5))) == Vector2i(5, 4),
		"Yui remains interactable at the same viewport location")
	_check(not view.get_node("WorldPixels").transparent_bg or view._world._illustrated_ids.is_empty(),
		"Yui and the furnishings remain in their original depth-sorted WorldCanvas")
	_check(frame == original, "Clinic scenery is read-only against the map projection")

	var harbor := projector.project(HARBOR, harbor_state, bundle)
	view.show_world(harbor)
	view.show_position(harbor_state.location, 4.0, true)
	view.show_target("", "")
	await process_frame
	await process_frame
	_check(not floor.visible and floor._clinic_furniture.is_empty(),
		"Returning to the harbor clears the clinic floor and furniture shadows")
	view.queue_free()
	await process_frame
	print("CLINIC INTEGRATION: %d passed, %d failed" % [_checks - _failures, _failures])
	quit(1 if _failures else 0)


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
	print("PASS: " if condition else "FAIL: ", description)
