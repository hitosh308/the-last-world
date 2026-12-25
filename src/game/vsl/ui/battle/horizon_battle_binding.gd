extends RefCounted
## Install the HORIZON view before mounting the exact screen registered by BattlePort.

const View := preload("res://src/view/vsl/ui/battle/horizon_battle_view.gd")
const Controller := preload("res://src/game/battle/battle.gd")
const BattleAttempt := preload("res://src/game/battle_integration/battle_attempt.gd")


static func install(request: Dictionary, attempt: Dictionary, catalogs: Dictionary,
		cancel_battle: Callable) -> bool:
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
	if not view.bind_result(request, screen, read, catalogs, cancel_battle):
		view.free()
		return false
	screen.remove_child(original)
	original.free()
	view.name = "View"
	screen.add_child(view)
	view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.design_enabled = true
	screen.battle_fx_enabled = true
	return true
