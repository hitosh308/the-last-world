extends SceneTree

const Exploration := preload("res://scenes/exploration.tscn")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var game := Exploration.instantiate()
	game.prototype_override = "006"
	root.add_child(game)
	var sprite: Sprite2D = game._player_art
	_check(game._exploration_art_enabled and game._ground.art_region == "ashford", "007E entry")
	_check(sprite.texture.get_size() == Vector2(160, 128) and sprite.offset == Vector2(0, -10),
		"four facing rows and common foot origin")
	_check(game._player.position == Vector2(336, 400) and game._camera.limit_right == 1152,
		"original spawn and camera bounds")

	var inputs: Array[StringName] = [&"move_up", &"move_left", &"move_right", &"move_down"]
	var rows := [3, 1, 2, 0]
	# Exercise the real movement loop from the open center of the plaza.
	game._place_player(Vector2(460, 397))
	for i in inputs.size():
		var action := inputs[i]
		var before: Vector2 = game._player.position
		Input.action_press(action)
		await _ticks(3)
		var first := sprite.region_rect
		_check(first.position.y == rows[i] * 32 and first.position.x > 0
			and before.distance_to(game._player.position) > 1.0, "%s has a walking frame" % action)
		await _ticks(5)
		_check(sprite.region_rect != first, "%s advances its step" % action)
		Input.action_release(action)
		await _ticks()
		_check(sprite.region_rect.position == Vector2(0, rows[i] * 32), "%s idles in its facing" % action)

	game._place_player(Vector2(336, 400))
	Input.action_press("move_down")
	await _ticks(12)
	var blocked_at: Vector2 = game._player.position
	await _ticks(12)
	_check(game._player.position.is_equal_approx(blocked_at) and sprite.region_rect.position == Vector2.ZERO,
		"holding against the fence leaves the south-facing idle frame")
	Input.action_release("move_down")
	await _ticks()

	game._place_player(Vector2(383, 378))
	Input.action_press("move_right")
	await _ticks(3)
	game._interact()
	var talk_at: Vector2 = game._player.position
	var camera_at: Vector2 = game._camera.get_screen_center_position()
	_check(game._hud._dialogue_card.visible and not game._hud._modal.visible
		and sprite.region_rect.position == Vector2(0, 64), "Mara opens the lower card and immediately idles")
	await _ticks()
	_check(game._player.position == talk_at and game._camera.get_screen_center_position() == camera_at,
		"dialogue keeps the same world coordinates and camera")
	game._cancel_modal()
	await _ticks()
	_check(game._player.position == talk_at and sprite.region_rect.position == Vector2(0, 64),
		"returning with a held key keeps the idle frame")
	Input.action_release("move_right")
	await _ticks()
	Input.action_press("move_right")
	await _ticks()
	Input.action_release("move_right")
	_check(game._player.position.x > talk_at.x, "fresh input can move after dialogue")
	game.free()
	print("PROTO-007E exploration: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _ticks(count := 2) -> void:
	for i in count:
		await physics_frame


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
