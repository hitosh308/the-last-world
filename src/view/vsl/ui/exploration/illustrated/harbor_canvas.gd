extends Node2D
## Draws a harbor catalog against a read-only world projection.

const Harbor := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_state.gd")
const HarborFinish := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_finish.gd")
const R3Art := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_r3.gd")
const Details := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_details.gd")
const SeaShader := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_water.gdshader")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const CLOSED_HATCH := "res://assets/vsl/astera/object/event_hatch_closed.png"
const CARGO_CART := "res://assets/vsl/astera/object/cargo_cart.png"
const TIPPED_CART := "res://assets/vsl/astera/event/cart_tipped.png"
const RUBBLE := "res://assets/vsl/astera/event/rubble.png"
const CELL := Harbor.CELL
const IMAGE_SCALE := 0.25
const PHASE_DISTANCE := 0.5
const CREW_PATROLS := [
	Rect2(22.45, 3.56, 0.78, 0.79),
	Rect2(21.13, 14.10, 1.22, 0.70),
]
const TRACKED_ROLES := {
	"R1_lighthouse_20_2": "lighthouse", "R1_hatch_19_2": "hatch",
	"R1_lever_19_3": "white_lever", "R1_terminal_21_4": "keeper_terminal",
}

class Walker:
	var sprite: Sprite2D
	var shadow: Sprite2D
	var feet: Vector2
	var facing := "south"
	var phase := 0
	var distance := 0.0
	var spec: Dictionary

var polished := true
var use_delta := true
var _r3: R3Art
var _window_emission: Sprite2D
var _bridge_deck: Node2D
var _return_approach: Node2D
var _rubble: Sprite2D
var _foam_phase := -1
var rgba_bytes := 0
var visual_feet := Harbor.START
var _model: Harbor
var _index: Dictionary
var _catalog: Catalog
var _finish: HarborFinish
var _lid: Node2D
var _textures: Dictionary[String, Texture2D] = {}
var _props: Dictionary[String, Sprite2D] = {}
var _layers: Dictionary[String, Node2D] = {}
var _foam: Array[Sprite2D] = []
var _foam_frames: Array[Texture2D] = []
var _actor: Walker
var _lux: Walker
var _crew: Array[Walker] = []
var _actor_specs: Dictionary
var _sea := ShaderMaterial.new()
var _phase := 0.0
var _trail: Array[Vector2] = []
var _stair_signal: Node2D
var _target_marks: Node2D
var _glows: Array[Sprite2D] = []
var _marked_target := ""
var _canvas_transform := Transform2D.IDENTITY


func setup(model: Harbor, catalog: Catalog) -> bool:
	_model = model
	_catalog = catalog
	_index = catalog.entries
	var layout := catalog.layout
	var animation := catalog.animation
	if _index.is_empty() or layout.is_empty() or animation.is_empty():
		return false
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	if model.trial:
		_actor_specs = animation["characters"]
	_create_layer("back", -5)
	_create_layer("ground_shadow", -4)
	_create_layer("coast", -3)
	_create_layer("wall", -2)
	_create_layer("depth", 0, true)
	_create_layer("water_fx", -1)
	_create_layer("lighting", 1)
	_create_layer("markers", 2)
	if use_delta:
		_create_layer("floor_detail", -5)
		# Render floor decals behind the base scene's backdrops on the shared z plane.
		move_child(_layers["floor_detail"], 0)
		_r3 = R3Art.new(_sprite, _layers)
	var tiles: Array = layout["tiles"]
	if polished:
		_finish = HarborFinish.new()
		tiles = _finish.prepare(model, tiles, _index, use_delta)
		if tiles.is_empty():
			return false
	_terrain(tiles)
	for name: String in animation["water"]["frames"]:
		_foam_frames.append(_texture(name))
	for row: Dictionary in layout["placements"]:
		if _finish == null or not _finish.skip_preview(row):
			if not use_delta or not _replaced_preview(row):
				_place_preview(row)
	if _finish == null:
		_place_tied_to_map()
	else:
		_place_finished_harbor()
	if model.trial:
		_actor = _walker("kai", Harbor.START, 1.0)
		_lux = _walker("lux", Harbor.START + Vector2(0.85, 0.26), 0.9)
		for patrol: Rect2 in CREW_PATROLS:
			_crew.append(_walker("npc", patrol.position, 0.84))
		_target_marks = _layers["markers"]
		_target_marks.draw.connect(_draw_interaction_marks)
	if _finish == null:
		_stair_signal = Node2D.new()
		_props["stair_rail"].add_child(_stair_signal)
		_stair_signal.draw.connect(_draw_barrier_marker)
	else:
		_detail(Details.Kind.STAIR_SIGNAL, _props["stair_rail"], Vector2.ZERO).scale = Vector2.ONE / _props["stair_rail"].scale
	_add_lights()
	refresh()
	animate(0.0, 0.0, true, true)
	return true


func _create_layer(id: String, order: int, depth := false) -> void:
	var node := Node2D.new()
	node.name = id.capitalize().replace(" ", "")
	node.z_index = order
	node.y_sort_enabled = depth
	add_child(node)
	_layers[id] = node


func _terrain(rows: Array) -> void:
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(96, 96)
	var land := TileMapLayer.new()
	var sea := TileMapLayer.new()
	_sea.shader = SeaShader
	_sea.set_shader_parameter("polished", polished)
	sea.material = _sea
	sea.self_modulate = Color(0.86, 0.92, 0.94)
	for layer: TileMapLayer in [sea, land]:
		layer.tile_set = tile_set
		layer.scale = Vector2.ONE * IMAGE_SCALE
		layer.z_index = -6
		add_child(layer)
	var source_ids := {}
	for tile: Dictionary in rows:
		var name: String = tile["asset"]
		if not source_ids.has(name):
			var source := TileSetAtlasSource.new()
			source.texture = _texture(name)
			source.texture_region_size = tile_set.tile_size
			var columns := source.texture.get_width() / 96.0
			var lines := source.texture.get_height() / 96.0
			for y in int(lines):
				for x in int(columns):
					source.create_tile(Vector2i(x, y))
			source_ids[name] = tile_set.add_source(source)
		var region: Variant = tile["region_px"]
		var uv := Vector2i(int(region[0]) / 96, int(region[1]) / 96) if region != null else Vector2i.ZERO
		var layer := sea if tile["surface"] == "water" else land
		layer.set_cell(Vector2i(int(tile["x"]), int(tile["y"])), source_ids[name], uv)


func _place_preview(row: Dictionary) -> void:
	var role: String = row["role"]
	var layer: String = row["layer"]
	if layer == "person" or role == "R1_hatch_19_2":
		return
	var feet := _point(row["anchor_cell"])
	var factor: float = row["scale"]
	var name: String = row["asset"]
	var id: String = TRACKED_ROLES.get(role, "")
	if not _model.trial and name == "structure/bakery.png":
		feet = _map_feet("bakery")
	if id in Harbor.TARGETS:
		feet = _map_feet(id) # Keep the equipment and its prompt at the actual interact cell.
	elif layer == "rail" and feet.y > 15.0:
		feet.y = 16.02 # Keep the southern rails at the edge of the walkable quay.
	var visual_size := _point(row["visual_size_px"]) if row["visual_size_px"] != null else Vector2.ZERO
	match name:
		"structure/retaining_wall.png":
			visual_size = Vector2(412, 288)
		"structure/quay_side_vertical.png":
			visual_size.y += 12
		"structure/quay_face_white.png":
			visual_size.x += 12
	if layer == "water_fx":
		_add_foam(feet, factor, deg_to_rad(float(row["rotation_deg"])))
		return
	var parent := _layers["depth"] if layer in ["object", "rail"] else _layers[layer]
	var sprite := _sprite(name, feet, factor, parent, visual_size)
	if row["shadow"]:
		_shadow(feet, factor * 1.1, "soft")
	if not id.is_empty():
		_props[id] = sprite


func _place_tied_to_map() -> void:
	for id: String in ["quay_crates", "mooring_post", "south_bollard"]:
		var feet := _map_feet(id)
		_props[id] = _sprite("foreground/mooring_crate.png", feet, 0.73, _layers["depth"])
		_shadow(feet, 0.84, "medium")
	var cart_feet := _map_feet("cargo_cart")
	var cart := Sprite2D.new()
	cart.centered = false
	cart.texture = load(CARGO_CART) as Texture2D
	cart.offset = Vector2(-24, -47)
	cart.position = cart_feet * CELL
	cart.scale = Vector2.ONE * 0.83
	_layers["depth"].add_child(cart)
	_shadow(cart_feet, 0.74, "soft")
	var hatch := _map_feet("hatch")
	_props["hatch"] = _sprite("equipment/hatch_open.png", hatch, 0.68, _layers["depth"])
	var barrier_feet := Vector2(17.0, _map_feet("stair_rail").y)
	_props["stair_rail"] = _sprite("foreground/rail_horizontal.png", barrier_feet, 1.0, _layers["depth"])
	# The gap in the existing approach remains blocked. Add a visible stop at the end of its deck.
	var bridge := _map_feet("bridge_gate")
	_props["bridge_gate"] = _sprite("foreground/rail_vertical.png",
		Vector2(bridge.x - 0.35, bridge.y + 0.15), 0.85, _layers["depth"])
	for y: float in [2.1, 4.3, 6.5, 8.7, 10.8, 14.2, 15.4]:
		_add_foam(Vector2(25.53, y), 0.86, PI * 0.5)


func _place_finished_harbor() -> void:
	for row: Dictionary in _finish.features:
		var sprite := _sprite(row.asset, _point(row.feet), float(row.get("scale", 1.0)), _layers[row.layer],
			_point(row["size"]) if row.has("size") else Vector2.ZERO)
		if row.has("shade"):
			sprite.modulate = Color(row.shade)
	if use_delta:
		_r3.masonry()
		_r3.place_features(_finish.r3_features)
	else:
		_detail(Details.Kind.SERVICES, _layers["ground_shadow"], Vector2.ZERO)
	var equipment_assets := {"lighthouse": "structure/lighthouse.png", "hatch": "equipment/hatch_open.png",
		"white_lever": "equipment/white_lever.png", "keeper_terminal": "equipment/terminal.png"}
	for id: String in equipment_assets:
		var row: Dictionary = _finish.spec.equipment[id]
		var feet := _point(row.draw_feet)
		if use_delta and id == "lighthouse":
			_place_lighthouse(feet)
			continue
		_props[id] = _sprite(equipment_assets[id], feet, float(row.get("scale", 0.49)), _layers["depth"])
		if id == "lighthouse":
			_props[id].scale.y *= 1.30
		if id == "hatch":
			_lid = _r3.part("equipment/hatch_closed", feet, _layers["depth"], 0.94) if use_delta \
				else _detail(Details.Kind.HATCH, _layers["depth"], feet)
		elif use_delta:
			_r3.contact(feet, 0.85, Vector2(140, 56))
		else:
			var shadow := _shadow(feet + Vector2(0.14, 0.07), 0.66, "medium")
			shadow.scale.y *= 0.62
	# Use the crate and mooring post separately. Their footpoints remain on the existing obstacles.
	_props["quay_crates"] = _cargo_stack(_map_feet("quay_crates"), 0.96)
	for id: String in ["mooring_post", "south_bollard"]:
		_fitting(Rect2(28, 0, 56, 96), _map_feet(id), 0.94)
	var cart_feet := _map_feet("cargo_cart")
	if use_delta:
		cart_feet.y += 0.31
		var cart := _r3.part("foreground/handcart", cart_feet, _layers["depth"], 0.81)
		var cargo_scale := cart.scale.x
		_r3.part("foreground/cart_cargo", Vector2(-0.27, -0.56) / cargo_scale, cart, 0.60 / cargo_scale)
		var shadow := _r3.contact(cart_feet, 0.95, Vector2(252, 76))
		if not _model.trial:
			_props["cargo_cart"] = cart
			_props["cargo_cart_shadow"] = shadow
			var tipped := Sprite2D.new()
			tipped.centered = false
			tipped.texture = load(TIPPED_CART) as Texture2D
			tipped.offset = Vector2(-24, -47)
			tipped.position = _map_feet("cargo_cart") * CELL
			tipped.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			_layers["depth"].add_child(tipped)
			_props["cargo_cart_tipped"] = tipped
	else:
		_shadow(cart_feet + Vector2(0.13, 0.03), 0.68, "medium")
		_detail(Details.Kind.CART, _layers["depth"], cart_feet)
		_fitting(Rect2(86, 0, 78, 96), cart_feet + Vector2(0.0, -0.03), 0.93).offset.y -= 9
	_detail(Details.Kind.QUAY, _layers["wall"], Vector2.ZERO)
	for x: float in [14.85, 16.65, 18.45, 20.25, 22.05, 23.85]:
		var slope_shadow := _shadow(Vector2(x + 0.22, 1.53), 1.0, "strong")
		slope_shadow.scale *= Vector2(1.4, 0.49)
	for x: float in [20.15, 22.53, 24.05]:
		_sprite("foreground/rail_horizontal.png", Vector2(x, 5.08), 0.83, _layers["depth"])
	# The closed row has a separate stop on each approach to the stairs.
	_props["stair_rail"] = _sprite("foreground/rail_horizontal.png", Vector2(17.0, 5.03), 1.02, _layers["depth"])
	var lower_stop := _sprite("foreground/rail_horizontal.png", Vector2(17.0, 5.97), 1.02, _layers["depth"])
	lower_stop.scale.y *= 0.83
	lower_stop.modulate = Color("#d0c1ae")
	_props["stair_rail_lower"] = lower_stop
	_detail(Details.Kind.STAIR_SIGNAL, lower_stop, Vector2.ZERO).scale = Vector2.ONE / lower_stop.scale
	var approach := _map_feet("bridge_gate")
	if use_delta:
		var stop := Vector2(approach.x - 0.42, approach.y + 0.26)
		_props["bridge_gate"] = _r3.part("foreground/bridge_barrier_closed", stop, _layers["depth"], 0.96)
		var shadow := _r3.contact(stop, 0.74, Vector2(158, 53))
		if not _model.trial:
			_props["bridge_gate_shadow"] = shadow
			_place_bridge_deck()
			_place_return_route()
	else:
		_props["bridge_gate"] = _sprite("foreground/rail_vertical.png", Vector2(approach.x - 0.5, approach.y + 0.48),
			0.55, _layers["depth"])
		_cargo_stack(Vector2(24.56, 11.67), 0.75)
		_fitting(Rect2(28, 0, 56, 96), Vector2(24.54, 13.56), 0.92)
	_place_quay_edges()


func _place_bridge_deck() -> void:
	_bridge_deck = Node2D.new()
	_bridge_deck.name = "BridgeDeck"
	# Draw over the shoreline and its foam. The projected broken edge and child are
	# composited by WorldCanvas above this illustration.
	add_child(_bridge_deck)
	var wood := _texture("terrain/macro_wood_plank.png")
	for cell: Vector2i in Harbor.BRIDGE_APPROACH:
		_pave_cell(_bridge_deck, wood, cell)
	for y: float in [12.13, 12.98]:
		_sprite("foreground/rail_horizontal.png", Vector2(26.0, y), 0.96, _bridge_deck)


func _place_return_route() -> void:
	_return_approach = Node2D.new()
	_return_approach.name = "ReturnDoorPaving"
	_layers["floor_detail"].add_child(_return_approach)
	var landing := _texture("terrain/macro_stone_landing.png")
	var gate: Array = _model.frame["placements"]["upper_alley_door"]["cell"]
	var entry := Vector2i(int(gate[0]), int(gate[1]))
	for offset in range(3):
		var slab := _pave_cell(_return_approach, landing, entry + Vector2i.DOWN * offset)
		slab.modulate = Color(0.96, 0.93, 0.88, 0.56)

	_rubble = Sprite2D.new()
	_rubble.centered = false
	_rubble.texture = load(RUBBLE) as Texture2D
	_rubble.offset = Vector2(-36, -47)
	_rubble.position = (_map_feet("rubble") + Vector2(0.0, 0.25)) * CELL
	# Fit the visible stones inside their single blocked cell, clear of both detours.
	_rubble.scale = Vector2.ONE * 0.40
	_rubble.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_layers["depth"].add_child(_rubble)


func _pave_cell(parent: Node2D, texture: Texture2D, cell: Vector2i) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.centered = false
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	sprite.region_rect = Rect2(posmod(cell.x, 2) * 96, posmod(cell.y, 2) * 96, 96, 96)
	sprite.position = Vector2(cell) * CELL
	sprite.scale = Vector2.ONE * IMAGE_SCALE
	parent.add_child(sprite)
	return sprite


func _place_lighthouse(feet: Vector2) -> void:
	# Keep the tower, glass and podium in the same Y-sort group as the blocked support.
	var podium := _r3.part("structure/lighthouse_podium", feet, _layers["depth"])
	_props["lighthouse"] = podium
	var pivot := Vector2(0.0, -1.24)
	_r3.part("structure/lighthouse_tower_body", pivot, podium, 2.51)
	_r3.part("lighting/lighthouse_window_off", pivot, podium, 2.51)
	_window_emission = _r3.part("lighting/lighthouse_window_emission", pivot, podium, 2.51)
	_r3.contact(feet, 0.96, Vector2(214, 68))


func _replaced_preview(row: Dictionary) -> bool:
	var feet := _point(row.anchor_cell)
	return feet.x >= 9.5 and ((row.asset == "structure/retaining_wall_cont.png")
		or (row.asset == "shadow/strong.png" and feet.y > 5.0 and feet.y < 7.0)
		or row.role == "outer_breakwater_context"
		or (row.asset == "decoration/bush.png" and feet.y > 5.3 and feet.y < 7.4))


func _place_quay_edges() -> void:
	if use_delta:
		_r3.shore(not _model.trial)
	else:
		# Horizontal stones start just inside the logical wet edge. Shadow and foam continue seaward.
		for x: float in [11.65, 15.15, 18.65, 22.15]:
			var wall := _sprite("structure/quay_face_white.png", Vector2(x, HarborFinish.SOUTH_EDGE + 0.70),
				1.0, _layers["coast"], Vector2(360, 90))
			wall.modulate = Color("#cec3a9")
		for y: float in [2.85, 5.44, 8.03, 10.62, 13.21, 15.80]:
			var wall := _sprite("structure/quay_side_vertical.png", Vector2(HarborFinish.QUAY_EDGE + 0.30, y),
				1.0, _layers["coast"], Vector2(92, 267))
			wall.modulate = Color("#c1c5ab")
	for y: float in [2.55, 4.16, 5.78, 7.40, 9.02, 10.64, 12.05, 13.84, 15.40]:
		if not use_delta or y != 12.05:
			_sprite("foreground/rail_vertical.png", Vector2(HarborFinish.QUAY_EDGE - 0.03, y), 0.90, _layers["depth"])
	for x: float in [10.82, 12.54, 14.26, 16.0, 17.72, 19.44, 21.16, 22.88, 24.17]:
		_sprite("foreground/rail_horizontal.png", Vector2(x, HarborFinish.SOUTH_EDGE + 0.03),
			0.95 if x < 24.0 else 0.64, _layers["depth"])
	for x: float in [11.1, 12.5, 14.1, 15.7, 17.5, 18.8, 20.4, 21.9, 23.6, 24.61]:
		_add_foam(Vector2(x, HarborFinish.SOUTH_EDGE + 1.03), 1.09, 0.0)
	for y: float in [1.8, 3.3, 4.9, 6.5, 8.2, 9.9, 11.63, 13.45, 14.89, 15.92]:
		_add_foam(Vector2(HarborFinish.QUAY_EDGE + 0.46, y), 0.85, PI * 0.5)


func _cargo_stack(feet: Vector2, factor: float) -> Sprite2D:
	_shadow(feet + Vector2(0.11, 0.07), factor * 0.74, "medium")
	return _fitting(Rect2(86, 0, 78, 96), feet, factor)


func _fitting(region: Rect2, feet: Vector2, factor: float) -> Sprite2D:
	var sprite := _sprite("foreground/mooring_crate.png", feet, factor, _layers["depth"])
	sprite.region_enabled = true
	sprite.region_filter_clip_enabled = true
	sprite.region_rect = region
	sprite.offset = Vector2(-region.size.x * 0.5, -91)
	return sprite


func _detail(kind: Details.Kind, parent: Node2D, feet: Vector2) -> Node2D:
	var detail := Details.new()
	detail.kind = kind
	detail.position = feet * CELL
	parent.add_child(detail)
	return detail


func _add_foam(feet: Vector2, factor: float, angle: float) -> void:
	var sprite := _sprite("water/foam_0.png", feet, factor, _layers["water_fx"])
	sprite.rotation = angle
	if polished:
		# Some phases contain shore fragments above the wave band. Keep the shared foam anchor.
		sprite.region_enabled = true
		sprite.region_filter_clip_enabled = true
		sprite.region_rect = Rect2(0, 55, 192, 41)
		sprite.offset.y += 55
	sprite.modulate.a = 0.82
	_foam.append(sprite)


func _add_lights() -> void:
	var tower := _props["lighthouse"].position / CELL
	var tower_lamp := Vector2(0.02, -1.48) if polished else Vector2(0.02, -1.68)
	if use_delta:
		tower_lamp = Vector2(0.01, -1.15)
	var lantern := _sprite("lighting/amber_glow.png", tower + tower_lamp,
		0.48 if use_delta else (0.92 if polished else 1.5), _layers["lighting"])
	if polished:
		lantern.offset.y = -96.0
	_glows.append(lantern)
	for id: String in ["guide_inner", "guide_middle", "guide_outer"]:
		var feet := _map_feet(id)
		_sprite("equipment/lantern.png", feet, 0.30, _layers["water_fx"])
		var glow_height := -0.13 if polished else 0.21
		var lamp := _sprite("lighting/amber_glow.png", feet + Vector2(0.0, glow_height), 0.43,
			_layers["lighting"])
		if polished:
			lamp.offset.y = -96.0
		_glows.append(lamp)


func _sprite(name: String, feet: Vector2, factor: float, parent: Node2D,
		draw_size := Vector2.ZERO) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = _texture(name)
	sprite.centered = false
	sprite.offset = -_point(_index[name]["anchor_px"])
	sprite.position = feet * CELL
	sprite.scale = Vector2.ONE * IMAGE_SCALE * factor
	if draw_size != Vector2.ZERO:
		sprite.scale *= draw_size / sprite.texture.get_size()
	parent.add_child(sprite)
	return sprite


func _texture(name: String) -> Texture2D:
	if not _textures.has(name):
		var texture := _catalog.texture(name)
		_textures[name] = texture
		rgba_bytes += texture.get_width() * texture.get_height() * 4
	return _textures[name]


func _shadow(feet: Vector2, factor: float, tone: String) -> Sprite2D:
	return _sprite("shadow/%s.png" % tone, feet, factor, _layers["ground_shadow"])


func _walker(id: String, feet: Vector2, factor: float) -> Walker:
	var walker := Walker.new()
	walker.spec = _actor_specs[id]
	walker.feet = feet
	walker.sprite = _sprite(walker.spec["sheet"], feet, factor, _layers["depth"])
	walker.sprite.region_enabled = true
	walker.sprite.region_filter_clip_enabled = true
	# Lux's transparent margin encodes the 29px float. Its shadow uses the ground anchor.
	walker.shadow = _shadow(feet, 0.43 if id == "lux" else 0.56, "medium" if id == "kai" else "soft")
	_draw_walker(walker)
	return walker


func refresh() -> void:
	if _bridge_deck != null:
		_bridge_deck.visible = _model.bridge_deck_visible()
		_props["bridge_gate"].visible = not _bridge_deck.visible
		_props["bridge_gate_shadow"].visible = not _bridge_deck.visible
		var cart: Dictionary = _model.frame["placements"]["cargo_cart"]
		var upright: bool = cart.asset_id == "astera_object_cargo_cart"
		_props["cargo_cart"].visible = cart.enabled and upright
		_props["cargo_cart_shadow"].visible = cart.enabled and upright
		_props["cargo_cart_tipped"].visible = cart.enabled and not upright
		var placements: Dictionary = _model.frame["placements"]
		_rubble.visible = placements["rubble"]["enabled"]
		_return_approach.visible = (_rubble.visible and placements["upper_alley"]["enabled"]
			and placements["upper_alley_door"]["enabled"])
	var hatch := _props["hatch"]
	var opened: bool = _model.frame["placements"]["hatch"]["asset_id"] == "astera_event_hatch_open"
	if polished:
		hatch.visible = opened
		_lid.visible = not opened
	else:
		hatch.texture = _texture("equipment/hatch_open.png") if opened else load(CLOSED_HATCH) as Texture2D
		hatch.offset = Vector2(-96, -187) if opened else Vector2(-24, -47)
		hatch.scale = Vector2.ONE * (0.17 if opened else 0.68)
		hatch.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_props["stair_rail"].visible = _model.frame["placements"]["stair_rail"]["enabled"]
	if polished:
		_props["stair_rail_lower"].visible = _props["stair_rail"].visible
	if _window_emission != null:
		_window_emission.visible = _model.guidance
	for light in _glows:
		light.visible = _model.guidance
	if _model.trial:
		_marked_target = _model.nearby()
		_target_marks.queue_redraw()


func animate(delta: float, travelled: float, freeze: bool, snap := false) -> void:
	if not freeze and not snap:
		_phase = fmod(_phase + delta, 1200.0)
	var phase := 1.25 if freeze else _phase
	_sea.set_shader_parameter("phase", phase)
	var smooth := 1.0 if snap else 1.0 - exp(-delta * 28.0)
	visual_feet = visual_feet.lerp(_model.feet, smooth)
	if _model.trial:
		_move_walker(_actor, visual_feet, _model.facing, travelled, false, phase)
		_move_lux(delta, phase, snap)
	for index in _crew.size():
		var crew := _crew[index]
		var route: Rect2 = CREW_PATROLS[index]
		var next := _patrol_point(route, phase * 1.3 + index * 1.1)
		var step := next - crew.feet
		if _model.walkable(Vector2i(next.floor())):
			var facing := crew.facing if step.is_zero_approx() else _direction(step)
			_move_walker(crew, next, facing, step.length(), true, phase)
	var foam_phase := int(phase * 5.0) % _foam_frames.size()
	if foam_phase != _foam_phase:
		_foam_phase = foam_phase
		for index in _foam.size():
			_foam[index].texture = _foam_frames[(foam_phase + index) % _foam_frames.size()]
	for light in _glows:
		light.modulate.a = 0.78 + 0.15 * sin(phase * 2.2)
	var target := _model.nearby()
	if _model.trial and target != _marked_target:
		_marked_target = target
		_target_marks.queue_redraw()


func _move_lux(delta: float, phase: float, snap: bool) -> void:
	if snap:
		_trail.assign([_model.feet + Vector2(0.86, 0.26), _model.feet])
		_lux.feet = _trail.front()
	if _trail.back().distance_to(_model.feet) >= 0.055:
		_trail.append(_model.feet)
	while _trail.size() > 13:
		_trail.pop_front()
	var target: Vector2 = _trail.front()
	var next := _lux.feet.move_toward(target, Harbor.SPEED * delta)
	var move := next - _lux.feet
	var facing := _model.facing if move.is_zero_approx() else _direction(move)
	_move_walker(_lux, next, facing, move.length(), true, phase)


func _move_walker(walker: Walker, feet: Vector2, facing: String, travelled: float,
		clocked: bool, phase: float) -> void:
	walker.feet = feet
	walker.facing = facing
	walker.distance += travelled
	walker.phase = 0
	if int(walker.spec["float_px"]) > 0 or (clocked and travelled > 0.001):
		walker.phase = int(phase * float(walker.spec["walk_fps_candidate"])) % 4
	elif travelled > 0.0001:
		walker.phase = int(walker.distance / PHASE_DISTANCE) % 4
	_draw_walker(walker)


func _draw_walker(walker: Walker) -> void:
	var directions: Array = walker.spec["directions"]
	var size := _point(walker.spec["frame_px"])
	walker.sprite.region_rect = Rect2(Vector2(walker.phase, directions.find(walker.facing)) * size, size)
	walker.sprite.position = walker.feet * CELL
	walker.shadow.position = walker.sprite.position


func behind(id: String) -> bool:
	return _actor.sprite.position.y < _props[id].position.y


func sync_water_transform() -> void:
	var transform_to_canvas := get_global_transform()
	if transform_to_canvas == _canvas_transform:
		return
	_canvas_transform = transform_to_canvas
	_sea.set_shader_parameter("scene_origin", transform_to_canvas.origin)
	_sea.set_shader_parameter("scene_scale", transform_to_canvas.get_scale().max(Vector2.ONE * 0.0001))


func verify_layout() -> bool:
	return _finish == null or _finish.verify(_model, _model.closed)


func verify_catalog() -> bool:
	for name: String in _index:
		var texture := _catalog.texture(name)
		if texture == null or texture.get_size() != _point(_index[name]["size_px"]):
			push_error("Unable to resolve the candidate texture at the declared size: " + name)
			return false
	var used: Array = _textures.keys()
	used.sort()
	print("MAP_ASSETS ", _index.size())
	print("MAP_ASSET_USAGE ", JSON.stringify(used))
	return true


func probe() -> Dictionary:
	var actors := [_actor, _lux] + _crew
	var tracks: Array[Dictionary] = []
	for walker: Walker in actors:
		tracks.append({"direction": walker.facing, "phase": walker.phase,
			"flip": walker.sprite.flip_h or walker.sprite.flip_v, "row": int(walker.sprite.region_rect.position.y / 192.0)})
	var lever := _map_feet("white_lever")
	var terminal := _map_feet("keeper_terminal")
	return {"assets_registered": _index.size(), "textures_loaded": _textures.size(),
		"staged": "r003" if use_delta else "r002", "actors": tracks, "lever_cell": [lever.x, lever.y],
		"terminal_cell": [terminal.x, terminal.y], "rail_visible": _props["stair_rail"].visible,
		"lower_rail_visible": polished and _props["stair_rail_lower"].visible,
		"look": "r3" if use_delta else ("r2" if polished else "r1"),
		"foam_phase": _foam_phase, "window_lit": is_instance_valid(_window_emission) and _window_emission.visible}


func _draw_interaction_marks() -> void:
	for id: String in Harbor.TARGETS:
		var offset := Vector2(8.0, -14.0) if polished and id == "white_lever" else Vector2(0.0, -26.0)
		var at := _props[id].position + offset
		var is_target := id == _marked_target
		var points := PackedVector2Array([at + Vector2.UP * 2.7, at + Vector2.RIGHT * 2.7,
			at + Vector2.DOWN * 2.7, at + Vector2.LEFT * 2.7])
		_target_marks.draw_colored_polygon(points, Color("#f7db94") if is_target else Color("#426063"))
		for edge in points.size():
			_target_marks.draw_line(points[edge], points[(edge + 1) % points.size()],
				Color("#364e59") if is_target else Color("#e9d5a2"), 0.55, true)
		var state := _model.guidance if id == "white_lever" else _model.closed
		if state:
			_target_marks.draw_circle(_props[id].position - Vector2(0, 11), 1.4,
				Color("#ffca84") if id == "keeper_terminal" else Color("#fff1ba"), true, -1.0, true)


func _draw_barrier_marker() -> void:
	_stair_signal.draw_set_transform(Vector2(0, -38.0))
	_stair_signal.draw_rect(Rect2(-66, -9, 132, 18), Color("#5b473a"))
	_stair_signal.draw_rect(Rect2(-64, -7, 128, 14), Color("#e8dabe"))
	for x in range(-63, 52, 22):
		_stair_signal.draw_colored_polygon(PackedVector2Array([Vector2(x, -7), Vector2(x + 10, -7),
			Vector2(x + 20, 7), Vector2(x + 10, 7)]), Color("#a55337"))


func _map_feet(id: String) -> Vector2:
	return _point(_model.frame["placements"][id]["cell"]) + Vector2(0.5, 0.5)


static func _direction(delta: Vector2) -> String:
	if absf(delta.x) > absf(delta.y):
		return "east" if delta.x > 0 else "west"
	return "south" if delta.y > 0 else "north"


static func _patrol_point(route: Rect2, distance: float) -> Vector2:
	var size := route.size
	var along := fposmod(distance, 2.0 * (size.x + size.y))
	if along < size.x:
		return route.position + Vector2(along, 0)
	along -= size.x
	if along < size.y:
		return route.position + Vector2(size.x, along)
	along -= size.y
	if along < size.x:
		return route.end - Vector2(along, 0)
	return Vector2(route.position.x, route.end.y - (along - size.x))


static func _point(values: Array) -> Vector2:
	return Vector2(values[0], values[1])
