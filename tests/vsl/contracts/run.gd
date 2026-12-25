extends SceneTree

const Launch := preload("res://src/game/vsl/launch.gd")
const Loader := preload("res://src/data/vsl/content_loader.gd")
const Host := preload("res://src/game/vsl/run_host.gd")
const State := preload("res://src/domain/vsl/run_state.gd")
const Mocks := preload("res://tests/vsl/contracts/mock_ports.gd")
const FIXTURE := Launch.FIXTURE_MANIFEST
const OUTPUT := "res://build/vsl-contracts/"

var _passed := 0
var _failed := 0
var _sequence := 0


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(OUTPUT)
	var loaded := Loader.load(FIXTURE)
	_check(loaded["error"] == null, "Load and link the complete fixture: %s" % [loaded["error"]])
	if loaded["error"] == null:
		_data(loaded["bundle"])
		_portraits()
		_host(loaded["bundle"])
		_ports(loaded["bundle"])
	_options()
	print("VSL CONTRACTS: %d passed, %d failed, %d total" % [_passed, _failed, _passed + _failed])
	quit(1 if _failed else 0)


func _check(ok: bool, label: String) -> void:
	if ok:
		_passed += 1
		print("PASS: " + label)
	else:
		_failed += 1
		printerr("FAIL: " + label)


func _code(result: Dictionary, expected: String, label: String, field := "") -> void:
	var error: Variant = result.get("error")
	_check(error is Dictionary and error["code"] == expected and (field.is_empty() or field in error["path"]),
		"%s (%s)" % [label, error])


func _read(path: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(path))


func _write_json(value: Variant) -> String:
	_sequence += 1
	var path := OUTPUT + "input_%d.json" % _sequence
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value))
	file.close()
	return path


func _mutated_table(kind: String, mutate: Callable, fixture := FIXTURE) -> Dictionary:
	var manifest := _read(fixture)
	var source := _read(manifest["tables"][kind])
	mutate.call(source)
	manifest["tables"][kind] = _write_json(source)
	return Loader.load(_write_json(manifest))


func _data(bundle: Dictionary) -> void:
	_check(bundle["build_id"] == "vsl" and bundle["content_version"] == 1
		and bundle["tables"]["maps"].keys() == ["glade", "lookout"], "Bundle exposes versions and ID indexes")
	_check(bundle.is_read_only() and bundle["tables"]["maps"]["glade"]["collision"][0].is_read_only(),
		"ContentBundle is recursively read-only")
	_check(bundle["catalogs"]["growth"]["equipment"] == bundle["catalogs"]["equipment"]
		and bundle["catalogs"]["battle"]["formations"].has("gate_sentinel"), "Manifest catalogs connect to legacy domains")
	var manifest := _read(FIXTURE)
	manifest["content_version"] = 7
	var newer := Loader.load(_write_json(manifest))
	_check(newer["error"] == null and newer["bundle"]["content_version"] == 7, "Positive content version is independent of schema")
	manifest.erase("locale")
	_code(Loader.load(_write_json(manifest)), "invalid_manifest", "Required manifest key", ".locale")
	manifest = _read(FIXTURE)
	manifest["schema_version"] = 2
	_code(Loader.load(_write_json(manifest)), "unsupported_schema_version", "Unsupported manifest schema", ".schema_version")
	manifest = _read(FIXTURE)
	manifest["build_id"] = "proto_006"
	_code(Loader.load(_write_json(manifest)), "wrong_build", "Reject another build", ".build_id")
	manifest = _read(FIXTURE)
	manifest["catalogs"]["battle"] = "res://data/../battle.json"
	_code(Loader.load(_write_json(manifest)), "invalid_manifest", "Reject noncanonical catalog paths", ".catalogs.battle")
	manifest = _read(FIXTURE)
	manifest["entry_checkpoint_id"] = "missing"
	_code(Loader.load(_write_json(manifest)), "invalid_reference", "Reject unknown starting point", ".entry_checkpoint_id")
	manifest = _read(FIXTURE)
	manifest["entry_checkpoint_id"] = "goal"
	_code(Loader.load(_write_json(manifest)), "invalid_reference", "Starting point conditions must hold", ".entry_checkpoint_id")

	var broken := FileAccess.open(OUTPUT + "broken.json", FileAccess.WRITE)
	broken.store_string("{")
	broken.close()
	_code(Loader.load(OUTPUT + "broken.json"), "invalid_json", "Report malformed JSON", "broken.json")
	var invalid_utf8 := FileAccess.open(OUTPUT + "invalid_utf8.json", FileAccess.WRITE)
	invalid_utf8.store_buffer(PackedByteArray([0x7b, 0xff, 0x7d]))
	invalid_utf8.close()
	_code(Loader.load(OUTPUT + "invalid_utf8.json"), "invalid_json", "Reject invalid UTF-8", "invalid_utf8.json")
	_code(Loader.load("res://tests/vsl/contracts/missing/manifest.json"), "missing_file", "Missing file diagnostic", "manifest.json")

	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["schema_version"] = 2),
		"unsupported_schema_version", "Unsupported table schema", ".schema_version")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0].erase("collision")),
		"invalid_record", "Required record key", "(glade).collision")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0]["width_cells"] = 2.5),
		"invalid_record", "Reject fractional integers", "(glade).width_cells")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0]["script"] = "x"),
		"invalid_record", "Reject unknown record key", "(glade).script")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"].append(t["records"][0])),
		"duplicate_id", "Duplicate table ID", "(glade).id")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0]["spawns"].append(t["records"][0]["spawns"][0])),
		"duplicate_id", "Duplicate map-local ID", ".spawns[1].id")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0]["spawns"][0]["cell"] = [3, 1]),
		"invalid_reference", "Blocked spawn", ".spawns.start.cell")
	_code(_mutated_table("maps", func(t: Dictionary) -> void: t["records"][0]["terrain_layers"][0]["tiles"][0][0] = "unknown"),
		"invalid_reference", "Terrain frame reference", ".tiles[0][0]")
	_code(_mutated_table("npcs", func(t: Dictionary) -> void: t["records"][0]["sprite_asset_id"] = "portrait"),
		"invalid_reference", "Asset kind reference", ".sprite_asset_id")
	_code(_mutated_table("assets", func(t: Dictionary) -> void: t["records"][0]["res_path"] = "res://no_texture.tres"),
		"invalid_resource", "Missing texture", ".res_path")
	_code(_mutated_table("encounters", func(t: Dictionary) -> void: t["records"][0]["formation_id"] = "wrong"),
		"invalid_reference", "Battle formation reference", ".formation_id")
	_code(_mutated_table("events", func(t: Dictionary) -> void: t["records"][0]["steps"][2]["value"] = 1),
		"invalid_reference", "Flag operand type", ".steps[2].value")
	_code(_mutated_table("events", func(t: Dictionary) -> void: t["records"][2]["steps"][2]["reward_id"] = "missing"),
		"invalid_reference", "Reward reference", ".steps[2].reward_id")
	_code(_mutated_table("events", func(t: Dictionary) -> void: t["records"][2]["repeat"] = "repeatable"),
		"invalid_record", "Reject repeatable fixed battle", ".steps[0]")
	_code(_mutated_table("events", func(t: Dictionary) -> void:
		t["records"][1]["trigger"] = {"kind": "map_entered", "source_id": "start"}
		t["records"][1]["conditions"] = []
		t["records"][1]["steps"] = [{"kind": "travel", "map_id": "glade", "spawn_id": "start"}]),
		"invalid_reference", "Reject unconditional entry loop", "glade/start")
	_code(_mutated_table("party_presets", func(t: Dictionary) -> void: t["records"][0]["members"][0]["hp"] = 999),
		"invalid_reference", "Preset vitals validated by growth domain", ".hp")
	manifest = _read(FIXTURE)
	var equipment := _read(manifest["catalogs"]["equipment"])
	equipment["map_drops"]["missing"] = {"trail_coat": 1}
	manifest["catalogs"]["equipment"] = _write_json(equipment)
	_code(Loader.load(_write_json(manifest)), "invalid_reference", "Equipment map drop reference", "map_drops.missing")


func _portraits() -> void:
	var fixture := "res://tests/vsl/presentation/fixtures/manifest.json"
	for test in [
		["unregistered", "Unknown portrait", 0],
		["memory", "Expected kind portrait", 0],
		["fixture_relief", "must declare speaker ito", 0],
		["portrait", "must declare speaker ito", 0],
		["fixture_relief", "Only companion pages", 4],
		["fixture_relief", "Only companion pages", 6],
		[null, "Expected id", 0],
	]:
		var asset_id: Variant = test[0]
		var page_index: int = test[2]
		var result := _mutated_table("dialogues", func(table: Dictionary) -> void:
			var page: Dictionary = table["records"][1]["pages"][page_index]
			if page_index == 0:
				page["speaker_id"] = "ito"
			page["portrait_asset_id"] = asset_id, fixture)
		var code := "invalid_record" if page_index != 0 or asset_id == null else "invalid_reference"
		_code(result, code, test[1], ".pages[%d].portrait_asset_id" % page_index)
		_check(result["error"] is Dictionary and test[1] in result["error"]["message"],
			"Diagnose the portrait reference: %s" % test[1])

	_code(_mutated_table("assets", func(table: Dictionary) -> void:
		table["records"][0]["portrait_character_id"] = "nagi"),
		"invalid_record", "Character ownership is only accepted on portrait assets", ".portrait_character_id")
	_code(_mutated_table("assets", func(table: Dictionary) -> void:
		table["records"][2]["portrait_character_id"] = "missing"),
		"invalid_reference", "Portrait owner must refer to a registered character", ".portrait_character_id")


func _host(bundle: Dictionary) -> void:
	var world := Mocks.World.new()
	var host := Host.new(bundle, world)
	_check(host.initialize(Mocks.Party.new())["error"] == null
		and host.snapshot()["location"]["position_cell"] == [0.5, 1.5], "Prepare the initial state and projected spawn")
	var origin := host.snapshot()
	var origin_entry := host.map_entry_token()
	var copy := host.snapshot()
	copy["flags"]["met_guide"] = true
	_check(host.snapshot() == origin, "Snapshot edits cannot mutate the live state")
	_check(host.move({"map_id": "glade", "position_cell": [1.2, 1.5], "facing": "east"}, origin_entry)["error"] == null
		and host.snapshot()["revision"] == 0, "Continuous movement preserves revision")
	_code(host.acquire("event", 9), "revision_mismatch", "Lock acquisition checks revision")
	var source := RefCounted.new()
	var wrong_source := RefCounted.new()
	var held := host.acquire("event", 0, source)
	var token: String = held["run_token"]
	_code(host.acquire("save", 0), "operation_locked", "Competing save cannot acquire the event lock")
	_code(host.move(origin["location"], origin_entry), "operation_locked", "Movement is locked during an event")
	_code(host.commit(1, token, host.snapshot()), "revision_mismatch", "Commit checks base revision")
	_code(host.commit(0, "stale", host.snapshot()), "owner_token_mismatch", "Commit checks owner token")
	var bad := host.snapshot()
	bad["flags"]["met_guide"] = "true"
	_code(host.commit(0, token, bad), "invalid_state", "Reject an invalid candidate without exchanging state", ".flags")
	bad = host.snapshot()
	bad["revision"] = 1
	_code(host.commit(0, token, bad), "revision_mismatch", "Reject a candidate copied from a different revision")
	var before_failure := host.snapshot()
	_check(host.expect_notification(0, token, "presentation", 0, source)["error"] == null, "Register one expected callback")
	_code(host.accept_presentation_reply(0, {"run_token": token, "step_index": 0, "status": "failed"}, source),
		"invalid_notification", "Failure reply must carry a diagnostic")
	_code(host.accept_notification(0, token, "presentation", 0, wrong_source), "stale_notification", "Reject callback from old sender")
	_code(host.accept_notification(0, token, "presentation", 1, source), "stale_notification", "Reject callback for future step")
	_code(host.commit(0, token, host.snapshot()), "operation_locked", "Pending callback blocks commit")
	_check(host.accept_presentation_reply(0, {"run_token": token, "step_index": 0, "status": "done"}, source)["error"] == null,
		"Accept matching completion")
	_code(host.accept_notification(0, token, "presentation", 0, source), "stale_notification", "Reject duplicate completion")
	_check(host.expect_notification(0, token, "presentation", 0, wrong_source)["error"] == null,
		"Same step can retry with a new source")
	_check(host.cancel_notification(0, token, "presentation")["error"] == null, "Cancel invalidates a pending notification")
	_code(host.expect_notification(0, token, "presentation", 0, source), "invalid_notification", "Cannot rearm an old sender")
	_code(host.accept_notification(0, token, "presentation", 0, wrong_source), "stale_notification", "Cancelled sender cannot complete")

	world.failure = Loader.Validation.error("mock_projection_failed", "world", "Injected failure.")
	var next := host.snapshot()
	next["flags"]["met_guide"] = true
	next["completed_event_ids"]["meet_guide"] = true
	var join := Loader.Validation.preset_validation_input(bundle["tables"]["party_presets"]["join_ito"], bundle["tables"])
	for key in ["members", "owned_lynxes", "links", "sync"]:
		next["growth"][key].merge(join[key])
	next["growth"]["roster"].append_array(join["roster"])
	next["growth"]["active_slots"][1] = join["active_slots"][1]
	next["growth"]["revision"] += 1
	_code(host.commit(0, token, next), "mock_projection_failed", "Projection preparation failure is returned")
	_check(host.snapshot() == before_failure and host.map_entry_token() == origin_entry and host.locked(),
		"Failed preparation leaves state and projection live for retry")
	world.failure = null
	_check(host.commit(0, token, next)["error"] == null and host.snapshot()["revision"] == 1 and not host.locked()
		and host.snapshot()["growth"]["active_slots"][1] == "ito", "Commit flags, party and history in one revision")
	next["flags"]["met_guide"] = false
	_check(host.snapshot()["flags"]["met_guide"], "Mutation of a committed candidate cannot change live state")
	_code(host.release(1, token), "owner_token_mismatch", "Completed owner token expires")

	held = host.acquire("event", 1)
	token = held["run_token"]
	_check(host.expect_notification(1, token, "event", 0, source)["error"] == null, "Register terminal EventReply")
	var event_reply := {"status": "completed", "base_revision": 1, "run_token": token}
	_code(host.accept_event_reply(event_reply, source), "invalid_notification", "Completion needs a candidate")
	next = host.snapshot()
	next["location"] = {"map_id": "lookout", "position_cell": [0.5, 1.5], "facing": "south"}
	next["completed_event_ids"]["leave_glade"] = true
	event_reply["candidate"] = next
	_check(host.accept_event_reply(event_reply, source)["error"] == null and host.commit(1, token, next)["error"] == null,
		"Commit one event reply and cross-map arrival")
	_code(host.move(next["location"], origin_entry), "owner_token_mismatch", "Old map entry token expires")

	held = host.acquire("event", 2)
	token = held["run_token"]
	_check(host.reserve_encounter(2, token)["battle_id"] == "encounter-1", "Allocate a monotonic battle ID")
	next = host.snapshot()
	next["completed_event_ids"]["clear_lookout"] = true
	next["claimed_reward_ids"]["fixed:lookout_guard"] = true
	_code(host.commit(2, token, next), "invalid_state", "Fixed victory and one-time reward require one transaction", ".claimed_reward_ids")
	next["claimed_reward_ids"]["lookout_reward"] = true
	next["flags"]["met_guide"] = true
	next["scenario_node_id"] = "goal"
	next["checkpoint_id"] = "goal"
	next["location"] = State.checkpoint_location("goal", bundle)
	next["map_deltas"]["lookout"] = {"guard_state": "cleared"}
	next["growth"]["inventory"]["salve"] += 1
	next["growth"]["equipment_instances"]["lookout_coat"] = {"definition_id": "trail_coat", "affixes": []}
	next["growth"]["revision"] += 1
	_check(host.commit(2, token, next, true)["error"] == null and host.snapshot()["revision"] == 3
		and host.snapshot()["growth"]["inventory"]["salve"] == 2 and host.snapshot()["encounter_serial"] == 1
		and not host.projection()["interaction_targets"].has("guard"), "Commit victory, reward, growth, checkpoint and map delta together")
	held = host.acquire("event", 3)
	_code(host.commit(3, held["run_token"], origin), "revision_mismatch", "Old snapshots cannot be used as ordinary edits")
	var rewind := origin.duplicate(true)
	rewind["revision"] = 3
	_code(host.commit(3, held["run_token"], rewind), "invalid_state", "Only restore can rewind completed history")
	_check(host.release(3, held["run_token"])["error"] == null, "Abort releases ownership without a commit")

	var closed := []
	host.operation_closed.connect(func(closed_token: String) -> void: closed.append(closed_token))
	var transient := Node.new()
	held = host.acquire("battle", 3, transient)
	_check(host.reserve_encounter(3, held["run_token"])["battle_id"] == "encounter-2", "Second encounter ID is issued")
	var stable := host.snapshot()
	transient.free()
	_check(not host.locked() and host.snapshot() == stable and closed == [held["run_token"]]
		and not host.locked(), "Owner destruction releases once and preserves committed state")
	held = host.acquire("load", 3)
	_check(host.commit(3, held["run_token"], origin)["error"] == null and host.snapshot()["revision"] == 4
		and host.snapshot()["encounter_serial"] == 2 and host.map_entry_token() != origin_entry,
		"Restore keeps live revision, encounter high-water and entry tokens monotonic")
	held = host.acquire("battle", 4)
	_check(host.reserve_encounter(4, held["run_token"])["battle_id"] == "encounter-3",
		"Encounter ID issued before abort is never reused")
	host.release(4, held["run_token"])


func _ports(bundle: Dictionary) -> void:
	var events := Mocks.Events.new()
	events.selected = "meet_guide"
	var trigger := {"kind": "interact", "map_id": "glade", "source_id": "guide", "map_entry_token": "map"}
	_check(events.select(trigger, {}, bundle) == "meet_guide" and events.run("meet_guide", 0, "run")["run_token"] == "run",
		"EventRunner mock exposes selection and tokenized reply")
	var party := Mocks.Party.new()
	_check(party.prepare_initial("initial", bundle)["state"]["version"] == 2
		and party.prepare_join({}, "join_ito", bundle).has("error"), "PartyService mock exposes initial and join DTOs")
	var battle := Mocks.Battle.new()
	battle.begin_reply["attempt"] = {"battle_id": "encounter-1"}
	var request := {"run_token": "run", "battle_id": "encounter-1", "base_revision": 0,
		"growth_revision": 0, "attempt": 1, "kind": "random", "encounter_id": "wild_wisp", "formation_id": "glade_wisp"}
	_check(battle.begin(request, {}, bundle)["attempt"]["battle_id"] == "encounter-1"
		and battle.finish({"request_id": 1}, battle).has("candidate"), "BattlePort mock exposes begin and finish")
	var save := Mocks.Save.new()
	_check(save.save("manual", {}, null, "save")["status"] == "saved"
		and save.load("auto")["status"] == "empty", "SavePort mock exposes save and load outcomes")
	var playback := Mocks.Presentation.new()
	var replies := []
	playback.finished.connect(func(reply: Dictionary) -> void: replies.append(reply))
	playback.play({"kind": "dialogue"}, "run", 0)
	playback.complete("run", 0)
	playback.cancel("run")
	_check(replies.size() == 1 and replies[0]["step_index"] == 0 and playback.calls[-1]["cancelled"] == "run",
		"PresentationPort mock emits the completion DTO and records cancellation")


func _options() -> void:
	_check(Launch.native_options(["--mode=vsl"])["options"] == {"mode": "vsl", "platform": "native"}, "Native --mode=vsl")
	_check(Launch.web_options(["vsl"], ["mode"])["options"] == {"mode": "vsl", "platform": "web"}, "Web mode selection")
	_code(Launch.native_options(["--mode=vsl", "--mode"]), "invalid_launch_options", "Reject duplicate native mode")
	_code(Launch.native_options(["--mode=vsl", "--prototype=006"]), "invalid_launch_options", "Reject mixed native prototype")
	_code(Launch.native_options(["--design=0", "--mode=vsl"]), "invalid_launch_options", "Native conflict checks key presence")
	_code(Launch.native_options(["--mode=vsl"], true), "invalid_launch_options", "Injected legacy selection also conflicts")
	_code(Launch.web_options(["vsl", "other"], ["mode", "mode"]), "invalid_launch_options", "Reject duplicate URL modes")
	_code(Launch.web_options(["vsl"], ["mode", "battle_fx"]), "invalid_launch_options", "Web conflict checks key presence")
	_check(Launch.native_options(["--mode=future", "--prototype=006", "--exploration-art", "--battle-fx"])["options"] == null
		and Launch.native_options([])["options"] == null and Launch.web_options(["future"], ["mode"])["options"] == null,
		"Unspecified or unknown mode keeps legacy option handling")
