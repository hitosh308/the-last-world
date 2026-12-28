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
			_check(not layer._canvas._bridge_deck.visible and layer._canvas._props.bridge_gate.visible,
				"Closed bridge shows the barrier above water")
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
	# The same direct layer must remain active at the western entry, without changing the map.
	state.location.position_cell = [4.5, 10.5]
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(2.5, 10.5))) == Vector2i(2, 10),
		"West gate still uses its committed interaction cell")
	if active:
		_check(layer.visible and view.get_node("WorldPixels").transparent_bg,
			"West bakery approach now uses the R3 layer")
		_check("bakery" in Layer.REPLACED and "bakery_alley" not in Layer.REPLACED and "lift" not in Layer.REPLACED,
			"Only the bakery is replaced; gate and lift preserve their projected sprites")
		var terrain: Dictionary = layer._canvas._finish._painted
		for cell: Vector2i in [Vector2i(1, 10), Vector2i(2, 14), Vector2i(3, 14),
				Vector2i(2, 15), Vector2i(3, 15), Vector2i(4, 15), Vector2i(5, 15)]:
			_check(Projector.walkable(frame, cell) and terrain.get(cell) != "water",
				"Western walkable cell is visibly land: %s" % cell)
		_check(terrain.get(Vector2i(2, 16)) == "water" and not Projector.walkable(frame, Vector2i(2, 16)),
			"The western quay ends at the actual water boundary")
	_check(not Projector.walkable(frame, Vector2i(8, 12))
		and frame.placements.lift.asset_id == "astera_event_lift_closed",
		"Closed lift appears on its existing blocked support")
	state.map_deltas[MAP] = {"upper_access": "closed", "guidance": "lit", "lift_gate": "open"}
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	await process_frame
	await process_frame
	_check(not Projector.walkable(frame, Vector2i(16, 5)) and frame.placements.stair_rail.enabled,
		"Production state still closes the real staircase")
	if active:
		_check(layer.visible and layer._canvas._props.stair_rail_lower.visible and layer._canvas._window_emission.visible,
			"Committed door and lighting states reach the replacement artwork")
	_check(not Projector.walkable(frame, Vector2i(8, 12))
		and frame.placements.lift.asset_id == "astera_event_lift_open",
		"Opening the lift changes its sprite, not its collision or anchor")
	if active:
		_check(layer.visible and view.get_node("WorldPixels").transparent_bg,
			"West approach remains directly rendered after the lift changes state")
	state.location.position_cell = [24.5, 12.5]
	var bridge_state: Dictionary = state.map_deltas[MAP]
	bridge_state.merge({"bridge_access": "open", "quay_encounter": "cleared"}, true)
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	_check(Projector.walkable(frame, Vector2i(25, 12)) and Projector.walkable(frame, Vector2i(26, 12))
		and not Projector.walkable(frame, Vector2i(27, 12)), "Win opens only the bridge approach cells")
	if active:
		_check(layer.visible and layer._canvas._bridge_deck.visible and not layer._canvas._props.bridge_gate.visible,
			"The opened bridge remains R3 with a deck in place of the gate")
		var tipped_cart: Sprite2D = layer._canvas._props.cargo_cart_tipped
		_check(tipped_cart.visible and tipped_cart.texture != null and not layer._canvas._props.cargo_cart.visible,
			"Victory shows the textured tipped cart in place of the upright cart")
	bridge_state.merge({"bridge_access": "broken", "rescue_site": "trapped"}, true)
	state.location.position_cell = [26.5, 12.5]
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	view.show_position(state.location, 4.0, true)
	view.show_target("child_trapped", "助ける")
	await process_frame
	await process_frame
	_check(frame.placements.bridge_edge.asset_id == "astera_event_bridge_broken"
		and not frame.placements.bridge_far_plank.enabled and frame.placements.child_trapped.enabled,
		"The committed broken bridge has a broken edge, no far plank and a trapped child")
	_check(view.viewport_to_cell(view.cell_to_viewport(Vector2(27.5, 12.5))) == Vector2i(27, 12),
		"Rescue target coordinates still round-trip through the viewport")
	if active:
		_check(layer.visible and layer._canvas._bridge_deck.visible, "R3 stays active at the trapped child")
		_check(not view._world._illustrated_ids.has("child_trapped")
			and not view._world._illustrated_ids.has("bridge_edge") and view._world._target == "child_trapped",
			"The broken edge, child and interaction mark retain WorldCanvas foreground ordering")
	bridge_state.merge({"rescue_site": "rescued", "main_road": "blocked", "return_access": "open"}, true)
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	view.show_target("", "")
	await process_frame
	await process_frame
	_check(not frame.placements.child_trapped.enabled and frame.placements.child_red.enabled
		and frame.placements.rubble.enabled and not Projector.walkable(frame, Vector2i(13, 10)),
		"Rescue clears the target and closes the road at the projected rubble")
	if active:
		_check(layer.visible and layer._canvas._bridge_deck.visible,
			"The R3 shoreline persists after rescue")
	# Reapply an earlier projection on the same view, as when loading a pre-battle save.
	bridge_state.clear()
	state.location.position_cell = [24.5, 12.5]
	frame = projector.project(MAP, state, bundle)
	view.show_world(frame)
	view.show_position(state.location, 4.0, true)
	await process_frame
	await process_frame
	if active:
		_check(layer.visible and not layer._canvas._bridge_deck.visible and layer._canvas._props.bridge_gate.visible
			and layer._canvas._props.cargo_cart.visible and not layer._canvas._props.cargo_cart_tipped.visible,
			"An earlier projection restores the closed bridge and upright cart")
	view.queue_free()
	await process_frame
	print("HARBOR_INTEGRATION ", "failed" if _failed else "passed")
	quit(1 if _failed else 0)


func _check(condition: bool, description: String) -> void:
	print("PASS: " if condition else "FAIL: ", description)
	_failed = _failed or not condition
