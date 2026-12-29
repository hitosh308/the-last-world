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


class GatedRead extends Demo.Save:
	signal release_read
	var hold := false
	var waiting := false

	func load(slot: String) -> Dictionary:
		if hold:
			waiting = true
			await release_read
			waiting = false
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


class ChronologyStorage extends Demo.Save:
	var lose_manual_reply := true
	var lose_auto_reply := false
	var withhold_auto_readback := false

	func _request(action: String, slot: String, op: Dictionary,
			expected := {}, replacement := {}) -> Dictionary:
		if action == "read" and slot == "auto" and withhold_auto_readback:
			return Codec.failure("unconfirmed", "test_readback_lost")
		var reply := await super._request(action, slot, op, expected, replacement)
		if action == "commit" and reply["status"] == "ok":
			if slot == "manual" and lose_manual_reply:
				lose_manual_reply = false
				return Codec.failure("unconfirmed", "test_manual_reply_lost")
			if slot == "auto" and lose_auto_reply:
				lose_auto_reply = false
				return Codec.failure("unconfirmed", "test_auto_reply_lost")
		return reply


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var path := ProjectSettings.globalize_path("user://").replace("\\", "/").simplify_path()
	var profile := OS.get_environment("VSL_TEST_PROFILE")
	if profile.is_empty():
		profile = OS.get_environment("XDG_DATA_HOME")
	profile = profile.replace("\\", "/").simplify_path()
	var userdata := profile.path_join("godot/app_userdata") + "/"
	if OS.get_name() == "Windows":
		path = path.to_lower()
		userdata = userdata.to_lower()
	if (not profile.is_absolute_path() or not path.begins_with(userdata)
			or DirAccess.dir_exists_absolute("user://vsl") or FileAccess.file_exists("user://vsl")):
		printerr("Use a fresh Godot data profile. Set VSL_TEST_PROFILE to its absolute path.")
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
	var face := menu.get_theme_stylebox(&"normal", &"Button") as StyleBoxTexture
	var edge := face.texture.get_image().get_pixel(24, 0)
	_check(edge.r > edge.g + 0.04 and edge.g > edge.b + 0.04,
		"Rasterized bevel keeps its warm brass edge")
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
	await _discard_late_reads(bundle)
	await _chronology(bundle)
	_party_layout()
	demo.queue_free()
	await process_frame
	print("UI-IMP-02: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _title_and_delayed(source: Dictionary) -> void:
	var bundle := source.duplicate(true)
	const SAVED_GOAL := "見張り台に着いた"
	bundle["tables"]["scenario_nodes"]["goal"]["label"] = SAVED_GOAL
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
	_check(slots._progress.is_visible_in_tree() and slots._progress.text == SAVED_GOAL
		and slots._progress_caption.is_visible_in_tree()
		and slots.rows["auto"].tooltip_text.contains(SAVED_GOAL),
		"The load screen describes the saved progress even before a run starts")
	slots.rows["manual"].pressed.emit()
	_check(slots._place.is_visible_in_tree() and not slots._place.text.is_empty()
		and slots._generation.is_visible_in_tree() and not slots._generation.text.is_empty()
		and not slots._progress.is_visible_in_tree() and not slots._progress_caption.is_visible_in_tree(),
		"A legacy slot without a scenario label still shows its location and generation")
	slots.rows["auto"].pressed.emit()
	scene.navigation.request_cancel()
	_check(title.resume.has_focus(), "Title load returns focus to Continue")
	title.new_game.pressed.emit()
	_check(FileAccess.get_file_as_string("user://vsl/auto.json") == encoded["text"]
		and FileAccess.get_file_as_string("user://vsl/manual.json") == manual, "New game preserves both slots")
	scene.open_menu()
	var menu: Demo.Flow.Menu = scene.navigation.top()
	_check(menu.auto_status.text.contains("保護中") and menu.auto_status.text.contains("この枠から再開"),
		"M2 explains why the existing autosave is protected")
	menu.save.pressed.emit()
	var policy_view: Demo.Flow.Slots = scene.navigation.top()
	_check(policy_view.auto_status.text.contains("保護中") and not policy_view.auto_retry.visible,
		"S1-R1 shows the protected state without an overwrite path")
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


func _discard_late_reads(bundle: Dictionary) -> void:
	var world := Demo.World.new()
	var host := Demo.Host.new(bundle, world)
	var party := Demo.Party.new(host, bundle)
	var writer := Demo.Save.new(bundle, host)
	var reader := GatedRead.new(bundle, host)
	var runner := Demo.Runner.new(host, bundle, party, null, null, writer, world)
	var ports := Demo.Ports.new(bundle, host, party, runner, writer, reader)
	var flow: Demo.Flow = Demo.FLOW_SCENE.instantiate()
	root.add_child(flow)
	flow.bind(ports)
	var arrivals: Array[bool] = []
	flow.run_ready.connect(func(restored: bool) -> void: arrivals.append(restored))

	reader.hold = true
	flow.open_title()
	var title: WeakRef = weakref(flow.navigation.top())
	_check(reader.waiting, "Hold the title slot read before preemption")
	flow.navigation.close_all(&"quit")
	await process_frame
	_check(title.get_ref() == null, "Title is freed before storage replies")
	reader.hold = false
	reader.release_read.emit()
	_check(not ports.busy and flow.navigation.depth() == 0 and arrivals.is_empty(),
		"Late title reply after quit does not reopen or start the game")

	flow.open_title()
	var current: Demo.Flow.Title = flow.navigation.top()
	reader.hold = true
	current.resume.pressed.emit()
	var slots: WeakRef = weakref(flow.navigation.top())
	_check(reader.waiting, "Hold the slot screen read before preemption")
	flow.navigation.close_all(&"preempted")
	await process_frame
	_check(slots.get_ref() == null, "Slot screen is freed before storage replies")
	reader.hold = false
	reader.release_read.emit()
	_check(not ports.busy and flow.open_title() and arrivals.is_empty(),
		"Late slot reply leaves a reopened title usable")

	current = flow.navigation.top()
	reader.hold = true
	current.new_game.pressed.emit()
	_check(reader.waiting, "Hold the new game result before closing the title")
	flow.navigation.close_all(&"preempted")
	await process_frame
	reader.hold = false
	reader.release_read.emit()
	_check(not host.snapshot().is_empty() and arrivals.is_empty() and flow.open_title(),
		"New game initializes the host without notifying a closed title")

	current = flow.navigation.top()
	reader.hold = true
	current.resume.pressed.emit()
	reader.hold = false
	reader.release_read.emit()
	var load_view: Demo.Flow.Slots = flow.navigation.top()
	var cover := Control.new()
	reader.hold = true
	load_view.auto_saved.emit()
	flow.navigation.push(cover)
	flow.navigation.pop()
	await process_frame
	_check(not reader.waiting and flow.navigation.top() == load_view,
		"A deferred autosave refresh cannot cross a route activation")
	reader.hold = false
	reader.release_read.emit()

	reader.hold = true
	load_view.action.pressed.emit()
	_check(reader.waiting, "Hold the load result before destroying its screen")
	flow.navigation.close_all(&"preempted")
	await process_frame
	reader.hold = false
	reader.release_read.emit()
	_check(not ports.busy and host.snapshot()["checkpoint_id"] == "goal"
		and flow.navigation.depth() == 0 and arrivals.is_empty(),
		"Preempted load still adopts the save without notifying the retired screen owner")

	flow.open_menu()
	var menu: Demo.Flow.Menu = flow.navigation.top()
	menu.save.pressed.emit()
	var save_view: Demo.Flow.Slots = flow.navigation.top()
	save_view.action.pressed.emit()
	var confirm: Demo.Flow.Confirm = flow.navigation.top()
	reader.hold = true
	confirm.confirm_button.pressed.emit()
	_check(reader.waiting, "Hold the list refresh after a completed save")
	flow.navigation.close_all(&"preempted")
	await process_frame
	reader.hold = false
	reader.release_read.emit()
	_check(not ports.busy and flow.navigation.depth() == 0 and arrivals.is_empty(),
		"Late refresh after a save cannot restore focus to a freed screen")

	reader.hold = true
	flow.open_title()
	_check(reader.waiting, "Hold a read while the entire flow exits")
	flow.queue_free()
	await process_frame
	reader.hold = false
	reader.release_read.emit()
	_check(not ports.busy and arrivals.is_empty(), "Storage can settle after the flow is freed")


func _chronology(source: Dictionary) -> void:
	var bundle := Demo.checkpoint_bundle(source)
	var event: Dictionary = bundle["tables"]["events"]["clear_lookout"]
	var auto_path := "user://vsl/auto.json"
	DirAccess.remove_absolute(auto_path)
	var world := Demo.World.new()
	var host := Demo.Host.new(bundle, world)
	var party := Demo.Party.new(host, bundle)
	var writer := ChronologyStorage.new(bundle, host)
	var runner := Demo.Runner.new(host, bundle, party, null, null, writer, world)
	var ports := Demo.Ports.new(bundle, host, party, runner, writer)
	var flow: Demo.Flow = Demo.FLOW_SCENE.instantiate()
	root.add_child(flow)
	flow.bind(ports)
	_check((await ports.start_new())["status"] == "started" and ports.autosave_state()["status"] == "enabled",
		"Empty autosave slot enables the runner")
	flow.open_menu()
	var menu: Demo.Flow.Menu = flow.navigation.top()
	menu.save.pressed.emit()
	var slots: Demo.Flow.Slots = flow.navigation.top()
	slots.action.pressed.emit()
	var modal: Demo.Flow.Confirm = flow.navigation.top()
	modal.confirm_button.pressed.emit()
	_check(ports.pending_manual() == "unconfirmed" and slots.status.text.contains("未確認"),
		"Manual write is durable but unconfirmed while leaving S1-R1")
	flow.navigation.request_cancel()
	flow.navigation.request_cancel()
	_check(flow.navigation.depth() == 0 and not host.locked(), "Return to exploration with no pending host lock")

	var stage := auto_path + ".stage"
	DirAccess.make_dir_absolute(stage)
	_write(stage.path_join("fixture"), "obstruction")
	var trigger := Demo.checkpoint_trigger(host)
	var terminal: Array[Dictionary] = []
	runner.finished.connect(terminal.append)
	_check(runner.start(trigger), "Real EventRunner processes the reward and checkpoint event")
	_check(not terminal.is_empty() and terminal.back()["status"] == "completed",
		"Checkpoint event completes: %s" % str(terminal.back().get("error") if not terminal.is_empty() else "no terminal"))
	var goal := host.snapshot()
	_check(goal["checkpoint_id"] == "goal" and goal["completed_event_ids"].has(event["id"])
		and goal["claimed_reward_ids"].has("lookout_reward"), "Event advances the checkpoint and records reward once")
	_check(ports.autosave_state()["status"] == "failed" and ports.autosave_state()["retry"],
		"Failed autosave exposes the runner's retained retry")
	DirAccess.remove_absolute(stage.path_join("fixture"))
	DirAccess.remove_absolute(stage)

	flow.open_menu()
	menu = flow.navigation.top()
	menu.save.pressed.emit()
	slots = flow.navigation.top()
	_check(slots.auto_retry.visible and not slots.auto_retry.disabled and slots.auto_status.text.contains("失敗"),
		"S1-R1 offers the existing retry operation alongside manual reconciliation")
	writer.lose_auto_reply = true
	writer.withhold_auto_readback = true
	slots.auto_retry.pressed.emit()
	_check(ports.autosave_state()["status"] == "unconfirmed" and slots.auto_status.text.contains("未確認")
		and slots.auto_retry.text == "結果を照合", "Autosave unconfirmed state offers readback")

	writer.withhold_auto_readback = false
	slots.auto_retry.pressed.emit()
	_check(ports.autosave_state()["status"] == "enabled" and not slots.auto_retry.visible,
		"Exact EventRunner readback restores enabled state")
	# Use a separate reader so reading display receipts cannot retire either attempt.
	var reader := Demo.Save.new(bundle, host)
	var autosave := await reader.load("auto")
	_check(autosave.get("candidate") == goal and runner._recovery == goal,
		"New autosave established a newer recovery before manual readback")

	slots.action.pressed.emit()
	_check(ports.pending_manual().is_empty() and slots.status.text == "保存完了",
		"Older manual storage result can still be confirmed")
	_check(runner._recovery == goal and host.snapshot() == goal,
		"Older manual readback leaves the newer confirmed recovery unchanged")
	flow.navigation.close_all()
	_check(runner._restore() == null, "EventRunner restores its confirmed recovery target")
	var recovered := host.snapshot()
	_check(recovered["location"] == goal["location"] and recovered["checkpoint_id"] == "goal"
		and recovered["completed_event_ids"] == goal["completed_event_ids"]
		and recovered["claimed_reward_ids"] == goal["claimed_reward_ids"] and recovered["growth"] == goal["growth"],
		"Recovery preserves progress, inventory and reward ledger")
	# Return to the original trigger with the recovered ledger to test eligibility.
	var restored_start := recovered.duplicate(true)
	restored_start["location"] = State.checkpoint_location("start", bundle)
	var travel := host.acquire("exploration", recovered["revision"])
	_check(host.commit(travel["base_revision"], travel["run_token"], restored_start, true)["error"] == null,
		"Restore the trigger location with the redeemed ledger")
	_check(not runner.start(Demo.checkpoint_trigger(host)) and host.snapshot()["growth"] == goal["growth"],
		"Completed event cannot pay its reward again after recovery")
	flow.queue_free()

	# A separate run checks conflict handling against a write made after the empty-slot receipt.
	DirAccess.remove_absolute(auto_path)
	var competing_host := Demo.Host.new(bundle, world)
	var competing_party := Demo.Party.new(competing_host, bundle)
	var competing_writer := Demo.Save.new(bundle, competing_host)
	var competing_runner := Demo.Runner.new(competing_host, bundle, competing_party, null, null, competing_writer, world)
	var competing_ports := Demo.Ports.new(bundle, competing_host, competing_party, competing_runner, competing_writer)
	await competing_ports.start_new()
	var external := Codec.new(bundle).encode(goal, 1)
	_write(auto_path, external["text"])
	_check(competing_runner.start(Demo.checkpoint_trigger(competing_host)) and competing_ports.autosave_state()["status"] == "concurrent_write"
		and not competing_ports.autosave_state()["retry"] and FileAccess.get_file_as_string(auto_path) == external["text"],
		"Auto CAS conflict is visible, preserves competing bytes and disallows retry")
	_write(auto_path, "damaged")
	var unavailable_host := Demo.Host.new(bundle, world)
	var unavailable_party := Demo.Party.new(unavailable_host, bundle)
	var unavailable_runner := Demo.Runner.new(unavailable_host, bundle, unavailable_party, null, null, null, world)
	var unavailable := Demo.Ports.new(bundle, unavailable_host, unavailable_party, unavailable_runner,
		Demo.Save.new(bundle, unavailable_host))
	await unavailable.start_new()
	_check(unavailable.autosave_state()["status"] == "unavailable"
		and unavailable.autosave_state()["reason"] == "corrupt", "Corrupt autosave is unavailable with a distinct reason")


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
