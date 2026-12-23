extends Node

const Fixture := preload("res://tests/save/spike/fixture.gd")
const Service := preload("res://src/data/save/save_service.gd")

var _fixture := Fixture.new()
var _service: Service
var _harness: JavaScriptObject
var _action: JavaScriptObject


func _ready() -> void:
	_harness = JavaScriptBridge.get_interface("proto006bHarness")
	if _fixture.error != null:
		push_error(str(_fixture.error))
		return
	_service = Service.new(_fixture.snapshots)
	_action = JavaScriptBridge.create_callback(_operate)
	_harness.attach(_action)


func _operate(args: Array) -> void:
	var id: int = args[0]
	var action: String = args[1]
	var slot: String = args[2]
	var value: int = args[3]
	var to_town: bool = args[4]
	var result: Dictionary
	if action == "save":
		var captured := _fixture.make(value)
		var snapshot: Dictionary = captured["snapshot"]
		result = await _service.save(slot, snapshot)
		if result["status"] == "saved":
			snapshot["generation"] = result["generation"]
			result["snapshot"] = snapshot
	else:
		result = await _service.load(slot, value, to_town)
		if result.has("candidate"):
			var candidate: Dictionary = result["candidate"]
			result["snapshot"] = {
				"format_version": 1, "generation": result["generation"],
				"progress": candidate["state"].progress(), "spawn_id": candidate["spawn_id"],
				"growth": candidate["growth"], "quest_stage": candidate["quest_stage"],
				"encounter_number": candidate["encounter_number"],
			}
			for key: String in ["boss_defeated", "await_movement_release", "encounter_grace"]:
				result[key] = candidate[key]
			result.erase("candidate")
	_harness.report(id, JSON.stringify(result))
