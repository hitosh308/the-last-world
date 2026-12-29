extends RefCounted

const Guidance := preload("res://src/game/vsl/ui/exploration/exit_guidance.gd")
const Minimap := preload("res://src/game/vsl/ui/exploration/minimap_model.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const MAP := "astera_harbor"
const OBJECTIVE := {"id": "return_to_bakery", "summaryKey": "パン屋へ戻る"}
const EXIT := {"id": "upper_alley", "anchorId": "upper_alley", "direction": "out",
	"nameKey": "裏道東口", "instructionKey": "帰路の木戸へ進む"}
const REVEALED := Rect2i(0, 0, 34, 19)
const NORMAL := {"main_road": "clear", "return_access": "open"}
const DETOUR := {"main_road": "blocked", "return_access": "open"}
const CLOSED := {"main_road": "blocked", "return_access": "closed"}


static func enter(host: Host, bundle: Dictionary, variants: Dictionary, spawn_position := Vector2(-1, -1)) -> Dictionary:
	var state := host.snapshot()
	if spawn_position.x < 0:
		for spawn: Dictionary in bundle["tables"]["maps"][MAP]["spawns"]:
			if spawn["id"] == "evacuation":
				spawn_position = Vector2(spawn["cell"][0] + 0.5, spawn["cell"][1] + 0.5)
				break
	state["location"] = {"map_id": MAP, "position_cell": [spawn_position.x, spawn_position.y], "facing": "east"}
	state["scenario_node_id"] = "vs_s03_child_rescued"
	state["map_deltas"] = {MAP: variants}
	var lock := host.acquire("event", state["revision"])
	return lock if lock["error"] != null else host.commit(state["revision"], lock["run_token"], state, true)


static func scope_for(host: Host) -> Dictionary:
	var state := host.snapshot()
	return {"mapId": state["location"]["map_id"], "entryToken": host.map_entry_token(),
		"worldRevision": state["revision"], "navigationRevision": state["revision"]}


static func project(scope: Dictionary, sequence: int, state: Dictionary, frame: Dictionary,
		bundle: Dictionary, disclose: bool) -> Dictionary:
	var navigation := Guidance.project(scope, sequence, frame, state, bundle, OBJECTIVE, [EXIT] if disclose else [], 1.25)
	var closures: Array[Vector2i] = []
	var rubble: Dictionary = frame.get("placements", {}).get("rubble", {})
	if rubble.get("enabled", false):
		closures.append(Data.cell_key(rubble["cell"]))
	return Minimap.project(navigation, scope, sequence, OBJECTIVE["id"], frame, state["location"], REVEALED, closures)
