extends RefCounted
## Maps battle presentation IDs to validated artwork. Nothing here feeds back into battle state.

const Resolver := preload("res://src/view/vsl/asset_resolver.gd")
const BACKGROUND_ID := "astera_bg_astella_battle_background"
const KAI := "astera_battle_kai_ready"
const BEAST := "astera_battle_beast_idle"
const LUX := "astera_battle_lux_hover"
const SPRITES := [
	KAI, "astera_battle_kai_lunge", "astera_battle_kai_guard", "astera_battle_kai_deep_cut",
	"astera_battle_kai_recoil", "astera_battle_kai_relax", BEAST, "astera_battle_beast_raise",
	"astera_battle_beast_slam", "astera_battle_beast_swollen", "astera_battle_beast_recoil",
	"astera_battle_beast_open_jaw", "astera_battle_beast_withdraw",
	"astera_battle_cart_intact", "astera_battle_cart_bent",
	LUX, "astera_battle_lux_focus", "astera_battle_lux_breath",
]
const FX := [
	"astera_fx_fx_focus_ring", "astera_fx_fx_target_ring", "astera_fx_fx_cutter_activation",
	"astera_fx_fx_contact_sparks", "astera_fx_fx_metal_impact",
	"astera_fx_fx_lux_projection",
]

const ILLUSTRATED := "astera_battle_illustrated_"
const KAI_POSES := ["kai_ready", "kai_lunge", "kai_guard", "kai_cast", "kai_recoil", "kai_victory", "kai_defeat"]
const LUX_POSES := ["lux_hover", "lux_focus", "lux_breath", "lux_victory", "lux_defeat"]
const BEAST_POSES := [
	"beast_idle", "beast_swollen", "beast_raise", "beast_open_jaw", "beast_recoil", "beast_withdraw", "beast_slam",
]
const ILLUSTRATED_FX := ["fx_slash", "fx_charge", "fx_impact", "fx_claw", "fx_dust", "fx_shield"]

var background: Texture2D
var illustrated := false
var quay_presentation := false
var _art := {}
var _units: Dictionary
var _lynxes: Dictionary


func configure(bundle: Dictionary, units: Dictionary, lynxes: Dictionary,
		background_id: Variant = BACKGROUND_ID, use_quay_presentation := true) -> bool:
	var resolver := Resolver.new(bundle)
	var ground := resolver.resolve(background_id, "battle_background")
	if ground["error"] != null:
		push_error(str(ground["error"]))
		return false
	background = ground["resource"]
	quay_presentation = use_quay_presentation
	_units = units.duplicate()
	_lynxes = lynxes.duplicate()
	var registered: Dictionary = bundle["tables"]["assets"]
	illustrated = quay_presentation and registered.has(ILLUSTRATED + "kai_ready")
	_art.clear()
	var ids: Array = units.values() + lynxes.values()
	if quay_presentation:
		ids += SPRITES + FX
	if illustrated:
		# Retain the established carts, selection rings and registered fallbacks.
		ids = units.values() + lynxes.values() + ["astera_battle_cart_intact", "astera_battle_cart_bent",
			"astera_fx_fx_focus_ring", "astera_fx_fx_target_ring"]
		ids.append_array(_illustration_ids(KAI_POSES + LUX_POSES + BEAST_POSES + ILLUSTRATED_FX))
	elif not quay_presentation:
		# Chapter battles can reuse the approved ally poses with their own backdrop and enemy placements.
		var kai := _illustration_ids(KAI_POSES)
		var lux := _illustration_ids(LUX_POSES)
		if KAI in units.values() and registered.has_all(kai):
			ids.append_array(kai)
		if LUX in lynxes.values() and registered.has_all(lux):
			ids.append_array(lux)
	for id: Variant in ids:
		if id == null or _art.has(id):
			continue
		var is_fx: bool = id in FX or str(id).begins_with(ILLUSTRATED + "fx_")
		var picture := resolver.resolve(id, "effect_texture" if is_fx else "battle_sprite")
		if picture["resource"] == null:
			push_error("Missing Astera battle art: %s" % id)
			return false
		var frames: Array = picture["definition"].get("frames", [])
		var texture: Texture2D = picture["resource"]
		var anchor := Vector2(texture.get_width() * 0.5, texture.get_height())
		if not frames.is_empty() and frames[0].has("anchor_px"):
			var pixels: Array = frames[0]["anchor_px"]
			anchor = Vector2(pixels[0], pixels[1])
		_art[id] = {"texture": texture, "anchor": anchor}
	return true


static func _illustration_ids(roles: Array) -> Array:
	return roles.map(func(role: String) -> String: return ILLUSTRATED + role)


func cover_backdrop() -> bool:
	return background != null and (illustrated or not quay_presentation)


func has_illustrated_party() -> bool:
	return _art.has(ILLUSTRATED + "kai_ready") or _art.has(ILLUSTRATED + "lux_hover")


func icon(id: String) -> Texture2D:
	if has_illustrated_unit(id):
		var role := "beast_idle" if is_beast(id) else "kai_ready"
		return illustration(role)["texture"]
	return _art.get(_units.get(id), {}).get("texture")


func unit_pose(id: String, info: Dictionary, effect: Dictionary, field: Dictionary, result: bool, motion: float) -> Dictionary:
	var base: Variant = _units.get(id)
	if not quay_presentation:
		if has_illustrated_unit(id):
			return illustrated_unit(id, info, effect, field, "", motion)
		return _art.get(base, {})
	var pose: Variant = base
	var move: String = effect.get("motion", "")
	var option: String = effect.get("option_id", "")
	if base == KAI:
		if result:
			pose = "astera_battle_kai_relax"
		elif move == "damage":
			pose = "astera_battle_kai_recoil"
		elif info["guarding"] or option == "guard":
			pose = "astera_battle_kai_guard"
		elif move == "cast" and option.begins_with("art/"):
			pose = "astera_battle_kai_deep_cut"
		elif move == "cast" and option == "attack":
			pose = "astera_battle_kai_lunge"
	elif base == BEAST:
		if info["ko"]:
			pose = "astera_battle_beast_withdraw"
		elif move == "damage":
			pose = "astera_battle_beast_recoil"
		elif move == "cast" and "噛みつき" in effect.get("text", ""):
			pose = "astera_battle_beast_open_jaw"
		elif move == "cast":
			pose = "astera_battle_beast_raise" if motion > 0.30 else "astera_battle_beast_slam"
		elif field.get("state") == "broken":
			pose = "astera_battle_beast_open_jaw"
		elif field.get("state") == "active" and field.get("current", 0) > 0:
			pose = "astera_battle_beast_swollen"
	return _art.get(pose, {})


func lynx_pose(id: String, effect: Dictionary) -> Dictionary:
	var pose: Variant = _lynxes.get(id)
	if not quay_presentation and has_illustrated_lynx(id):
		return illustrated_lynx(id, effect, "")
	if quay_presentation and pose == LUX:
		if (str(effect.get("option_id", "")).begins_with("link_art/")
				or effect.get("option_id") == "art/astera_aimed_cut") and effect.get("motion") == "cast":
			pose = "astera_battle_lux_focus"
		elif effect.get("motion") == "heal":
			pose = "astera_battle_lux_breath"
	return _art.get(pose, {})


func illustration(role: String) -> Dictionary:
	return _art[ILLUSTRATED + role]


func has_illustrated_unit(id: String) -> bool:
	var base: Variant = _units.get(id)
	return ((base == KAI and _art.has(ILLUSTRATED + "kai_ready"))
		or (base == BEAST and _art.has(ILLUSTRATED + "beast_idle")))


func has_illustrated_lynx(id: String) -> bool:
	return _lynxes.get(id) == LUX and _art.has(ILLUSTRATED + "lux_hover")


func illustrated_unit(id: String, unit: Dictionary, effect: Dictionary, field: Dictionary,
		outcome: String, motion: float) -> Dictionary:
	var move: String = effect.get("motion", "")
	var option: String = effect.get("option_id", "")
	if is_beast(id):
		if unit["ko"]:
			# The beast leaves the encounter alive. Only draw it during the retreat beat.
			if move != "damage":
				return {}
			return illustration("beast_recoil" if motion > 0.55 else "beast_withdraw")
		if move == "damage":
			return illustration("beast_recoil")
		if move == "cast":
			if "噛みつき" in effect.get("text", ""):
				return illustration("beast_open_jaw")
			return illustration("beast_raise" if motion > 0.30 else "beast_slam")
		if field.get("state") == "broken":
			return illustration("beast_open_jaw")
		if field.get("state") == "active" and field.get("current", 0) > 0:
			return illustration("beast_swollen")
		return illustration("beast_idle")
	if _units.get(id) != KAI:
		return _art.get(_units.get(id), {})
	if outcome == "victory":
		return illustration("kai_victory")
	if outcome == "defeat" or unit["ko"]:
		return illustration("kai_defeat")
	if move == "damage":
		return illustration("kai_recoil")
	if unit["guarding"] or option == "guard":
		return illustration("kai_guard")
	if move == "cast":
		if option.begins_with("art/") or option.begins_with("link_art/"):
			return illustration("kai_cast" if motion > 0.55 else "kai_lunge")
		if option == "attack":
			return illustration("kai_lunge")
	return illustration("kai_ready")


func illustrated_lynx(id: String, effect: Dictionary, outcome: String) -> Dictionary:
	if not has_illustrated_lynx(id):
		return _art.get(_lynxes.get(id), {})
	if outcome == "victory":
		return illustration("lux_victory")
	if outcome == "defeat":
		return illustration("lux_defeat")
	var option: String = effect.get("option_id", "")
	if (option.begins_with("link_art/") or option == "art/astera_aimed_cut") and effect.get("motion") == "cast":
		return illustration("lux_focus")
	if effect.get("motion") == "heal":
		return illustration("lux_breath")
	return illustration("lux_hover")


func cart(bent: bool) -> Dictionary:
	return _art["astera_battle_cart_bent" if bent else "astera_battle_cart_intact"]


func is_beast(id: String) -> bool:
	return _units.get(id) == BEAST


func fx(role: String) -> Dictionary:
	return _art["astera_fx_" + role]
