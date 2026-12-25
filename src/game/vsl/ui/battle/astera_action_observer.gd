extends RefCounted
## Forwards the exact session replies. Records only resolved casts for the HORIZON view.

var _source: RefCounted
var _accepted_option := ""
var _casts: Array[Dictionary] = []


func _init(source: RefCounted) -> void:
	_source = source


func get_snapshot() -> Dictionary:
	return _source.get_snapshot()


func get_result() -> Variant:
	return _source.get_result()


func submit(intent: Dictionary) -> Dictionary:
	var reply: Dictionary = _source.submit(intent)
	if reply["ok"]:
		_accepted_option = intent["option_id"]
	return _observe(reply)


func advance() -> Dictionary:
	return _observe(_source.advance())


func _observe(reply: Dictionary) -> Dictionary:
	_casts.clear()
	if reply["ok"]:
		for event: Dictionary in reply["events"]:
			if event["type"] != "action_resolved":
				continue
			var id: String = event["actor_id"]
			var side: String = reply["snapshot"]["units"][id]["side"]
			_casts.append({"id": id, "option_id": _accepted_option if side == "party" else event["data"]["kind"],
				"targets": event["data"]["targets"].map(
					func(target: Dictionary) -> String: return target["target_id"])})
			if side == "party":
				_accepted_option = ""
	return reply


func take_cast(id: String) -> Dictionary:
	if _casts.is_empty() or _casts[0]["id"] != id:
		return {}
	return _casts.pop_front()
