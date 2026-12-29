extends RefCounted
## Install the HORIZON view before mounting the exact screen registered by BattlePort.

const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const Controller := preload("res://src/game/battle/battle.gd")
const AsteraArt := preload("res://src/view/vsl/ui/battle/astera_battle_art.gd")
const Observer := preload("res://src/game/vsl/ui/battle/astera_action_observer.gd")
const BattleAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")
const CHAPTER_MAPS := ["eden_observatory", "eden_waterworks", "novapolis_clinic", "novapolis_seawall"]


static func install(request: Dictionary, attempt: Dictionary, catalogs: Dictionary,
		cancel_battle: Callable, bundle := {}, growth := {}, pad_controls := false) -> bool:
	var screen: Variant = attempt.get("scene")
	var read: Variant = attempt.get("get_result_view")
	var battle: Variant = attempt.get("battle")
	if not screen is Controller or not is_instance_valid(screen) or screen.is_inside_tree() \
			or screen.is_queued_for_deletion() or not read is Callable or not read.is_valid() \
			or not cancel_battle.is_valid():
		return false
	if not battle is BattleAttempt or battle.scene != screen or request.get("battle_id") != battle.start["battle_id"] \
			or request.get("attempt") != battle.start["attempt"]:
		return false
	var original: Node = screen.get_node_or_null("View")
	if original == null or original is View or not screen.has_node("PlaybackTimer"):
		return false
	var view := View.new()
	view.set_pad_controls(pad_controls)
	if not view.bind_result(request, screen, read, catalogs, cancel_battle):
		view.free()
		return false
	var formation: Dictionary = catalogs.get("battle", {}).get("formations", {}).get(battle.start.get("formation_id"), {})
	view.astera_guide_enabled = (request.get("kind") == "fixed" and request.get("encounter_id") == "astera_black_beast"
		or formation.has("linked_part"))
	var encounter: Dictionary = bundle.get("tables", {}).get("encounters", {}).get(request.get("encounter_id"), {})
	var background: Variant = encounter.get("background_asset_id")
	var quay: bool = request.get("encounter_id") == "astera_black_beast" and background == AsteraArt.BACKGROUND_ID
	var chapter: bool = request.get("origin", {}).get("map_id") in CHAPTER_MAPS
	if quay or chapter:
		var art := _astera_art(bundle, battle, growth, background, quay)
		if art == null:
			view.free()
			return false
		view.astera_art = art
		if quay:
			var observer := Observer.new(battle.session)
			if screen.bind_session(observer) != null:
				view.free()
				return false
			view.confirmed_cast = observer.take_cast
	screen.remove_child(original)
	original.free()
	view.name = "View"
	screen.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.design_enabled = true
	screen.battle_fx_enabled = true
	return true

static func _astera_art(bundle: Dictionary, battle: BattleAttempt, growth: Dictionary,
		background: Variant, quay: bool) -> AsteraArt:
	var tables: Dictionary = bundle["tables"]
	var characters := {}
	var enemies := {}
	var species := {}
	for entry: Dictionary in tables["characters"].values():
		characters[entry["battle_character_id"]] = entry.get("battle_sprite_asset_id")
	for entry: Dictionary in tables["enemies"].values():
		enemies[entry["battle_enemy_id"]] = entry.get("battle_sprite_asset_id")
	for entry: Dictionary in tables["lynxes"].values():
		species[entry["species_id"]] = entry.get("battle_sprite_asset_id")
	var units := {}
	var lynxes := {}
	for member: Dictionary in battle.start["party"]:
		var id: String = member["unit_id"]
		units[id] = characters.get(member["character_id"])
		var lynx: Variant = member.get("lynx_id")
		if lynx != null:
			var owned: Dictionary = growth.get("owned_lynxes", {}).get(lynx, {})
			lynxes[id] = species.get(owned.get("species_id"))
	var formation: Dictionary = bundle["catalogs"]["battle"]["formations"][battle.start["formation_id"]]
	for enemy: Dictionary in formation["enemy_slots"]:
		units[enemy["unit_id"]] = enemies.get(enemy["enemy_id"])
	var art := AsteraArt.new()
	return art if art.configure(bundle, units, lynxes, background, quay) else null
