extends RefCounted
## Navigation for the published objectives of the Astera route.

const Guidance := preload("res://src/game/vsl/ui/exploration/exit_guidance.gd")
const Minimap := preload("res://src/game/vsl/ui/exploration/minimap_model.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")

const LAB := "astera_lab"
const HARBOR := "astera_harbor"
const ALLEY := "astera_backstreet"
const CLINIC := "astera_clinic"
const WATERWORKS := "eden_waterworks"
const CHAPTER_MAPS := ["eden_observatory", WATERWORKS, "novapolis_clinic", "novapolis_seawall"]
const HARBOR_OBJECTIVE := "vs_s03_child_rescued"
const ALLEY_OBJECTIVE := "vs_s03_in_alley"
const CLINIC_OBJECTIVE := "vs_s03_back_at_bakery"
const MORNING_ENTRY := "vs_s01_enter_alley"
const MORNING_PASSAGE := "vs_s01_leave_alley"
const RESCUE := "vs_s03_rescue_child"
const RETURN_ALLEY := "vs_s03_return_alley"
const RETURN_BAKERY := "vs_s03_return_bakery"
const LAB_GOALS := {"vs_s00_opening": "fogged_window", "vs_s00_window_seen": "lab_door",
	"vs_s00_exit_ready": "lab_door"}
# These waypoints are disclosed by the current story objective.
const HARBOR_GOALS := {
	"vs_s01_morning": "bakery", "vs_s01_bakery_seen": "mina", "vs_s01_mina_met": "bakery_alley",
	"vs_s01_upper_lane": "white_lever", "vs_s01_lights_on": "keeper_terminal",
	"vs_s01_lighthouse_seen": "boat_view", "vs_s01_boat_seen": "seaward_view",
	"vs_s02_ship_seen": "white_lever", "vs_s02_lights_cut": "port_worker",
	"vs_s02_evacuated": "astera_quay_beast", "vs_s03_bridge_closed": "child_trapped",
	"vs_s03_dawn_ready": "dawn",
}
const CHAPTER_GOALS := {
	"vs_s04_eden_arrived": "research_bench", "vs_s04_recording_ready": "recording_console",
	"vs_s04_descent_ready": "underground_hatch", "vs_s04_waterworks_entered": "pressure_gate",
	"vs_s04_m01_pending": "pressure_gate",
	"vs_s04_m01_cleared": "pressure_gate", "vs_s05_at_fire_door": "fire_door",
	"vs_s05_underfloor_ready": "underfloor_hatch", "vs_s05_at_release_wheel": "release_wheel",
	"vs_s05_fire_door_open": "evacuee_register", "vs_s05_evacuees_clear": "return_ladder",
	"vs_s05_ledger_ready": "ines_ledger", "vs_s05_ledger_read": "capital_exit",
	"vs_s06_clinic_arrived": "prisoner_bed", "vs_s06_test_armor_ready": "empty_armor",
	"vs_s06_clasp_identified": "external_clasp", "vs_s06_exterior_stopped": "prisoner_bed",
	"vs_s06_prisoner_treated": "corridor_radio", "vs_s06_seawall_report": "seawall_exit",
	"vs_s07_seawall_arrived": "pile_driver", "vs_s07_b01_pending": "pile_driver",
	"vs_s07_b01_cleared": "tracking_console",
	"vs_s07_departure_ready": "family_line",
}
const PRESSURE_APPROACH := Rect2i(1, 1, 8, 9)
const LAB_CELLS := Rect2i(1, 1, 13, 8)
const HARBOR_PUBLIC_CELLS := Rect2i(1, 1, 32, 17)
# Publish only the return corridor between the bridge and the previously traversed alley.
const RETURN_CELLS := Rect2i(10, 8, 18, 7)
const ALLEY_CELLS := Rect2i(1, 2, 16, 7)
const CLINIC_CELLS := Rect2i(1, 1, 10, 6)
const HARBOR_EXIT := {"id": "upper_alley", "anchorId": "upper_alley", "direction": "out",
	"instructionKey": "帰路の木戸へ進む"}
const HILL_EXIT := {"id": "hill_route", "anchorId": "hill_route", "direction": "out",
	"instructionKey": "南西の丘道から観測所へ"}
const ALLEY_ENTRY := {"id": "east_exit", "anchorId": "east_exit", "direction": "in"}
const ALLEY_EXIT := {"id": "west_exit", "anchorId": "west_exit", "direction": "out",
	"instructionKey": "西の木戸へ進む"}

var _scope := {}
var _cell := Vector2i(-1, -1)
var _nearest := ""
var _sequence := 0
var _model := {}


func project(frame: Dictionary, snapshot: Dictionary, location: Dictionary, entry: String,
		bundle: Dictionary, summary: String, interaction_radius: float) -> Dictionary:
	var history: Dictionary = snapshot.get("completed_event_ids", {})
	var map_id: String = location["map_id"]
	var objective_id: String = snapshot.get("scenario_node_id", "")
	var revealed := Rect2i()
	var exits := []
	var local_target := ""
	var public_closures: Array[Vector2i] = []
	if map_id == HARBOR and objective_id == HARBOR_OBJECTIVE and history.has(MORNING_PASSAGE) and history.has(RESCUE):
		revealed = RETURN_CELLS
		exits = [HARBOR_EXIT]
		var rubble: Dictionary = frame.get("placements", {}).get("rubble", {})
		if rubble.get("enabled", false):
			public_closures.append(Data.cell_key(rubble["cell"]))
	elif map_id == ALLEY and objective_id == ALLEY_OBJECTIVE and history.has(MORNING_PASSAGE) and history.has(RETURN_ALLEY):
		revealed = ALLEY_CELLS
		exits = [ALLEY_ENTRY]
		if history.has(MORNING_ENTRY):
			exits.append(ALLEY_EXIT)
	elif map_id == CLINIC and objective_id == CLINIC_OBJECTIVE and history.has(RETURN_BAKERY):
		revealed = CLINIC_CELLS
		local_target = "yui"
	elif map_id == LAB and LAB_GOALS.has(objective_id):
		revealed = LAB_CELLS
		local_target = LAB_GOALS[objective_id]
	elif map_id == HARBOR and HARBOR_GOALS.has(objective_id):
		revealed = HARBOR_PUBLIC_CELLS
		local_target = HARBOR_GOALS[objective_id]
	elif map_id == HARBOR and objective_id == "vs_s03_complete":
		revealed = HARBOR_PUBLIC_CELLS
		exits = [HILL_EXIT]
	elif map_id in CHAPTER_MAPS:
		var map: Dictionary = frame["map"]
		revealed = Rect2i(1, 1, map["width_cells"] - 2, map["height_cells"] - 2)
		if map_id == WATERWORKS and not history.has("vs_s05_pass_pressure_gate"):
			revealed = PRESSURE_APPROACH
		local_target = CHAPTER_GOALS.get(objective_id, "")
	if not revealed.has_area():
		_model = {}
		return _model
	var position: Array = location["position_cell"]
	var cell := Vector2i(floori(position[0]), floori(position[1]))
	if not revealed.has_point(cell):
		_model = {}
		return _model

	var revision: int = snapshot["revision"]
	var scope := {"mapId": map_id, "entryToken": entry, "worldRevision": revision, "navigationRevision": revision}
	var nearest := Rules.nearest_target(frame, position, interaction_radius) if frame.get("error") == null else ""
	if (not _model.is_empty() and _scope == scope and _cell == cell and _nearest == nearest
			and _model["summary"] == summary):
		return _model
	_scope = scope
	_cell = cell
	_nearest = nearest
	_sequence += 1
	var objective := {"id": objective_id, "summaryKey": summary}
	var live := snapshot.merged({"location": location}, true)
	var navigation := Guidance.project(scope, _sequence, frame, live, bundle, objective, exits,
		interaction_radius, revealed, local_target)
	_model = Minimap.project(navigation, scope, _sequence, objective_id, frame, location, revealed, public_closures)
	return _model
