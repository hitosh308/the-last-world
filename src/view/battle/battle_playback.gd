extends RefCounted

const Style := preload("res://src/view/battle/battle_style.gd")
const Field := preload("res://src/view/battle/battle_field.gd")

const OUTCOMES := {"victory": "Victory", "defeat": "Defeat", "escaped": "Escaped"}


static func frames(before: Dictionary, after: Dictionary, events: Array,
		battle_fx := false, option_id := "") -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var display := before.duplicate(true)
	display["round"] = after["round"]
	for event: Dictionary in events:
		var actor: Variant = event["actor_id"]
		var data: Dictionary = event["data"]
		match event["type"]:
			"round_started":
				display["turn_order"] = data["order"]
				for id: String in display.get("lynx", {}).get("fields", {}):
					var field: Dictionary = display["lynx"]["fields"][id]
					var latest: Dictionary = after["lynx"]["fields"][id]
					if field["state"] == "broken" and latest["state"] == "broken":
						field["break_rounds_remaining"] = latest["break_rounds_remaining"]
				result.append(_frame(display, "Round %d begins." % event["round"], 0.20))
			"guard_expired":
				display["units"][actor]["guarding"] = false
				result.append(_frame(display, "%s drops their guard." % Field.unit_name(display, actor), 0.24))
			"turn_started":
				display["actor_id"] = actor
				display["turn_order"] = after["turn_order"]
				result.append(_frame(display, "%s takes the turn." % Field.unit_name(display, actor), 0.17))
			"action_resolved":
				_action_frames(result, display, after, actor, data, battle_fx and option_id == "link_art/cinder_arc")
			"reinforcements":
				display["actor_id"] = null
				display["turn_order"] = after["turn_order"]
				display["active_slots"] = data["active_slots"]
				var names: PackedStringArray = []
				for id: Variant in data["active_slots"]:
					if id != null:
						names.append(Field.unit_name(display, id))
				result.append(_frame(display, "Emergency reinforcements: %s." % ", ".join(names), 0.84,
					_effect(data["active_slots"][0], "Reinforced", Style.MINT, "heal")))
			"link_gauge_changed", "field_changed", "law_break_started", "law_break_ended", "lynx_support_triggered":
				if display.has("lynx"):
					var frame := _lynx_frame(display, after, event)
					if battle_fx and event["type"] == "law_break_started":
						_add_fx(frame, "law_break", data["target_id"])
					result.append(frame)
			"battle_ended":
				result.append(_frame(after, "%s." % OUTCOMES[data["outcome"]], 0.36))
	return result


static func _lynx_frame(display: Dictionary, after: Dictionary, event: Dictionary) -> Dictionary:
	var data: Dictionary = event["data"]
	var lynx: Dictionary = display["lynx"]
	var id: String
	var text: String
	var tint := Style.AMBER
	match event["type"]:
		"link_gauge_changed":
			id = event["actor_id"]
			lynx["party"][id]["link_gauge"] = data["after"]
			text = "Link gauge %s%d" % ["+" if data["after"] >= data["before"] else "−",
				absi(data["after"] - data["before"])]
		"lynx_support_triggered":
			id = event["actor_id"]
			var companion: Variant = display["units"][id]["lynx_name"]
			return _frame(display, "%s  ·  Lynx support: %s (%s)" % [
				Field.unit_name(display, id), companion, data["support_id"]], 0.65,
				_effect(id, "Lynx support", Style.MINT, "heal"))
		_:
			id = data["target_id"]
			var field_id: String = data["field_id"]
			if event["type"] == "field_changed":
				if not lynx["fields"].has(field_id):
					lynx["fields"][field_id] = after["lynx"]["fields"][field_id].duplicate()
				lynx["field_id_by_enemy"][id] = field_id
				lynx["fields"][field_id]["current"] = data["after"]
				text = "Field %d → %d" % [data["before"], data["after"]]
			else:
				lynx["fields"][field_id] = after["lynx"]["fields"][field_id].duplicate()
				text = "Field restored"
				if event["type"] == "law_break_started":
					text = "Law Break  ·  %dR" % lynx["fields"][field_id]["break_rounds_remaining"]
			tint = Style.MINT
	return _frame(display, "%s  ·  %s" % [Field.unit_name(display, id), text], 0.52,
		_effect(id, text, tint))


static func _action_frames(result: Array[Dictionary], display: Dictionary, after: Dictionary,
		actor: String, action: Dictionary, cinder_arc: bool) -> void:
	var actor_info: Dictionary = display["units"][actor]
	var actor_name := Field.unit_name(display, actor)
	actor_info["ap"] = action["actor_ap_before"]
	var label: String = action["label"]
	var log := "%s  /  %s" % [actor_name, label]
	if action["kind"] == "link_art":
		log += "  ·  Link Art"
	if action["item_spent"] > 0:
		log += "  ·  ×%d used" % action["item_spent"]
	var cast := _frame(display, log, 0.22, _effect(actor, label, Style.TEXT, "cast"))
	cinder_arc = cinder_arc and action["kind"] == "link_art" and not action["targets"].is_empty()
	if cinder_arc:
		_add_fx(cast, "charge", actor)
	result.append(cast)
	actor_info["ap"] = action["actor_ap_after_cost"]
	if action["ap_spent"] > 0:
		var payment := "AP −%d" % action["ap_spent"]
		result.append(_frame(display, "%s  %s" % [actor_name, payment], 0.48,
			_effect(actor, payment, Style.AMBER)))

	for target: Dictionary in action["targets"]:
		var id: String = target["target_id"]
		if cinder_arc:
			var travel := _frame(display, "", 0.28)
			_add_fx(travel, "arc", id, actor)
			result.append(travel)
		var unit: Dictionary = display["units"][id]
		var before_hp: int = target["hp_before"]
		var after_hp: int = target["hp_after"]
		unit["hp"] = after_hp
		unit["ap"] = target["ap_after"]
		unit["ko"] = after_hp == 0
		if unit["ko"]:
			unit["guarding"] = false
		var reaction := _target_feedback(target)
		var message := "%s  %s" % [Field.unit_name(display, id), reaction[0]]
		var impact := _frame(display, message, 0.52, _effect(id, reaction[0], reaction[1], reaction[2]))
		if cinder_arc and target["hit"]:
			_add_fx(impact, "impact", id)
		result.append(impact)
		if before_hp > 0 and after_hp == 0:
			result.append(_frame(display, "%s is down." % Field.unit_name(display, id),
				0.50, _effect(id, "KO", Style.CORAL)))
		elif before_hp == 0 and after_hp > 0:
			result.append(_frame(display, "%s is back on their feet." % Field.unit_name(display, id),
				0.48, _effect(id, "Revived", Style.MINT)))

	if action["guard_applied"]:
		actor_info["guarding"] = true
		result.append(_frame(display, "%s is guarding." % actor_name, 0.48,
			_effect(actor, "Guard", Style.BLUE)))
	if action["swap_in_id"] != null:
		var incoming: String = action["swap_in_id"]
		display["active_slots"] = after["active_slots"]
		result.append(_frame(display, "%s swaps with %s." % [actor_name, Field.unit_name(display, incoming)],
			0.72, _effect(incoming, "Swapped in", Style.MINT)))
	if action["escape_succeeded"] != null:
		var message := "The party broke away." if action["escape_succeeded"] else "The party could not escape."
		result.append(_frame(display, message, 0.60))


static func _target_feedback(target: Dictionary) -> Array:
	if not target["hit"]:
		return ["Miss", Style.MUTED, ""]
	var hp: int = target["hp_after"] - target["hp_before"]
	var ap: int = target["ap_after"] - target["ap_before"]
	if hp < 0:
		var text := "−%d HP" % -hp
		if target["critical"]:
			text = "Crit  " + text
		return [text, Style.CORAL, "damage"]
	if hp > 0:
		return ["HP +%d" % hp, Style.MINT, "heal"]
	if ap > 0:
		return ["AP +%d" % ap, Style.MINT, "heal"]
	return ["No change", Style.MUTED, ""]


static func _frame(snapshot: Dictionary, message: String, delay: float, effect: Dictionary = {}) -> Dictionary:
	return {"snapshot": snapshot.duplicate(true), "message": message, "delay": delay, "effect": effect}


static func _add_fx(frame: Dictionary, kind: String, target: String, source := "") -> void:
	frame["fx"] = {"kind": kind, "target": target, "source": source, "duration": frame["delay"]}


static func _effect(id: String, text: String, color: Color, motion := "") -> Dictionary:
	return {"id": id, "text": text, "color": color, "motion": motion}
