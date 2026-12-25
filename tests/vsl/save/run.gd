extends "res://tests/vsl/battle/runner_contract.gd"

const Codec := preload("res://src/data/vsl/save_codec.gd")
const Service := preload("res://src/data/vsl/save_service.gd")
const Store := preload("res://src/data/vsl/slot_store.gd")
const EventFixture := preload("res://tests/vsl/events/fixture.gd")


class FaultStore extends Store:
	var fail_at := ""
	var observations := []
	var changing_slot := "manual"

	func _stage(path: String, contents: String) -> Error:
		var phase := "stage_backup" if path.ends_with(".bak.json.stage") else "stage_primary"
		_observe(phase)
		if phase == fail_at:
			return ERR_FILE_CANT_WRITE
		return super._stage(path, contents)

	func _rename(source: String, destination: String) -> Error:
		var name := "backup" if source.get_file().contains(".bak.") else "primary"
		var phase := "replace_" + name if source.ends_with(".stage") else "retire_" + name
		if not source.ends_with(".rollback"):
			_observe(phase)
			if phase == fail_at:
				return ERR_FILE_CANT_WRITE
		return super._rename(source, destination)

	func _observe(phase: String) -> void:
		var current := read(changing_slot)
		var selected := _codec.select(current["pair"])
		observations.append([phase, selected["status"], selected.get("generation")])


class Browser extends Service:
	var pair := Store.EMPTY.duplicate()
	var held: WebReply
	var attempted_pair := {}
	var mode := ""
	var read_fails := false
	var commits := 0

	func _uses_web() -> bool:
		return true

	func _dispatch_web(action: String, _slot: String, expected: Dictionary,
			replacement: Dictionary, waiting: WebReply) -> Dictionary:
		if action == "read":
			if read_fails:
				waiting.finish('{"status":"save_unavailable","reason":"indexeddb_open_failed"}')
			else:
				waiting.finish(JSON.stringify({"status": "ok", "pair": pair}))
			return {}
		commits += 1
		if expected != pair:
			waiting.finish('{"status":"concurrent_write"}')
		else:
			attempted_pair = replacement.duplicate(true)
			match mode:
				"quota": waiting.finish('{"status":"save_unavailable","reason":"indexeddb_quota_exceeded"}')
				"lost_saved", "lost_unsaved":
					if mode == "lost_saved":
						pair = replacement.duplicate(true)
					held = waiting
				_:
					pair = replacement.duplicate(true)
					waiting.finish('{"status":"ok"}')
		return {}


func _run() -> void:
	var user_root := ProjectSettings.globalize_path("user://")
	var profile := OS.get_environment("XDG_DATA_HOME")
	if profile.is_empty() or not user_root.begins_with(profile.path_join("godot/app_userdata/")):
		printerr("Use a fresh absolute XDG_DATA_HOME for the real native storage tests.")
		quit(2)
		return
	if DirAccess.dir_exists_absolute("user://vsl") or DirAccess.dir_exists_absolute("user://proto-006"):
		printerr("The native tests require a fresh profile with empty VSL and PROTO-006 directories.")
		quit(2)
		return
	var fixture := Fixture.load_bundle("five")
	_check(fixture["error"] == null, "Load shared battle and save fixture")
	if _failed == 0:
		var bundle := _reinforcement_bundle(fixture["bundle"])
		Data.freeze(bundle)
		var host := Host.new(bundle, Mocks.World.new())
		_check(host.initialize(Party.new(host, bundle))["error"] == null, "Initialize committed run")
		await _native(bundle, host)
		await _browser_mock(bundle, host)
		_runner_timeout()
		await _fixed_return(bundle)
	await process_frame
	print("VSL SAVE: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _native(bundle: Dictionary, host: Host) -> void:
	var service := Service.new(bundle, host)
	var codec := Codec.new(bundle)
	DirAccess.make_dir_recursive_absolute("user://proto-006")
	for name in ["manual.json", "manual.bak.json", "auto.json", "auto.bak.json"]:
		_put("user://proto-006/" + name, "legacy " + name)
	var empty := await service.load("manual")
	_status(empty, "empty", "Native missing slot")
	_status(await service.load("auto"), "empty", "Native auto starts independently")
	_status(await service.load("../proto-006/manual"), "invalid_slot", "Reject path as slot")
	var captured := service.capture_manual()
	_status(captured, "ok", "Capture manual at current checkpoint")
	var state: Dictionary = captured["candidate"]
	var first := await service.save("manual", state, empty["expected"], "first")
	_status(first, "saved", "Publish first real native generation")
	if first.get("status") != "saved":
		printerr(first)
		return
	_check(first["generation"] == 1 and first["expected"]["backup"] == null, "Manual generation 1, backup absent")
	_status(await service.load("auto"), "empty", "Native manual leaves auto untouched")
	var first_text: String = first["expected"]["primary"]
	var doc: Dictionary = JSON.parse_string(first_text)
	_check(doc.size() == Codec.FIELDS.size() and doc.has_all(Codec.FIELDS) and first_text.to_utf8_buffer().size() < Codec.MAX_BYTES,
		"Envelope contains only v1 fields and fits in 1 MiB")
	var loaded := await service.load("manual")
	_check(loaded["candidate"] == state and loaded["expected"] == first["expected"], "Round trip detached RunState and CAS receipt")
	loaded["candidate"]["location"]["facing"] = "west"
	_check(host.snapshot() == state, "Changing a load candidate leaves the live run untouched")
	var second := await service.save("manual", state, first["expected"], "second")
	_check(second["status"] == "saved" and second["generation"] == 2 and second["expected"]["backup"] == first_text,
		"An identical capture advances generation and retains old primary")
	_status(await service.save("manual", state, first["expected"], "stale"), "concurrent_write", "Native CAS rejects stale pair")
	_status(await service.save("auto", state, null, "disallowed-auto"), "save_unavailable", "Start checkpoint disallows auto")
	var lock := host.acquire("growth", state["revision"])
	_status(service.capture_manual(), "save_unavailable", "Manual capture rejects a growth edit lock")
	_status(await service.save("manual", state, second["expected"], "locked"), "save_unavailable", "SavePort rechecks exploration lock")
	host.release(lock["base_revision"], lock["run_token"])
	var away := {"map_id": "glade", "position_cell": [1.5, 1.5], "facing": "west"}
	_check(host.move(away, host.map_entry_token())["error"] == null, "Leave the registered checkpoint cell")
	_status(service.capture_manual(), "save_unavailable", "Manual save requires the checkpoint cell")
	host.move(state["location"], host.map_entry_token())
	var restricted := bundle.duplicate(true)
	restricted["tables"]["checkpoints"]["start"]["allow_manual"] = false
	_status(Service.new(restricted, host).capture_manual(), "save_unavailable", "Manual save honors allow_manual")

	var primary := "user://vsl/manual.json"
	var backup := "user://vsl/manual.bak.json"
	var second_text: String = second["expected"]["primary"]
	for invalid in ["{", first_text.insert(first_text.length() - 1, ","), "あ".repeat(350000)]:
		_put(primary, invalid)
		var fallback := await service.load("manual")
		_check(fallback["status"] == "recovered" and fallback["generation"] == 1
			and FileAccess.get_file_as_string(primary) == invalid, "Real corrupt, trailing comma or oversized primary recovers read-only")
	var oversized: Dictionary = (await service.load("manual"))["expected"]
	_put(primary, "い".repeat(350000))
	_status(await service.save("manual", state, oversized, "oversized-cas"), "concurrent_write",
		"Same-length corrupt oversized primary still participates in native CAS")
	var oversize_receipt: Dictionary = (await service.load("manual"))["expected"]
	var oversize_repaired := await service.save("manual", state, oversize_receipt, "overwrite-oversized")
	_check(oversize_repaired.get("expected") == second["expected"], "Repair from healthy backup without rotating corrupt oversized primary")
	for pair in [["format_version", 2, "unsupported_version"], ["build_id", "proto-006", "wrong_build"],
			["content_version", bundle["content_version"] + 1, "incompatible_content"]]:
		_put(primary, JSON.stringify(doc.merged({pair[0]: pair[1]}, true)))
		var opaque := await service.load("manual")
		_status(opaque, pair[2], "Opaque primary blocks auto-demotion: " + pair[0])
		_put(backup, FileAccess.get_file_as_string(primary))
		_put(primary, second_text)
		_status(await service.load("manual"), pair[2], "Opaque backup blocks overwrite: " + pair[0])
	_put(backup, first_text)
	for bad in [{"checkpoint_id": "deleted"}, {"scenario_node_id": "deleted"}, {"generation": 0},
			{"state_revision": "0"}, {"growth": {"version": 1}}, {"completed_event_ids": ["clear_lookout", "clear_lookout"]},
			{"claimed_reward_ids": ["fixed:lookout_guard"]}, {"map_deltas": {"glade": {"missing_target": "open"}}},
			{"location": state["location"]}]:
		_status(codec.decode(JSON.stringify(doc.merged(bad, true))), "corrupt", "Validate persisted field: " + str(bad.keys()))
	_status(codec.decode(first_text.replace('"state_revision":0', '"state_revision":9007199254740990.5')),
		"corrupt", "Reject fractional revision rounded by binary64")
	_status(codec.decode(first_text.replace('"state_revision":0', '"state_revision":9007199254740992')),
		"corrupt", "Reject integer above exact range")
	_status(codec.decode(first_text.replace('"state_revision":0', '"state_revision":9007199254740991')),
		"ok", "Accept largest exact revision")
	_status(codec.decode(first_text.replace('"state_revision":0', '"state_revision":0,"state_revision":0')),
		"corrupt", "Reject a duplicate JSON member")
	_put(primary, first_text)
	_put(backup, second_text)
	_status(await service.load("manual"), "corrupt", "Reject reversed generations")
	_put(backup, JSON.stringify(doc.merged({"state_revision": 1}, true)))
	_status(await service.load("manual"), "corrupt", "Reject divergent JSON in one generation")
	_put(backup, JSON.stringify(doc, "  "))
	_status(await service.load("manual"), "ok", "Compare structurally identical same-generation files")
	_put(backup, first_text)
	DirAccess.remove_absolute(primary)
	var missing := await service.load("manual")
	_check(missing["status"] == "recovered" and missing["generation"] == 1, "Recover a missing primary")
	var repaired := await service.save("manual", state, missing["expected"], "recover-write")
	_check(repaired["status"] == "saved" and repaired["expected"] == second["expected"], "Save from recovered slot without rotating the only healthy backup")

	var faulty := FaultStore.new(codec)
	service._store = faulty
	for phase in ["stage_primary", "stage_backup", "retire_backup", "replace_backup", "retire_primary", "replace_primary"]:
		faulty.fail_at = phase
		faulty.observations.clear()
		var interrupted := await service.save("manual", state, second["expected"], phase)
		_status(interrupted, "save_unavailable", "Inject native write failure at " + phase)
		_check(faulty.observations.all(func(observation: Array) -> bool:
			return observation[1] in ["ok", "recovered"] and observation[2] == 2),
			"Last confirmed generation readable at each interruption before " + phase)
		_check(faulty.read("manual")["pair"] == {"primary": second_text, "backup": first_text},
			"Recoverable native failure restores exact pair at " + phase)
	faulty.fail_at = ""
	DirAccess.remove_absolute(primary + ".stage")
	DirAccess.make_dir_absolute(primary + ".stage")
	_status(await service.save("manual", state, second["expected"], "unwriteable"),
		"save_unavailable", "Real filesystem prevents staging through a directory")
	DirAccess.remove_absolute(primary + ".stage")
	_check(FileAccess.get_file_as_string(primary) == second_text and FileAccess.get_file_as_string(backup) == first_text,
		"Native I/O failure preserves previous files")
	DirAccess.make_dir_absolute("user://vsl/auto.json")
	_status(await service.load("auto"), "save_unavailable", "Directory collision is I/O failure, not corruption or empty")
	DirAccess.remove_absolute("user://vsl/auto.json")
	for name in ["manual.json", "manual.bak.json", "auto.json", "auto.bak.json"]:
		_check(FileAccess.get_file_as_string("user://proto-006/" + name) == "legacy " + name, "Preserve PROTO-006 " + name)


func _browser_mock(bundle: Dictionary, host: Host) -> void:
	var image := _goal_image(host, bundle)
	var service := Browser.new(bundle, host, 20)
	service.mode = "quota"
	var quota := await service.save("auto", image, null, "quota")
	_check(quota["status"] == "save_unavailable" and quota["reason"] == "indexeddb_quota_exceeded", "Injected quota rejection")
	_check(service.pair == Store.EMPTY, "Quota rejection preserves raw pair")

	service.mode = "lost_saved"
	_status(await service.save("auto", image, null, "lost"), "unconfirmed", "Committed write loses callback")
	var reconciled := await service.reconcile("auto", "lost")
	_check(reconciled["status"] == "saved" and reconciled["generation"] == 1
		and reconciled["expected"]["primary"] == service.pair["primary"], "Readback confirms exact published replacement")
	service.held.receive(['{"status":"save_unavailable","reason":"late"}'])
	_status(await service.reconcile("auto", "lost"), "saved", "Ignore delayed reply after deadline")

	service.mode = "lost_unsaved"
	_status(await service.save("auto", image, reconciled["expected"], "unwritten"), "unconfirmed", "Uncommitted write loses callback")
	service.read_fails = true
	_status(await service.reconcile("auto", "unwritten"), "unconfirmed", "Readback unavailable")
	service.read_fails = false
	_status(await service.reconcile("auto", "unknown"), "unconfirmed", "Unknown write token")
	_status(await service.reconcile("auto", "unwritten"), "retryable", "Readback matches original expected pair")
	var other := service.attempted_pair.duplicate(true)
	var changed: Dictionary = JSON.parse_string(other["primary"])
	changed["state_revision"] += 1
	other["primary"] = JSON.stringify(changed)
	service.pair = other
	service.mode = ""
	var before := service.commits
	_status(await service.save("auto", image, reconciled["expected"], "retry"), "concurrent_write",
		"CAS rejects other tab between readback and resend")
	_check(service.commits == before + 1 and service.pair == other, "Resend executed CAS without overwriting")
	_status(await service.reconcile("auto", "retry"), "concurrent_write", "Readback sees neither saved nor original pair")
	_status(await service.reconcile("auto", "unwritten"), "unconfirmed", "A newer request retires the old token")
	var latest := await service.load("auto")
	_status(await service.reconcile("auto", "retry"), "unconfirmed", "Explicit load retires old receipt")

	service.mode = "lost_unsaved"
	_status(await service.save("auto", image, latest["expected"], "delayed"), "unconfirmed", "Delayed commit deadline")
	_status(await service.reconcile("auto", "delayed"), "retryable", "Readback before delayed transaction")
	service.pair = service.attempted_pair.duplicate(true)
	service.mode = ""
	before = service.commits
	_status(await service.save("auto", image, latest["expected"], "delayed-retry"), "saved", "Resend reconciles a late original commit after CAS")
	_check(service.commits == before + 1, "Already persisted resend still attempts CAS")

	service = Browser.new(bundle, host, 50)
	service.mode = "lost_saved"
	var pending := []
	_collect_write(service, image, pending)
	_status(await service.load("manual"), "save_unavailable", "Serialize load during Web commit")
	_status(await service.save("auto", image, null, "parallel"), "save_unavailable", "Serialize simultaneous save requests")
	_status(await service.reconcile("auto", "pending"), "saved", "Runner may reconcile before service timeout")
	_check(pending.size() == 1 and pending[0]["status"] == "unconfirmed", "Superseded write cannot signal success")
	service.held.receive(['{"status":"ok"}'])
	_check(pending.size() == 1, "Delayed callback does not resume the old request again")
	service.invalidate_pending()
	_status(await service.reconcile("auto", "pending"), "unconfirmed", "New run drops old token")


func _collect_write(service: Service, image: Dictionary, replies: Array) -> void:
	replies.append(await service.save("auto", image, null, "pending"))


func _runner_timeout() -> void:
	var content := EventFixture.Loader.load(EventFixture.MANIFEST)
	_check(content["error"] == null, "Load EventRunner Web timeout fixture")
	if content["error"] != null:
		return
	var bundle: Dictionary = content["bundle"]
	var storage := Browser.new(bundle, null, 1000)
	storage.mode = "lost_saved"
	var session := EventFixture.Session.new(bundle, null, storage)
	session.runner.configure_autosave("auto", null, storage.reconcile)
	var state := session.host.snapshot()
	var travel := session.host.acquire("exploration", state["revision"])
	state["location"] = {"map_id": "lookout", "position_cell": [1.5, 1.5], "facing": "east"}
	session.host.commit(travel["base_revision"], travel["run_token"], state)
	if not session.runner.start(_guard(session.host)):
		_check(false, "Start checkpoint event on real EventRunner")
		session.runner.shutdown()
		return
	session.battle_reply("victory")
	session.accept_presentation()
	var committed := session.host.snapshot()
	_check(session.host.locked() and session.saves.is_empty() and session.runner.get("_recovery")["checkpoint_id"] == "start",
		"Real EventRunner preserves old recovery while Web completion is pending")
	storage.read_fails = true
	session.runner.poll(Time.get_ticks_msec() + session.runner.save_timeout_ms + 1)
	_check(not session.host.locked() and session.saves.size() == 1
		and session.saves[0]["status"] == "unconfirmed" and session.runner.get("_recovery")["checkpoint_id"] == "start",
		"Failed automatic reconciliation leaves the committed progress and recovery targets distinct")
	storage.held.receive(['{"status":"ok"}'])
	storage.read_fails = false
	session.runner.retry_autosave()
	_check(session.saves.size() == 2 and session.saves[1]["status"] == "saved"
		and session.runner.get("_recovery") == committed and session.host.snapshot() == committed and storage.commits == 1,
		"Retry readback alone confirms the original save and advances recovery once")
	session.runner.shutdown()


func _fixed_return(bundle: Dictionary) -> void:
	var world := Mocks.World.new()
	var host := Host.new(bundle, world)
	var party := Party.new(host, bundle)
	var port := Port.new(host, bundle)
	host.initialize(party)
	var service := Service.new(bundle, host)
	var runner: RefCounted = load(RUNNER_PATH).new(host, bundle, party, Mocks.Presentation.new(), port, service, world)
	runner.remember_recovery(host.snapshot())
	runner.configure_autosave("auto", (await service.load("auto"))["expected"], service.reconcile)
	var starts := []
	var saved := []
	runner.battle_started.connect(func(request: Dictionary, attempt: Variant) -> void:
		starts.append({"request": request, "attempt": attempt}))
	runner.save_finished.connect(func(reply: Dictionary) -> void: saved.append(reply))
	var fault := FaultStore.new(Codec.new(bundle))
	fault.changing_slot = "auto"
	fault.fail_at = "stage_primary"
	service._store = fault

	_check(_commit_growth(host, _reinforcement_growth(host)) and _enter_lookout(host), "Prepare fixed battle with living reserves")
	var approach := {"map_id": "lookout", "position_cell": [1.5, 1.5], "facing": "east"}
	host.move(approach, host.map_entry_token())
	_check(runner.start(_guard(host)), "Start real fixed battle")
	if starts.is_empty():
		runner.shutdown()
		return
	var battle: RefCounted = starts[0]["attempt"]["battle"]
	var result := _play(battle.session, ["guard"], "art/flash")
	_check(result.get("outcome") == "victory" and result["party_vitals"]["nagi"]["hp"] == 0,
		"Win fixed battle with original front line knocked out")
	var scene := _mount_result(battle)
	scene._request_exit("return")
	var live := host.snapshot()
	_check(saved.size() == 1 and saved[0]["status"] == "save_unavailable" and live["checkpoint_id"] == "goal",
		"Autosave failure follows committed fixed battle")
	_check(runner.get("_recovery")["checkpoint_id"] == "start" and not host.locked(),
		"Failed save preserves last confirmed recovery and unlocks host")
	_check(live["growth"]["active_slots"][1] in ["sora", "mio"] and live["growth"]["members"]["nagi"]["hp"] == 0,
		"Committed growth contains BD-BATTLE-RETURN-01 promotion")
	_check(live["completed_event_ids"].has("clear_lookout") and live["claimed_reward_ids"].has_all(["fixed:lookout_guard", "lookout_reward"]),
		"Fixed victory and scenario reward are committed once")
	fault.fail_at = ""
	runner.retry_autosave()
	_check(saved.size() == 2 and saved[1]["status"] == "saved" and host.snapshot() == live,
		"Retry persists the committed image without rerunning battle or rewards")
	_check(runner.get("_recovery") == live, "Only confirmed save moves the recovery image")
	var loaded := await service.load("auto")
	_check(loaded.get("candidate") == live and loaded.get("generation") == 1, "Auto reload preserves promoted party, vitals and ledgers")
	var codec := Codec.new(bundle)
	var with_sets := live.duplicate(true)
	with_sets["completed_event_ids"] = {"meet_guide": true, "clear_lookout": true}
	with_sets["claimed_reward_ids"] = {"lookout_reward": true, "fixed:lookout_guard": true}
	var ordered: Dictionary = JSON.parse_string(codec.encode(with_sets, 1)["text"])
	_check(ordered["completed_event_ids"] == ["clear_lookout", "meet_guide"]
		and ordered["claimed_reward_ids"] == ["fixed:lookout_guard", "lookout_reward"],
		"Persist both ledgers in stable ID order regardless of insertion order")
	var manual := await service.load("manual")
	_check(manual.get("generation") == 2 and manual["candidate"]["checkpoint_id"] == "start",
		"Writing auto leaves native manual generation and data isolated")

	var fresh := Host.new(bundle, world)
	var fresh_party := Party.new(fresh, bundle)
	var next_port := Port.new(fresh, bundle)
	fresh.initialize(fresh_party)
	var op := fresh.acquire("load", fresh.snapshot()["revision"])
	var adopted := fresh.commit(op["base_revision"], op["run_token"], loaded["candidate"])
	_check(adopted["error"] == null and fresh.snapshot()["growth"] == live["growth"]
		and fresh.snapshot()["revision"] > live["revision"] and fresh.encounter_high_water() == live["encounter_serial"],
		"RunHost alone adopts the persisted candidate and high-water marks")
	fresh.move(approach, fresh.map_entry_token())
	var next: RefCounted = load(RUNNER_PATH).new(fresh, bundle, fresh_party, Mocks.Presentation.new(), next_port, null, world)
	_check(not next.start(_guard(fresh)) and fresh.snapshot()["growth"] == live["growth"],
		"Restored fixed encounter cannot start or grant its reward twice")
	# The defined random encounter is on glade. Enter it through the host with the restored growth.
	var back := fresh.snapshot()
	back["location"] = State.checkpoint_location("start", bundle)
	var travel := fresh.acquire("event", back["revision"])
	fresh.commit(travel["base_revision"], travel["run_token"], back, true)
	var next_attempts := []
	next.battle_started.connect(func(_request: Dictionary, attempt: Variant) -> void: next_attempts.append(attempt))
	_check(next.start_random("wild_wisp") and next_attempts.size() == 1,
		"Restored promoted formation starts the next real battle")
	if not next_attempts.is_empty():
		_check(next_attempts[0]["battle"].session.get_snapshot()["active_slots"] == live["growth"]["active_slots"],
			"Next battle starts with exactly the restored formation")
	next.shutdown()
	runner.shutdown()


static func _goal_image(host: Host, bundle: Dictionary) -> Dictionary:
	var image := host.snapshot()
	image["checkpoint_id"] = "goal"
	image["scenario_node_id"] = "goal"
	image["location"] = State.checkpoint_location("goal", bundle)
	return image


static func _guard(host: Host) -> Dictionary:
	return {"kind": "interact", "map_id": "lookout", "map_entry_token": host.map_entry_token(), "source_id": "guard"}


static func _put(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func _status(result: Dictionary, status: String, label: String) -> void:
	_check(result.get("status") == status, label + " (got " + str(result.get("status")) + ", " + str(result.get("reason", "")) + ")")
