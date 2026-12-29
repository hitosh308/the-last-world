extends SceneTree

const Launch := preload("res://src/game/vsl/launch.gd")
const LAUNCH_SCENE := preload("res://scenes/vsl/exploration.tscn")
const Splash := preload("res://src/view/vsl/ui/publisher/splash.gd")
const SCENE := preload("res://scenes/vsl/ui/publisher/splash.tscn")

var _checks := 0
var _failed := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_normal()
	_delayed_frames()
	_skip_and_drain()
	_hidden_tab()
	await _same_game_title()
	print("VSL Publisher: %d passed, %d failed" % [_checks - _failed, _failed])
	quit(int(_failed != 0))


func _normal() -> void:
	var splash := _open()
	splash._advance(70)
	_check(is_equal_approx(splash._logo.modulate.a, 0.104), "Fade-in eases in")
	splash._advance(280)
	_check(is_equal_approx(splash._logo.modulate.a, 0.896), "Fade-in eases out")
	for time: int in [350, 1000, 1650]:
		splash._advance(time)
		_check(splash._logo.modulate.a == 1.0, "Full opacity at %d ms" % time)
	splash._advance(1825)
	_check(is_equal_approx(splash._logo.modulate.a, 0.5), "Fade-out midpoint")
	splash._advance(2000)
	_check(splash._logo.modulate.a == 0.0 and splash.modulate.a == 1.0, "Logo ends at 2000 ms")
	splash._advance(2225)
	_check(is_equal_approx(splash.modulate.a, 0.5), "Title fade midpoint")
	splash._advance(2449)
	_check(splash.visible, "Input remains gated before 2450 ms")
	splash._advance(2450)
	_check(not splash.visible, "Title accepts input at 2450 ms")
	splash.free()


func _delayed_frames() -> void:
	var splash := _open()
	var requests: Array[int] = []
	splash.revealing_title.connect(func() -> void: requests.append(splash._title_fade_at))
	splash._advance(2280)
	_check(requests == [2000] and is_equal_approx(splash.modulate.a, 1.0 - smoothstep(0.0, 450.0, 280.0)),
		"A late frame shows the correct point of the title fade and reveals it once")
	splash._advance(2449)
	_check(splash.visible, "A late frame cannot unlock input early")
	splash._advance(2450)
	_check(not splash.visible and requests.size() == 1, "A late frame cannot extend the title deadline")
	splash.free()

	splash = _open()
	splash._try_skip(700)
	splash._advance(1400)
	_check(not splash.visible and splash._title_fade_at == 850,
		"After a stall spanning both skip fades, the next rendered frame has usable title input")
	splash.free()


func _skip_and_drain() -> void:
	var splash := _open()
	splash._try_skip(349)
	_check(splash._skip_at == -1, "Skip rejected before 350 ms")
	splash._try_skip(350)
	_check(splash._logo_ends_at == 500, "Skip allowed at 350 ms and finishes in 150 ms")
	splash._try_skip(400)
	_check(splash._logo_ends_at == 500, "Repeated skip cannot extend the fade")
	var key := InputEventKey.new()
	key.keycode = KEY_ENTER
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	var touch := InputEventScreenTouch.new()
	touch.index = 2
	var pad := InputEventJoypadButton.new()
	pad.button_index = JOY_BUTTON_A
	var inputs: Array[InputEvent] = [key, click, touch, pad]
	for event in inputs:
		event.pressed = true
		_check(splash.consume_input(event), "Press consumed: %s" % event.get_class())
	splash._advance(500)
	splash._advance(949)
	_check(splash.visible, "Skip still uses the full title fade")
	splash._advance(950)
	_check(not splash.visible, "Skip hands off to title")
	key.echo = true
	_check(splash.consume_input(key), "Held key repeat consumed after fade")
	key.echo = false
	for event in inputs:
		event.pressed = false
		_check(splash.consume_input(event), "Carried release consumed: %s" % event.get_class())
		event.pressed = true
		_check(not splash.consume_input(event), "New input passes: %s" % event.get_class())
	splash.free()
	splash = _open()
	splash._try_skip(1900)
	_check(splash._logo_ends_at == 2000, "Late skip never lengthens the normal fade")
	splash.free()


func _hidden_tab() -> void:
	var splash := _open()
	splash._advance(1000)
	splash._set_tab_hidden(true, 1000)
	splash._set_tab_hidden(true, 1500)
	splash._advance(7000)
	splash._try_skip(7000)
	_check(splash._logo.modulate.a == 1.0 and splash._skip_at == -1,
		"Hidden tab freezes the logo and ignores skip")
	splash._set_tab_hidden(false, 7000)
	splash._advance(8000)
	_check(splash._logo.modulate.a == 0.0 and splash.modulate.a == 1.0,
		"Resume ends the logo only after the remaining visible interval")
	splash._advance(8100)
	var alpha := splash.modulate.a
	splash._set_tab_hidden(true, 8100)
	splash._advance(10000)
	_check(splash.modulate.a == alpha, "Hidden tab also freezes the title fade")
	splash._set_tab_hidden(false, 10000)
	splash._advance(10350)
	_check(not splash.visible, "Title fade completes after its remaining visible interval")
	splash.free()


func _same_game_title() -> void:
	var game: Launch = LAUNCH_SCENE.instantiate()
	root.add_child(game)
	var deadline := Time.get_ticks_msec() + 10000
	while game._publisher.visible and Time.get_ticks_msec() < deadline:
		await process_frame
	var nav := game._flow.navigation
	var title := nav.top() as Launch.Flow.Title
	_check(title != null and not title.new_game.disabled and not game._publisher.visible and nav.depth() == 1,
		"Boot opens one operational title")
	_check(not game._music.playing, "Startup is silent")
	_check(not game._flow.open_title() and nav.depth() == 1, "The existing title route rejects duplicates")
	nav.close_all(&"publisher_test")
	_check(game._flow.open_title() and nav.depth() == 1 and not game._publisher.visible,
		"Reopening a title route in the same game does not replay the splash")
	game.free()


func _open() -> Splash:
	var splash: Splash = SCENE.instantiate()
	var raster := Image.create_empty(4, 2, false, Image.FORMAT_RGBA8)
	splash.get_node("Logo").texture = ImageTexture.create_from_image(raster)
	root.add_child(splash)
	splash.set_process(false)
	splash._advance(0)
	return splash


func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failed += 1
	print("%s: %s" % ["PASS" if condition else "FAIL", label])
