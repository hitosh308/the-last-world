extends RefCounted
## Navigation for the committed return leg through Astera Harbor.

const Guidance := preload("res://src/game/vsl/ui/exploration/exit_guidance.gd")
const Minimap := preload("res://src/game/vsl/ui/exploration/minimap_model.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")

const HARBOR := "astera_harbor"
const OBJECTIVE := "vs_s03_child_rescued"
const MORNING_PASSAGE := "vs_s01_leave_alley"
const RESCUE := "vs_s03_rescue_child"
# Publish only the return corridor between the bridge and the previously traversed alley.
const RETURN_CELLS := Rect2i(10, 8, 18, 7)
const EXIT := {"id": "upper_alley", "anchorId": "upper_alley", "direction": "out",
	"instructionKey": "帰路の木戸へ進む"}

var _scope := {}
var _cell := Vector2i(-1, -1)
var _at_exit := false
var _sequence := 0
var _model := {}


func project(frame: Dictionary, snapshot: Dictionary, location: Dictionary, entry: String,
		bundle: Dictionary, summary: String, interaction_radius: float) -> Dictionary:
	var history: Dictionary = snapshot.get("completed_event_ids", {})
	if (location.get("map_id") != HARBOR or snapshot.get("scenario_node_id") != OBJECTIVE
			or not history.has(MORNING_PASSAGE) or not history.has(RESCUE)):
		_model = {}
		return _model
	var position: Array = location["position_cell"]
	var cell := Vector2i(floori(position[0]), floori(position[1]))
	if not RETURN_CELLS.has_point(cell):
		_model = {}
		return _model

	var revision: int = snapshot["revision"]
	var scope := {"mapId": HARBOR, "entryToken": entry, "worldRevision": revision, "navigationRevision": revision}
	var at_exit := frame.get("error") == null and Rules.nearest_target(frame, position, interaction_radius) == EXIT["id"]
	if not _model.is_empty() and _scope == scope and _cell == cell and _at_exit == at_exit and _model["summary"] == summary:
		return _model
	_scope = scope
	_cell = cell
	_at_exit = at_exit
	_sequence += 1
	var objective := {"id": OBJECTIVE, "summaryKey": summary}
	var live := snapshot.merged({"location": location}, true)
	var navigation := Guidance.project(scope, _sequence, frame, live, bundle, objective, EXIT, interaction_radius)
	var public_closures: Array[Vector2i] = []
	var rubble: Dictionary = frame.get("placements", {}).get("rubble", {})
	if rubble.get("enabled", false):
		public_closures.append(Data.cell_key(rubble["cell"]))
	_model = Minimap.project(navigation, scope, _sequence, OBJECTIVE, frame, location, RETURN_CELLS, public_closures)
	return _model
