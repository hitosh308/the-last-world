extends SceneTree
## Exercise the Japanese UI through the 006 exploration host and prepare an isolated Web fixture.

const Exploration := preload("res://scenes/exploration.tscn")
const TextJA := preload("res://src/view/lynx/growth_text_ja.gd")
const ROWAN := "p_rowan"
const MIRA := "p_mira"
const SPARE_COAT := "proto_007f_reed_coat"
const SPARE_BLADE := "proto_007f_reed_blade"

var _game: Node
var _view: Control
var _checks := 0
var _failures := 0


func _initialize() -> void:
	root.size = Vector2i(1120, 704)
	_run.call_deferred()


func _run() -> void:
	_game = Exploration.instantiate()
	_game.save_directory = "user://proto-007f-test-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	root.add_child(_game)
	if _check(_game._design_enabled and _game._trial != null, "006 --design enables the exploration design"):
		_prepare_party()
		await _write_fixture()
		_key(KEY_G)
		await process_frame
		if _check(is_instance_valid(_game._growth_scene), "G opens growth from exploration"):
			_view = _game._growth_scene.get_node("View")
			_check(_view.theme.default_font == TextJA.FONT and _has_text("ローワン")
				and _has_text("リンクゲージ") and _has_text("シンダー 2"), "Japanese character and Lynx status")
			_check_layout("overview")
			await _inheritance()
			await _equipment()
			await _links_and_evolution()
			await _press(_button("Tab3"))
			_check(_has_text("出場メンバー") and _has_text("編成の変更"), "Japanese formation")
			_check_layout("formation")
			_view.close_selected.emit()
			await process_frame
			_check(_game._growth_scene == null and _game._mode == _game.Mode.EXPLORE, "close returns to exploration")
	_game.free()
	print("PROTO-007F: %d passed, %d failed, %d total" % [_checks - _failures, _failures, _checks])
	quit(0 if _failures == 0 else 1)


func _prepare_party() -> void:
	var growth: Dictionary = _game._growth
	var rowan: Dictionary = growth["members"][ROWAN]
	rowan["learned_art_ids"] = ["mend", "pulse"]
	rowan["protocol_wins"] = {"mend": 2, "pulse": 2}
	rowan["inherited_art_ids"] = ["mend", "pulse"]
	rowan["equipment_slots"]["weapon"] = "starter_reed_blade"
	growth["owned_lynxes"]["lynx_rowan"]["learning"] = 45
	growth["equipment_instances"][SPARE_COAT] = {"definition_id": "reed_coat", "affixes": [{"id": "guard", "value": 2}]}
	growth["equipment_instances"][SPARE_BLADE] = {"definition_id": "reed_blade", "affixes": [{"id": "force", "value": 1}]}
	growth["equipment_instances"]["proto_007f_reed_charm"] = {"definition_id": "reed_charm", "affixes": []}


func _write_fixture() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build"))
	_game._commit_exploration()
	var saved: Dictionary = await _game._trial.save("manual")
	var fixture := FileAccess.open("res://build/proto-007f-growth.json", FileAccess.WRITE)
	if _check(saved["status"] == "saved" and fixture != null, "write a validated 006 save for Web"):
		fixture.store_string(FileAccess.get_file_as_string(_game.save_directory.path_join("manual.json")))
		fixture.close()


func _inheritance() -> void:
	await _press(_button("Tab2"))
	_check(_has_text("継承設定（優先順）") and _has_text("手当て") and _has_text("波動"), "Japanese inheritance and arts")
	_check_layout("inheritance")
	await _press(_button("Later_mend"))
	_check(_game._growth["members"][ROWAN]["inherited_art_ids"] == ["pulse", "mend"]
		and _has_text("変更を反映しました。"), "reorder preserves art IDs and reports success")
	_game._growth["revision"] += 1
	await _press(_button("Earlier_mend"))
	_check(_game._growth["members"][ROWAN]["inherited_art_ids"] == ["pulse", "mend"]
		and _has_text("候補を選び直してください。"), "stale command fails with a Japanese notice")


func _equipment() -> void:
	await _press(_button("Tab4"))
	_check(_button("Slot_weapon").text.begins_with("武器") and _button("Slot_armor").text.begins_with("防具")
		and _button("Slot_accessory_1").text.begins_with("装飾品1")
		and _button("Slot_accessory_2").text.begins_with("装飾品2"), "four Japanese equipment slots")
	await _press(_button("Slot_armor"))
	await _press(_button("Candidate_1"))
	_check(_has_text("葦織りの上着 1") and _has_text("葦織りの上着 2")
		and _has_text("物理防御") and _has_text("(+2)") and _has_text("守備"), "same-name comparison shows both copies and authoritative delta")
	_check_layout("equipment comparison")
	await _press(_button("ApplyEquipment"))
	_check(_game._growth["members"][ROWAN]["equipment_slots"]["armor"] == SPARE_COAT, "replacement commits the selected instance ID")
	await _press(_button("Candidate_0"))
	_check(_button("ApplyEquipment").text == "装備を外す", "unequip can be previewed")
	await _press(_button("ApplyEquipment"))
	_check(_game._growth["members"][ROWAN]["equipment_slots"]["armor"] == null, "unequip clears the existing slot")
	await _press(_button("Member_" + MIRA))
	await _press(_button("Slot_weapon"))
	await _press(_button("Candidate_0"))
	_check(_has_text("このジョブでは装備不可") and _button("ApplyEquipment").disabled,
		"incompatible shared items can be inspected but cannot be equipped")
	_check_layout("equipment restriction")
	await _press(_button("Member_" + ROWAN))


func _links_and_evolution() -> void:
	await _press(_button("Tab1"))
	var modal: ConfirmationDialog = _view.find_child("ConfirmChange", true, false)
	var swap := _button_containing("ミラと交換")
	await _press(swap)
	_check(modal.visible and "ローワンとミラのリンクを交換しますか？" in modal.dialog_text
		and modal.get_cancel_button().text == "取消" and modal.get_ok_button().text == "決定", "Japanese confirmation includes both participants")
	_check_layout("link confirmation")
	_key(KEY_ESCAPE)
	_check(not modal.visible and _game._growth["links"][ROWAN] == "lynx_rowan", "Escape cancels without changing the link")
	await _press(swap)
	await _press(modal.get_ok_button())
	_check(_game._growth["links"][ROWAN] == "lynx_mira" and _game._growth["links"][MIRA] == "lynx_rowan",
		"confirmation exchanges original instance IDs")
	await _press(_button("Tab4"))
	_check(_has_text("効果無効") and _has_text("このジョブでは装備不可"), "incumbent stays visible after job becomes incompatible")
	await _press(_button("Tab1"))
	await _press(_button("Lynx_lynx_rowan"))
	_check(_has_text("番人の核 ×1") and _has_text("炎護士に進化"), "progressed Lynx lists Japanese evolution and material")
	_check_layout("evolution")
	await _press(_button_containing("炎護士に進化"))
	_check(modal.visible and "番人の核 ×1" in modal.dialog_text, "evolution confirms the material cost")
	await _press(modal.get_ok_button())
	_check(_game._growth["owned_lynxes"]["lynx_rowan"]["evolution_id"] == "evolve_flare_guard"
		and _has_text("進化 炎護士"), "evolution commits its original ID and displays its localized job")


func _has_text(value: String) -> bool:
	for control in _view.find_children("*", "Control", true, false):
		if (control is Label or control is Button) and control.is_visible_in_tree() and value in control.text:
			return true
	return false


func _button_containing(value: String) -> Button:
	for button: Button in _view.find_children("*", "Button", true, false):
		if button.is_visible_in_tree() and value in button.text:
			return button
	return null


func _button(id: String) -> Button:
	return _view.find_child(id, true, false) as Button


func _press(button: Button) -> void:
	if _check(button != null and not button.disabled, "can operate " + (str(button.name) if button else "missing button")):
		button.pressed.emit()
	await process_frame


func _key(code: Key) -> void:
	for pressed in [true, false]:
		var event := InputEventKey.new()
		event.physical_keycode = code
		event.keycode = code
		event.pressed = pressed
		root.push_input(event)


func _check_layout(screen: String) -> void:
	var unexpected_latin := RegEx.new()
	unexpected_latin.compile("[A-Za-z_]+")
	var problems := PackedStringArray()
	for control in _view.find_children("*", "Control", true, false):
		if not (control is Label or control is Button) or not control.is_visible_in_tree():
			continue
		var text: String = control.text
		for match_ in unexpected_latin.search_all(text):
			if match_.get_string() not in ["HP", "AP", "Tab", "Enter", "Esc"]:
				problems.append("unlocalized: " + text)
				break
		var font: Font = control.get_theme_font("font")
		for character in text:
			if character != "\n" and not font.has_char(character.unicode_at(0)):
				problems.append("missing glyph %s in %s" % [character, text])
				break
		if control is Label and control.get_visible_line_count() < control.get_line_count():
			problems.append("label lines are clipped: " + text)
		if control is Button or control.autowrap_mode == TextServer.AUTOWRAP_OFF:
			var style: StyleBox = control.get_theme_stylebox("normal")
			for line in text.split("\n"):
				var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, control.get_theme_font_size("font_size")).x
				if width + style.get_minimum_size().x > control.size.x + 1:
					problems.append("text overflows: " + line)
	_check(problems.is_empty(), "%s glyphs, locale and text bounds %s" % [screen, " / ".join(problems)])


func _check(ok: bool, description: String) -> bool:
	_checks += 1
	if ok:
		print("PASS: " + description)
	else:
		_failures += 1
		printerr("FAIL: " + description)
	return ok
