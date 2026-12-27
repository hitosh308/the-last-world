extends Control

const Harbor := preload("res://tests/vsl/harbor-illustration/harbor.gd")
const Catalog := preload("res://src/view/vsl/ui/exploration/illustrated/catalog.gd")
const CandidateIllustration := preload("res://src/view/vsl/ui/exploration/illustrated/harbor_canvas.gd")
const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Verification := preload("res://tests/vsl/harbor-illustration/verification.gd")

const VIEW := Vector2(Coordinates.SIZE)
const CELL := Harbor.CELL

var model := Harbor.new()
var art: Node2D
var camera := Vector2.ZERO
var mode := "direct"
var freeze := false
var _legacy_view: SubViewport
var _legacy_surface: TextureRect
var _notice := ""
var _notice_left := 0.0
var _travel := 0.0
var _nearby := ""
var _terminal_used := false
var _verification: Verification

@onready var field: Control = $Field
@onready var hud = $HUD


func _ready() -> void:
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	var look := Verification.requested_look()
	var catalog := Catalog.release() as Catalog if look == "r3" else null
	if catalog == null:
		catalog = Catalog.preview() as Catalog
	if catalog == null:
		var notice := Label.new()
		notice.text = "アステラ港の素材が見つかりません。\nREADMEの G1-MAP-BASE-INT-01 の手順で非公開パックを準備してください。"
		add_child(notice)
		notice.position = Vector2(24, 24)
		if DisplayServer.get_name() == "headless":
			push_error("Harbor illustration source assets are missing.")
			get_tree().quit(1)
		return
	var candidate := CandidateIllustration.new()
	candidate.polished = look != "r1"
	candidate.use_delta = look != "r2"
	art = candidate
	if not model.load_map() or not candidate.setup(model, catalog):
		push_error("Could not start the harbor illustration preview.")
		get_tree().quit(1)
		return
	field.add_child(art)
	hud.menu_requested.connect(_reset)
	_reset()
	_verification = Verification.new()
	_verification.attach(self)


func _physics_process(delta: float) -> void:
	if _verification == null:
		return
	if _verification != null and _verification.controls_movement:
		return
	var desired := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	var direction := Vector2i.ZERO
	if absf(desired.x) >= absf(desired.y):
		direction.x = int(signf(desired.x))
	else:
		direction.y = int(signf(desired.y))
	_travel += model.walk(direction, delta)
	_notice_left = maxf(0.0, _notice_left - delta)
	if _nearby != model.nearby() or (_notice_left == 0.0 and not _notice.is_empty()):
		if _notice_left == 0.0:
			_notice = ""
		_refresh_hud()


func _unhandled_key_input(event: InputEvent) -> void:
	if _verification == null or not event.pressed or event.echo:
		return
	if event.is_action_pressed("explore_interact") or event.is_action_pressed("ui_accept"):
		_interact()
	elif event.physical_keycode == KEY_F2:
		set_mode("legacy" if mode == "direct" else "direct")
	elif event.physical_keycode == KEY_R:
		_reset()
	else:
		return
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _verification == null:
		return
	art.animate(delta, _travel, freeze)
	_travel = 0.0
	camera = camera.lerp(_camera_target(), 1.0 - exp(-delta * 12.0))
	_place_art()
	_verification.sample_frame(delta)


func set_mode(value: String) -> void:
	if value == mode:
		return
	mode = value
	if mode == "legacy":
		_legacy_view = SubViewport.new()
		_legacy_view.size = Coordinates.SIZE
		_legacy_view.disable_3d = true
		_legacy_view.gui_disable_input = true
		_legacy_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_legacy_view)
		art.reparent(_legacy_view, false)
		_legacy_surface = TextureRect.new()
		_legacy_surface.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_legacy_surface.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_legacy_surface.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		_legacy_surface.texture = _legacy_view.get_texture()
		field.add_child(_legacy_surface)
	else:
		art.reparent(field, false)
		_legacy_surface.hide()
		_legacy_surface.queue_free()
		_legacy_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_legacy_view.queue_free()
	_place_art()


func _place_art() -> void:
	var viewport_rect: Rect2 = hud.coordinates.fitted_rect
	if field.get_rect() != viewport_rect:
		field.position = viewport_rect.position
		field.size = viewport_rect.size
	if mode == "legacy":
		_legacy_surface.size = viewport_rect.size
		art.scale = Vector2.ONE
		art.position = -camera
	else:
		art.scale = viewport_rect.size / VIEW
		art.position = -camera * art.scale
	if art is CandidateIllustration:
		art.sync_water_transform()


func _camera_target() -> Vector2:
	var area := Rect2(Harbor.EXTENT.position * CELL, Harbor.EXTENT.size * CELL)
	var look := Vector2(0.0, -2.15 * CELL)
	return (model.feet * CELL + look - VIEW * 0.5).clamp(area.position, area.end - VIEW)


func _reset() -> void:
	model.reset()
	_notice = ""
	_notice_left = 0.0
	_terminal_used = false
	camera = _camera_target()
	art.refresh()
	art.animate(0.0, 0.0, freeze, true)
	_refresh_hud()


func _interact() -> void:
	var result := model.interact()
	if result.is_empty():
		return
	_terminal_used = _terminal_used or (_nearby == "keeper_terminal" and model.guidance)
	_notice = result
	_notice_left = 2.5
	art.refresh()
	_refresh_hud()


func _refresh_hud() -> void:
	_nearby = model.nearby()
	var objective := "白いレバーで誘導灯を点灯"
	if model.guidance:
		objective = "保守端末で階段を封鎖"
		if _terminal_used:
			objective = "階段の封鎖を確認" if model.closed else "岸壁へ下りる"
	var prompt := _notice
	if prompt.is_empty():
		match _nearby:
			"white_lever": prompt = "白いレバー [E]"
			"keeper_terminal": prompt = "保守端末 [E]"
	hud.present("アステラ港", objective, prompt)
