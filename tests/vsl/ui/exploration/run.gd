extends SceneTree

const Coordinates := preload("res://src/view/vsl/ui/exploration/world_coordinates.gd")
const Art := preload("res://src/view/vsl/ui/exploration/world_art.gd")
const Fixture := preload("res://tests/vsl/ui/exploration/fixture.gd")
const Scene := preload("res://tests/vsl/ui/exploration/fixture.tscn")
const Details := preload("res://src/view/vsl/ui/exploration/details.gd")
const FirstMoveHint := preload("res://src/game/vsl/ui/exploration/first_move_hint.gd")

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_coordinates()
	_first_move()
	var game: Fixture = Scene.instantiate()
	root.add_child(game)
	_check(game.failure == null, "Fixture content loads through ContentLoader")
	if game.failure == null:
		_art(game)
		await _explore(game)
		await _region_labels(game)
		await _context_priority(game)
		await _autosave_notice(game)
		await _details(game)
	game.free()
	print("UI-IMP-03: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _coordinates() -> void:
	var coords := Coordinates.new()
	for item: Array in [[Vector2(1920, 1080), 1.0, 4], [Vector2(1120, 704), 1.0, 2],
			[Vector2(1024, 768), 1.0, 2], [Vector2(1120, 704), 2.0, 4], [Vector2(320, 240), 1.0, 2.0 / 3.0]]:
		var density: float = item[1]
		var transform := Transform2D(0.0, Vector2.ONE * density, 0.0, Vector2(11, 7))
		coords.fit(item[0], transform)
		var pixels: Rect2 = transform * coords.fitted_rect
		_check(pixels.size.is_equal_approx(Vector2(Coordinates.SIZE) * float(item[2])),
			"Uses the largest fitting integer scale in drawable pixels, or nearest downscale below 1×")
		_check(pixels.position.is_equal_approx(pixels.position.floor()), "Drawable origin uses whole device pixels")
		coords.follow(Vector2i(36, 28), Vector2(14.75, 13.125))
		var center := coords.logical_to_local(Vector2(15.5, 13.5))
		_check(coords.local_to_cell(center) == Vector2i(15, 13), "Cue center maps back to the same logical cell")
		_check(coords.local_to_cell(coords.fitted_rect.end) == null, "Exclusive right and bottom bounds reject a hit")
	var float_residue := Transform2D(0.0, Vector2(0.00006, -0.00006))
	coords.fit(Vector2(Coordinates.SIZE), float_residue)
	_check((float_residue * coords.fitted_rect).size.is_equal_approx(Vector2(Coordinates.SIZE)),
		"Whole-pixel window edges survive floating-point transform residue")
	coords.follow(Vector2i(36, 28), Vector2(35.999, 27.999))
	_check(coords.camera_origin == Vector2(384, 402), "Camera clamps at far map edges")
	coords.follow(Vector2i(4, 3), Vector2(0.5, 0.5))
	_check(coords.camera_origin == Vector2(-192, -99), "A smaller map is centered in the 480×270 field")
	_check(coords.local_to_cell(coords.fitted_rect.position) == null, "Small-map padding has no logical cell")
	_check(coords.local_to_cell(coords.logical_to_local(Vector2(3.5, 2.5))) == Vector2i(3, 2),
		"Small-map padding is included in both transforms")
	var alley_feet := Vector2(16.5, 5.5)
	coords.follow(Vector2i(18, 10), alley_feet)
	_check(coords.limit_focus_right(300.0) and coords.logical_to_local(alley_feet).x <= 300.0,
		"A short map keeps the east arrival clear of the panel")
	var gate := Vector2(16.5, 3.5)
	_check(coords.local_to_cell(coords.logical_to_local(gate)) == Vector2i(16, 3),
		"Input uses the same shifted camera as the world")
	_check(coords.limit_focus_right(float(Coordinates.SIZE.x)) and coords.camera_origin == Vector2(-24, -15),
		"Closing the panel restores the map-centered camera")
	var door_right := 324.0
	coords.follow(Vector2i(15, 10), Vector2(4.5, 7.5), door_right)
	coords.limit_focus_right(302.0)
	_check(door_right - coords.camera_origin.x <= 302.0, "The lab door fits clear of the minimap")
	var door := Vector2(11.5, 5.5)
	_check(coords.local_to_cell(coords.logical_to_local(door)) == Vector2i(11, 5),
		"The compensated camera hits the existing lab door cell")
	coords.follow(Vector2i(15, 10), Vector2(1.5, 7.5), door_right)
	coords.limit_focus_right(200.0)
	_check(36.0 - coords.camera_origin.x >= Coordinates.ACTOR / 2.0,
		"On a very narrow display the hero remains visible at the west edge")
	coords.limit_focus_right(float(Coordinates.SIZE.x))
	_check(coords.camera_origin == Vector2(-60, -15), "Hiding the HUD releases the door clearance")


func _first_move() -> void:
	var early := FirstMoveHint.new()
	early.active = true
	_check(not early.advance(20.0, false, false, false), "Opening and held inputs do not start the hint clock")
	_check(not early.advance(1.0, true, true, true), "The first walk leaves the hint visible until two seconds")
	_check(not early.advance(2.0, true, false, true), "An interaction prompt does not count as visible hint time")
	_check(early.advance(1.0, true, true, true), "The hint ends after two visible seconds and a walk")
	var idle := FirstMoveHint.new()
	idle.active = true
	_check(not idle.advance(7.99, true, true, false) and idle.advance(0.01, true, true, false),
		"The hint expires after eight seconds even when the hero stays put")


func _context_priority(game: Fixture) -> void:
	var view = game.h2
	view.show_target("", "")
	view.set_move_hint("十字キー　移動")
	_check(view._context_card.visible and view._context.text == "十字キー　移動",
		"The move hint uses the existing bottom context slot")
	view.show_target("guide", "[A] 案内人と話す")
	_check(view._context.text == "[A] 案内人と話す", "The interaction prompt takes precedence")
	view.show_target("", "")
	_check(view._context.text == "十字キー　移動", "Leaving the target restores a still-active move hint")
	view.set_move_hint("")
	await _frames(2)
	_check(not view._context_card.visible, "The bottom context closes after the hint expires")


func _autosave_notice(game: Fixture) -> void:
	var view = game.h2
	view.set_hud_visible(true)
	view.show_autosave({"status": "enabled", "reason": "ok", "waiting": false})
	_check(not view._save_notice.visible, "Loading an enabled slot is not a new save")
	view.show_autosave({"status": "unconfirmed", "reason": "unconfirmed", "waiting": true})
	_check(view._save_notice_text.text == "オートセーブ確認中", "An in-flight retry does not claim completion")
	view.show_autosave({"status": "unconfirmed", "reason": "unconfirmed", "waiting": false})
	_check(view._save_notice_text.text == "オートセーブ未確認" and view._save_notice_timer.is_stopped(),
		"An unconfirmed save stays distinct and does not dismiss itself")
	view.show_autosave({"status": "enabled", "reason": "saved", "waiting": false})
	await _frames(2)
	var rect: Rect2 = view._save_notice.get_global_rect()
	_check(view._save_notice.is_visible_in_tree() and view._save_notice_text.text == "オートセーブ完了"
		and view._save_notice.mouse_filter == Control.MOUSE_FILTER_IGNORE
		and not rect.intersects(view._region_card.get_global_rect())
		and not rect.intersects(view._objective_card.get_global_rect()),
		"Confirmed autosave appears between H2 plates without taking input")
	view.set_hud_visible(false)
	_check(not view._save_notice.is_visible_in_tree() and view._save_notice_timer.paused,
		"Covered exploration does not consume notification visibility time")
	view.set_hud_visible(true)
	_check(view._save_notice.is_visible_in_tree() and not view._save_notice_timer.paused,
		"Returning to exploration resumes the confirmation")
	view._save_notice_timer.timeout.emit()
	_check(not view._save_notice.visible, "The confirmation disappears after its visibility interval")
	view.show_autosave({"status": "protected", "reason": "ok", "waiting": false})
	_check(view._save_notice_text.text == "オートセーブ枠は保護中", "A manual load identifies a protected autosave")
	view.show_autosave({"status": "enabled", "reason": "ok", "waiting": false})
	_check(not view._save_notice.visible, "Loading autosave clears an earlier protection notice")


func _art(game: Fixture) -> void:
	var art := Art.new(game.bundle)
	var actor := art.get_asset("actor", "actor_sprite")
	_check(actor["frames"]["plain"]["rect"].size == Vector2(48, 48), "Actor atlas resolves native 48px cells")
	_check(actor["frames"]["plain"]["anchor"] == Vector2(24, 44), "Actor source foot anchors are retained")
	_check(Art.clip_frame(actor, "walk_east", 110.0) == "stride", "Walk selects frames by clip durations")
	_check(Art.clip_frame(actor, "walk_east", 210.0) == "plain", "Walk cycles")
	_check(art.get_asset("tile", "tileset")["frames"]["plain"]["rect"].size == Vector2(24, 24), "Tile atlas resolves a 24px region")
	var bad_bundle: Dictionary = Fixture.Loader.load("res://tests/vsl/contracts/fixtures/manifest.json")["bundle"]
	var invalid := Art.new(bad_bundle)
	var issues: Array = []
	invalid.issue_detected.connect(issues.append)
	_check(invalid.get_asset("tile", "tileset").is_empty(), "A legacy 4px fixture cannot be silently stretched")
	invalid.get_asset("tile", "tileset")
	_check(issues.size() == 1 and issues[0]["code"] == "invalid_frame_size", "Invalid asset is reported once")


func _explore(game: Fixture) -> void:
	await process_frame
	var view = game.h2
	var start: Array = game.probe()["feet"]
	_check(game.probe()["hud"] and game.probe()["target"].ends_with("案内人と話す"), "Near eligible NPC shows a talk prompt")
	_check(view._hp.value_label.text.contains("20") and view._ap.value_label.text.contains("4"),
		"Leader gauge reads committed values")
	var wrong: Vector2 = view.cell_to_viewport(Vector2(8.5, 7.5))
	_click(wrong)
	await _frames(3)
	_check(not game.host.locked(), "Clicking the unavailable gate cannot activate a neighboring target")
	var guide: Vector2 = view.cell_to_viewport(Vector2(7.5, 7.5))
	_check(view.viewport_to_cell(guide) == Vector2i(7, 7), "Presentation point and mouse cell agree in the hosted Control")
	_click(guide)
	await _frames(3)
	_check(game.probe()["dialogue"] and game.host.locked() and not game.probe()["hud"],
		"Clicking the exact projected NPC cell opens real PresentationPort dialogue and hides HUD")
	Input.action_press("ui_right")
	await _frames(4)
	_check(game.probe()["feet"] == start, "Input polling cannot move the player during dialogue")
	game.presentation.action_requested.emit("ui_accept")
	game.presentation.action_requested.emit("ui_accept")
	_check(game.probe()["cg"], "Dialogue advances to the existing CG")
	game.presentation.action_requested.emit("ui_accept")
	await _frames(3)
	_check(game.probe()["hud"] and game.probe()["target"].is_empty(), "HUD returns and spent target disappears")
	_check(game.probe()["feet"] == start, "Held direction across dialogue close stays blocked")
	Input.action_release("ui_right")
	await _frames(2)
	game.controller.tick(Vector2i.RIGHT, 4.0, false)
	_check(is_equal_approx(float(game.probe()["feet"][0]), 9.0), "Blocked cell stops motion at the existing collision edge")
	_check(game.probe()["target"].contains("調べる"), "Gate becomes actionable after dialogue and approach")
	game.controller.tick(Vector2i.ZERO, 0.0, true)
	await _frames(3)
	_check(game.probe()["map"] == "lookout" and view._region.text == "見張り台", "Travel refreshes region and projection")
	_check(game.probe()["feet"] == start, "Travel uses the destination spawn")
	game.controller.tick(Vector2i.RIGHT, 1.5, false)
	game.controller.tick(Vector2i.ZERO, 0.0, true)
	await _frames(3)
	_check(game.probe()["battle"] and not game.probe()["hud"], "Fixed encounter owns input and hides H2")
	var guard: Vector2 = view.cell_to_viewport(Vector2(8.5, 7.5))
	game.nav.top().confirm_button.pressed.emit()
	_check(game.presentation.effect.visible, "Victory triggers the existing targeted visual cue")
	var effect: Sprite2D = game.presentation.effect
	var effect_center := effect.get_global_transform_with_canvas() * (effect.texture.get_size() / 2.0)
	_check(effect_center.is_equal_approx(guard), "Actual cue sprite is centered at the same parent viewport point as the hit cell")
	game.presentation.cue_finished.emit()
	await _frames(3)
	_check(game.probe()["feet"] == [9.5, 8.5] and game.probe()["hud"], "Victory commits the new spawn and returns to H2")
	_check(view._hp.value_label.text.begins_with("17 /") and view._ap.value_label.text.begins_with("3 /"),
		"Victory refreshes committed HP and AP")
	_check(not game.probe()["objective"] and game.probe()["target"].is_empty(), "Absent objective and disabled target leave no HUD rows")
	game.restore_saved()
	await _frames(3)
	_check(game.probe()["map"] == "glade" and game.probe()["feet"] == start and game.probe()["hp"] == 20
		and game.probe()["objective"], "Host load replaces location, projection, resource values and objective")
	game._open_menu()
	Input.action_press("ui_right")
	await _frames(4)
	_check(game.probe()["menu"] and not game.probe()["hud"] and game.probe()["feet"] == start,
		"Menu ownership blocks motion with no RunHost operation lock")
	game.nav.request_cancel()
	await _frames(4)
	_check(game.probe()["feet"] == start, "Closing a modal gates already-held motion")
	Input.action_release("ui_right")
	await _frames(2)
	Input.action_press("ui_up")
	await _frames(4)
	Input.action_release("ui_up")
	_check(game.probe()["feet"][1] < start[1], "A fresh direction moves after release")
	_check(game.issues.is_empty(), "All diagnostic render assets resolve under their declared kinds")


func _region_labels(game: Fixture) -> void:
	var view = game.h2
	var original_size: Vector2 = view.size
	var frame := game.host.projection().duplicate(true)
	var original_name: String = frame["map"]["label"]
	for resolution: Vector2 in [Vector2(1024, 768), Vector2(1120, 704),
			Vector2(1180, 812), Vector2(1920, 1080)]:
		view.size = resolution
		view.show_status({}, "赤帽子の子を助ける")
		for label: String in ["アステラ港", "パン屋の裏道", "アステラ港・診療所"]:
			frame["map"]["label"] = label
			view.show_world(frame)
			await _frames(2)
			var font: Font = view._region.get_theme_font(&"font")
			var font_size: int = view._region.get_theme_font_size(&"font_size")
			var text_width := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
			_check(view._region.text == label and view._region.size.x >= text_width
				and not view._region_card.get_global_rect().intersects(view._objective_card.get_global_rect()),
				"%s shows %s in full beside the objective" % [resolution, label])
	view.size = original_size
	frame["map"]["label"] = original_name
	view.show_world(frame)


func _details(game: Fixture) -> void:
	var view = game.h2
	var frame := game.host.projection().duplicate(true)
	var full_label := "アステラ港臨海研究区画".repeat(20)
	var full_objective := ("ゴム長靴をはいた港の作業員に、避難の進み具合と待ち合わせ場所を確認する。\n").repeat(30)
	frame["map"]["label"] = full_label
	view.enable_details(true)
	view.show_world(frame)
	view.show_status({}, full_objective)
	await _frames(2)
	_check(view._details_button.visible and view._details_button.size.y >= 44
		and view._region.max_lines_visible == 2 and view._objective.max_lines_visible == 3,
		"Compressed map and objective labels expose a 44-pixel details button")
	var requests := []
	view.details_requested.connect(func() -> void: requests.append(true))
	_click(view._details_button.get_global_rect().get_center())
	await _frames(2)
	_check(requests == [true], "The details affordance takes the pointer click")
	var values: Dictionary = view.details_contents()
	_check(values["region"] == full_label and values["objective"] == full_objective,
		"Opening details retains the complete formal place name and objective")

	var panel := Details.new()
	panel.configure(values["region"], values["objective"], values["instruction"])
	panel.show_controls("操作案内の末尾")
	root.add_child(panel)
	panel.size = Vector2(1024, 768)
	await _frames(3)
	var bar := panel._scroll.get_v_scroll_bar()
	_check(bar.visible and bar.max_value > bar.page, "Long text scrolls within the details panel")
	var down := InputEventAction.new()
	down.action = &"ui_down"
	down.pressed = true
	for index in 100:
		panel.scroll_input(down)
	_check(is_equal_approx(bar.value, bar.max_value - bar.page),
		"Directions can read through the end of a long details panel")
	panel.free()


func _click(point: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = true
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)


func _frames(count: int) -> void:
	for frame in range(count):
		await physics_frame
	await process_frame


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures += 1
		printerr("FAIL: " + label)
