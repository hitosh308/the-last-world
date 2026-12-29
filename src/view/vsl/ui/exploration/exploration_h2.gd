extends Control
## The HUD presents committed data in the parent viewport. Only the world uses WorldPixels.

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Illustration := preload("res://src/view/vsl/ui/exploration/illustrated/region_layer.gd")
const AsteraFloorLayer := preload("res://src/view/vsl/ui/exploration/illustrated/astera_floor_layer.gd")
const Art := preload("res://src/view/vsl/ui/exploration/world_art.gd")
const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const MinimapPanel := preload("res://src/view/vsl/ui/exploration/minimap_panel.gd")

signal menu_requested
signal details_requested
signal asset_issue(issue: Dictionary)


const PANEL_PAD := 12
const ICON_SIZE := 22
const HUD_GAP := 8
const AUTOSAVE_SECONDS := 3.5
const AUTOSAVE_NOTICES := {
	"protected": "オートセーブ枠は保護中",
	"unconfirmed": "オートセーブ未確認",
	"concurrent_write": "オートセーブの競合",
	"failed": "オートセーブ失敗",
	"unavailable": "オートセーブ利用不可",
}


class HudIcon extends Control:
	enum Kind { PIN, OBJECTIVE, LEADER, MENU }

	var kind: Kind

	func _draw() -> void:
		var center := size * 0.5
		var ink := ThemeTokens.INK_NAVY
		match kind:
			Kind.PIN:
				draw_colored_polygon(PackedVector2Array([
					center + Vector2(-7, 0), center + Vector2(7, 0), center + Vector2(0, 10)]), ink)
				draw_circle(center - Vector2(0, 2), 8, ink, true, -1, true)
				draw_circle(center - Vector2(0, 2), 3, ThemeTokens.SURFACE, true, -1, true)
			Kind.OBJECTIVE:
				draw_circle(center, 9, ThemeTokens.WARNING, true, -1, true)
				draw_line(center - Vector2(0, 5), center + Vector2(0, 1), ThemeTokens.SURFACE, 2, true)
				draw_circle(center + Vector2(0, 5), 1, ThemeTokens.SURFACE, true, -1, true)
			Kind.LEADER:
				draw_circle(center, 10, ink, true, -1, true)
				for direction: int in [-1, 1]:
					draw_line(center + Vector2(-5, -5 * direction), center + Vector2(5, 5 * direction),
						ThemeTokens.SURFACE, 2, true)
				draw_circle(center, 2, ThemeTokens.SURFACE, true, -1, true)
			Kind.MENU:
				for offset: int in [-5, 0, 5]:
					draw_line(center + Vector2(-7, offset), center + Vector2(7 if offset == 0 else 5, offset), ink, 2, true)


var coordinates := Coordinates.new()

var _region_card: PanelContainer
var _region: Label
var _details_button: Button
var _details_enabled := false
var _objective_overflow := false
var _objective_card: PanelContainer
var _objective: Label
var _objective_scroll: ScrollContainer
var _objective_width := 0.0
var _minimap: MinimapPanel
var _hud_margin := 8.0
var _leader_card: PanelContainer
var _leader: Label
var _hp: Components.Gauge
var _ap: Components.Gauge
var _context_card: PanelContainer
var _context: Label
var _target_caption := ""
var _move_hint := ""
var _menu: Button
var _save_notice: PanelContainer
var _save_notice_text: Label
var _save_notice_timer: Timer
var _pixel_transform := Transform2D.IDENTITY
var _layout_size := Vector2.ZERO
var _illustration: Illustration
var _astera_floor: AsteraFloorLayer
var _illustrated_replacements: Array
var _suspend_illustration_for_pose := false
var _illustrated_guidance := false
var _world_tone := Color.WHITE
var _retain_illustration_for_tone := false
var _committed_frame := {}
var _committed_location := {}
var _presenting_scene := false

@onready var _world_surface: Sprite2D = $WorldSurface
@onready var _world: Node2D = $WorldPixels/World
@onready var _hud: Control = $HUD


func _ready() -> void:
	_world.coordinates = coordinates
	_world_surface.texture = $WorldPixels.get_texture()
	_illustration = Illustration.open() as Illustration
	if _illustration != null:
		add_child(_illustration)
		move_child(_illustration, _world_surface.get_index())
	_astera_floor = AsteraFloorLayer.new()
	add_child(_astera_floor)
	move_child(_astera_floor, _world_surface.get_index())
	_layout()
	resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)


func _process(delta: float) -> void:
	_sync_layout()
	var suspended := (_suspend_illustration_for_pose or _illustrated_guidance
		or (_world_tone != Color.WHITE and not _retain_illustration_for_tone))
	var harbor_active := _illustration != null and _illustration.present(coordinates, suspended, delta)
	var floor_active := _astera_floor.present(coordinates, suspended)
	var active := harbor_active or floor_active
	var replacements: Array = Illustration.REPLACED if harbor_active else []
	if $WorldPixels.transparent_bg != active or _illustrated_replacements != replacements:
		$WorldPixels.transparent_bg = active
		_illustrated_replacements = replacements
		_world.set_illustration(active, replacements)


func configure_art(bundle: Dictionary) -> void:
	_world.art = Art.new(bundle)
	_world.art.issue_detected.connect(asset_issue.emit)


func show_pose(map_id: String, placement_id: String, hidden: Array, frames: Array, timer: Timer) -> void:
	# The official harbor draws character poses above its illustrated floor and shore.
	_suspend_illustration_for_pose = map_id != "astera_harbor"
	_world.show_pose(map_id, placement_id, hidden, frames, timer)


func show_guidance(timer: Timer) -> bool:
	_illustrated_guidance = _world.show_guidance(timer)
	return _illustrated_guidance


func clear_guidance() -> void:
	_illustrated_guidance = false
	_world.clear_guidance()


func clear_pose() -> void:
	_suspend_illustration_for_pose = false
	_world.clear_pose()


func show_lift_shot(active: bool) -> bool:
	return _world.show_lift_shot(active)


func show_rescue_shot(shot: String, timer: Timer = null) -> bool:
	return _world.show_rescue_shot(shot, timer)


func show_bridge_shot(shot: String) -> bool:
	return _world.show_bridge_shot(shot)


func show_world(frame: Dictionary) -> void:
	_committed_frame = frame
	if not _presenting_scene:
		_draw_world(frame)
	var region_name: String = frame["map"]["label"]
	if _region.text != region_name:
		_region.text = region_name
		_fit_region(_region_card.offset_left)


func _draw_world(frame: Dictionary) -> void:
	_world.show_world(frame)
	_astera_floor.show_world(frame)
	if _illustration != null:
		_illustration.show_world(frame)


func show_position(location: Dictionary, speed: float, reset: bool) -> void:
	_committed_location = location
	if not _presenting_scene:
		_draw_position(location, speed, reset)


func _draw_position(location: Dictionary, speed: float, reset: bool) -> void:
	_world.show_position(location, speed, reset)
	_astera_floor.show_position(location)
	if _illustration != null:
		_illustration.show_position(location)


## A scripted view uses the same map renderer, independently of the live HUD and controller.
func show_presentation_scene(frame: Dictionary, location: Dictionary) -> void:
	_presenting_scene = true
	_draw_world(frame)
	_draw_position(location, 0.0, true)


func move_presentation_actor(location: Dictionary, speed: float) -> void:
	if _presenting_scene:
		_draw_position(location, speed, false)


func clear_presentation_scene() -> void:
	if not _presenting_scene:
		return
	_presenting_scene = false
	if not _committed_frame.is_empty():
		_draw_world(_committed_frame)
	if not _committed_location.is_empty():
		_draw_position(_committed_location, 0.0, true)


func set_world_tone(tone: Color, retain_illustration := false) -> void:
	_world_tone = tone
	_retain_illustration_for_tone = retain_illustration
	_apply_world_tone(tone)


func show_first_light(weight: float, to: Color) -> void:
	_apply_world_tone(_world_tone.lerp(to, weight))


func clear_first_light() -> void:
	_apply_world_tone(_world_tone)


func _apply_world_tone(tone: Color) -> void:
	_world_surface.self_modulate = tone
	_astera_floor.modulate = tone
	if _illustration != null:
		_illustration.modulate = tone


func stop_walk() -> void:
	_world.idle()


func show_status(leader: Dictionary, objective: String) -> void:
	if _objective.text != objective:
		_objective.text = objective
		_objective_scroll.set_deferred("scroll_vertical", 0)
		_fit_objective()
		_fit_region(_hud_margin)
	_objective_card.visible = not objective.is_empty() and not _minimap_visible()
	_leader_card.visible = not leader.is_empty()
	_world.player_asset_id = leader.get("asset_id")
	if not leader.is_empty():
		_leader.text = leader["name"]
		_hp.set_value(leader["hp"], leader["max_hp"])
		_ap.set_value(leader["ap"], leader["max_ap"])
	_world.queue_redraw()


func show_minimap(model: Dictionary, location: Dictionary) -> void:
	var visible_now: bool = model.get("status") == "ready"
	if not visible_now and _minimap == null:
		return
	if _minimap == null:
		_minimap = MinimapPanel.new()
		_minimap.name = "ExplorationMinimap"
		_minimap.hide()
		_hud.add_child(_minimap)
	if _minimap.visible != visible_now:
		_minimap.visible = visible_now
		_objective_card.visible = not visible_now and not _objective.text.is_empty()
		_layout_minimap()
		_fit_region(_hud_margin)
		if not visible_now:
			_minimap.expect({}, -1, "", "")
	if not visible_now:
		return
	if _minimap.displayed.get("sequence") != model["sequence"]:
		_minimap.expect(model["scope"], model["sequence"], model["objective_id"], model["summary"])
		_minimap.apply_projection(model)
		_fit_region(_hud_margin)
	var position: Array = location["position_cell"]
	_minimap.show_pose(Vector2(position[0], position[1]), location.get("facing", ""))


func is_over_minimap(point: Vector2) -> bool:
	return (_minimap != null and _minimap.is_visible_in_tree()
		and Rect2(Vector2.ZERO, _minimap.size).has_point(
			_minimap.get_global_transform_with_canvas().affine_inverse() * point))


func _minimap_visible() -> bool:
	return _minimap != null and _minimap.visible


func show_target(id: String, caption: String) -> void:
	_world.show_target(id)
	_target_caption = caption
	_show_context()


func set_move_hint(caption: String) -> void:
	if _move_hint == caption:
		return
	_move_hint = caption
	_show_context()


func _show_context() -> void:
	_context.text = _move_hint if _target_caption.is_empty() else _target_caption
	_context_card.visible = not _context.text.is_empty()


func set_hud_visible(enabled: bool) -> void:
	if _hud.visible == enabled:
		return
	_hud.visible = enabled
	_layout_minimap()


func show_autosave(state: Dictionary) -> void:
	var confirmed: bool = state["status"] == "enabled" and state["reason"] == "saved"
	if confirmed:
		_save_notice_text.text = "オートセーブ完了"
		_save_notice_text.theme_type_variation = &"HorizonPositive"
		_save_notice_timer.start(AUTOSAVE_SECONDS)
	else:
		_save_notice_timer.stop()
		_save_notice_text.text = "オートセーブ確認中" if state["waiting"] else AUTOSAVE_NOTICES.get(state["status"], "")
		_save_notice_text.theme_type_variation = &"HorizonWarningText"
	_layout_save_notice()


func set_menu_hint(enabled: bool, hint: String) -> void:
	_menu.visible = enabled
	_menu.text = hint
	_menu.accessibility_name = hint


func enable_details(enabled: bool) -> void:
	_details_enabled = enabled
	_region.max_lines_visible = 2 if enabled else -1
	_region.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS if enabled else TextServer.OVERRUN_NO_TRIMMING
	_objective.max_lines_visible = 3 if enabled else -1
	_objective.text_overrun_behavior = _region.text_overrun_behavior
	_fit_objective()
	_fit_region(_hud_margin)


func details_contents() -> Dictionary:
	var instruction := ""
	if _minimap_visible():
		instruction = _minimap.displayed.get("instruction", "")
	return {"region": _region.text, "objective": _objective.text, "instruction": instruction}


## Parent viewport coordinates (the same space as InputEventMouseButton.position).
## Points outside the camera keep their projected coordinates for the presentation surface.
func cell_to_viewport(point: Vector2) -> Vector2:
	_sync_layout()
	return get_global_transform_with_canvas() * coordinates.logical_to_local(point)


func viewport_to_cell(point: Vector2) -> Variant:
	_sync_layout()
	# Input uses the window's logical attachment, while rendering uses the raster attachment.
	var drawable_point := get_viewport().get_final_transform() * point
	return coordinates.local_to_cell(_pixel_transform.affine_inverse() * drawable_point)


## Actual drawable pixels for points in the parent Viewport.
func viewport_raster_transform() -> Transform2D:
	var viewport := get_viewport()
	var transform := viewport.get_final_transform()
	var window := get_tree().root
	if (OS.has_feature("web") and viewport == window
			and window.content_scale_mode == Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
			and RenderingServer.get_current_rendering_method() == "gl_compatibility"):
		# The Web GL viewport blits with a bottom-origin Y margin. The input transform uses
		# the same rounded margin from the top, which differs when the two bars add to an odd height.
		var attachment := (transform * window.global_canvas_transform.affine_inverse()) * window.get_visible_rect()
		transform.origin.y += window.size.y - roundf(attachment.end.y) - roundf(attachment.position.y)
	return transform


func _local_to_pixels() -> Transform2D:
	return viewport_raster_transform() * get_global_transform_with_canvas()


func _sync_layout() -> void:
	# The parent Control can keep its logical size while the backing canvas changes DPR.
	if size != _layout_size or _local_to_pixels() != _pixel_transform:
		_layout()


func _layout() -> void:
	_layout_size = size
	_pixel_transform = _local_to_pixels()
	coordinates.fit(size, _pixel_transform)
	var region := coordinates.fitted_rect
	_world_surface.position = region.position
	# A Control's draw transform rounds its local origin before the window stretch.
	# Keep the Sprite2D at the fractional local origin returned by the device-pixel fit.
	_world_surface.scale = region.size / Vector2(Coordinates.SIZE)
	_world_surface.visible = region.has_area()
	_hud.position = region.position
	_hud.size = region.size
	var compact := (_pixel_transform * region).size.x < 1400.0 or size.x < 1400.0
	_hud.theme = ThemeTokens.shared(compact)
	if _region_card == null:
		# Build controls with their final theme so initial layout measures them only once.
		_build_hud()
	var margin := float(HUD_GAP if compact else 12)
	_hud_margin = margin
	var half := region.size.x / 2.0
	var lead_width := clampf(region.size.x * 0.177, 172.0, 310.0)
	_objective_width = clampf(region.size.x * 0.25, 190.0, 384.0)
	_fit_objective()
	_fit_region(margin)
	_place(_objective_card, Vector2.RIGHT, Vector2.RIGHT, Rect2(-_objective_width - margin, margin, _objective_width, 0))
	_layout_minimap()
	_place(_leader_card, Vector2.DOWN, Vector2.DOWN, Rect2(margin, -margin, lead_width, 0))
	_place(_menu, Vector2.ONE, Vector2.ONE, Rect2(-margin, -margin, 0, 0))
	_layout_context(half)


func _layout_context(half: float) -> void:
	var width := minf(half, 288.0)
	var left := _hud_margin + _leader_card.size.x + HUD_GAP
	var right := _hud.size.x - _hud_margin - _menu.size.x - HUD_GAP
	var rise := 0.0
	if half - width / 2.0 < left or half + width / 2.0 > right:
		rise = maxf(_leader_card.size.y, _menu.size.y)
	_place(_context_card, Vector2(0.5, 1), Vector2(0.5, 1),
		Rect2(-width / 2.0, -_hud_margin - HUD_GAP - rise, width, 0))


func _fit_region(margin: float) -> void:
	var font := _region.get_theme_font(&"font")
	var font_size := _region.get_theme_font_size(&"font_size")
	var text_width := font.get_string_size(_region.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var objective_width := maxf(_objective_width, MinimapPanel.MIN_WIDTH) if _minimap_visible() else _objective_width
	var available := maxf(1.0, _hud.size.x - objective_width - margin * 2.0 - HUD_GAP)
	var preferred := clampf(_hud.size.x * 0.162, 142.0, 284.0)
	var measured := ceilf(text_width) + PANEL_PAD * 2.0 + ICON_SIZE + HUD_GAP + 2.0
	var width := minf(available, maxf(preferred, measured))
	if _details_enabled:
		var region_text_width := maxf(1.0, width - PANEL_PAD * 2.0 - ICON_SIZE - HUD_GAP)
		var objective_is_shortened := _objective_overflow
		if _minimap_visible():
			objective_is_shortened = _minimap.fit_objective(objective_width, _objective.text)
		_details_button.visible = objective_is_shortened or _text_lines(_region, region_text_width, 3) > 2
		if _details_button.visible:
			width = minf(available, width + _details_button.get_combined_minimum_size().x + HUD_GAP)
	_place(_region_card, Vector2.ZERO, Vector2.ZERO, Rect2(margin, margin, width, 0))
	_layout_save_notice()


func _layout_save_notice() -> void:
	var left := _region_card.offset_right + HUD_GAP
	var objective_width := maxf(_objective_width, MinimapPanel.MIN_WIDTH) if _minimap_visible() else _objective_width
	var right := _hud.size.x - _hud_margin - objective_width - HUD_GAP
	var notice_width := _save_notice.get_combined_minimum_size().x
	_save_notice.visible = not _save_notice_text.text.is_empty() and right - left >= notice_width
	if _save_notice.visible:
		var middle := (left + right) * 0.5
		_place(_save_notice, Vector2.ZERO, Vector2.ZERO,
			Rect2(roundf(middle - notice_width * 0.5), _hud_margin, notice_width, 0))
	_sync_save_notice_timer()


func _sync_save_notice_timer() -> void:
	_save_notice_timer.paused = not _save_notice.is_visible_in_tree()


func _layout_minimap() -> void:
	var limit := float(Coordinates.SIZE.x)
	if _minimap != null:
		var width := maxf(_objective_width, MinimapPanel.MIN_WIDTH)
		_place(_minimap, Vector2.RIGHT, Vector2.RIGHT, Rect2(-width - _hud_margin, _hud_margin, width, 0))
		if _hud.visible and _minimap_visible() and _hud.size.x > 0.0:
			var left := (_hud.size.x - width - _hud_margin) * Coordinates.SIZE.x / _hud.size.x
			var padding := Coordinates.ACTOR / 2.0 + HUD_GAP
			limit = maxf(padding, left - padding)
	if coordinates.limit_focus_right(limit):
		_world.queue_redraw()


func _fit_objective() -> void:
	var text_width := _objective_width - PANEL_PAD * 2 - ICON_SIZE - HUD_GAP
	if text_width <= 0.0:
		return
	var font := _objective.get_theme_font(&"font")
	var font_size := _objective.get_theme_font_size(&"font_size")
	var spacing := _objective.get_theme_constant(&"line_spacing")
	var line_height := font.get_height(font_size)
	# Label adds line spacing beyond the font's paragraph measurement.
	var lines := _text_lines(_objective, text_width, 4)
	_objective_overflow = lines > 3
	_objective_scroll.vertical_scroll_mode = (
		ScrollContainer.SCROLL_MODE_AUTO if _objective_overflow and not _details_enabled
		else ScrollContainer.SCROLL_MODE_DISABLED)
	_objective_scroll.custom_minimum_size.y = ceilf((line_height + spacing) * mini(lines, 3))


static func _text_lines(label: Label, width: float, limit: int) -> int:
	var font := label.get_theme_font(&"font")
	var font_size := label.get_theme_font_size(&"font_size")
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var measured := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, limit, flags)
	return clampi(roundi(measured.y / font.get_height(font_size)), 1, limit)


func _build_hud() -> void:
	_region_card = _plate(&"RegionName")
	_region = Components.label("", &"HorizonSection", true)
	_region.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var region_row := _icon_row(HudIcon.Kind.PIN, _region)
	_details_button = Components.button("詳細")
	_details_button.custom_minimum_size.y = 44
	_details_button.focus_mode = Control.FOCUS_NONE
	_details_button.pressed.connect(details_requested.emit)
	_details_button.hide()
	region_row.add_child(_details_button)
	_region_card.add_child(region_row)
	_hud.add_child(_region_card)

	_objective_card = _plate(&"Objective")
	_objective_scroll = ScrollContainer.new()
	_objective_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_objective_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_objective_scroll.accessibility_name = "現在の目的"
	_objective = Components.label("", &"", true)
	_objective_scroll.add_child(_objective)
	_objective_card.add_child(_icon_row(HudIcon.Kind.OBJECTIVE, _objective_scroll))
	_hud.add_child(_objective_card)

	_leader_card = _plate(&"Leader")
	var vitals := VBoxContainer.new()
	vitals.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vitals.add_theme_constant_override(&"separation", 2)
	_leader = _one_line("", &"HorizonSection")
	_leader.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vitals.add_child(_icon_row(HudIcon.Kind.LEADER, _leader))
	_hp = _vital(Components.GaugeKind.HP)
	_ap = _vital(Components.GaugeKind.AP)
	vitals.add_child(_hp)
	vitals.add_child(_ap)
	_leader_card.add_child(vitals)
	_hud.add_child(_leader_card)

	_context_card = _plate(&"InteractionHint")
	_context = _one_line("", &"")
	_context.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_context_card.add_child(_context)
	_hud.add_child(_context_card)
	_context_card.hide()

	_save_notice = _plate(&"AutosaveNotice")
	_save_notice_text = Components.label("", &"HorizonMuted")
	_save_notice.add_child(_save_notice_text)
	_hud.add_child(_save_notice)
	_save_notice.hide()
	_save_notice_timer = Timer.new()
	_save_notice_timer.one_shot = true
	_save_notice.add_child(_save_notice_timer)
	_save_notice.visibility_changed.connect(_sync_save_notice_timer)
	_save_notice.minimum_size_changed.connect(_layout_save_notice)
	_save_notice_timer.timeout.connect(func() -> void:
		_save_notice_text.text = ""
		_save_notice.hide())

	_menu = Components.button("メニュー")
	_menu.add_theme_color_override(&"font_color", ThemeTokens.INK_NAVY)
	_menu.add_theme_color_override(&"font_hover_color", ThemeTokens.INK_NAVY)
	_menu.add_theme_color_override(&"font_pressed_color", ThemeTokens.INK_NAVY)
	_menu.add_theme_stylebox_override(&"normal", _plate_box(38))
	_menu.add_theme_stylebox_override(&"hover", ThemeTokens.plaque(
		ThemeTokens.HOVER, Color("#c8dee4"), ThemeTokens.OCEAN_BLUE, Vector4(38, 6, PANEL_PAD, 6)))
	_menu.add_theme_stylebox_override(&"pressed", _plate_box(38))
	var menu_icon := _icon(HudIcon.Kind.MENU)
	_menu.add_child(menu_icon)
	menu_icon.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	menu_icon.position.x = PANEL_PAD
	_menu.focus_mode = Control.FOCUS_NONE
	_menu.pressed.connect(menu_requested.emit)
	_hud.add_child(_menu)
	_menu.hide()
	_menu.resized.connect(func() -> void: _layout_context(_hud.size.x / 2.0))
	_leader_card.resized.connect(func() -> void: _layout_context(_hud.size.x / 2.0))


static func _vital(kind: Components.GaugeKind) -> Components.Gauge:
	var gauge := Components.gauge(kind, 0, 0)
	gauge.caption.custom_minimum_size.x = 26
	gauge.caption.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	gauge.value_label.theme_type_variation = &"HorizonValue"
	gauge.track.custom_minimum_size.y = 9
	var reading := VBoxContainer.new()
	reading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reading.add_theme_constant_override(&"separation", 0)
	gauge.remove_child(gauge.value_label)
	gauge.remove_child(gauge.track)
	reading.add_child(gauge.value_label)
	reading.add_child(gauge.track)
	gauge.add_child(reading)
	# The panel is display-only, including the bar and its number.
	gauge.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_DISABLED
	return gauge


static func _icon(kind: HudIcon.Kind) -> HudIcon:
	var icon := HudIcon.new()
	icon.kind = kind
	icon.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return icon


static func _icon_row(kind: HudIcon.Kind, content: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override(&"separation", HUD_GAP)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_icon(kind))
	row.add_child(content)
	return row


static func _plate(node_name: StringName) -> PanelContainer:
	var plate := Components.panel()
	plate.name = node_name
	plate.add_theme_stylebox_override(&"panel", _plate_box(PANEL_PAD))
	return plate


static func _plate_box(leading: int) -> StyleBoxTexture:
	return ThemeTokens.plaque(ThemeTokens.PAPER_HIGHLIGHT, ThemeTokens.PAPER_EDGE,
		ThemeTokens.BRASS_DEEP, Vector4(leading, 6, PANEL_PAD, 6))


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
