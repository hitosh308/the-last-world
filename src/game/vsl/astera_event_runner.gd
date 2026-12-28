extends "res://src/game/vsl/event_runner.gd"
## Align the rescue approach at the same commit that breaks the bridge.

const BRIDGE_EVENT := "vs_s02_bridge"
const BRIDGE_EDGE := Vector2i(26, 12)


func _settle(reply: Dictionary) -> bool:
	if reply.status != "completed":
		return super._settle(reply)

	var before := _host.snapshot()
	var next: Dictionary = reply.candidate
	var location: Dictionary = next.location
	if (before.completed_event_ids.has(BRIDGE_EVENT)
			or not next.completed_event_ids.has(BRIDGE_EVENT)
			or next.scenario_node_id != "vs_s03_bridge_closed"
			or location.map_id != "astera_harbor" or State.location_cell(location) != BRIDGE_EDGE):
		return super._settle(reply)

	var staged := reply.duplicate(true)
	staged.candidate.location.position_cell = [BRIDGE_EDGE.x + 0.5, BRIDGE_EDGE.y + 0.5]
	return super._settle(staged)
