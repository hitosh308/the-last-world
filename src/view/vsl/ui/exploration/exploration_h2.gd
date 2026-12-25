extends Control
## The HUD presents committed data in the parent viewport. Only the world uses WorldPixels.

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Art := preload("res://src/view/vsl/ui/exploration/world_art.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")

signal menu_requested
signal asset_issue(issue: Dictionary)


class ObjectiveLabel extends Label:
	func _make_custom_tooltip(value: String) -> Object:
		var panel := Components.panel()
		panel.theme = ThemeTokens.shared(true)
		var label := Components.label(value, &"", true)
		label.custom_minimum_size.x = minf(400.0, get_viewport_rect().size.x * 0.6)
		panel.add_child(label)
		return panel


var coordinates := Coordinates.new()

var _region_card: PanelContainer
var _region: Label
var _objective_card: PanelContainer
var _objective: Label
var _leader_card: PanelContainer
var _leader: Label
var _hp: Components.Gauge
var _ap: Components.Gauge
var _context_card: PanelContainer
var _context: Label
var _menu: Button
var _pixel_transform := Transform2D.IDENTITY

@onready var _world_surface: TextureRect = $WorldSurface
@onready var _world: Node2D = $WorldPixels/World
@onready var _hud: Control = $HUD


func _ready() -> void:
	_world.coordinates = coordinates
	_world_surface.texture = $WorldPixels.get_texture()
	_build_hud()
	resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	_layout()


func _process(_delta: float) -> void:
	# A display/DPR change can change the backing transform with the same Control size.
	if _local_to_pixels() != _pixel_transform:
		_layout()


func configure_art(bundle: Dictionary) -> void:
	_world.art = Art.new(bundle)
	_world.art.issue_detected.connect(asset_issue.emit)


func show_world(frame: Dictionary) -> void:
	_world.show_world(frame)
	_region.text = frame["map"]["label"]


func show_position(location: Dictionary, speed: float, reset: bool) -> void:
	_world.show_position(location, speed, reset)


func stop_walk() -> void:
	_world.idle()


func show_status(leader: Dictionary, objective: String) -> void:
	_objective.text = objective
	_objective.tooltip_text = objective
	_objective_card.visible = not objective.is_empty()
	_leader_card.visible = not leader.is_empty()
	_world.player_asset_id = leader.get("asset_id")
	if not leader.is_empty():
		_leader.text = leader["name"]
		_hp.set_value(leader["hp"], leader["max_hp"])
		_ap.set_value(leader["ap"], leader["max_ap"])
	_world.queue_redraw()


func show_target(id: String, caption: String) -> void:
	_world.show_target(id)
	_context.text = caption
	_context_card.visible = not id.is_empty()


func set_hud_visible(enabled: bool) -> void:
	_hud.visible = enabled


func set_menu_hint(enabled: bool, hint: String) -> void:
	_menu.visible = enabled
	_menu.text = hint


## Parent viewport coordinates (the same space as InputEventMouseButton.position).
## Points outside the camera keep their projected coordinates for the presentation surface.
func cell_to_viewport(point: Vector2) -> Vector2:
	return get_global_transform_with_canvas() * coordinates.logical_to_local(point)


func viewport_to_cell(point: Vector2) -> Variant:
	return coordinates.local_to_cell(get_global_transform_with_canvas().affine_inverse() * point)


func _local_to_pixels() -> Transform2D:
	return get_viewport().get_final_transform() * get_global_transform_with_canvas()


func _layout() -> void:
	_pixel_transform = _local_to_pixels()
	coordinates.fit(size, _pixel_transform)
	var region := coordinates.fitted_rect
	_world_surface.position = region.position
	_world_surface.size = region.size
	_hud.position = region.position
	_hud.size = region.size
	var compact := (_pixel_transform * region).size.x < 1400.0 or size.x < 1400.0
	_hud.theme = ThemeTokens.shared(compact)
	var margin := float(ThemeTokens.GAP if compact else ThemeTokens.PAGE_PAD)
	var half := region.size.x / 2.0
	var region_width := clampf(region.size.x * 0.22, 160.0, 320.0)
	var objective_width := half - margin * 2.0
	var lead_width := clampf(region.size.x * 0.30, 248.0, 400.0)
	var context_width := minf(half, 384.0)
	_place(_region_card, Vector2.ZERO, Vector2.ZERO, Rect2(margin, margin, region_width, 0))
	_place(_objective_card, Vector2.RIGHT, Vector2.RIGHT, Rect2(-objective_width - margin, margin, objective_width, 0))
	_place(_leader_card, Vector2.DOWN, Vector2.DOWN, Rect2(margin, -margin, lead_width, 0))
	_place(_menu, Vector2.ONE, Vector2.ONE, Rect2(-margin, -margin, 0, 0))
	_place(_context_card, Vector2(0.5, 1), Vector2(0.5, 1), Rect2(-context_width / 2.0, -margin - 126.0, context_width, 0))


func _build_hud() -> void:
	_region_card = Components.panel()
	_region = _one_line("", &"HorizonSection")
	_region_card.add_child(_region)
	_hud.add_child(_region_card)

	_objective_card = Components.panel()
	var objective_body := VBoxContainer.new()
	objective_body.mouse_filter = Control.MOUSE_FILTER_PASS
	objective_body.add_theme_constant_override(&"separation", 4)
	objective_body.add_child(Components.label("現在の目的", &"HorizonMuted"))
	_objective = ObjectiveLabel.new()
	_objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_objective.mouse_filter = Control.MOUSE_FILTER_PASS
	_objective.max_lines_visible = 3
	_objective.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	objective_body.add_child(_objective)
	_objective_card.add_child(objective_body)
	_hud.add_child(_objective_card)

	_leader_card = Components.panel()
	var vitals := VBoxContainer.new()
	vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vitals.add_theme_constant_override(&"separation", 4)
	_leader = _one_line("", &"HorizonSection")
	vitals.add_child(_leader)
	_hp = Components.gauge(Components.GaugeKind.HP, 0, 0)
	_ap = Components.gauge(Components.GaugeKind.AP, 0, 0)
	vitals.add_child(_hp)
	vitals.add_child(_ap)
	_leader_card.add_child(vitals)
	_hud.add_child(_leader_card)

	_context_card = Components.panel()
	_context = _one_line("", &"")
	_context.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_card.add_child(_context)
	_hud.add_child(_context_card)
	_context_card.hide()

	_menu = Components.button("メニュー")
	_menu.focus_mode = Control.FOCUS_NONE
	_menu.pressed.connect(menu_requested.emit)
	_hud.add_child(_menu)
	_menu.hide()


static func _one_line(value: String, style: StringName) -> Label:
	var item := Components.label(value, style)
	item.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return item


static func _place(control: Control, anchor: Vector2, pivot: Vector2, bounds: Rect2) -> void:
	control.grow_horizontal = Control.GROW_DIRECTION_BEGIN if pivot.x == 1 else Control.GROW_DIRECTION_END
	control.grow_vertical = Control.GROW_DIRECTION_BEGIN if pivot.y == 1 else Control.GROW_DIRECTION_END
	control.anchor_left = anchor.x
	control.anchor_right = anchor.x
	control.anchor_top = anchor.y
	control.anchor_bottom = anchor.y
	control.offset_left = bounds.position.x
	control.offset_right = bounds.end.x
	control.offset_top = bounds.position.y
	control.offset_bottom = bounds.end.y
