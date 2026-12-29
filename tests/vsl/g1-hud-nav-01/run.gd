extends SceneTree

const Guidance := preload("res://src/game/vsl/ui/exploration/exit_guidance.gd")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Party := preload("res://src/game/vsl/party_service.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")

const MAP := "astera_harbor"
const EXIT := "upper_alley"
const EVENT := "vs_s03_return_alley"
const OBJECTIVE := {"id": "return_to_bakery", "summaryKey": "パン屋へ戻る"}
const DISCLOSED_EXIT := {"id": EXIT, "anchorId": EXIT, "direction": "out",
	"nameKey": "裏道東口", "instructionKey": "帰路の木戸へ進む"}
const RADIUS := 1.25

var _passed := 0
var _failed := 0


func _initialize() -> void:
	var loaded := Loader.load(Loader.MANIFEST_PATH)
	_check(loaded["error"] == null, "Load the real Astera content for the logical HUD fixture")
	if loaded["error"] == null:
		_verify(loaded["bundle"])
	print("G1 HUD NAV LOGIC: %d passed, %d failed" % [_passed, _failed])
	quit(1 if _failed else 0)


func _verify(bundle: Dictionary) -> void:
	var world := World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	_check(host.initialize(party)["error"] == null, "Initialize the real RunHost")
	var state := host.snapshot()
	state["location"] = {"map_id": MAP, "position_cell": [10.5, 10.5], "facing": "east"}
	state["scenario_node_id"] = "vs_s03_child_rescued"
	state["map_deltas"] = {MAP: {"return_access": "open"}}
	var op := host.acquire("event", state["revision"])
	var adopted := host.commit(state["revision"], op["run_token"], state, true)
	_check(adopted["error"] == null, "Commit an Astera return-route fixture through the existing host: %s" % [adopted["error"]])
	if adopted["error"] != null:
		return
	state = host.snapshot()
	var frame := host.projection()
	var scope := {"mapId": MAP, "entryToken": host.map_entry_token(), "worldRevision": state["revision"],
		"navigationRevision": 1}
	var unseen := _project(scope, frame, state, bundle, {})
	_check(unseen["guidance"] == {"status": "none"} and unseen["exits"].is_empty()
		and unseen["objective"] == OBJECTIVE, "An open but undisclosed exit does not replace the public objective")
	_check(not str(unseen).contains(EXIT) and not str(unseen).contains("裏道東口"),
		"The unpublished exit identifier and label never reach the HUD projection")
	var hidden_target := OBJECTIVE.merged({"target": {"mapId": MAP, "anchorId": EXIT}})
	_check(Guidance.project(scope, 4, frame, state, bundle, hidden_target, [], RADIUS) == unseen,
		"An unpublished objective anchor cannot leak through the summary")

	var normal := _project(scope, frame, state, bundle)
	_check(normal["guidance"]["status"] == "viaExit" and normal["exits"][0]["state"] == "open",
		"The disclosed, usable exit receives a route")
	var route: Array = normal["guidance"].get("routeRef", [])
	_check(_walkable_path(frame, route), "Each consecutive route cell follows existing world collision")
	var illustration := frame.duplicate(true)
	illustration.erase("terrain_layers")
	_check(_project(scope, illustration, state, bundle) == normal and host.snapshot() == state,
		"Removing drawing data leaves the route unchanged and the committed state intact")
	if not route.is_empty():
		var end: Vector2i = route.back()
		var location := {"map_id": MAP, "position_cell": [end.x + 0.5, end.y + 0.5], "facing": "east"}
		var move := host.move(location, scope["entryToken"])
		var runner := Runner.new(host, bundle, party, null, null, null, world)
		var trigger := {"map_id": MAP, "map_entry_token": host.map_entry_token(), "kind": "interact", "source_id": EXIT}
		_check(move["error"] == null and runner.select(trigger, host.snapshot(), bundle) == EVENT,
			"The real EventRunner selects the return-door event at the projected approach")
		runner.shutdown()

	var changed := state.duplicate(true)
	Rules.set_map_state(changed, {"map_id": MAP, "target_id": "return_access", "variant_id": "closed"}, bundle)
	var closed := _project(scope, world.project(MAP, changed, bundle), changed, bundle)
	_check(closed["guidance"] == {"status": "blocked"} and closed["exits"][0]["state"] == "closed",
		"Physical closure drops the route while keeping the disclosed exit")
	var premature := state.duplicate(true)
	premature["scenario_node_id"] = "vs_s03_bridge_closed"
	var locked := _project(scope, world.project(MAP, premature, bundle), premature, bundle)
	_check(locked["guidance"] == {"status": "blocked"},
		"A physically open door has no route while its story condition is false")
	var arrival := bundle.duplicate(true)
	arrival["tables"]["maps"]["astera_backstreet"]["collision"][5][16] = true
	var landing_blocked := _project(scope, frame, state, arrival)
	_check(landing_blocked["guidance"] == {"status": "blocked"},
		"A valid trigger is insufficient when the destination landing is blocked")

	var obstacle := frame.duplicate(true)
	for y in range(frame["map"]["height_cells"]):
		if y != 12:
			obstacle["collision"][y][12] = true
	var detour_scope := scope.merged({"navigationRevision": 2}, true)
	var detour := _project(detour_scope, obstacle, state, bundle)
	var alternate: Array = detour["guidance"].get("routeRef", [])
	_check(_walkable_path(obstacle, alternate) and alternate != route and Vector2i(12, 12) in alternate,
		"A changed logical collision boundary recomputes the path through the open gap")
	obstacle["collision"][12][12] = true
	var blocked := _project(detour_scope.merged({"navigationRevision": 3}, true), obstacle, state, bundle)
	_check(blocked["guidance"] == {"status": "blocked"}, "A sealed boundary clears the old route")
	_check(Guidance.is_current(normal, scope, OBJECTIVE["id"], 4)
		and not Guidance.is_current(normal, detour_scope, OBJECTIVE["id"], 4)
		and not Guidance.is_current(normal, scope.merged({"entryToken": "new-entry"}, true), OBJECTIVE["id"], 4)
		and not Guidance.is_current(normal, scope, OBJECTIVE["id"], 5)
		and not Guidance.is_current(normal, scope, "next-objective", 4),
		"A route cannot survive a closure, another entry, a newer position or a changed objective")
	var foreign := _project(scope.merged({"worldRevision": state["revision"] + 1}, true), frame, state, bundle)
	_check(foreign["guidance"] == {"status": "unavailable"} and foreign["exits"].is_empty(),
		"A projection from the wrong world revision supplies no active route or exit")


func _project(scope: Dictionary, frame: Dictionary, state: Dictionary, bundle: Dictionary,
		disclosed_exit := DISCLOSED_EXIT) -> Dictionary:
	return Guidance.project(scope, 4, frame, state, bundle, OBJECTIVE, [] if disclosed_exit.is_empty() else [disclosed_exit], RADIUS)


func _walkable_path(frame: Dictionary, route: Array) -> bool:
	if route.is_empty():
		return false
	for index in range(route.size()):
		var cell: Vector2i = route[index]
		if not World.walkable(frame, cell):
			return false
		if index > 0:
			var difference: Vector2i = cell - route[index - 1]
			if absi(difference.x) + absi(difference.y) != 1:
				return false
	return true


func _check(ok: bool, description: String) -> void:
	if ok:
		_passed += 1
		print("PASS: ", description)
	else:
		_failed += 1
		printerr("FAIL: ", description)
