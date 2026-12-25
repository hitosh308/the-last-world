extends SceneTree

const Demo := preload("res://tests/vsl/ui/start_save/demo.gd")
const SCENE := preload("res://tests/vsl/ui/start_save/demo.tscn")
const Fixture := preload("res://tests/vsl/battle/fixture.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const Codec := preload("res://src/data/vsl/save_codec.gd")

var _checks := 0
var _failures := 0


class DelayedRead extends Demo.Save:
	func load(slot: String) -> Dictionary:
		await (Engine.get_main_loop() as SceneTree).create_timer(0.06).timeout
		return await super.load(slot)


class DeferredWrite extends Demo.Save:
	var writes := 0

	func _request(action: String, slot: String, op: Dictionary, expected := {}, replacement := {}) -> Dictionary:
		var reply := await super._request(action, slot, op, expected, replacement)
		if action == "commit":
			writes += 1
			await (Engine.get_main_loop() as SceneTree).create_timer(0.04).timeout
			if reply["status"] == "ok":
				return Codec.failure("unconfirmed", "test_lost_reply")
		return reply


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := ProjectSettings.globalize_path("user://")
	var profile := OS.get_environment("XDG_DATA_HOME")
	if (profile.is_empty() or not path.begins_with(profile.path_join("godot/app_userdata/"))
			or DirAccess.dir_exists_absolute("user://vsl")):
		printerr("Use a fresh absolute XDG_DATA_HOME.")
		quit(2)
		return
	var demo: Demo = SCENE.instantiate()
	root.add_child(demo)
	var flow := demo.flow
	var nav := flow.navigation
	var title: Demo.Flow.Title = nav.top()
	_check(title.resume.disabled and not title.new_game.disabled, "Empty title permits new game only")
	_check(title.settings.disabled and not title.quit.disabled, "Only wired native features are enabled")
	title.new_game.pressed.emit()
	_check(demo.arrivals == [false] and not demo.host.snapshot().is_empty(), "New game initializes via RunHost")
	_check(flow.open_menu(demo.open_menu), "Open M2")
	var menu: Demo.Flow.Menu = nav.top()
	_check(menu.active.get_child_count() == 1 and menu.standby.get_child_count() == 0, "Actual starting roster")
	menu.save.grab_focus()
	menu.save.pressed.emit()
	var view: Demo.Flow.Slots = nav.top()
	_check(view.rows.size() == 2 and view.rows["manual"].has_focus(), "Two fixed rows, manual selected for save")
	view.rows["auto"].pressed.emit()
	_check(view.action.disabled, "Autosave cannot be manually written")
	view.rows["manual"].pressed.emit()
	view.action.pressed.emit()
	_check(view.status.text == "保存完了", "Verified receipt before showing success")
	var saved := await demo.service.load("manual")
	_check(saved["generation"] == 1 and saved["candidate"]["growth"] == demo.host.snapshot()["growth"],
		"Real persisted generation and party")
	view.action.grab_focus()
	view.action.pressed.emit()
	var modal: Demo.Flow.Confirm = nav.top()
	_check(modal.cancel_button.has_focus(), "Overwrite defaults to cancel")
	var cancel := InputEventAction.new()
	cancel.action = &"ui_cancel"
	cancel.pressed = true
	flow.consume_input(cancel)
	_check(nav.top() == view and view.action.has_focus(), "Escape restores the save action")
	_check((await demo.service.load("manual"))["expected"] == saved["expected"], "Cancel keeps original bytes")
	view.action.pressed.emit()
	modal = nav.top()
	var other := await demo.service.save("manual", saved["candidate"], saved["expected"], "external-update")
	_check(other["status"] == "saved", "External write while modal is open")
	modal.confirm_button.pressed.emit()
	_check(view.status.text.contains("競合") and (await demo.service.load("manual"))["generation"] == 2,
		"Confirmation uses the observed receipt and prevents stale overwrite")

	var manual_path := "user://vsl/manual.json"
	var backup_path := "user://vsl/manual.bak.json"
	var primary := FileAccess.get_file_as_string(manual_path)
	var backup := FileAccess.get_file_as_string(backup_path)
	_write(manual_path, "invalid")
	view.refresh.pressed.emit()
	_check(view.rows["manual"].text.contains("復旧可能"), "Backup selected through real codec")
	_write(backup_path, "invalid")
	view.refresh.pressed.emit()
	_check(view.rows["manual"].text.contains("破損") and view.action.disabled, "Damaged slot cannot be overwritten")
	var incompatible: Dictionary = JSON.parse_string(primary)
	incompatible["format_version"] = 100
	_write(manual_path, JSON.stringify(incompatible))
	view.refresh.pressed.emit()
	_check(view.rows["manual"].text.contains("非互換") and view.action.disabled, "Incompatible slot protected")
	_write(manual_path, primary)
	_write(backup_path, backup)
	view.refresh.pressed.emit()

	var stage := manual_path + ".stage"
	DirAccess.make_dir_absolute(stage)
	_write(stage.path_join("keep"), "fixture")
	view.action.pressed.emit()
	modal = nav.top()
	modal.confirm_button.pressed.emit()
	_check(view.status.text.contains("失敗") and FileAccess.get_file_as_string(manual_path) == primary,
		"Real write failure never claims success")
	DirAccess.remove_absolute(stage.path_join("keep"))
	DirAccess.remove_absolute(stage)

	nav.request_cancel()
	_check(nav.top() == menu and menu.save.has_focus(), "Save return restores M2 entrance")
	menu.load_game.grab_focus()
	menu.load_game.pressed.emit()
	view = nav.top()
	_check(view.rows["manual"].has_focus(), "Load defaults to available manual slot")
	view.action.pressed.emit()
	modal = nav.top()
	modal.cancel_button.pressed.emit()
	_check(demo.arrivals == [false] and nav.top() == view, "Progress loss confirmation cancels safely")
	nav.request_cancel()
	_check(menu.load_game.has_focus(), "Load return restores M2 entrance")
	menu.load_game.pressed.emit()
	view = nav.top()
	var location: Dictionary = demo.host.snapshot()["location"]
	location["position_cell"][0] += 0.1
	_check(demo.host.move(location, demo.host.map_entry_token())["error"] == null, "Move away from captured position")
	view.action.pressed.emit()
	modal = nav.top()
	modal.confirm_button.pressed.emit()
	_check(demo.arrivals == [false, true] and nav.depth() == 0 and demo.open_menu.has_focus(),
		"Adopted load closes to exploration and restores entry")
	_check(demo.host.snapshot()["location"] == saved["candidate"]["location"], "RunHost reloaded persisted landing")
	var bundle: Dictionary = Demo.Loader.load(Demo.MANIFEST)["bundle"]
	await _title_and_delayed(bundle)
	_party_layout()
	demo.queue_free()
	await process_frame
	print("UI-IMP-02: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _title_and_delayed(bundle: Dictionary) -> void:
	var world := Demo.World.new()
	var host := Demo.Host.new(bundle, world)
	var party := Demo.Party.new(host, bundle)
	var writer := DeferredWrite.new(bundle, host)
	var runner := Demo.Runner.new(host, bundle, party, null, null, writer, world)
	var ports := Demo.Ports.new(bundle, host, party, runner, writer)
	var scene: Demo.Flow = Demo.FLOW_SCENE.instantiate()
	root.add_child(scene)
	scene.bind(ports)
	# Seed a real auto generation and verify fresh start leaves both files byte-identical.
	var seed: Dictionary = (await writer.load("manual"))["candidate"]
	seed["checkpoint_id"] = "goal"
	seed["scenario_node_id"] = "goal"
	seed["location"] = State.checkpoint_location("goal", bundle)
	var encoded := Codec.new(bundle).encode(seed, 1)
	_check(encoded["status"] == "ok", "Encode existing autosave fixture")
	_write("user://vsl/auto.json", encoded["text"])
	var manual := FileAccess.get_file_as_string("user://vsl/manual.json")
	scene.open_title()
	var title: Demo.Flow.Title = scene.navigation.top()
	_check(not title.resume.disabled, "Existing slots enable title resume")
	title.resume.grab_focus()
	title.resume.pressed.emit()
	var slots: Demo.Flow.Slots = scene.navigation.top()
	_check(slots.rows["auto"].has_focus() and slots.rows["auto"].text.contains("正常"),
		"Title load defaults to available autosave")
	scene.navigation.request_cancel()
	_check(title.resume.has_focus(), "Title load returns focus to Continue")
	title.new_game.pressed.emit()
	_check(FileAccess.get_file_as_string("user://vsl/auto.json") == encoded["text"]
		and FileAccess.get_file_as_string("user://vsl/manual.json") == manual, "New game preserves both slots")
	scene.open_menu()
	var menu: Demo.Flow.Menu = scene.navigation.top()
	menu.save.pressed.emit()
	slots = scene.navigation.top()
	slots.action.pressed.emit()
	var modal: Demo.Flow.Confirm = scene.navigation.top()
	modal.confirm_button.pressed.emit()
	modal.confirm_button.pressed.emit()
	_check(slots.status.text == "処理中…" and slots.action.disabled, "Pending write locks activation and shows progress")
	await create_timer(0.08).timeout
	_check(writer.writes == 1 and slots.status.text.contains("未確認"), "Lost reply and repeated activation distinguished")
	slots.refresh.pressed.emit()
	slots.action.pressed.emit()
	_check(writer.writes == 1 and slots.status.text == "保存完了", "Readback confirms a write even after refreshing the list")
	scene.queue_free()

	var delayed := Demo.Ports.new(bundle, host, party, runner, writer, DelayedRead.new(bundle, host))
	var replacement: Demo.Flow = Demo.FLOW_SCENE.instantiate()
	root.add_child(replacement)
	replacement.bind(delayed)
	replacement.open_title()
	replacement.navigation.close_all()
	replacement.bind(ports)
	replacement.open_title()
	title = replacement.navigation.top()
	_check(not title.resume.disabled, "Replacement title obtains current receipts")
	await create_timer(0.18).timeout
	_check(replacement.navigation.top() == title and not title.resume.disabled and title.status.text.is_empty(),
		"Old async slot notification cannot alter a replacement route")
	replacement.queue_free()


func _party_layout() -> void:
	var loaded := Fixture.load_bundle("five")
	var bundle: Dictionary = loaded["bundle"]
	var world := Demo.World.new()
	var host := Demo.Host.new(bundle, world)
	var party := Demo.Party.new(host, bundle)
	var writer := Demo.Save.new(bundle, host)
	var runner := Demo.Runner.new(host, bundle, party, null, null, writer, world)
	var ports := Demo.Ports.new(bundle, host, party, runner, writer)
	_check(host.initialize(party)["error"] == null, "Initialize max-party fixture")
	var members := ports.party_view()
	_check(members["active"].size() == 4 and members["standby"].size() == 1,
		"Four active slots and actual standby; non-roster excluded")
	var menu: Demo.Flow.Menu = Demo.Flow.MENU_SCENE.instantiate()
	menu.build(members)
	_check(menu.active.columns == 2 and menu.active.get_child_count() == 4 and menu.standby.get_child_count() == 1,
		"2×2 pair cards and compact standby row")
	menu.free()


func _check(condition: bool, description: String) -> void:
	_checks += 1
	if not condition:
		_failures += 1
		printerr("FAIL: " + description)


static func _write(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()
