extends Node

const Host := preload("res://src/game/vsl/run_host.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const World := preload("res://src/game/vsl/world_projection.gd")

signal world_changed(frame: Dictionary)
signal position_changed(location: Dictionary, nearby_id: String)

@export var speed_cells_per_second := 4.0
@export var automatic_input := true

const MAX_SWEEP_STEP := 0.25
const CELL_EDGE_CLEARANCE := 0.00001
const FACING := {Vector2i.UP: "north", Vector2i.RIGHT: "east", Vector2i.DOWN: "south", Vector2i.LEFT: "west"}

var _host: Host
var _runner: Runner
var _bundle: Dictionary
var _frame := {}
var _rng := RandomNumberGenerator.new()
var _roll := Callable()
var _encounter_table := {}
var _encounter_cells := {}
var _encounter_distance := 0.0
var _grace_remaining := 0.0
var _entry_token := ""
var _entry_spawn := ""
var _automatic_arrivals := {}
var _interaction_was_down := false
var _wait_for_release := false


func configure(host: Host, runner: Runner, bundle: Dictionary, restored := false,
		encounter_roll := Callable()) -> void:
	assert(_host == null and not host.snapshot().is_empty())
	_host = host
	_runner = runner
	_bundle = bundle
	_roll = encounter_roll if encounter_roll.is_valid() else _rng.randf
	_entry_token = host.map_entry_token()
	if not restored:
		var checkpoint: String = host.snapshot()["checkpoint_id"]
		_entry_spawn = bundle["tables"]["checkpoints"][checkpoint]["spawn_id"]
	else:
		_wait_for_release = true
	host.committed.connect(_on_committed)
	_adopt_projection()
	_reset_encounters()


func _physics_process(delta: float) -> void:
	if _host == null:
		return
	if not automatic_input:
		_runner.poll()
		return
	var input := Input.get_vector("ui_left", "ui_right", "ui_up", "ui_down")
	var direction := Vector2i.ZERO
	if not input.is_zero_approx():
		if absf(input.x) >= absf(input.y):
			direction.x = int(signf(input.x))
		else:
			direction.y = int(signf(input.y))
	tick(direction, speed_cells_per_second * delta, Input.is_action_pressed("ui_accept"))


## One physics frame of cardinal movement, with distance in logical cells.
func tick(direction: Vector2i, distance: float, interaction_down: bool) -> void:
	_runner.poll()
	var pressed := interaction_down and not _interaction_was_down and not _wait_for_release
	_interaction_was_down = interaction_down
	if not interaction_down:
		_wait_for_release = false
	if _host.locked():
		_wait_for_release = interaction_down
		return

	if not _entry_spawn.is_empty() and _consume_arrival():
		_wait_for_release = interaction_down
		return
	var travelled := 0.0
	if direction in FACING and is_finite(distance) and distance > 0.0:
		var movement := _move(direction, distance)
		if movement["triggered"]:
			_wait_for_release = interaction_down
			return
		travelled = movement["distance"]

	if pressed:
		var location: Dictionary = _host.snapshot()["location"]
		var target := Rules.nearest_target(_frame, location["position_cell"], _runner.interaction_radius)
		if not target.is_empty():
			_automatic_arrivals.clear()
			if _start("interact", {"source_id": target}):
				_wait_for_release = true
				return
	var encounter := _encounter_candidate(travelled)
	if not encounter.is_empty() and _runner.start_random(encounter):
		_wait_for_release = interaction_down
		_reset_encounters()


func _consume_arrival() -> bool:
	var spawn := _entry_spawn
	_entry_spawn = ""
	var key := "%s/%s" % [_frame["map"]["id"], spawn]
	if _automatic_arrivals.has(key):
		return false
	_automatic_arrivals[key] = true
	if _start("map_entered", {"source_id": spawn}):
		return true
	return _contact(State.location_cell(_host.snapshot()["location"]))


func _move(direction: Vector2i, distance: float) -> Dictionary:
	var location: Dictionary = _host.snapshot()["location"]
	var travelled := 0.0
	var triggered := false
	var axis := 0 if direction.x != 0 else 1
	while distance > 0.0:
		var cell := State.location_cell(location)
		var position: Array = location["position_cell"].duplicate()
		var from: float = position[axis]
		var stride := minf(distance, MAX_SWEEP_STEP)
		position[axis] += direction[axis] * stride
		var next_cell := Vector2i(floori(position[0]), floori(position[1]))
		var blocked := not World.walkable(_frame, next_cell)
		if blocked:
			var edge := float(cell[axis])
			if direction[axis] > 0:
				position[axis] = maxf(from, edge + 1.0 - CELL_EDGE_CLEARANCE)
			else:
				position[axis] = minf(from, edge + CELL_EDGE_CLEARANCE)
		var next := {"map_id": location["map_id"], "position_cell": position, "facing": FACING[direction]}
		if _host.move(next, _entry_token)["error"] != null:
			break
		location = next
		var moved := absf(position[axis] - from)
		travelled += moved
		if moved > 0.0:
			_automatic_arrivals.clear()
		if not blocked and next_cell != cell and _contact(next_cell):
			triggered = true
			break
		if blocked or moved == 0.0:
			break
		distance -= stride
	_publish_position()
	return {"distance": travelled, "triggered": triggered}


func _contact(cell: Vector2i) -> bool:
	return _start("enter_cell", {"cell": [cell.x, cell.y]})


func _start(kind: String, fields: Dictionary) -> bool:
	var trigger := fields.merged({"kind": kind, "map_id": _frame["map"]["id"], "map_entry_token": _entry_token})
	if not _runner.start(trigger):
		return false
	_reset_encounters()
	return true


func _on_committed(_revision: int, token: String) -> void:
	if token != _entry_token:
		_entry_token = token
		# A new token without an event's published spawn is an external load/recovery.
		_entry_spawn = _runner.arrival_spawn()
		if _entry_spawn.is_empty():
			_automatic_arrivals.clear()
		_wait_for_release = true
		_adopt_projection()
		_reset_encounters()
	else:
		_adopt_projection()


func _adopt_projection() -> void:
	_frame = _host.projection()
	world_changed.emit(_frame.duplicate(true))
	_publish_position()


func _publish_position() -> void:
	var location: Dictionary = _host.snapshot()["location"]
	position_changed.emit(location, Rules.nearest_target(_frame, location["position_cell"], _runner.interaction_radius))


func _reset_encounters() -> void:
	var map: Dictionary = _frame["map"]
	_encounter_table = _bundle["tables"]["encounter_tables"].get(map.get("encounter_table_id"), {})
	_encounter_cells.clear()
	for cell: Array in map.get("encounter_cells", []):
		_encounter_cells[Vector2i(int(cell[0]), int(cell[1]))] = true
	_encounter_distance = 0.0
	_grace_remaining = float(_encounter_table.get("entry_grace_cells", 0.0))


func _encounter_candidate(travelled: float) -> String:
	if travelled <= 0.0 or _encounter_table.is_empty() or _encounter_table["chance"] == 0.0:
		return ""
	if not _encounter_cells.is_empty() and not _encounter_cells.has(
			State.location_cell(_host.snapshot()["location"])):
		_encounter_distance = 0.0
		return ""
	var grace_used := minf(_grace_remaining, travelled)
	_grace_remaining -= grace_used
	_encounter_distance += travelled - grace_used
	var interval: float = _encounter_table["interval_cells"]
	if _encounter_distance < interval:
		return ""
	var remaining := fmod(_encounter_distance, interval)
	var covered := _encounter_distance - remaining
	_encounter_distance = remaining
	var chance: float = _encounter_table["chance"]
	var roll := float(_roll.call())
	if chance < 1.0:
		# Compare the log probabilities for all crossed intervals in one draw.
		# Scale both sides by the interval to avoid computing an unbounded number of rolls.
		var rate := chance if chance < 0.00000001 else -log(1.0 - chance)
		var draw := roll if roll < 0.00000001 else -log(1.0 - roll)
		if roll > 0.0 and covered * rate <= interval * draw:
			return ""
	var ids: Array = _encounter_table["encounter_ids"]
	return ids[mini(int(float(_roll.call()) * ids.size()), ids.size() - 1)]


func _exit_tree() -> void:
	if _host != null:
		_host.committed.disconnect(_on_committed)
		_runner.shutdown()
