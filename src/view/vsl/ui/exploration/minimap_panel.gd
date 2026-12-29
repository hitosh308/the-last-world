extends VBoxContainer
## Display-only HORIZON minimap. A new context clears the previous display.

const ThemeTokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")
const Components := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const INK := Color("#14253a")
const LAND := Color("#eee3cc")
const WALL := Color("#49637a")
const HATCH := Color("#263d54")
const OCEAN := Color("#24627a")
const BRASS := Color("#bb884f")
const MIN_WIDTH := 284.0

var displayed := {}
var _scope := {}
var _sequence := -1
var _objective_id := ""
var _map: MapCanvas
var _notice: Label
var _objective: PanelContainer
var _summary: Label
var _instruction: Label


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_constant_override(&"separation", 8)
	var plate := _plate()
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_child(column)
	_map = MapCanvas.new()
	column.add_child(_map)
	_notice = _label("")
	column.add_child(_notice)
	var legend := HBoxContainer.new()
	legend.mouse_filter = Control.MOUSE_FILTER_IGNORE
	legend.alignment = BoxContainer.ALIGNMENT_CENTER
	legend.add_theme_constant_override(&"separation", 4)
	column.add_child(legend)
	for item: Array in [["here", "現在地"], ["goal", "目的地"], ["exit", "出入口"], ["blocked", "通行不能"]]:
		var group := HBoxContainer.new()
		group.mouse_filter = Control.MOUSE_FILTER_IGNORE
		group.add_theme_constant_override(&"separation", 2)
		var icon := LegendMark.new()
		icon.kind = item[0]
		group.add_child(icon)
		var caption := _label(item[1])
		caption.autowrap_mode = TextServer.AUTOWRAP_OFF
		group.add_child(caption)
		legend.add_child(group)
	add_child(plate)
	_objective = _plate()
	var objective_text := VBoxContainer.new()
	objective_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary = _label("")
	_summary.add_theme_font_size_override(&"font_size", 16)
	_instruction = _label("")
	objective_text.add_child(_summary)
	objective_text.add_child(_instruction)
	_objective.add_child(objective_text)
	add_child(_objective)
	_show_data()


func expect(scope: Dictionary, sequence: int, objective_id: String, summary: String) -> void:
	if scope == _scope and sequence == _sequence and objective_id == _objective_id:
		return
	_scope = scope.duplicate(true)
	_sequence = sequence
	_objective_id = objective_id
	displayed = {"status": "loading", "summary": summary}
	_show_data()


func apply_projection(model: Dictionary) -> bool:
	if (model.get("scope") != _scope or model.get("sequence") != _sequence
			or model.get("objective_id") != _objective_id):
		return false
	displayed = model
	_show_data()
	return true


func show_pose(feet: Vector2, facing: String) -> void:
	if displayed.get("status") == "ready":
		_map.show_pose(feet, facing)


func fit_objective(plate_width: float, full_objective: String) -> bool:
	var width := maxf(1.0, plate_width - 16.0)
	var summary_limit := 2 if _instruction.visible else 3
	var summary_lines := _limit_lines(_summary, width, summary_limit)
	var instruction_limit := 3 - mini(summary_lines, summary_limit)
	var instruction_lines := _limit_lines(_instruction, width, maxi(1, instruction_limit))
	return (_summary.text != full_objective or summary_lines > summary_limit
		or (_instruction.visible and instruction_lines > instruction_limit))


static func _limit_lines(label: Label, width: float, limit: int) -> int:
	label.max_lines_visible = limit
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	var font := label.get_theme_font(&"font")
	var font_size := label.get_theme_font_size(&"font_size")
	var flags := TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	var measurement := font.get_multiline_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, width, font_size, limit + 1, flags)
	return roundi(measurement.y / font.get_height(font_size))


func _show_data() -> void:
	_map.model = displayed
	_map.show_pose(displayed.get("feet", Vector2.ZERO), displayed.get("facing", ""))
	_map.queue_redraw()
	var status: String = displayed.get("status", "loading")
	_notice.text = "地図を準備中" if status == "loading" else "地図を表示できません"
	_notice.visible = status != "ready"
	_summary.text = displayed.get("summary", "")
	_instruction.text = displayed.get("instruction", "")
	_instruction.visible = not _instruction.text.is_empty()
	_objective.visible = not _summary.text.is_empty()


func _plate() -> PanelContainer:
	var plate := PanelContainer.new()
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate.add_theme_stylebox_override(&"panel", ThemeTokens.plaque(
		LAND, Color("#f6ebd4"), BRASS, Vector4(8, 7, 8, 7)))
	return plate


func _label(value: String) -> Label:
	var label := Components.label(value, &"", true)
	label.add_theme_color_override(&"font_color", INK)
	label.add_theme_font_size_override(&"font_size", 13)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


class Marks:
	static func paint_mark(canvas: Control, kind: String, point: Vector2, facing: String = "", state: String = "",
			highlight := false, heading := Vector2.ZERO) -> void:
		match kind:
			"here":
				if facing.is_empty():
					canvas.draw_circle(point, 6, Color.WHITE)
					canvas.draw_circle(point, 6, INK, false, 2, true)
					return
				var angle: float = {"east": PI / 2, "south": PI, "west": PI * 1.5}.get(facing, 0.0)
				var polygon := PackedVector2Array()
				for vertex: Vector2 in [Vector2(0, -8), Vector2(6, 5), Vector2(-6, 5)]:
					polygon.append(point + vertex.rotated(angle))
				canvas.draw_colored_polygon(polygon, Color.WHITE)
				polygon.append(polygon[0])
				canvas.draw_polyline(polygon, INK, 2, true)
			"goal":
				var diamond := PackedVector2Array([point + Vector2(0, -8), point + Vector2(8, 0),
					point + Vector2(0, 8), point + Vector2(-8, 0)])
				canvas.draw_colored_polygon(diamond, BRASS)
				diamond.append(diamond[0])
				canvas.draw_polyline(diamond, INK, 2, true)
			"exit":
				var rect := Rect2(point - Vector2(5, 7), Vector2(10, 14))
				if highlight:
					canvas.draw_rect(rect.grow(4), INK, false, 4)
					canvas.draw_rect(rect.grow(3), BRASS, false, 2)
				canvas.draw_rect(rect, Color("#516172") if state == "unknown" else OCEAN)
				canvas.draw_rect(rect, Color.WHITE, false, 1.5)
				if state == "closed":
					paint_mark(canvas, "blocked", point)
				else:
					canvas.draw_circle(point + Vector2(2, 1), 1.3, Color.WHITE)
			"blocked":
				canvas.draw_rect(Rect2(point - Vector2(6, 6), Vector2(12, 12)), HATCH)
				canvas.draw_line(point - Vector2(4, 4), point + Vector2(4, 4), Color.WHITE, 2)
				canvas.draw_line(point + Vector2(-4, 4), point + Vector2(4, -4), Color.WHITE, 2)
		if heading != Vector2.ZERO:
			var arrow := point + heading * 10
			var arrow_tip := PackedVector2Array([arrow + heading * 5,
				arrow + heading.orthogonal() * 3, arrow - heading.orthogonal() * 3])
			canvas.draw_colored_polygon(arrow_tip, Color.WHITE)
			arrow_tip.append(arrow_tip[0])
			canvas.draw_polyline(arrow_tip, INK, 1.5, true)


class LegendMark extends Control:
	var kind := ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		custom_minimum_size = Vector2(20, 18)

	func _draw() -> void:
		Marks.paint_mark(self, kind, size * 0.5, "north")


class MapCanvas extends Control:
	const VIEW_CELLS := Vector2(20, 12)
	var model := {}
	var _feet := Vector2.ZERO
	var _facing := ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		clip_contents = true
		custom_minimum_size.y = 134
		resized.connect(queue_redraw)

	func show_pose(feet: Vector2, facing: String) -> void:
		if feet == _feet and facing == _facing:
			return
		_feet = feet
		_facing = facing
		queue_redraw()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		draw_rect(rect, INK)
		if model.get("status") != "ready" or minf(size.x, size.y) <= 0:
			return
		var cell_pixels := minf(size.x / VIEW_CELLS.x, size.y / VIEW_CELLS.y)
		var origin := rect.get_center() - _feet * cell_pixels
		for cell: Vector2i in model["cells"]:
			var tile := Rect2(origin + Vector2(cell) * cell_pixels, Vector2.ONE * cell_pixels)
			if not tile.intersects(rect):
				continue
			if model["cells"][cell]:
				draw_rect(tile, LAND)
			else:
				draw_rect(tile, WALL)
				draw_line(tile.position + Vector2(0, cell_pixels), tile.position + Vector2(cell_pixels, 0), HATCH, 1)
		var marker_area := rect.grow(-16)
		for marker: Dictionary in model["markers"]:
			var raw := origin + (Vector2(marker["cell"]) + Vector2(0.5, 0.5)) * cell_pixels
			var point := raw
			var heading := Vector2.ZERO
			if not marker_area.has_point(raw):
				if not marker.get("guide", false):
					continue
				var ray := raw - rect.get_center()
				var factor := minf((marker_area.size.x / 2.0) / maxf(0.001, absf(ray.x)),
					(marker_area.size.y / 2.0) / maxf(0.001, absf(ray.y)))
				point = rect.get_center() + ray * factor
				heading = ray.normalized()
			if point.distance_to(rect.get_center()) < 10.0:
				point += Vector2(12, 4)
			Marks.paint_mark(self, marker["kind"], point, "", marker.get("state", ""), marker.get("guide", false), heading)
		Marks.paint_mark(self, "here", rect.get_center(), _facing)
