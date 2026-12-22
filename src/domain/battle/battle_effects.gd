extends RefCounted

const INT_LIMIT := 9223372036854775808.0
# Keep the low part small enough to multiply by five when comparing strengths.
const STRENGTH_BASE := 1 << 60


static func apply(
		id: String, actor: Dictionary, target: Dictionary, effect: Dictionary,
		defaults: Dictionary, roll: Callable, power_multiplier: float = 1.0
) -> Dictionary:
	var result := {
		"target_id": id, "hit": true, "critical": false,
		"hp_before": target["hp"], "hp_after": target["hp"],
		"ap_before": target["ap"], "ap_after": target["ap"],
	}
	if effect["kind"] == "damage":
		result["hit"] = roll.call("hit") < effect["hit_rate"]
		if result["hit"]:
			_damage(actor, target, effect, defaults.merged(effect["modifiers"], true), roll, result, power_multiplier)
	else:
		_recover(actor, target, effect)
	result["hp_after"] = target["hp"]
	result["ap_after"] = target["ap"]
	return result


static func _damage(
		actor: Dictionary, target: Dictionary, effect: Dictionary, modifiers: Dictionary,
		roll: Callable, result: Dictionary, power_multiplier: float
) -> void:
	var critical := false
	if modifiers["crit_enabled"]:
		critical = roll.call("crit") < modifiers["crit_rate"]
	result["critical"] = critical
	var variance: float = modifiers["variance_min"]
	if variance != modifiers["variance_max"]:
		variance += (modifiers["variance_max"] - variance) * roll.call("variance")

	var physical: bool = effect["channel"] == "physical"
	var attack: int = actor["stats"]["physical_attack" if physical else "art_power"]
	var defense: int = target["stats"]["physical_defense" if physical else "art_resistance"]
	var critical_multiplier: float = modifiers["crit_multiplier"] if critical else 1.0
	var guard_multiplier := 0.5 if target["guarding"] else 1.0
	var power: float = effect["power"] * (power_multiplier if attack > 0 else 1.0)
	var damage := float(attack) * power * (100.0 / (100.0 + float(defense)))
	damage *= critical_multiplier
	damage *= variance
	damage *= guard_multiplier
	target["hp"] -= _limited_amount(damage, target["hp"])
	if target["hp"] == 0:
		target["guarding"] = false


static func _recover(actor: Dictionary, target: Dictionary, effect: Dictionary) -> void:
	var resource: String = effect["resource"]
	var maximum: int = target["stats"]["max_" + resource]
	var amount: float = effect["amount"]
	match effect["mode"]:
		"ratio":
			amount *= float(maximum)
		"stat":
			amount *= float(actor["stats"][effect["stat"]])
	target[resource] += _limited_amount(amount, maximum - target[resource])


static func _limited_amount(amount: float, limit: int) -> int:
	if amount >= INT_LIMIT:
		return limit
	return mini(limit, maxi(1, floori(amount)))


## Sum the high and low parts separately to preserve the integer threshold even for large values.
static func total_strength(ids: Array, units: Dictionary) -> Array[int]:
	var high := 0
	var low := 0
	for id in ids:
		var strength: int = units[id]["strength"]
		@warning_ignore("integer_division")
		high += strength / STRENGTH_BASE
		low += strength % STRENGTH_BASE
		if low >= STRENGTH_BASE:
			high += 1
			low -= STRENGTH_BASE
	return [high, low]


static func escape_succeeds(party: Array[int], enemy: Array[int], roll: Callable) -> bool:
	# A >= 1.25 E is equivalent to 4 A >= 5 E, including exact equality.
	var party_low := party[1] * 4
	var enemy_low := enemy[1] * 5
	@warning_ignore("integer_division")
	var party_high := party[0] * 4 + party_low / STRENGTH_BASE
	@warning_ignore("integer_division")
	var enemy_high := enemy[0] * 5 + enemy_low / STRENGTH_BASE
	if party_high > enemy_high or (party_high == enemy_high and party_low % STRENGTH_BASE >= enemy_low % STRENGTH_BASE):
		return true
	var party_value := float(party[0]) * float(STRENGTH_BASE) + float(party[1])
	var enemy_value := float(enemy[0]) * float(STRENGTH_BASE) + float(enemy[1])
	return roll.call("escape") < clampf(0.5 * (party_value / enemy_value), 0.05, 0.95)
