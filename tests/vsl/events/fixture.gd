extends RefCounted

const Loader := preload("res://src/data/vsl/content_loader.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const World := preload("res://src/game/vsl/world_projection.gd")
const Runner := preload("res://src/game/vsl/event_runner.gd")
const Ports := preload("res://tests/vsl/contracts/mock_ports.gd")
const MANIFEST := "res://tests/vsl/events/fixtures/manifest.json"
const COMMON_MANIFEST := "res://tests/vsl/contracts/fixtures/manifest.json"


class Screen extends RefCounted:
	signal exit_requested(request: Dictionary)

	var replies := []

	func receive_exit_reply(reply: Dictionary) -> void:
		replies.append(reply)


class Session extends RefCounted:
	var host: Host
	var runner: Runner
	var bundle: Dictionary
	var party := Ports.Party.new()
	var presentation := Ports.Presentation.new()
	var battle := Ports.Battle.new()
	var save: Host.SavePort = Ports.Save.new()
	var screen: Screen
	var terminal := []
	var failures := []
	var saves := []

	func _init(content: Dictionary, world: Host.WorldProjection = null, save_port: Host.SavePort = null) -> void:
		bundle = content
		host = Host.new(bundle, world if world != null else World.new())
		if save_port != null:
			save = save_port
		var initialized := host.initialize(party)
		assert(initialized["error"] == null)
		runner = Runner.new(host, bundle, party, presentation, battle, save, world)
		runner.remember_recovery(host.snapshot())
		runner.configure_autosave("auto", null)
		runner.finished.connect(_collect.bind(terminal))
		runner.step_failed.connect(_collect.bind(failures))
		runner.save_finished.connect(_collect.bind(saves))
		new_screen()
		prepare_join()

	func _collect(reply: Dictionary, records: Array) -> void:
		records.append(reply)

	func new_screen() -> Screen:
		screen = Screen.new()
		battle.begin_reply["attempt"] = {"scene": screen}
		return screen

	func prepare_join() -> void:
		var growth: Dictionary = host.snapshot()["growth"]
		var tables: Dictionary = bundle["tables"]
		var join := Data.preset_validation_input(tables["party_presets"]["join_ito"], tables)
		for field in ["members", "owned_lynxes", "links", "sync", "equipment_instances"]:
			growth[field].merge(join[field])
		growth["roster"].append_array(join["roster"])
		for slot in range(join["active_slots"].size()):
			if join["active_slots"][slot] != null:
				growth["active_slots"][slot] = join["active_slots"][slot]
		growth["revision"] += 1
		party.join_reply = {"state": growth, "error": null}

	func move_to(x: float, y: float) -> Dictionary:
		var loc: Dictionary = host.snapshot()["location"]
		loc["position_cell"] = [x, y]
		return host.move(loc, host.map_entry_token())

	func trigger(kind: String, fields: Dictionary) -> Dictionary:
		return fields.merged({"kind": kind, "map_id": host.snapshot()["location"]["map_id"],
			"map_entry_token": host.map_entry_token()})

	func accept_presentation(status := "done", error: Variant = null) -> void:
		var call: Dictionary = presentation.calls.back()
		presentation.complete(call["run_token"], call["step_index"], status, error)

	func _last_begin() -> Dictionary:
		for index in range(battle.calls.size() - 1, -1, -1):
			var call: Dictionary = battle.calls[index]
			if call.has("growth"):
				return call
		return {}

	func request() -> Dictionary:
		return _last_begin().get("request", {})

	func battle_reply(outcome: String, action := "return", request_id := 1) -> Dictionary:
		var request := self.request()
		var growth: Variant = null
		if outcome != "defeat":
			growth = _last_begin()["growth"].duplicate(true)
			growth["revision"] += 1
			growth["members"]["nagi"]["hp"] -= 1
		battle.finish_reply = {"outcome": outcome, "candidate": {"state": growth, "equipment_drops": [], "error": null},
			"error": null}
		return runner.battle_exit({"battle_id": request["battle_id"], "attempt": request["attempt"],
			"request_id": request_id, "action": action}, screen)
