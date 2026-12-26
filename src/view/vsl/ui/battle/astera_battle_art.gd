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

var background: Texture2D
var _art := {}
var _units: Dictionary
var _lynxes: Dictionary


func configure(bundle: Dictionary, units: Dictionary, lynxes: Dictionary) -> bool:
	var resolver := Resolver.new(bundle)
	var ground := resolver.resolve(BACKGROUND_ID, "battle_background")
	if ground["error"] != null:
		push_error(str(ground["error"]))
		return false
	background = ground["resource"]
	_units = units.duplicate()
	_lynxes = lynxes.duplicate()
	for id: Variant in (SPRITES + units.values() + lynxes.values() + FX):
		if _art.has(id):
			continue
		var picture := resolver.resolve(id, "effect_texture" if id in FX else "battle_sprite")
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


func icon(id: String) -> Texture2D:
	return _art.get(_units.get(id), {}).get("texture")


func unit_pose(id: String, info: Dictionary, effect: Dictionary, field: Dictionary, result: bool, motion: float) -> Dictionary:
	var base: Variant = _units.get(id)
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
	if pose == LUX:
		if (str(effect.get("option_id", "")).begins_with("link_art/")
				or effect.get("option_id") == "art/astera_aimed_cut") and effect.get("motion") == "cast":
			pose = "astera_battle_lux_focus"
		elif effect.get("motion") == "heal":
			pose = "astera_battle_lux_breath"
	return _art.get(pose, {})


func cart(bent: bool) -> Dictionary:
	return _art["astera_battle_cart_bent" if bent else "astera_battle_cart_intact"]


func is_beast(id: String) -> bool:
	return _units.get(id) == BEAST


func fx(role: String) -> Dictionary:
	return _art["astera_fx_" + role]
