extends RefCounted

const Harbor := preload("res://tests/vsl/harbor-illustration/harbor.gd")
## Optional evidence hooks for the isolated prototype build.

var controls_movement := false
var _scene: Control
var _countdown := 0.0
var _browser: JavaScriptObject
var _output := ""
var _exit_pending := false
var _elapsed := 0.0
var _frame_ms: Array[float] = []
var _engine_ms: Array[float] = []
var _last_frame := 0
var _run_check := false
var _shot := "arrival"


static func requested_look() -> String:
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		for option: String in str(browser.location.search).trim_prefix("?").split("&"):
			if option in ["look=r1", "look=r2"]:
				return option.trim_prefix("look=")
	else:
		for argument: String in OS.get_cmdline_user_args():
			if argument in ["--map-r1", "--map-r2"]:
				return argument.trim_prefix("--map-")
	return "r3"


func attach(scene: Control) -> void:
	_scene = scene
	if OS.has_feature("web"):
		var browser := JavaScriptBridge.get_interface("window")
		var options := str(browser.location.search).trim_prefix("?").split("&")
		if "probe=1" in options:
			_browser = browser
			scene.freeze = "freeze=1" in options
			if "mode=legacy" in options:
				scene.set_mode("legacy")
			for option: String in options:
				if option.begins_with("shot="):
					_apply_shot(option.trim_prefix("shot="))
		return
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--map-output="):
			_output = argument.trim_prefix("--map-output=")
		elif argument == "--map-legacy":
			scene.set_mode("legacy")
		elif argument.begins_with("--map-shot="):
			_shot = argument.trim_prefix("--map-shot=")
		elif argument == "--map-verify":
			_run_check = true
		elif argument == "--map-verify-art":
			var ok: bool = scene.art.has_method("verify_catalog") and scene.art.verify_catalog()
			scene.get_tree().quit(0 if ok else 1)
			return
	if not _output.is_empty():
		scene.freeze = true
		controls_movement = true
		_countdown = 1.5
	if _run_check:
		controls_movement = true
		_verify_logic()
	if not _output.is_empty():
		_apply_shot(_shot)


func _apply_shot(shot: String) -> void:
	var model = _scene.model
	var pose := Harbor.START
	var facing := "north"
	match shot:
		"arrival": pass
		"service-off": pose = Vector2(20.5, 3.5)
		"service", "closed", "quay":
			model.feet = Vector2(19.5, 4.5)
			_scene._interact()
			if shot in ["closed", "quay"]:
				model.feet = Vector2(21.5, 4.5)
				_scene._refresh_hud()
				_scene._interact()
				if shot == "quay":
					_scene._interact()
			match shot:
				"service": pose = Vector2(20.5, 3.5)
				"closed": pose = Vector2(17.5, 6.5)
				"quay":
					pose = Vector2(23.5, 14.5)
					facing = "south"
		_:
			push_error("Unknown harbor capture shot: " + shot)
			_scene.get_tree().quit(1)
			return
	if not model.walkable(Vector2i(pose.floor())):
		push_error("Harbor capture pose is outside the walkable area: %s." % pose)
		_scene.get_tree().quit(1)
		return
	_shot = shot
	_scene.freeze = true
	controls_movement = true
	model.feet = pose
	model.facing = facing
	_scene._notice = ""
	_scene._notice_left = 0.0
	_scene._refresh_hud()
	_scene.art.refresh()
	_scene.art.animate(0.0, 0.0, true, true)
	_scene.camera = _scene._camera_target()
	_scene._place_art()


func _verify_logic() -> void:
	var model = _scene.model
	var checks: Array[bool] = []
	checks.append(model.walkable(Vector2i(16, 5)) and model.walkable(Vector2i(17, 5)))
	model.walk(Vector2i.UP, 0.75)
	checks.append(model.feet.is_equal_approx(Vector2(17.5, 4.5)))
	model.walk(Vector2i.RIGHT, 0.5)
	checks.append(model.nearby() == "white_lever")
	model.interact()
	checks.append(model.guidance)
	model.walk(Vector2i.RIGHT, 0.5)
	checks.append(model.nearby() == "keeper_terminal")
	model.interact()
	checks.append(model.closed and model.frame["placements"]["stair_rail"]["enabled"])
	checks.append(not model.walkable(Vector2i(16, 5)) and not model.walkable(Vector2i(17, 5)))
	var closed_visual_ok: bool = not _scene.art.has_method("verify_layout") or _scene.art.verify_layout()
	model.walk(Vector2i.LEFT, 1.0)
	model.walk(Vector2i.DOWN, 1.0)
	checks.append(floori(model.feet.y) == 4)
	var top_stop: Vector2 = model.feet
	model.feet = Vector2(17.5, 6.5)
	model.walk(Vector2i.UP, 0.5)
	var bottom_stop: bool = floori(model.feet.y) == 6
	model.feet = top_stop
	model.walk(Vector2i.RIGHT, 1.0)
	model.interact()
	checks.append(not model.closed and not model.frame["placements"]["stair_rail"]["enabled"])
	model.walk(Vector2i.LEFT, 1.0)
	model.walk(Vector2i.DOWN, 1.25)
	checks.append(model.feet.y > 9.0)
	model.walk(Vector2i.RIGHT, 4.0)
	checks.append(model.feet.x < 25.0)
	var reopened_visual_ok: bool = not _scene.art.has_method("verify_layout") or _scene.art.verify_layout()
	var visual_ok := closed_visual_ok and reopened_visual_ok and bottom_stop
	print("MAP_VERIFY ", JSON.stringify(checks))
	print("MAP_VERIFY_LAYOUT ", JSON.stringify({"closed": closed_visual_ok, "open": reopened_visual_ok, "stop_from_south": bottom_stop}))
	_scene._reset()
	var passed := not checks.has(false) and visual_ok
	if not passed or _output.is_empty():
		_scene.get_tree().quit(0 if passed else 1)


func sample_frame(_delta: float) -> void:
	if _browser == null and _output.is_empty():
		return
	var now := Time.get_ticks_usec()
	var delta := (now - _last_frame) / 1000000.0 if _last_frame != 0 else 0.0
	_last_frame = now
	_elapsed += delta
	if _elapsed > 1.5 and not _exit_pending:
		_frame_ms.append(delta * 1000.0)
		_engine_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	if _browser != null:
		_countdown -= delta
		if _countdown <= 0.0:
			_countdown = 0.08 if not _scene.freeze else 0.2
			_browser.mapProbeJson = JSON.stringify(_report())
		if _frame_ms.size() >= 600:
			_frame_ms.clear()
			_engine_ms.clear()
	elif _elapsed >= 5.5 and not _exit_pending:
		_exit_pending = true
		_save.call_deferred()


func _save() -> void:
	await RenderingServer.frame_post_draw
	var image := _scene.get_viewport().get_texture().get_image()
	var error := image.save_png(_output + ".png")
	var data := _report()
	data["capture"] = [image.get_width(), image.get_height()]
	var frame_log := FileAccess.open(_output + ".frames.csv", FileAccess.WRITE)
	if frame_log == null:
		push_error("Could not open the frame timing CSV.")
		_scene.get_tree().quit(1)
		return
	frame_log.store_line("frame,frame_ms,process_ms")
	for index in _frame_ms.size():
		frame_log.store_csv_line(PackedStringArray([str(index + 1), str(_frame_ms[index]), str(_engine_ms[index])]))
	var logged := frame_log.get_error() == OK
	frame_log.close()
	print("MAP_RESULT ", JSON.stringify(data))
	_scene.get_tree().quit(0 if error == OK and logged else 1)


func _report() -> Dictionary:
	var rect: Rect2 = _scene.hud.viewport_raster_transform() * _scene.hud.coordinates.fitted_rect
	var model = _scene.model
	var camera: Vector2 = _scene.camera
	var feet: Vector2 = model.feet
	var window := _scene.get_window()
	var total_frame_ms: float = _frame_ms.reduce(func(total: float, ms: float) -> float: return total + ms, 0.0)
	return {
		"shot": _shot, "mode": _scene.mode, "feet": [feet.x, feet.y], "camera": [camera.x, camera.y],
		"field": [rect.position.x, rect.position.y, rect.size.x, rect.size.y],
		"drawable": [window.size.x, window.size.y], "guidance": model.guidance, "closed": model.closed,
		"nearby": model.nearby(), "behind_tower": _scene.art.behind("lighthouse"),
		"behind_crates": _scene.art.behind("quay_crates"), "stair_walkable": model.walkable(Vector2i(17, 5)),
		"hud_visible": _scene.hud.get_node("HUD").visible,
		"elapsed": _elapsed, "frames": _frame_ms.size(), "fps": Engine.get_frames_per_second(),
		"fps_mean": 1000.0 * _frame_ms.size() / total_frame_ms if total_frame_ms > 0.0 else 0.0,
		"frame_median_ms": _percentile(_frame_ms, 0.5), "frame_p95_ms": _percentile(_frame_ms, 0.95),
		"frame_p99_ms": _percentile(_frame_ms, 0.99),
		"process_median_ms": _percentile(_engine_ms, 0.5),
		"static_bytes": OS.get_static_memory_usage(),
		"static_peak_bytes": OS.get_static_memory_peak_usage(),
		"texture_rgba_bytes": _scene.art.rgba_bytes,
		"texture_monitor_bytes": int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)),
		"draw_calls": int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		"video_adapter": RenderingServer.get_video_adapter_name(),
		"video_adapter_vendor": RenderingServer.get_video_adapter_vendor(),
		"video_api_version": RenderingServer.get_video_adapter_api_version(),
		"video_rendering_method": RenderingServer.get_current_rendering_method(),
		"candidate": _scene.art.probe() if _scene.art.has_method("probe") else {},
	}


static func _percentile(samples: Array[float], percentile: float) -> float:
	if samples.is_empty():
		return 0.0
	var sorted := samples.duplicate()
	sorted.sort()
	return sorted[ceili((sorted.size() - 1) * percentile)]
