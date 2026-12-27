extends SceneTree

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Projector := preload("res://src/game/vsl/world_projection.gd")
const Layer := preload("res://src/view/vsl/ui/exploration/illustrated/region_layer.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const Exploration := preload("res://scenes/vsl/ui/exploration/exploration_h2.tscn")
const MAP := "astera_harbor"

var _failed := false


func _initialize() -> void:
	_test.call_deferred()


func _test() -> void:
	var view := Exploration.instantiate()
	root.add_child(view)
	var loaded := Loader.load()
	if loaded.error != null:
		printerr(loaded.error)
		quit(1)
		return
	var bundle: Dictionary = loaded.bundle
	view.configure_art(bundle)
	var state := {"map_deltas": {}, "location": {"map_id": MAP, "position_cell": [21.5, 4.5], "facing": "south"}}
	var projector := Projector.new()
	var frame := projector.project(MAP, state, bundle)
	var original := frame.duplicate(true)
	_check(Layer._supported(frame), "Default harbor projection is eligible")
	view.show_world(frame)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	var layer = view._illustration
	var registry := Catalog.document(Catalog.REGISTRY)
	var has_public_assets: bool = not registry.get("assets", []).is_empty()
	var audition := "--harbor-illustrated-local" in OS.get_cmdline_user_args()
	var active: bool = layer != null and layer.visible and view.get_node("WorldPixels").transparent_bg
	if has_public_assets or audition:
		_check(active, "An installed harbor catalog activates the real H2 direct layer")
		if active:
			_check(not layer._canvas._props.stair_rail.visible, "Open stair uses the projected placement")
			_check(not layer._canvas._window_emission.visible, "Unlit frame does not change the lighthouse window")
			var used: Array = layer._canvas._textures.keys()
			used.sort()
			var required: Array = Catalog.document(Catalog.REQUIRED)["keys"]
			_check(used == required, "The H2 representative layer uses precisely its catalog texture keys")
			if used != required:
				print("HARBOR_TEXTURES ", JSON.stringify(used))
	else:
		_check(layer == null and not view.get_node("WorldPixels").transparent_bg,
			"Without published assets the stock H2 renderer remains")
	_check(frame == original, "The drawing layer does not mutate the authoritative frame")
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(21.5, 4.5))) == Vector2i(21, 4),
		"Projected interaction coordinate round-trips through the existing H2 input mapping")
	state.map_deltas[MAP] = {"upper_access": "closed", "guidance": "lit"}
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(not Projector.walkable(frame, Vector2i(16, 5)) and frame.placements.stair_rail.enabled,
		"Production state still closes the real staircase")
	if active:
		_check(layer.visible and layer._canvas._props.stair_rail_lower.visible and layer._canvas._window_emission.visible,
			"Committed door and lighting states reach the replacement artwork")
	state.map_deltas[MAP]["bridge_access"] = "open"
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(not Layer._supported(frame) and not view.get_node("WorldPixels").transparent_bg,
		"Open bridge returns to legacy artwork before traversable deck cells can look like water")
	view.queue_free()
	await process_frame
	print("HARBOR_INTEGRATION ", "failed" if _failed else "passed")
	quit(1 if _failed else 0)


func _check(condition: bool, description: String) -> void:
	print("PASS: " if condition else "FAIL: ", description)
	_failed = _failed or not condition
