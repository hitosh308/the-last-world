extends "res://src/view/vsl/ui/exploration/exploration_h2.gd"
## Reuse HORIZON's exploration plates and layout in the parent viewport.

class IllustrationFit extends "res://src/view/vsl/ui/exploration/world_coordinates.gd":
	func fit(area: Vector2, local_to_pixels: Transform2D) -> void:
		var drawable := local_to_pixels * Rect2(Vector2.ZERO, area)
		var available := drawable.size.floor()
		var factor := minf(available.x / SIZE.x, available.y / SIZE.y)
		var extent := (Vector2(SIZE) * factor).round()
		fitted_rect = local_to_pixels.affine_inverse() * Rect2(
			drawable.position + ((available - extent) * 0.5).floor(), extent)


func _ready() -> void:
	coordinates = IllustrationFit.new()
	var unused_world: SubViewport = $WorldPixels
	unused_world.render_target_update_mode = SubViewport.UPDATE_DISABLED
	unused_world.size = Vector2i(2, 2)
	_world.process_mode = Node.PROCESS_MODE_DISABLED
	$Matte.hide()
	_layout()
	resized.connect(_layout)
	get_viewport().size_changed.connect(_layout)
	set_hud_visible(true)
	set_menu_hint(true, "リセット [R]")


func _layout() -> void:
	super._layout()
	_world_surface.hide()


func present(region_name: String, objective: String, prompt: String) -> void:
	_region.text = region_name
	show_status({"name": "カイ", "hp": 44, "max_hp": 44, "ap": 12, "max_ap": 12}, objective)
	_context.text = prompt
	_context_card.visible = not prompt.is_empty()
