extends RefCounted

const MIN_MOVEMENT := 0.01

var _rng := RandomNumberGenerator.new()
var _roll: Callable
var _table: Dictionary
var _distance := 0.0
var _grace := 0.0


func _init(roll: Callable = Callable()) -> void:
	_roll = roll if roll.is_valid() else _rng.randf


func reset(table: Dictionary, grace: float) -> void:
	_table = table
	_distance = 0.0
	_grace = grace


func advance(distance: float) -> String:
	if _table.is_empty() or distance < MIN_MOVEMENT:
		return ""
	var grace_used := minf(_grace, distance)
	_grace -= grace_used
	_distance += distance - grace_used
	var interval: float = _table["interval"]
	var chance: float = _table["chance"]
	while _distance >= interval:
		_distance -= interval
		var roll := float(_roll.call())
		if roll < chance or chance == 1.0:
			var ids: Array = _table["ids"]
			var index := mini(int(float(_roll.call()) * ids.size()), ids.size() - 1)
			_distance = 0.0
			return ids[index]
	return ""
