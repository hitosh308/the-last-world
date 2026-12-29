extends RefCounted

const BattleText := preload("res://src/view/battle/battle_text_ja.gd")
const Style := preload("res://src/view/battle/battle_style.gd")
const Field := preload("res://src/view/battle/battle_field.gd")

const OUTCOMES := {"victory": "Victory", "defeat": "Defeat", "escaped": "Escaped"}


static func frames(before: Dictionary, after: Dictionary, events: Array,
		battle_fx := false, option_id := "", japanese := false) -> Array[Dictionary]:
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
				result.append(_frame(display, ("第%dラウンド開始。" if japanese else "Round %d begins.") % event["round"], 0.20))
			"guard_expired":
				display["units"][actor]["guarding"] = false
				result.append(_frame(display, ("%sは防御を解いた。" if japanese else "%s drops their guard.") % Field.unit_name(display, actor, japanese), 0.24))
			"turn_started":
				display["actor_id"] = actor
				display["turn_order"] = after["turn_order"]
				result.append(_frame(display, ("%sの手番。" if japanese else "%s takes the turn.") % Field.unit_name(display, actor, japanese), 0.17))
			"action_resolved":
				_action_frames(result, display, after, actor, data, battle_fx and option_id == "link_art/cinder_arc", japanese)
			"part_repair":
				display["units"][actor]["hp"] = data["hp"]
				var message := ("給水管から修理。HP +%d　残りの水 %d" if japanese
					else "Pipe repair. HP +%d. Water left: %d") % [data["amount"], data["charges"]]
				result.append(_frame(display, message, 0.68,
					_effect(actor, "+%d" % data["amount"], Style.MINT, "heal")))
			"part_interference":
				var message := ("鐘が鳴り、攻撃がそれる。外側の留め金を狙える。" if japanese
					else "The bells deflect attacks. The outer clasp is exposed.")
				result.append(_frame(display, message, 0.55))
			"reinforcements":
				display["actor_id"] = null
				display["turn_order"] = after["turn_order"]
				display["active_slots"] = data["active_slots"]
				var names: PackedStringArray = []
				for id: Variant in data["active_slots"]:
					if id != null:
						names.append(Field.unit_name(display, id, japanese))
				result.append(_frame(display, ("増援が到着した。%s" if japanese else "Emergency reinforcements: %s.") % ("、" if japanese else ", ").join(names), 0.84,
					_effect(data["active_slots"][0], "増援" if japanese else "Reinforced", Style.MINT, "heal")))
			"link_gauge_changed", "field_changed", "law_break_started", "law_break_ended", "lynx_support_triggered":
				if display.has("lynx"):
					var frame := _lynx_frame(display, after, event, japanese)
					if battle_fx and event["type"] == "law_break_started":
						_add_fx(frame, "law_break", data["target_id"])
					result.append(frame)
			"battle_ended":
				var outcome: String = OUTCOMES[data["outcome"]]
				var message := "%s。" % BattleText.UI[outcome] if japanese else "%s." % outcome
				result.append(_frame(after, message, 0.36))
	return result


static func _lynx_frame(display: Dictionary, after: Dictionary, event: Dictionary, japanese: bool) -> Dictionary:
	var data: Dictionary = event["data"]
	var lynx: Dictionary = display["lynx"]
	var id: String
	var text: String
	var tint := Style.AMBER
	match event["type"]:
		"link_gauge_changed":
			id = event["actor_id"]
			lynx["party"][id]["link_gauge"] = data["after"]
			text = ("リンク %s%d" if japanese else "Link gauge %s%d") % ["+" if data["after"] >= data["before"] else "−",
				absi(data["after"] - data["before"])]
		"lynx_support_triggered":
			id = event["actor_id"]
			var companion: Variant = display["units"][id]["lynx_name"]
			if japanese:
				companion = BattleText.NAMES.get(companion, companion)
				return _frame(display, "%sを%sが支援した。" % [
					Field.unit_name(display, id, true), companion], 0.65,
					_effect(id, "リンクス支援", Style.MINT, "heal"))
			return _frame(display, "%s  ·  Lynx support: %s (%s)" % [
				Field.unit_name(display, id, japanese), companion, data["support_id"]], 0.65,
				_effect(id, "Lynx support", Style.MINT, "heal"))
		_:
			id = data["target_id"]
			var field_id: String = data["field_id"]
			if event["type"] == "field_changed":
				if not lynx["fields"].has(field_id):
					lynx["fields"][field_id] = after["lynx"]["fields"][field_id].duplicate()
				lynx["field_id_by_enemy"][id] = field_id
				lynx["fields"][field_id]["current"] = data["after"]
				text = ("異界場 %d → %d" if japanese else "Field %d → %d") % [data["before"], data["after"]]
			else:
				lynx["fields"][field_id] = after["lynx"]["fields"][field_id].duplicate()
				text = "異界場が復活した" if japanese else "Field restored"
				if event["type"] == "law_break_started":
					text = ("法則ブレイク・残り%dR" if japanese else "Law Break  ·  %dR") % lynx["fields"][field_id]["break_rounds_remaining"]
			tint = Style.MINT
	return _frame(display, "%s  ·  %s" % [Field.unit_name(display, id, japanese), text], 0.52,
		_effect(id, text, tint))


static func _action_frames(result: Array[Dictionary], display: Dictionary, after: Dictionary,
		actor: String, action: Dictionary, cinder_arc: bool, japanese: bool) -> void:
	var actor_info: Dictionary = display["units"][actor]
	var actor_name := Field.unit_name(display, actor, japanese)
	actor_info["ap"] = action["actor_ap_before"]
	var label: String = action["label"]
	var log := ("%sは「%s」を使った。" if japanese else "%s  /  %s") % [actor_name, label]
	if action["kind"] == "link_art" and not japanese:
		log += "  ·  Link Art"
	if action["item_spent"] > 0:
		log += ("  ×%d消費" if japanese else "  ·  ×%d used") % action["item_spent"]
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
		var reaction := _target_feedback(target, japanese)
		var message := ("%sに%s。" if japanese else "%s  %s") % [Field.unit_name(display, id, japanese), reaction[0]]
		var impact := _frame(display, message, 0.52, _effect(id, reaction[0], reaction[1], reaction[2]))
		if cinder_arc and target["hit"]:
			_add_fx(impact, "impact", id)
		result.append(impact)
		if before_hp > 0 and after_hp == 0:
			result.append(_frame(display, ("%sは戦闘不能になった。" if japanese else "%s is down.") % Field.unit_name(display, id, japanese),
				0.50, _effect(id, "戦闘不能" if japanese else "KO", Style.CORAL)))
		elif before_hp == 0 and after_hp > 0:
			result.append(_frame(display, ("%sが復帰した。" if japanese else "%s is back on their feet.") % Field.unit_name(display, id, japanese),
				0.48, _effect(id, "復帰" if japanese else "Revived", Style.MINT)))

	if action["guard_applied"]:
		actor_info["guarding"] = true
		result.append(_frame(display, ("%sは防御した。" if japanese else "%s is guarding.") % actor_name, 0.48,
			_effect(actor, "防御" if japanese else "Guard", Style.BLUE)))
	if action["swap_in_id"] != null:
		var incoming: String = action["swap_in_id"]
		display["active_slots"] = after["active_slots"]
		result.append(_frame(display, ("%sは%sと交代した。" if japanese else "%s swaps with %s.") % [actor_name, Field.unit_name(display, incoming, japanese)],
			0.72, _effect(incoming, "交代" if japanese else "Swapped in", Style.MINT)))
	if action["escape_succeeded"] != null:
		var message := "The party broke away." if action["escape_succeeded"] else "The party could not escape."
		if japanese:
			message = "戦闘から離脱した。" if action["escape_succeeded"] else "逃走できなかった。"
		result.append(_frame(display, message, 0.60))


static func _target_feedback(target: Dictionary, japanese: bool) -> Array:
	if not target["hit"]:
		return ["ミス" if japanese else "Miss", Style.MUTED, ""]
	var hp: int = target["hp_after"] - target["hp_before"]
	var ap: int = target["ap_after"] - target["ap_before"]
	if hp < 0:
		var text := ("%dダメージ" if japanese else "−%d HP") % -hp
		if target["critical"]:
			text = ("会心 " if japanese else "Crit  ") + text
		return [text, Style.CORAL, "damage"]
	if hp > 0:
		return [("HP %d回復" if japanese else "HP +%d") % hp, Style.MINT, "heal"]
	if ap > 0:
		return [("AP %d回復" if japanese else "AP +%d") % ap, Style.MINT, "heal"]
	return ["変化なし" if japanese else "No change", Style.MUTED, ""]


static func _frame(snapshot: Dictionary, message: String, delay: float, effect: Dictionary = {}) -> Dictionary:
	return {"snapshot": snapshot.duplicate(true), "message": message, "delay": delay, "effect": effect}


static func _add_fx(frame: Dictionary, kind: String, target: String, source := "") -> void:
	frame["fx"] = {"kind": kind, "target": target, "source": source, "duration": frame["delay"]}


static func _effect(id: String, text: String, color: Color, motion := "") -> Dictionary:
	return {"id": id, "text": text, "color": color, "motion": motion}
