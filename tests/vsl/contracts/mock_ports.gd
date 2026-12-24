extends RefCounted

const Host := preload("res://src/game/vsl/run_host.gd")
const Data := preload("res://src/data/vsl/content_validation.gd")


class World extends Host.WorldProjection:
	var failure: Variant = null
	var calls := 0

	func project(map_id: String, state: Dictionary, bundle: Dictionary) -> Dictionary:
		calls += 1
		if failure != null:
			return {"error": failure}
		var map: Dictionary = bundle["tables"]["maps"][map_id]
		var deltas: Dictionary = state["map_deltas"].get(map_id, {})
		var placements := {}
		for row: Dictionary in map["placements"]:
			placements[row["id"]] = row.duplicate(true)
			placements[row["id"]]["enabled"] = true
			placements[row["id"]]["facing"] = row.get("facing", "south")
		for target: Dictionary in map["state_targets"]:
			for variant: Dictionary in target["variants"]:
				if variant["id"] != deltas.get(target["id"], target["default_variant_id"]):
					continue
				for change: Dictionary in variant["placement_overrides"]:
					for key in change:
						if key != "placement_id":
							placements[change["placement_id"]][key] = change[key]
		var collision := []
		for y in range(map["height_cells"]):
			var row := []
			for x in range(map["width_cells"]):
				row.append(Data.blocked(map, Vector2i(x, y), deltas))
			collision.append(row)
		var targets := {}
		for id in placements:
			if placements[id]["enabled"]:
				targets[id] = placements[id]
		return {"map": map, "terrain_layers": map["terrain_layers"], "collision": collision,
			"spawns": map["spawns"], "placements": placements, "interaction_targets": targets, "error": null}


class Events extends Host.EventRunner:
	var selected: Variant = null
	var reply := {"status": "cancelled", "error": null}
	var calls := []

	func select(trigger: Dictionary, _state: Dictionary, _bundle: Dictionary) -> Variant:
		calls.append(trigger.duplicate(true))
		return selected

	func run(event_id: String, base_revision: int, run_token: String) -> Dictionary:
		calls.append(event_id)
		return reply.merged({"base_revision": base_revision, "run_token": run_token}, true).duplicate(true)


class Battle extends Host.BattlePort:
	var begin_reply := {"attempt": null, "error": null}
	var finish_reply := {"candidate": null, "error": null}
	var calls := []

	func begin(request: Dictionary, frozen_growth: Dictionary, _bundle: Dictionary) -> Dictionary:
		calls.append({"request": request.duplicate(true), "growth": frozen_growth.duplicate(true)})
		return begin_reply.duplicate(true)

	func finish(exit_request: Dictionary, source: Object) -> Dictionary:
		calls.append({"request": exit_request.duplicate(true), "source_id": source.get_instance_id()})
		return finish_reply.duplicate(true)


class Party extends Host.PartyService:
	var join_reply := {"state": null, "error": Data.error("mock_reply_missing", "party.join", "Configure a join result.")}
	var view := {}
	var submit_reply := {"error": null}

	func prepare_initial(preset_id: String, bundle: Dictionary) -> Dictionary:
		var tables: Dictionary = bundle["tables"]
		var preset: Variant = tables["party_presets"].get(preset_id)
		if preset == null or preset["kind"] != "initial":
			return {"state": null, "error": Data.error("invalid_reference", "party.preset_id", "Unknown initial preset.")}
		return {"state": Data.preset_validation_input(preset, tables), "error": null}

	func prepare_join(_growth: Dictionary, _preset_id: String, _bundle: Dictionary) -> Dictionary:
		return join_reply.duplicate(true)

	func get_view() -> Dictionary:
		return view.duplicate(true)

	func submit(_command: Dictionary) -> Dictionary:
		return submit_reply.duplicate(true)


class Save extends Host.SavePort:
	var save_reply := {"status": "saved", "generation": 1, "error": null}
	var load_reply := {"status": "empty", "error": null}
	var calls := []

	func save(slot: String, captured: Dictionary, expected: Variant, save_token: String) -> Dictionary:
		calls.append({"slot": slot, "captured": captured, "expected": expected, "save_token": save_token}.duplicate(true))
		return save_reply.duplicate(true)

	func load(slot: String) -> Dictionary:
		calls.append(slot)
		return load_reply.duplicate(true)


class Presentation extends Host.PresentationPort:
	var calls := []

	func play(step: Dictionary, run_token: String, step_index: int) -> void:
		calls.append({"step": step.duplicate(true), "run_token": run_token, "step_index": step_index})

	func complete(run_token: String, step_index: int, status := "done", error: Variant = null) -> void:
		finished.emit({"status": status, "run_token": run_token, "step_index": step_index, "error": error})

	func cancel(run_token: String) -> void:
		calls.append({"cancelled": run_token})
