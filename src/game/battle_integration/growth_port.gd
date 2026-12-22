extends RefCounted

var view_id: String
var _host: WeakRef


func _init(host: Node, id: String) -> void:
	_host = weakref(host)
	view_id = id


func get_view() -> Dictionary:
	var host: Node = _host.get_ref()
	return {} if host == null else host._growth_view(self)


func submit(command: Dictionary) -> Dictionary:
	var host: Node = _host.get_ref()
	if host == null:
		return {"ok": false, "view": {}, "error": {
			"code": "stale_view", "message": "The exploration session has closed.", "path": "view_id"}}
	return host._submit_growth(self, command)
