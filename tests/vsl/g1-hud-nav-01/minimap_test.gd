extends SceneTree

const Cases := preload("res://tests/vsl/g1-hud-nav-01/harbor_cases.gd")
const HudPanel := preload("res://tests/vsl/g1-hud-nav-01/minimap_panel.gd")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Harbor := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_state.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")

var _passed := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var loaded := Loader.load(Loader.MANIFEST_PATH)
	_check(loaded["error"] == null, "The real Astera manifest loads")
	if loaded["error"] == null:
		_compare(loaded["bundle"])
	print("G1 HUD MINIMAP: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _compare(bundle: Dictionary) -> void:
	var host := Host.new(bundle, World.new())
	var party := Party.new(host, bundle)
	_check(host.initialize(party)["error"] == null, "Initialize the real run host")
	var saved := host.snapshot()
	if not _enter(host, bundle, Cases.NORMAL):
		return
	var normal := _model(host, bundle, 1, true)
	var hidden := _model(host, bundle, 1, false)
	var texture_free := host.projection().duplicate(true)
	texture_free.erase("terrain_layers")
	var scope := Cases.scope_for(host)
	_check(Cases.project(scope, 1, host.snapshot(), texture_free, bundle, true) == normal,
		"P-01: removing the rendering data does not change the minimap model")
	_check(normal["status"] == "ready" and normal["cells"][Vector2i(13, 10)] and _guide(normal),
		"P-02: existing clear road and disclosed usable return entrance")
	_check(hidden["markers"].is_empty() and hidden["instruction"].is_empty()
		and hidden["summary"] == normal["summary"] and not str(hidden).contains("upper_alley"),
		"P-02: an open undisclosed exit supplies no mark, name or instruction")
	_check(_follow_route(host, bundle, party, 1, false),
		"P-02: walking the normal route reaches the real return trigger")
	if not _enter(host, bundle, Cases.DETOUR):
		return
	var detour := _model(host, bundle, 2, true)
	_check(not detour["cells"][Vector2i(13, 10)] and _guide(detour),
		"P-02: the real rubble closes the road without removing the reachable entrance")
	_check(_follow_route(host, bundle, party, 2, true),
		"P-02: the detour avoids the blocked road and reaches the real return trigger")
	var renderer := Harbor.new()
	var actual := host.projection()
	renderer.adopt_projection(actual)
	var samples := [Vector2i(16, 5), Vector2i(17, 5), Vector2i(16, 6), Vector2i(25, 10), Vector2i(24, 12)]
	_check(samples.all(func(cell: Vector2i) -> bool: return renderer.walkable(cell) == detour["cells"][cell]),
		"P-03: stair and waterfront samples agree with the illustrated-map collision contract")
	var lever_state := host.snapshot()
	lever_state["scenario_node_id"] = "vs_s01_upper_lane"
	lever_state["map_deltas"][Cases.MAP]["upper_access"] = "open"
	var lever_frame := World.new().project(Cases.MAP, lever_state, bundle)
	var lever_cell: Array = lever_frame["placements"]["white_lever"]["cell"]
	var lever_event: Variant = Rules.select({"kind": "interact", "map_id": Cases.MAP, "source_id": "white_lever"},
		lever_state, bundle["tables"]["events"])
	_check(Data.cell_key(lever_cell) == Vector2i(19, 3) and lever_event == "vs_s01_lighthouse",
		"P-03: the lever anchor %s and story event %s identify the same interaction" % [lever_cell, lever_event])
	if not _enter(host, bundle, Cases.CLOSED):
		return
	var closed := _model(host, bundle, 3, true)
	_check(not _guide(closed) and closed["instruction"].is_empty() and closed["summary"] == detour["summary"]
		and closed["markers"].any(func(mark: Dictionary) -> bool: return mark.get("state") == "closed"),
		"P-02: the closed entrance retains its disclosed mark and removes the old guidance")
	_check(not _model(host, bundle, 3, false)["markers"].any(func(mark: Dictionary) -> bool: return mark["kind"] == "exit"),
		"P-02: the same closed but undisclosed entrance supplies no mark")

	var panel := HudPanel.new()
	root.add_child(panel)
	panel.expect(detour["scope"], 2, Cases.OBJECTIVE["id"], detour["summary"])
	_check(panel.apply_projection(detour) and _guide(panel.displayed), "Display the current validated route")
	panel.expect(closed["scope"], 3, Cases.OBJECTIVE["id"], closed["summary"])
	_check(panel.displayed["status"] == "loading" and not panel.apply_projection(detour)
		and not panel.apply_projection(closed.merged({"sequence": 2}, true))
		and not panel.apply_projection(closed.merged({"objective_id": "old-objective"}, true)),
		"New scope clears the display and rejects old entry, older position and previous objective")
	_check(panel.apply_projection(closed) and not _guide(panel.displayed),
		"A closed entrance never restores a previously valid route")
	var revision: int = host.snapshot()["revision"]
	var load_op := host.acquire("load", revision)
	var restored := host.commit(revision, load_op["run_token"], saved, true)
	var restored_scope := Cases.scope_for(host)
	_check(restored["error"] == null and restored_scope["entryToken"] != closed["scope"]["entryToken"],
		"A real RunHost load creates a fresh context at the checkpoint")
	panel.expect(restored_scope, 4, Cases.OBJECTIVE["id"], "研究室を調べる")
	_check(not panel.apply_projection(closed) and not panel.displayed.has("markers")
		and panel.displayed["summary"] == "研究室を調べる", "A checkpoint load cannot show the previous map's markers")
	_check(_contrast(HudPanel.INK, HudPanel.LAND) >= 4.5
		and _contrast(HudPanel.WALL, HudPanel.LAND) >= 3.0
		and _contrast(Color.WHITE, HudPanel.WALL) >= 3.0
		and _contrast(Color.WHITE, HudPanel.OCEAN) >= 3.0,
		"P-04: text on the plaque and the principal marker/terrain boundaries meet the contrast limits")
	panel.free()


func _contrast(first: Color, second: Color) -> float:
	var a := first.srgb_to_linear().get_luminance()
	var b := second.srgb_to_linear().get_luminance()
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


func _enter(host: Host, bundle: Dictionary, mode: Dictionary) -> bool:
	var result := Cases.enter(host, bundle, mode)
	_check(result["error"] == null, "Enter the real map with declared overrides: %s" % [result["error"]])
	return result["error"] == null


func _model(host: Host, bundle: Dictionary, sequence: int, disclosed: bool) -> Dictionary:
	return Cases.project(Cases.scope_for(host), sequence, host.snapshot(), host.projection(), bundle, disclosed)


func _guide(model: Dictionary) -> bool:
	return model.get("markers", []).any(func(mark: Dictionary) -> bool: return mark.get("guide", false))


func _follow_route(host: Host, bundle: Dictionary, party: Party, sequence: int, expect_rubble: bool) -> bool:
	var frame := host.projection()
	var state := host.snapshot()
	var navigation := Cases.Guidance.project(Cases.scope_for(host), sequence, frame, state, bundle,
		Cases.OBJECTIVE, Cases.EXIT, 1.25)
	var route: Array = navigation["guidance"].get("routeRef", [])
	if route.is_empty() or (expect_rubble and Vector2i(13, 10) in route):
		return false
	for cell: Vector2i in route:
		var location := {"map_id": Cases.MAP, "position_cell": [cell.x + 0.5, cell.y + 0.5], "facing": "east"}
		if host.move(location, host.map_entry_token())["error"] != null:
			return false
	var event := Runner.new(host, bundle, party, null, null, null)
	var trigger := {"kind": "interact", "source_id": "upper_alley", "map_id": Cases.MAP,
		"map_entry_token": host.map_entry_token()}
	var selected: Variant = event.select(trigger, host.snapshot(), bundle)
	event.shutdown()
	return selected == "vs_s03_return_alley"


func _check(ok: bool, message: String) -> void:
	if ok:
		_passed += 1
		print("PASS: ", message)
	else:
		_failed += 1
		printerr("FAIL: ", message)
