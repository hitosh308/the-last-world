extends RefCounted

const World := preload("res://src/data/exploration_loader.gd")
const State := preload("res://src/domain/exploration_state.gd")
const BattleCatalog := preload("res://src/data/battle/battle_catalog.gd")
const Party := preload("res://src/game/battle_integration/party.gd")
const LynxParty := preload("res://src/game/battle_integration/lynx_party.gd")
const Domain := preload("res://src/domain/lynx/growth_domain.gd")
const Snapshot := preload("res://src/data/save/snapshot.gd")

var world: Dictionary
var battle: Dictionary
var growth_catalog: Dictionary
var initial_growth: Dictionary
var snapshots: Snapshot
var error: Variant


func _init() -> void:
	var loaded := World.load_world()
	error = loaded.get("error")
	if error != null:
		return
	world = loaded["data"]
	loaded = BattleCatalog.load_catalog()
	error = loaded["error"]
	if error != null:
		return
	battle = loaded["catalog"]
	loaded = LynxParty.load_trial(Party.initial(battle), battle, Domain, true)
	error = loaded["error"]
	if error != null:
		return
	growth_catalog = loaded["growth"]
	initial_growth = loaded["state"]
	snapshots = Snapshot.new(world, growth_catalog, battle)


func state_in_mine() -> State:
	var state := State.new(world)
	state.visit("reedmarch", "road")
	state.open_chest("roadside_chest")
	state.visit("hollow_mine", "landing")
	return state


func make(which: int) -> Dictionary:
	var growth := initial_growth.duplicate(true)
	var rowan: Dictionary = growth["members"]["p_rowan"]
	rowan["hp"] = 2
	rowan["ap"] = 1
	rowan["exp"] = 40 * which
	rowan["equipment_slots"]["weapon"] = "starter_reed_blade" if which == 2 else null
	growth["members"]["p_mira"]["hp"] = 0
	growth["members"]["p_mira"]["ap"] = 0
	growth["owned_lynxes"][growth["links"]["p_rowan"]]["learning"] = 2 * which
	return snapshots.capture(state_in_mine(), growth,
		"investigating" if which == 1 else "defeated", which * 17)
