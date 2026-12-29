extends RefCounted

const State := preload("res://src/domain/vsl/run_state.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const OWNERS := ["exploration", "event", "battle", "growth", "save", "load", "recovery"]
const EVENT_STATUSES := ["completed", "escaped", "restore_requested", "cancelled", "failed"]
const PRESENTATION_STATUSES := ["done", "cancelled", "failed"]
const SAVE_STATUSES := ["saved", "ok", "recovered", "empty", "corrupt", "unsupported_version",
	"incompatible_content", "wrong_build", "invalid_slot", "concurrent_write", "save_unavailable", "unconfirmed"]


@abstract class WorldProjection extends RefCounted:
	@abstract func project(map_id: String, state: Dictionary, bundle: Dictionary) -> Dictionary


@abstract class EventRunner extends RefCounted:
	@abstract func select(trigger: Dictionary, state: Dictionary, bundle: Dictionary) -> Variant
	@abstract func run(event_id: String, base_revision: int, run_token: String) -> Dictionary


@abstract class BattlePort extends RefCounted:
	@abstract func begin(request: Dictionary, frozen_growth: Dictionary, bundle: Dictionary) -> Dictionary
	@abstract func finish(exit_request: Dictionary, source: Object) -> Dictionary


@abstract class PartyService extends RefCounted:
	@abstract func prepare_initial(preset_id: String, bundle: Dictionary) -> Dictionary
	@abstract func prepare_join(growth: Dictionary, preset_id: String, bundle: Dictionary) -> Dictionary
	@abstract func get_view() -> Dictionary
	@abstract func submit(command: Dictionary) -> Dictionary


@abstract class SavePort extends RefCounted:
	@abstract func save(slot: String, captured: Dictionary, expected: Variant, save_token: String) -> Dictionary
	@abstract func load(slot: String) -> Dictionary


@abstract class PresentationPort extends RefCounted:
	signal finished(reply: Dictionary)
	@abstract func play(step: Dictionary, run_token: String, step_index: int) -> void
	@abstract func cancel(run_token: String) -> void

	## A live interactive surface may stay open until the player confirms it.
	func awaits_player(_run_token: String, _step_index: int) -> bool:
		return false


signal committed(revision: int, map_entry_token: String)
signal operation_closed(run_token: String)

var _bundle: Dictionary
var _world: WorldProjection
var _state: Dictionary
var _projection: Dictionary
var _serial := 0
var _token_number := 0
var _map_entry_token := ""
var _owner := ""
var _run_token := ""
var _owner_source: WeakRef
var _pending := {}
var _last_notice := {}
var _preparing := false
var _closing := false


func _init(bundle: Dictionary, projector: WorldProjection) -> void:
	_bundle = bundle
	_world = projector


func snapshot() -> Dictionary:
	return _state.duplicate(true)


func projection() -> Dictionary:
	return _projection.duplicate(true)


func map_entry_token() -> String:
	return _map_entry_token


func encounter_high_water() -> int:
	return _serial


func locked() -> bool:
	_reap_owner()
	return not _owner.is_empty() or _preparing or _closing


func initialize(party: PartyService) -> Dictionary:
	if not _state.is_empty() or locked():
		return _error("operation_locked", "initialize", "Host has already initialized or is busy.")
	if party == null:
		return _error("missing_dependency", "party", "Party service is required.")
	_preparing = true
	var initial := party.prepare_initial(_bundle["initial_party_preset_id"], _bundle)
	if initial.get("error") != null:
		_preparing = false
		return {"error": initial["error"]}
	var checked := State.initial(initial.get("state"), _bundle)
	if checked["error"] != null:
		_preparing = false
		return {"error": checked["error"]}
	var prepared := _prepare(checked["value"])
	_preparing = false
	if prepared["error"] != null:
		return prepared
	_publish(checked["value"], prepared["projection"], true)
	committed.emit(_state["revision"], _map_entry_token)
	return {"error": null}


func acquire(owner: String, base_revision: int, source: Object = null) -> Dictionary:
	if owner not in OWNERS:
		return _error("invalid_owner", "owner", "Unknown operation owner.")
	if locked():
		return _error("operation_locked", "owner", "Another operation owns the host.")
	if _state.is_empty():
		return _error("run_uninitialized", "state", "Initialize the host first.")
	if base_revision != _state["revision"]:
		return _error("revision_mismatch", "base_revision", "The committed revision has changed.")
	_owner = owner
	_run_token = _token(owner)
	_owner_source = weakref(source) if source != null else null
	return {"run_token": _run_token, "base_revision": base_revision, "error": null}


## Delegate one expected notification per channel. Index and sender must both match.
## Use a new source when retrying a failed step with the same index.
func expect_notification(base_revision: int, run_token: String, channel: String, index: int, source: Object) -> Dictionary:
	var access := _access(base_revision, run_token)
	if access["error"] != null:
		return access
	var last: Dictionary = _last_notice.get(channel, {})
	if (channel.is_empty() or index < 0 or not is_instance_valid(source) or _pending.has(channel)
			or index < last.get("index", -1)
			or (index == last.get("index") and last["sources"].has(source.get_instance_id()))):
		return _error("invalid_notification", channel, "Notification is already pending, old or has no valid sender.")
	_pending[channel] = {"index": index, "source": weakref(source), "source_id": source.get_instance_id()}
	return {"error": null}


func accept_notification(base_revision: int, run_token: String, channel: String, index: int, source: Object) -> Dictionary:
	var access := _access(base_revision, run_token)
	if access["error"] != null:
		return access
	var expected: Dictionary = _pending.get(channel, {})
	if expected.is_empty() or expected["index"] != index or source == null or expected["source"].get_ref() != source:
		return _error("stale_notification", channel, "Notification does not match the expected index and sender.")
	_pending.erase(channel)
	_remember_notification(channel, expected)
	return {"error": null}


## Invalidate a pending callback before cancelling or replacing its source.
func cancel_notification(base_revision: int, run_token: String, channel: String) -> Dictionary:
	var access := _access(base_revision, run_token)
	if access["error"] != null:
		return access
	var expected: Dictionary = _pending.get(channel, {})
	if not expected.is_empty():
		_pending.erase(channel)
		_remember_notification(channel, expected)
	return {"error": null}


## EventRunner publishes one terminal reply per operation. Register "event" at index 0.
func accept_event_reply(reply: Dictionary, source: Object) -> Dictionary:
	if (not _valid_reply(reply, EVENT_STATUSES) or not Data.integer(reply.get("base_revision"), 0)
			or (reply["status"] in ["completed", "escaped"] and not reply.get("candidate") is Dictionary)):
		return _error("invalid_notification", "event", "Event reply is incomplete.")
	return accept_notification(int(reply["base_revision"]), reply["run_token"], "event", 0, source)


## Register the current step under "presentation" before calling PresentationPort.play.
func accept_presentation_reply(base_revision: int, reply: Dictionary, source: Object) -> Dictionary:
	if not _valid_reply(reply, PRESENTATION_STATUSES) or not Data.integer(reply.get("step_index"), 0):
		return _error("invalid_notification", "presentation", "Presentation reply is incomplete.")
	return accept_notification(base_revision, reply["run_token"], "presentation", int(reply["step_index"]), source)


static func _valid_reply(reply: Dictionary, statuses: Array) -> bool:
	var issue: Variant = reply.get("error")
	var valid_error: bool = (issue is Dictionary and issue.get("code") is String
		and issue.get("path") is String and issue.get("message") is String)
	return (reply.get("run_token") is String and reply.get("status") in statuses
		and (valid_error if reply["status"] == "failed" else issue == null))


func _remember_notification(channel: String, notice: Dictionary) -> void:
	var last: Dictionary = _last_notice.get(channel, {})
	if last.get("index") != notice["index"]:
		last = {"index": notice["index"], "sources": {}}
	last["sources"][notice["source_id"]] = true
	_last_notice[channel] = last


func reserve_encounter(base_revision: int, run_token: String) -> Dictionary:
	var access := _access(base_revision, run_token)
	if access["error"] != null:
		return access
	if _owner not in ["battle", "event"] or _serial >= Data.MAX_INT:
		return _error("invalid_encounter_request", "encounter_serial", "Cannot allocate an encounter ID for this operation.")
	_serial += 1
	return {"battle_id": "encounter-%d" % _serial, "encounter_serial": _serial, "error": null}


## Handle continuous movement in stable exploration, without increasing the committed revision.
func move(location: Variant, entry_token: String) -> Dictionary:
	if locked():
		return _error("operation_locked", "location", "Movement is locked.")
	if _state.is_empty() or entry_token != _map_entry_token:
		return _error("owner_token_mismatch", "map_entry_token", "Map entry token is no longer current.")
	var checked := State.validate_location(location, _state["map_deltas"], _bundle)
	if checked["error"] != null:
		return {"error": checked["error"]}
	if location["map_id"] != _state["location"]["map_id"]:
		return _error("invalid_state", "state.location.map_id", "Movement cannot change maps.")
	var cell := State.location_cell(location)
	if _projection["collision"][cell.y][cell.x]:
		return _error("invalid_projection", "world.collision", "Projected movement is blocked.")
	_state["location"] = checked["value"]
	return {"error": null}


## entered_map also covers a deliberate arrival at a spawn on the same map.
func commit(base_revision: int, owner_token: String, candidate: Variant, entered_map := false) -> Dictionary:
	var access := _access(base_revision, owner_token)
	if access["error"] != null:
		return access
	var restoring := _owner in ["load", "recovery"]
	if _owner == "save" or not _pending.is_empty():
		return _error("operation_locked", "commit", "This operation cannot commit while work is pending or saving.")
	var checked := State.validate(candidate, _bundle)
	if checked["error"] != null:
		return {"error": checked["error"]}
	var next: Dictionary = checked["value"]
	if not restoring and next["revision"] != base_revision:
		return _error("revision_mismatch", "state.revision", "Candidate was not made from the locked revision.")
	if not restoring and next["encounter_serial"] > _serial:
		return _error("invalid_state", "state.encounter_serial", "Encounter number was not issued by the host.")
	if not restoring:
		for ledger in ["completed_event_ids", "claimed_reward_ids"]:
			if not next[ledger].has_all(_state[ledger].keys()):
				return _error("invalid_state", "state." + ledger, "Only restoration may rewind committed history.")
		if next["growth"]["revision"] < _state["growth"]["revision"]:
			return _error("revision_mismatch", "state.growth.revision", "Candidate growth revision is older than the live state.")
	if restoring:
		var expected := State.checkpoint_location(next["checkpoint_id"], _bundle)
		var actual: Dictionary = next["location"]
		if (actual["map_id"] != expected["map_id"] or actual["facing"] != expected["facing"]
				or actual["position_cell"][0] != expected["position_cell"][0]
				or actual["position_cell"][1] != expected["position_cell"][1]):
			return _error("invalid_state", "state.location", "Restore must use the checkpoint spawn and facing.")
	elif next["checkpoint_id"] != _state["checkpoint_id"] and not State.at_checkpoint(next, _bundle):
		return _error("invalid_state", "state.location", "A new checkpoint must match the arrival cell.")
	var revision := maxi(base_revision, next["revision"])
	if revision >= Data.MAX_INT:
		return _error("revision_exhausted", "state.revision", "Run revision cannot advance.")
	next["revision"] = revision + 1
	next["encounter_serial"] = maxi(_serial, next["encounter_serial"])

	_preparing = true
	var prepared := _prepare(next)
	_preparing = false
	if prepared["error"] != null:
		return prepared
	var map_changed: bool = next["location"]["map_id"] != _state["location"]["map_id"]
	_publish(next, prepared["projection"], map_changed or entered_map or restoring)
	_close()
	committed.emit(_state["revision"], _map_entry_token)
	return {"error": null}


## End a successful read-only operation or discard a failed/cancelled candidate.
func release(base_revision: int, run_token: String) -> Dictionary:
	var access := _access(base_revision, run_token)
	if access["error"] != null:
		return access
	_close()
	return {"error": null}


func _prepare(next: Dictionary) -> Dictionary:
	if _world == null:
		return _error("missing_dependency", "world", "World projection is required.")
	var read_only := next.duplicate(true)
	Data.freeze(read_only)
	var map_id: String = next["location"]["map_id"]
	var prepared := _world.project(map_id, read_only, _bundle)
	if prepared.get("error") != null:
		return {"error": prepared["error"]}
	if not prepared.has_all(["map", "terrain_layers", "collision", "spawns", "placements", "interaction_targets", "error"]):
		return _error("invalid_projection", "world", "Projection result is incomplete.")
	if not prepared["map"] is Dictionary or prepared["map"].get("id") != map_id:
		return _error("invalid_projection", "world.map", "Projection is for a different map.")
	var grid: Variant = prepared["collision"]
	var map: Dictionary = _bundle["tables"]["maps"][map_id]
	if not grid is Array or grid.size() != map["height_cells"]:
		return _error("invalid_projection", "world.collision", "Projected collision height does not match the map.")
	for row in grid:
		if not row is Array or row.size() != map["width_cells"]:
			return _error("invalid_projection", "world.collision", "Projected collision width does not match the map.")
		if row.any(func(value: Variant) -> bool: return not value is bool):
			return _error("invalid_projection", "world.collision", "Projected collision requires booleans.")
	var cell := State.location_cell(next["location"])
	if grid[cell.y][cell.x]:
		return _error("invalid_projection", "world.collision", "Projected destination is blocked.")
	return {"projection": prepared.duplicate(true), "error": null}


func _access(base_revision: int, run_token: String) -> Dictionary:
	_reap_owner()
	if _preparing or _closing:
		return _error("operation_locked", "owner", "The operation is changing state.")
	if _owner.is_empty() or run_token != _run_token:
		return _error("owner_token_mismatch", "run_token", "Operation token is no longer current.")
	if base_revision != _state["revision"]:
		return _error("revision_mismatch", "base_revision", "The committed revision has changed.")
	return {"error": null}


func _reap_owner() -> void:
	if not _preparing and _owner_source != null and _owner_source.get_ref() == null:
		_close()


func _publish(next: Dictionary, frame: Dictionary, entered: bool) -> void:
	_state = next
	_projection = frame
	_serial = next["encounter_serial"]
	if entered:
		_map_entry_token = _token("map")


func _close() -> void:
	var closed := _run_token
	_owner = ""
	_run_token = ""
	_owner_source = null
	_pending.clear()
	_last_notice.clear()
	_closing = true
	operation_closed.emit(closed)
	_closing = false


func _token(mode: String) -> String:
	_token_number += 1
	return "vsl:%s:%d:%d" % [mode, get_instance_id(), _token_number]


static func _error(code: String, path: String, message: String) -> Dictionary:
	return {"error": Data.error(code, path, message)}
