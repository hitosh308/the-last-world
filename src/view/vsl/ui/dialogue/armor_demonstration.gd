extends PanelContainer
## A diagram of the empty-armor experiment, with no game-state side effects.

const Parts := preload("res://src/view/vsl/ui/common/horizon_components.gd")
const Tokens := preload("res://src/view/vsl/ui/common/horizon_theme.gd")

var cut := false
var _diagram: ScrewTrace
var _caption: Label
var _outer_label: Label


func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	theme_type_variation = &"HorizonPaper"
	var column := VBoxContainer.new()
	column.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(column)
	column.add_child(Parts.label("空の鎧の実験", &"HorizonSection"))
	var legend := HBoxContainer.new()
	legend.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_child(legend)
	_outer_label = Parts.label("", &"HorizonValue")
	_outer_label.size_flags_horizontal = SIZE_EXPAND_FILL
	legend.add_child(_outer_label)
	var inner := Parts.label("内側の鐘　包帯を保護", &"HorizonValue")
	inner.size_flags_horizontal = SIZE_EXPAND_FILL
	legend.add_child(inner)
	_diagram = ScrewTrace.new()
	_diagram.custom_minimum_size = Vector2(560, 132)
	_diagram.mouse_filter = MOUSE_FILTER_IGNORE
	column.add_child(_diagram)
	_caption = Parts.label("", &"HorizonMuted", true)
	column.add_child(_caption)
	set_cut(cut)


func set_cut(disconnected: bool) -> void:
	cut = disconnected
	_outer_label.text = "外側の鐘　停止" if cut else "外側の鐘　ネジに干渉"
	_caption.text = "ネジは真下へ。内側の包帯はつながったまま。" if cut else "ネジが真横へそれる。内側の包帯はそのまま。"
	_diagram.begin(cut)


class ScrewTrace extends Control:
	const INK := Color("#233649")
	const AMBER := Color("#a56a22")
	const BLUE := Color("#2f6378")
	const SOFT := Color("#b48754")
	const DURATION := 0.84

	var _cut := false
	var _elapsed := 0.0


	func begin(disconnected: bool) -> void:
		_cut = disconnected
		_elapsed = 0.0
		set_process(true)
		queue_redraw()


	func _process(delta: float) -> void:
		_elapsed = minf(DURATION, _elapsed + delta)
		queue_redraw()
		if _elapsed >= DURATION:
			set_process(false)


	func _draw() -> void:
		var half := size.x / 2.0
		var bell := Vector2(64, 42)
		var protector := Vector2(half + 46, 42)
		draw_line(Vector2(half, 6), Vector2(half, size.y - 6), SOFT, 1.0)
		_draw_bell(bell, INK if _cut else AMBER)
		_draw_bell(protector, BLUE)
		var source := bell + Vector2(26, 10)
		var start := Vector2(half * 0.44, 33)
		var finish := Vector2(start.x, 110) if _cut else Vector2(half * 0.87, 42)
		if _cut:
			draw_dashed_line(source, start, SOFT, 2.0, 6.0)
			var stop := (source + start) / 2.0
			draw_line(stop + Vector2(-5, -5), stop + Vector2(5, 5), INK, 2.5, true)
			draw_line(stop + Vector2(-5, 5), stop + Vector2(5, -5), INK, 2.5, true)
		else:
			draw_line(source, start, AMBER, 2.0, true)
		draw_dashed_line(start, finish, INK, 2.0, 5.0)
		var motion := start.lerp(finish, smoothstep(0.0, DURATION, _elapsed))
		draw_line(motion + Vector2(0, -6), motion + Vector2(0, 6), INK, 3.0, true)
		draw_line(motion + Vector2(-4, -6), motion + Vector2(4, -6), INK, 3.0, true)

		var bandage := Rect2(half + 104, 40, half - 143, 28)
		draw_line(protector + Vector2(25, 9), Vector2(bandage.position.x, 54), BLUE, 2.0, true)
		draw_rect(bandage, Tokens.IVORY, true)
		draw_rect(bandage, BLUE, false, 2.0)
		for index in 5:
			var top := bandage.position + Vector2(bandage.size.x * (index + 1) / 6.0, 4)
			draw_line(top, top + Vector2(-9, 20), BLUE, 1.0, true)


	func _draw_bell(center: Vector2, color: Color) -> void:
		draw_arc(center, 19.0, PI, TAU, 20, color, 2.5, true)
		draw_polyline(PackedVector2Array([center + Vector2(-19, 0), center + Vector2(-24, 12),
			center + Vector2(24, 12), center + Vector2(19, 0)]), color, 2.5, true)
		draw_circle(center + Vector2(0, 17), 3.0, color)
