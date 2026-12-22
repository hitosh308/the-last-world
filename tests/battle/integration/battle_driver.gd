extends RefCounted


static func finish(attempt: RefCounted, choose: Callable) -> Dictionary:
	# Drive the real session without waiting for playback between commands.
	attempt.scene.get_node("PlaybackTimer").stop()
	var trace := []
	for step in 600:
		var snapshot: Dictionary = attempt.session.get_snapshot()
		if snapshot["phase"] == "finished":
			attempt.scene._snapshot = snapshot
			attempt.scene._settle()
			return {"result": attempt.session.get_result(), "trace": trace}
		var reply: Dictionary
		if snapshot["phase"] == "awaiting_command":
			var request: Dictionary = snapshot["request"]
			var option: Dictionary = choose.call(request["options"])
			if option.is_empty():
				return {}
			var target: Variant = option["target_ids"][0] if option["target_mode"] == "choose_one" else null
			reply = attempt.session.submit({"battle_id": snapshot["battle_id"], "attempt": snapshot["attempt"],
				"request_id": request["request_id"], "actor_id": request["actor_id"],
				"option_id": option["option_id"], "selected_target_id": target})
		else:
			reply = attempt.session.advance()
		if not reply["ok"]:
			return {}
		trace.append(reply["events"])
	return {}


static func prefer(options: Array, kinds: Array) -> Dictionary:
	for kind: String in kinds:
		for option: Dictionary in options:
			if option["kind"] == kind and option["enabled"]:
				return option
	return {}


static func fight_warden(options: Array) -> Dictionary:
	for option: Dictionary in options:
		if option["option_id"] == "art/pulse" and option["enabled"]:
			return option
	var attack := prefer(options, ["attack"])
	if "e2" in attack.get("target_ids", []):
		attack = attack.duplicate(true)
		attack["target_ids"] = ["e2"]
	return attack
