extends RefCounted

const Snapshot := preload("res://src/data/save/snapshot.gd")
const SlotStore := preload("res://src/data/save/slot_store.gd")


class BrowserReply extends RefCounted:
	signal completed(payload: Variant)

	func receive(args: Array) -> void:
		completed.emit(args[0] if args.size() == 1 else null)


var _slots: SlotStore


func _init(snapshots: Snapshot, directory: String = SlotStore.ROOT) -> void:
	_slots = SlotStore.new(snapshots, directory)


## Pass the snapshot from a successful capture at a committed gameplay boundary.
func save(slot: String, captured: Dictionary) -> Dictionary:
	if not OS.has_feature("web"):
		return _slots.write_slot(slot, captured)
	if slot not in SlotStore.SLOTS:
		return {"status": "invalid_slot"}

	var snapshot := captured.duplicate(true)
	var previous := await _browser_request("read", slot)
	if previous["status"] != "ok":
		return previous

	var pair: Dictionary = previous["pair"]
	var prepared := _slots.prepare_slot_text(snapshot, pair["primary"], pair["backup"])
	if prepared["status"] != "ready":
		return prepared

	var replacement := {"primary": prepared["primary"], "backup": prepared["backup"]}
	var committed := await _browser_request("commit", slot, pair, replacement)
	if committed["status"] != "ok":
		return committed
	return {"status": "saved", "generation": prepared["generation"]}


## Returns a detached restore candidate for the caller to apply.
func load(slot: String, live_encounter_number: int, to_town: bool = false) -> Dictionary:
	if not OS.has_feature("web"):
		return _slots.load_slot(slot, live_encounter_number, to_town)
	if slot not in SlotStore.SLOTS:
		return {"status": "invalid_slot"}

	var reply := await _browser_request("read", slot)
	if reply["status"] != "ok":
		return reply
	var pair: Dictionary = reply["pair"]
	return _slots.load_slot_text(pair["primary"], pair["backup"], live_encounter_number, to_town)


func _browser_request(action: String, slot: String, expected: Dictionary = {}, replacement: Dictionary = {}) -> Dictionary:
	var bridge := JavaScriptBridge.get_interface("theLastWorldSave")
	if bridge == null or bridge.version != 1:
		return {"status": "save_unavailable", "reason": "missing_web_bridge"}

	var reply := BrowserReply.new()
	var callback := JavaScriptBridge.create_callback(reply.receive)
	bridge.request(action, slot, JSON.stringify(expected), JSON.stringify(replacement), callback)
	var payload: Variant = await reply.completed
	if payload is String:
		var parsed: Variant = JSON.parse_string(payload)
		if parsed is Dictionary and parsed.has("status"):
			return parsed
	return {"status": "save_unavailable", "reason": "invalid_web_reply"}
