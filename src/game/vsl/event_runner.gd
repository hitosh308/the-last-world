extends "res://src/game/vsl/run_host.gd".EventRunner

const Host := preload("res://src/game/vsl/run_host.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Rules := preload("res://src/domain/vsl/event_rules.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const Growth := preload("res://src/data/lynx/growth_state.gd")
const World := preload("res://src/game/vsl/world_projection.gd")

signal finished(reply: Dictionary)
signal step_failed(error: Dictionary)
signal battle_started(request: Dictionary, attempt: Variant)
signal save_finished(reply: Dictionary)
signal _terminal_ready

var interaction_radius := 1.25
var presentation_timeout_ms := 15000
var battle_timeout_ms := 300000
var save_timeout_ms := 15000

var _host: Host
var _bundle: Dictionary
var _world: Host.WorldProjection
var _party: Host.PartyService
var _presentation: Host.PresentationPort
var _presentation_connection := Callable()
var _battle: Host.BattlePort
var _save: Host.SavePort
var _rng := RandomNumberGenerator.new()

var _operation := {}
var _trigger := {}
var _event := {}
var _origin := {}
var _candidate := {}
var _step_index := 0
var _phase := ""
var _driving := false
var _settling := false
var _disposed := false
var _terminal := {}
var _deadline := 0
var _arrival_spawn := ""
var _checkpoint_reached := false

var _request := {}
var _battle_growth := {}
var _battle_source: WeakRef
var _battle_callback := Callable()
var _battle_notice := 0
var _last_exit_id := 0
var _handling_exit := false
var _battle_completion := {}

var _save_slot := ""
var _save_expected: Variant
var _save_reconcile := Callable()
var _save_op := {}
var _save_deadline := 0
var _entry_token := ""
var _pending_save := {}
var _recovery := {}


func _init(host: Host, bundle: Dictionary, party: Host.PartyService,
		presentation: Host.PresentationPort, battle: Host.BattlePort, save: Host.SavePort = null,
		projector: Host.WorldProjection = null) -> void:
	_host = host
	_bundle = bundle
	_world = projector if projector != null else World.new()
	_party = party
	_battle = battle
	_save = save
	_set_presentation(presentation)
	if _port_owns_battle_notices() and _battle.has_signal("interrupted"):
		_battle.connect("interrupted", _battle_interrupted)
	_host.operation_closed.connect(_on_operation_closed)
	_host.committed.connect(_on_committed)
	_entry_token = _host.map_entry_token()


## Set this after initializing the host and after any successful external load or save.
func remember_recovery(snapshot: Dictionary) -> void:
	_recovery = snapshot.duplicate(true)
	_pending_save = {}


## reconcile(slot, write_token) reads the exact storage pair for the adapter's attempted write.
func configure_autosave(slot: String, expected: Variant, reconcile := Callable()) -> void:
	_save_slot = slot
	_save_expected = expected.duplicate(true) if expected is Dictionary else expected
	_save_reconcile = reconcile


## The controller reads this during RunHost.committed, while a travel is being published.
func arrival_spawn() -> String:
	return _arrival_spawn if _settling else ""


func select(trigger: Dictionary, state: Dictionary, bundle: Dictionary) -> Variant:
	if _disposed or not _operation.is_empty() or _host.locked() or state != _host.snapshot():
		return null
	return _select_current(trigger, state, bundle)


func _select_current(trigger: Dictionary, state: Dictionary, bundle: Dictionary) -> Variant:
	if state.is_empty() or trigger.get("map_entry_token") != _host.map_entry_token():
		return null
	var location: Dictionary = state["location"]
	if trigger.get("map_id") != location["map_id"]:
		return null
	var frame := _host.projection()
	var cell := State.location_cell(location)
	match trigger.get("kind"):
		"interact":
			var id := Rules.nearest_target(frame, location["position_cell"], interaction_radius)
			if id.is_empty() or id != trigger.get("source_id"):
				return null
		"enter_cell":
			var entered: Variant = trigger.get("cell")
			if (not entered is Array or entered.size() != 2 or not Data.integer(entered[0], 0)
					or not Data.integer(entered[1], 0) or Data.cell_key(entered) != cell
					or not World.walkable(frame, cell)):
				return null
		"map_entered":
			var source: Variant = trigger.get("source_id")
			if not source is String:
				return null
			var landing := World.landing(frame, source)
			if landing["error"] != null or landing["location"] != location:
				return null
		_:
			return null
	return Rules.select(trigger, state, bundle["tables"]["events"])


## Resolve the trigger twice, once before acquiring ownership and once in run().
func start(trigger: Dictionary) -> bool:
	var state := _host.snapshot()
	var selected: Variant = select(trigger, state, _bundle)
	if selected == null or not _acquire("event", state):
		return false
	_trigger = trigger.duplicate(true)
	_run_selected(selected)
	return true


func _run_selected(event_id: String) -> void:
	_settle_battle_or_event(await run(event_id, _revision(), _token()))


## start() provides the trigger and owns terminal publication. run() returns the contract reply.
func run(event_id: String, base_revision: int, run_token: String) -> Dictionary:
	if _operation.is_empty() or _token() != run_token or _revision() != base_revision or _phase != "ready":
		return {"status": "failed", "run_token": run_token, "base_revision": base_revision,
			"error": _error("stale_event", "event", "The operation has no matching trigger.")}
	if _select_current(_trigger, _host.snapshot(), _bundle) != event_id:
		_complete("failed", _error("stale_event", "event", "The event is no longer eligible."))
	else:
		_event = _bundle["tables"]["events"][event_id]
		_phase = "running"
		_advance()
	if _terminal.is_empty():
		await _terminal_ready
	return _terminal


func start_random(encounter_id: String) -> bool:
	var state := _host.snapshot()
	if _disposed or state.is_empty() or _host.locked() or not _operation.is_empty():
		return false
	var tables: Dictionary = _bundle["tables"]
	var map: Dictionary = tables["maps"][state["location"]["map_id"]]
	var table: Dictionary = tables["encounter_tables"].get(map.get("encounter_table_id"), {})
	if table.is_empty() or encounter_id not in table["encounter_ids"] or not _acquire("battle", state):
		return false
	_run_random(tables["encounters"][encounter_id])
	return true


func _run_random(encounter: Dictionary) -> void:
	var issue: Variant = _prepare_battle(encounter)
	if issue != null:
		_complete("failed", issue)
	if _terminal.is_empty():
		await _terminal_ready
	_settle_battle_or_event(_terminal)


func _acquire(owner: String, state: Dictionary) -> bool:
	if _driving or _handling_exit:
		return false
	var op := _host.acquire(owner, state["revision"], self)
	if op["error"] != null:
		return false
	var expected := _host.expect_notification(op["base_revision"], op["run_token"], "event", 0, self)
	if expected["error"] != null:
		_host.release(op["base_revision"], op["run_token"])
		return false
	_operation = op
	_origin = state
	_candidate = state.duplicate(true)
	_phase = "ready"
	return true


func _advance() -> void:
	if _driving:
		return
	_driving = true
	while _phase == "running":
		var steps: Array = _event["steps"]
		if _step_index == steps.size():
			_mark_once(_candidate)
			_complete("completed")
			break
		var step: Dictionary = steps[_step_index]
		if step["kind"] in Rules.PRESENTATION_STEPS:
			_play(step)
			continue
		if step["kind"] == "battle":
			var issue: Variant = _prepare_battle(_bundle["tables"]["encounters"][step["encounter_id"]])
			if issue != null:
				_fail_step(issue)
			continue
		var next := _candidate.duplicate(true)
		var issue: Variant = _apply_step(step, next)
		if _phase != "running":
			break
		if issue != null:
			if step["kind"] == "travel":
				_complete("failed", issue)
			else:
				_fail_step(issue)
			continue
		_candidate = next
		_step_index += 1
	_driving = false


func _apply_step(step: Dictionary, next: Dictionary) -> Variant:
	match step["kind"]:
		"set_node":
			next["scenario_node_id"] = step["scenario_node_id"]
		"set_flag":
			next["flags"][step["flag_id"]] = step["value"]
		"set_map_state":
			Rules.set_map_state(next, step, _bundle)
		"join":
			var growth: Dictionary = next["growth"].duplicate(true)
			Data.freeze(growth)
			var joined := _party.prepare_join(growth, step["party_preset_id"], _bundle)
			return _apply_growth(next, joined)
		"grant_reward":
			return Rules.grant_reward(next, step["reward_id"], _bundle)
		"travel":
			var landing := _landing(next, step["map_id"], step["spawn_id"])
			if landing["error"] != null:
				return landing["error"]
			next["location"] = landing["location"]
			_arrival_spawn = step["spawn_id"]
		"set_checkpoint":
			_mark_once(next)
			var id: String = step["checkpoint_id"]
			var checkpoint: Dictionary = _bundle["tables"]["checkpoints"][id]
			var landing := _landing(next, checkpoint["map_id"], checkpoint["spawn_id"])
			if landing["error"] != null:
				return landing["error"]
			if not Rules.checkpoint_matches(next, checkpoint, landing["location"]):
				return _error("invalid_checkpoint", "checkpoints." + id, "Checkpoint arrival or conditions do not match.")
			next["checkpoint_id"] = id
			_checkpoint_reached = true
		_:
			return _error("invalid_step", "event.steps", "Unrecognized event step.")
	return null


func _mark_once(candidate: Dictionary) -> void:
	if _event.get("repeat") == "once":
		candidate["completed_event_ids"][_event["id"]] = true


func _landing(candidate: Dictionary, map_id: String, spawn_id: String) -> Dictionary:
	# Project the destination independently of the old live position, even for same-map travel.
	var target := {"map_deltas": candidate["map_deltas"], "location": {"map_id": ""}}
	var frame := World.new().project(map_id, target, _bundle)
	if frame["error"] != null:
		return frame
	return World.landing(frame, spawn_id)


func _apply_growth(candidate: Dictionary, response: Dictionary) -> Variant:
	if response.get("error") != null:
		return response["error"]
	var growth: Variant = response.get("state")
	if (not growth is Dictionary or growth.get("version") != 2
			or not Data.integer(growth.get("revision"), candidate["growth"]["revision"])):
		return _error("invalid_growth_candidate", "growth", "Expected growth v2 from the current revision.")
	var catalogs: Dictionary = _bundle["catalogs"]
	var checked := Growth.validate(growth, catalogs["growth"], catalogs["battle"])
	if checked["error"] != null or not Data.has_living_member(checked["state"]):
		return _error("invalid_growth_candidate", "growth", "The port did not return a valid living party.")
	candidate["growth"] = checked["state"]
	return null


func _set_presentation(port: Host.PresentationPort) -> void:
	if _presentation != null:
		_presentation.finished.disconnect(_presentation_connection)
	_presentation = port
	_presentation_connection = Callable()
	if _presentation != null:
		_presentation_connection = _presentation_finished.bind(_presentation.get_instance_id())
		_presentation.finished.connect(_presentation_connection)


func _play(step: Dictionary) -> void:
	if _presentation == null:
		_fail_step(_error("missing_dependency", "presentation", "A presentation port is required."))
		return
	var expected := _host.expect_notification(_revision(), _token(), "presentation", _step_index, _presentation)
	if expected["error"] != null:
		_fail_step(expected["error"])
		return
	_phase = "presentation"
	_deadline = Time.get_ticks_msec() + presentation_timeout_ms
	_presentation.play(step.duplicate(true), _token(), _step_index)


func _presentation_finished(reply: Dictionary, sender_id: int) -> void:
	if _phase != "presentation" or sender_id != _presentation.get_instance_id():
		return
	if _host.accept_presentation_reply(_revision(), reply, _presentation)["error"] != null:
		return
	_deadline = 0
	_phase = "running"
	match reply["status"]:
		"done":
			_step_index += 1
			_advance()
		"cancelled":
			if _event["steps"][_step_index].get("allow_cancel", false):
				_complete("cancelled")
			else:
				_fail_step(_error("invalid_presentation_cancel", "presentation", "This step requires confirmation."))
		"failed":
			_fail_step(reply["error"])


## A presentation retry needs a new sender because the common reply has no attempt field.
func retry_step(replacement: Host.PresentationPort = null) -> bool:
	if _phase != "step_failed" or _driving:
		return false
	if _event["steps"][_step_index]["kind"] in Rules.PRESENTATION_STEPS:
		if replacement == null or replacement == _presentation:
			return false
		_set_presentation(replacement)
	_phase = "running"
	_advance()
	return true


func _fail_step(issue: Dictionary) -> void:
	_deadline = 0
	_phase = "step_failed"
	step_failed.emit(issue.duplicate(true))


func _prepare_battle(encounter: Dictionary) -> Variant:
	if _battle == null:
		return _error("missing_dependency", "battle", "A battle port is required.")
	if _request.is_empty():
		var allocation: Dictionary = (_battle.call("reserve_encounter", _revision(), _token())
			if _port_owns_battle_notices() else _host.reserve_encounter(_revision(), _token()))
		if allocation["error"] != null:
			return allocation["error"]
		_battle_growth = _candidate["growth"].duplicate(true)
		Data.freeze(_battle_growth)
		_request = {"run_token": _token(), "base_revision": _revision(),
			"growth_revision": _battle_growth["revision"], "kind": encounter["kind"],
			"encounter_id": encounter["id"], "formation_id": encounter["formation_id"],
			"origin": _candidate["location"].duplicate(true), "battle_id": allocation["battle_id"],
			"attempt": 1, "battle_seed": _rng.randi(), "loot_seed": _rng.randi()}
		if encounter["kind"] == "fixed":
			_request["fixed_placement_id"] = encounter["fixed_placement_id"]
	return _begin_attempt()


func _begin_attempt() -> Variant:
	var phase := _phase
	var started := _battle.begin(_request.duplicate(true), _battle_growth, _bundle)
	if _phase != phase:
		return null
	if started.get("error") != null:
		return started["error"]
	return _activate_attempt(started.get("attempt"))


func _activate_attempt(attempt: Variant) -> Variant:
	var source: Variant = attempt.get("scene") if attempt is Dictionary else attempt
	if not source is Object or not is_instance_valid(source):
		return _error("invalid_battle_attempt", "battle.attempt", "The battle port must identify the exit sender.")
	_last_exit_id = 0
	if not _port_owns_battle_notices():
		var expected := _expect_battle_exit(source)
		if expected["error"] != null:
			return expected["error"]
	_connect_battle_screen(source)
	battle_started.emit(_request.duplicate(true), attempt)
	return null


func _connect_battle_screen(source: Object) -> void:
	_battle_source = weakref(source)
	if source.has_signal("exit_requested"):
		_battle_callback = _battle_exit_signal.bind(_battle_source)
		source.connect("exit_requested", _battle_callback)
	_phase = "battle"
	_deadline = Time.get_ticks_msec() + battle_timeout_ms


func _port_owns_battle_notices() -> bool:
	return _battle != null and _battle.has_method("complete_exit")


func _battle_interrupted(run_token: String) -> void:
	if _phase == "battle" and _token() == run_token:
		_complete("failed", _error("battle_source_lost", "battle", "The battle screen was removed."))


# The shared mock has only begin/finish and still needs a host notice from the runner.
func _expect_battle_exit(source: Object) -> Dictionary:
	_battle_notice += 1
	return _host.expect_notification(_revision(), _token(), "battle", _battle_notice, source)


func _battle_exit_signal(request: Dictionary, sender: WeakRef) -> void:
	battle_exit(request, sender.get_ref())


## Accepts the existing battle screen exit shape. finish() supplies the trusted outcome.
func battle_exit(request: Dictionary, source: Object) -> Dictionary:
	var request_id: Variant = request.get("request_id")
	if (_phase != "battle" or _handling_exit or source == null or _battle_source.get_ref() != source
			or request.get("battle_id") != _request["battle_id"]
			or not request.get("attempt") is int or request["attempt"] != _request["attempt"]
			or not request_id is int or request_id <= _last_exit_id
			or request.get("action") not in ["return", "retry", "load_checkpoint"]):
		return {"error": _error("stale_battle_exit", "battle.exit", "Exit does not match the live attempt.")}
	var port_manages_exit := _port_owns_battle_notices()
	if not port_manages_exit:
		var accepted := _host.accept_notification(_revision(), _token(), "battle", _battle_notice, source)
		if accepted["error"] != null:
			return accepted
	_last_exit_id = request_id
	_handling_exit = true
	var token := _token()
	var response := _battle.finish(request.duplicate(true), source)
	if _phase != "battle" or _operation.get("run_token") != token:
		_handling_exit = false
		return {"error": _error("stale_battle_exit", "battle.exit", "Battle ownership closed during result preparation.")}
	var issue: Variant = response.get("error")
	var prepared := issue == null
	var action: String = request["action"]
	var result: Variant = response.get("result")
	var outcome: Variant = response.get("outcome")
	if issue == null and result != null:
		if not result is Dictionary or result.get("battle_id") != _request["battle_id"] or result.get("attempt") != _request["attempt"]:
			issue = _error("invalid_battle_result", "battle.result", "Result does not match the live attempt.")
		else:
			outcome = result.get("outcome")
	if issue == null and port_manages_exit:
		var status: Variant = {"return": outcome, "retry": "retry", "load_checkpoint": "restore_requested"}[action]
		if (response.get("status") != status or response.get("run_token") != token
				or response.get("base_revision") != _revision()
				or not Data.integer(response.get("encounter_serial"), 1)):
			issue = _error("invalid_battle_result", "battle.exit", "The transition does not match this operation.")
	var next := {}
	if issue == null:
		match action:
			"return":
				next = (_origin if outcome == "escaped" else _candidate).duplicate(true)
				issue = _apply_battle_return(next, outcome, response)
				if issue == null and port_manages_exit:
					next["encounter_serial"] = response["encounter_serial"]
			"retry", "load_checkpoint":
				if outcome != "defeat":
					issue = _error("invalid_battle_result", "battle.outcome", "Only defeat may retry or restore.")
				elif action == "load_checkpoint":
					issue = _check_recovery()
	_handling_exit = false
	if _phase != "battle" or _operation.get("run_token") != token:
		return {"error": _error("stale_battle_exit", "battle.exit", "Battle ownership closed during result validation.")}
	var fixed_victory: bool = action == "return" and outcome == "victory" and _request["kind"] == "fixed"
	if issue != null:
		if port_manages_exit:
			if prepared:
				var exit_error: Variant = issue
				if action != "retry":
					exit_error = _battle.call("complete_exit", request, source, issue)["error"]
				if exit_error != null and _operation.get("run_token") == token:
					_complete("failed", exit_error)
		else:
			var expected := _expect_battle_exit(source)
			_reply_exit(source, request, issue)
			if expected["error"] != null and _operation.get("run_token") == token:
				_complete("failed", expected["error"])
		return {"error": issue}
	if port_manages_exit and action != "retry" and not fixed_victory:
		_battle_completion = {"source": source, "exit": request.duplicate(true)}
	_phase = "resolving_battle"
	_disconnect_battle()
	if not port_manages_exit:
		_reply_exit(source, request, null)
	if _phase != "resolving_battle":
		return {"error": null}
	match action:
		"retry":
			_request["attempt"] += 1
			var failure: Variant = (_activate_attempt(response.get("attempt"))
				if port_manages_exit else _begin_attempt())
			if failure != null:
				if port_manages_exit:
					_battle.call("cancel", token)
					_complete("failed", failure)
				elif _event.is_empty():
					_complete("failed", failure)
				else:
					_fail_step(failure)
		"load_checkpoint":
			_complete("restore_requested")
		"return":
			_candidate = next
			if port_manages_exit and fixed_victory:
				var completed: Dictionary = _battle.call("complete_exit", request, source)
				if completed["error"] != null:
					_battle.call("cancel", token)
				if _phase != "resolving_battle" or _operation.get("run_token") != token:
					return completed
				if completed["error"] != null:
					_complete("failed", completed["error"])
					return completed
			if outcome == "escaped":
				_complete("escaped")
			elif _event.is_empty():
				_complete("completed")
			else:
				_step_index += 1
				_phase = "running"
				_advance()
	return {"error": null}


func _apply_battle_return(next: Dictionary, outcome: Variant, response: Dictionary) -> Variant:
	if outcome not in ["victory", "escaped"]:
		return _error("invalid_battle_result", "battle.outcome", "Return requires a victory or escape.")
	if outcome == "escaped" and not _bundle["catalogs"]["battle"]["formations"][_request["formation_id"]]["escape_allowed"]:
		return _error("invalid_battle_result", "battle.outcome", "This formation does not allow escape.")
	var growth: Variant = response.get("candidate", response)
	if not growth is Dictionary:
		return _error("invalid_battle_result", "battle.candidate", "Missing battle growth candidate.")
	var issue: Variant = _apply_growth(next, growth)
	if issue == null and outcome == "victory" and _request["kind"] == "fixed":
		next["claimed_reward_ids"]["fixed:" + _request["fixed_placement_id"]] = true
	return issue


func _disconnect_battle() -> void:
	var source: Object = _battle_source.get_ref() if _battle_source != null else null
	if is_instance_valid(source) and _battle_callback.is_valid():
		source.disconnect("exit_requested", _battle_callback)
	_battle_source = null
	_battle_callback = Callable()
	_deadline = 0


func _reply_exit(source: Object, request: Dictionary, issue: Variant) -> void:
	if is_instance_valid(source) and source.has_method("receive_exit_reply"):
		source.receive_exit_reply(request.merged({"ok": issue == null, "error": issue}, true))


func _check_recovery() -> Variant:
	if _recovery.is_empty():
		return _error("recovery_unavailable", "checkpoint", "No confirmed recovery snapshot is available.")
	var restored := _recovery.duplicate(true)
	restored["location"] = State.checkpoint_location(restored["checkpoint_id"], _bundle)
	var checked := State.validate(restored, _bundle)
	if checked["error"] != null:
		return checked["error"]
	var candidate: Dictionary = checked["value"]
	var revision := maxi(_revision(), candidate["revision"])
	if revision >= Data.MAX_INT:
		return _error("revision_exhausted", "state.revision", "Recovery revision cannot advance.")
	candidate["revision"] = revision + 1
	candidate["encounter_serial"] = maxi(candidate["encounter_serial"], _host.encounter_high_water())
	Data.freeze(candidate)
	var projection := _world.project(candidate["location"]["map_id"], candidate, _bundle)
	if projection.get("error") != null:
		return projection["error"]
	if not World.walkable(projection, State.location_cell(candidate["location"])):
		return _error("invalid_projection", "recovery", "Projected recovery point is blocked.")
	return null


func poll(now_ms: int = Time.get_ticks_msec()) -> void:
	if not _save_op.is_empty() and now_ms >= _save_deadline:
		var op := _save_op
		if _finish_save_op(op):
			var reply := _unconfirmed_save("save_timeout", "Save completion was not confirmed.")
			if op["reconciling"]:
				save_finished.emit(reply)
			else:
				_reconcile_unconfirmed(op, reply)
	if _phase == "battle" and _battle_source.get_ref() == null:
		_complete("failed", _error("battle_source_lost", "battle", "The battle screen was destroyed."))
	elif _deadline > 0 and now_ms >= _deadline:
		if _phase == "presentation" and _presentation.awaits_player(_token(), _step_index):
			return
		_complete("failed", _error("event_timeout", _phase, "The port did not complete before its deadline."))


func cancel() -> void:
	if not _operation.is_empty() and not _settling:
		_complete("cancelled")


func shutdown() -> void:
	if _disposed:
		return
	_disposed = true
	cancel()
	if not _save_op.is_empty():
		_close_save()
	_set_presentation(null)
	if _port_owns_battle_notices() and _battle.has_signal("interrupted"):
		_battle.disconnect("interrupted", _battle_interrupted)
	_host.operation_closed.disconnect(_on_operation_closed)
	_host.committed.disconnect(_on_committed)


func _complete(status: String, issue: Variant = null) -> void:
	if _phase == "terminal":
		return
	var was_presenting := _phase == "presentation"
	_phase = "terminal"
	if was_presenting:
		_host.cancel_notification(_revision(), _token(), "presentation")
		_presentation.cancel(_token())
	if _battle_source != null:
		_disconnect_battle()
		if _port_owns_battle_notices():
			_battle.call("cancel", _token())
		else:
			_host.cancel_notification(_revision(), _token(), "battle")
	_deadline = 0
	_terminal = {"status": status, "base_revision": _revision(), "run_token": _token(), "error": issue}
	if status in ["completed", "escaped"]:
		_terminal["candidate"] = _candidate
	_terminal_ready.emit()


func _settle_battle_or_event(reply: Dictionary) -> void:
	while _settle(reply):
		if _terminal.is_empty():
			await _terminal_ready
		reply = _terminal


# Return true only when recovery failed and the same defeat screen is again active.
func _settle(reply: Dictionary) -> bool:
	_settling = true
	var status: String = reply["status"]
	var accepted := _host.accept_event_reply(reply, self)
	var issue: Variant = accepted["error"]
	var save_image := {}
	if issue == null and status in ["completed", "escaped"]:
		if status == "completed" and _checkpoint_reached:
			save_image = _prepare_save_image(reply["candidate"])
		issue = _host.commit(_revision(), _token(), reply["candidate"], not _arrival_spawn.is_empty())["error"]
	if issue != null and not _battle_completion.is_empty():
		_acknowledge_terminal_battle(issue)
		_battle.call("cancel", _token())
	if issue != null or status not in ["completed", "escaped"]:
		_host.release(_revision(), _token())
	if issue == null and status == "restore_requested":
		issue = _restore()
		if issue != null and not _battle_completion.is_empty() and _resume_battle_after_recovery_failure(issue):
			_settling = false
			return true
	if not _battle_completion.is_empty():
		if issue == null:
			var exit_error: Variant = _acknowledge_terminal_battle()
			if exit_error != null:
				_battle.call("cancel", _token())
				push_warning("Battle screen acknowledgement failed after commit: " + str(exit_error))
		else:
			_battle.call("cancel", _token())
	if issue != null:
		reply = {"status": "failed", "base_revision": reply["base_revision"],
			"run_token": reply["run_token"], "error": issue}
	_clear_operation()
	_settling = false
	if issue == null and not save_image.is_empty():
		_capture_autosave(save_image)
	finished.emit(reply.duplicate(true))
	return false


func _acknowledge_terminal_battle(issue: Variant = null) -> Variant:
	var completion := _battle_completion
	_battle_completion = {}
	var source: Variant = completion["source"]
	if not is_instance_valid(source):
		return _error("battle_source_lost", "battle", "The battle screen was destroyed before acknowledgement.")
	var reply: Dictionary = _battle.call("complete_exit", completion["exit"], source, issue)
	return reply["error"]


func _resume_battle_after_recovery_failure(issue: Dictionary) -> bool:
	var source: Variant = _battle_completion["source"]
	if not is_instance_valid(source) or _disposed:
		return false
	var owner := "battle" if _event.is_empty() else "event"
	var op := _host.acquire(owner, _revision(), self)
	if op["error"] != null:
		return false
	var expected := _host.expect_notification(op["base_revision"], op["run_token"], "event", 0, self)
	if expected["error"] != null:
		_host.release(op["base_revision"], op["run_token"])
		return false
	var reply: Dictionary = _battle.call("complete_exit", _battle_completion["exit"], source, issue, op["run_token"])
	if reply["error"] != null:
		_host.release(op["base_revision"], op["run_token"])
		return false
	_operation = op
	_request["run_token"] = op["run_token"]
	_battle_completion = {}
	_terminal = {}
	_connect_battle_screen(source)
	return true


func _restore() -> Variant:
	var restored := _recovery.duplicate(true)
	restored["location"] = State.checkpoint_location(restored["checkpoint_id"], _bundle)
	var op := _host.acquire("recovery", _host.snapshot()["revision"], self)
	if op["error"] != null:
		return op["error"]
	var result := _host.commit(op["base_revision"], op["run_token"], restored)
	if result["error"] != null:
		_host.release(op["base_revision"], op["run_token"])
	else:
		_pending_save = {}
	return result["error"]


func _clear_operation() -> void:
	_operation = {}
	_trigger = {}
	_event = {}
	_origin = {}
	_candidate = {}
	_request = {}
	_battle_growth = {}
	_battle_completion = {}
	_terminal = {}
	_phase = ""
	_step_index = 0
	_battle_notice = 0
	_arrival_spawn = ""
	_checkpoint_reached = false


func _on_operation_closed(token: String) -> void:
	if not _settling and not _operation.is_empty() and token == _token():
		_complete("failed", _error("owner_token_mismatch", "event", "The operation's ownership was lost."))


func _on_committed(_live_revision: int, token: String) -> void:
	if token != _entry_token:
		_entry_token = token
		if not _settling:
			_pending_save = {}


func _prepare_save_image(candidate: Dictionary) -> Dictionary:
	var checkpoint: Dictionary = _bundle["tables"]["checkpoints"][candidate["checkpoint_id"]]
	if not checkpoint["autosave_on_reach"]:
		return {}
	var checked := State.validate(candidate, _bundle)
	if checked["error"] != null:
		return {}
	var image: Dictionary = checked["value"]
	# Match RunHost's event commit before its listeners can move the player.
	image["revision"] = _revision() + 1
	image["encounter_serial"] = _host.encounter_high_water()
	return image


func _capture_autosave(captured: Dictionary) -> void:
	_pending_save = {"captured": captured, "slot": _save_slot, "expected": _save_expected,
		"reconcile": _save_reconcile, "unconfirmed_write_token": ""}
	retry_autosave()


func retry_autosave() -> void:
	if _disposed or _pending_save.is_empty() or not _save_op.is_empty():
		return
	var pending := _pending_save
	var write_token: String = pending["unconfirmed_write_token"]
	var reconciling := not write_token.is_empty()
	var reconcile: Callable = pending["reconcile"]
	if reconciling and not reconcile.is_valid():
		save_finished.emit(_unconfirmed_save("save_reconciliation_unavailable", "The original write cannot be confirmed."))
		return
	if _save == null or String(pending["slot"]).is_empty():
		save_finished.emit({"status": "save_unavailable", "error": _error("save_unavailable", "save", "No autosave slot is configured.")})
		return
	var op := _host.acquire("save", _host.snapshot()["revision"], self)
	if op["error"] != null:
		save_finished.emit({"status": "unconfirmed" if reconciling else "save_unavailable", "error": op["error"]})
		return
	op["pending"] = pending
	op["reconciling"] = reconciling
	_save_op = op
	_save_deadline = Time.get_ticks_msec() + save_timeout_ms
	if reconciling:
		var read_reply: Variant = await reconcile.call(pending["slot"], write_token)
		if _finish_save_op(op):
			_accept_save_readback(read_reply, pending)
	else:
		var expected: Variant = pending["expected"]
		var reply: Dictionary = await _save.save(pending["slot"], pending["captured"].duplicate(true),
			expected.duplicate(true) if expected is Dictionary else expected, op["run_token"])
		if _finish_save_op(op):
			_accept_save_reply(reply, op)


func _finish_save_op(op: Dictionary) -> bool:
	if _save_op.get("run_token") != op["run_token"]:
		return false
	return _close_save() and not _disposed and is_same(_pending_save, op["pending"])


func _accept_save_reply(reply: Dictionary, op: Dictionary) -> void:
	var pending: Dictionary = op["pending"]
	match reply.get("status"):
		"saved":
			if reply.get("error") == null and Data.integer(reply.get("generation"), 1):
				_confirm_save(pending, reply)
			else:
				_reconcile_unconfirmed(op, _unconfirmed_save("invalid_save_reply", "The saved generation was not confirmed."))
		"unconfirmed":
			_reconcile_unconfirmed(op, reply)
		"concurrent_write":
			_pending_save = {}
			save_finished.emit(reply.duplicate(true))
		"save_unavailable", "invalid_slot", "corrupt", "unsupported_version", "incompatible_content", "wrong_build":
			save_finished.emit(reply.duplicate(true))
		_:
			_reconcile_unconfirmed(op, _unconfirmed_save("invalid_save_reply", "The save port did not confirm the outcome."))


func _reconcile_unconfirmed(op: Dictionary, reply: Dictionary) -> void:
	var pending: Dictionary = op["pending"]
	pending["unconfirmed_write_token"] = op["run_token"]
	var reconcile: Callable = pending["reconcile"]
	if reconcile.is_valid():
		retry_autosave()
	else:
		save_finished.emit(reply.duplicate(true))


func _accept_save_readback(reply: Variant, pending: Dictionary) -> void:
	if reply is Dictionary:
		match reply.get("status"):
			"saved":
				if reply.get("error") == null and Data.integer(reply.get("generation"), 1):
					_confirm_save(pending, reply)
					return
			"retryable":
				if reply.get("error") == null:
					pending["unconfirmed_write_token"] = ""
					save_finished.emit(reply.duplicate(true))
					return
			"concurrent_write":
				_pending_save = {}
				save_finished.emit(reply.duplicate(true))
				return
			"unconfirmed":
				save_finished.emit(reply.duplicate(true))
				return
	save_finished.emit(_unconfirmed_save("invalid_save_readback", "The readback did not confirm the original write."))


func _confirm_save(pending: Dictionary, reply: Dictionary) -> void:
	remember_recovery(pending["captured"])
	if pending["slot"] == _save_slot and reply.has("expected"):
		var expected: Variant = reply["expected"]
		_save_expected = expected.duplicate(true) if expected is Dictionary else expected
	save_finished.emit(reply.duplicate(true))


static func _unconfirmed_save(code: String, message: String) -> Dictionary:
	return {"status": "unconfirmed", "error": _error(code, "save", message)}


func _close_save() -> bool:
	var op := _save_op
	_save_op = {}
	_save_deadline = 0
	return _host.release(op["base_revision"], op["run_token"])["error"] == null


func _revision() -> int:
	return _operation["base_revision"]


func _token() -> String:
	return _operation["run_token"]


static func _error(code: String, path: String, message: String) -> Dictionary:
	return Data.error(code, path, message)
