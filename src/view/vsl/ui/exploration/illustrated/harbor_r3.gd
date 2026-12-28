extends RefCounted
## R3 illustration assembly for the independent harbor trial.

var _sprite: Callable
var _layers: Dictionary


func _init(create_sprite: Callable, layers: Dictionary) -> void:
	_sprite = create_sprite
	_layers = layers


func place_features(rows: Array) -> void:
	for row: Dictionary in rows:
		var size := Vector2(row["size"][0], row["size"][1]) if row.has("size") else Vector2.ZERO
		var feet := Vector2(row.feet[0], row.feet[1])
		var name: String = row.asset if row.get("base", false) else "r003/" + row.asset
		var sprite: Sprite2D = _sprite.call(name, feet, float(row.get("scale", 1.0)), _layers[row.layer], size)
		sprite.modulate = Color(row.get("shade", "#ffffff"))
		sprite.modulate.a = row.get("alpha", 1.0)
		sprite.flip_h = row.get("flip", false)


func part(asset: String, feet: Vector2, parent: Node2D, factor := 1.0, size := Vector2.ZERO) -> Sprite2D:
	return _sprite.call("r003/" + asset + ".png", feet, factor, parent, size)


func contact(feet: Vector2, strength: float, size: Vector2) -> Sprite2D:
	var shadow := part("shadow/contact_shadow", feet + Vector2(0.09, 0.05), _layers["ground_shadow"], 1.0, size)
	shadow.modulate.a = strength
	return shadow


func shore(west := false) -> void:
	var coast: Node2D = _layers["coast"]
	var water: Node2D = _layers["water_fx"]
	if west:
		# The committed western coast is land through row 15, not the old preview's stepped sea.
		for x: float in [1.80, 3.70, 5.60, 7.50, 9.40]:
			part("structure/quay_south", Vector2(x, 16.82), coast, 1.0, Vector2(199, 96)).modulate = Color("#cfc5ac")
		for x: float in [1.40, 2.90, 4.40, 5.90, 7.40, 8.90, 10.00]:
			part("water/wet_strip_straight", Vector2(x, 16.79), water, 1.0, Vector2(142, 56)).modulate.a = 0.76
	for x: float in [11.10, 13.00, 14.90, 16.80, 18.70, 20.60, 22.50, 23.30]:
		var face := part("structure/quay_south", Vector2(x, 16.82), coast, 1.0, Vector2(199, 96))
		face.modulate = Color("#cfc5ac")
	for y: float in [2.03, 4.01, 5.99, 7.97, 9.95, 11.93, 13.91, 15.89]:
		var face := part("structure/quay_east", Vector2(25.29, y), coast, 1.0, Vector2(96, 195))
		face.modulate = Color("#c0c1a9")
	var curve := part("structure/quay_curve", Vector2(24.72, 16.82), coast, 1.0)
	curve.modulate = Color("#cfc5ac")
	for x: float in [10.85, 12.40, 13.83, 15.38, 16.78, 18.23, 19.75, 21.24, 22.65, 23.97]:
		var strip := part("water/wet_strip_straight", Vector2(x, 16.79), water, 1.0, Vector2(142, 56))
		strip.modulate.a = 0.76
	for y: float in [1.00, 2.67, 4.30, 5.91, 7.59, 9.19, 10.80, 12.41, 14.01, 15.43]:
		var strip := part("water/wet_strip_straight", Vector2(25.53, y), water, 1.0, Vector2(158, 53))
		strip.rotation = PI * 0.5
		strip.modulate.a = 0.64


func masonry() -> void:
	var wall: Node2D = _layers["wall"]
	for range_x: Vector2i in [Vector2i(10, 15), Vector2i(18, 25)]:
		for x in range(range_x.x, range_x.y):
			var tone := Color("#e2ceb4") if x % 3 != 0 else Color("#d7c8b3")
			var front := part("structure/wall_front", Vector2(x + 0.5, 6.22), wall, 1.0, Vector2(101, 152))
			front.modulate = tone
			part("structure/wall_cap", Vector2(x + 0.5, 5.23), wall, 1.0, Vector2(101, 96)).modulate = tone
			if x not in [15, 18]:
				var footing := part("structure/wall_footing", Vector2(x + 0.47, 6.32), wall, 1.0, Vector2(102, 96))
				footing.modulate = Color("#d6c6ab")
	for x: float in [10.69, 11.63, 12.56]:
		part("structure/wall_footing", Vector2(x, 8.83), wall, 1.0, Vector2(99, 98)).modulate = Color("#cbb298")
