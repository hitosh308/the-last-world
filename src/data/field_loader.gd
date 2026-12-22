extends RefCounted

const Movement := preload("res://src/domain/movement.gd")
const PATH := "res://data/prototype_field.json"


static func load_field(path: String = PATH) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {"error": "Cannot open %s (%s)." % [path, error_string(FileAccess.get_open_error())]}
	return parse(file.get_as_text())


static func parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"error": "Invalid JSON on line %d: %s" % [json.get_error_line(), json.get_error_message()]}
	if not json.data is Dictionary:
		return {"error": "Field data must be a JSON object."}

	var fields: Dictionary = json.data
	var field_name: Variant = fields.get("field_name")
	var field_description: Variant = fields.get("field_description")
	if not field_name is String or field_name.strip_edges().is_empty():
		return {"error": "field_name must be a non-empty string."}
	if not field_description is String or field_description.strip_edges().is_empty():
		return {"error": "field_description must be a non-empty string."}

	var spawn: Variant = fields.get("spawn")
	if not spawn is Array or spawn.size() != 2:
		return {"error": "spawn must contain two numeric coordinates."}
	if not _finite_number(spawn[0]) or not _finite_number(spawn[1]):
		return {"error": "spawn must contain two finite coordinates."}
	var position := Vector2(float(spawn[0]), float(spawn[1]))
	var area := Movement.PLAYABLE_AREA
	if position != position.clamp(area.position, area.end):
		return {"error": "spawn is outside the playable area."}

	var speed: Variant = fields.get("movement_speed")
	if not _finite_number(speed) or float(speed) <= 0.0:
		return {"error": "movement_speed must be a positive finite number."}

	return {
		"data": {
			"field_name": field_name,
			"field_description": field_description,
			"spawn": position,
			"movement_speed": float(speed),
		}
	}


static func _finite_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))
