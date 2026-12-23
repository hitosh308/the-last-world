extends SceneTree

const Story := preload("res://src/domain/story/mine_investigation.gd")
const StoryText := preload("res://src/data/story/mine_investigation_text.gd")
const Snapshot := preload("res://src/data/save/snapshot.gd")
const State := preload("res://src/domain/exploration_state.gd")
const SaveFixture := preload("res://tests/save/spike/fixture.gd")

const ACCEPT := {"kind": "accept", "event_id": "ashford_guide"}
const ENTER := {"kind": "enter_mine", "event_id": "mine_entrance"}
const VICTORY := {"kind": "battle_return", "encounter_id": "gate_warden", "outcome": "victory"}
const REPORT := {"kind": "report", "event_id": "ashford_guide"}

var _checks := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var fixture := SaveFixture.new()
	if _check(fixture.error == null, "006A fixture loaded"):
		_journey(fixture)
	_rejected_events()
	_text()
	print("PROTO-006C story: %d checks, %d failures" % [_checks, _failures])
	quit(0 if _failures == 0 else 1)


func _journey(fixture: SaveFixture) -> void:
	_equal(Story.STAGES, Snapshot.QUEST_STAGES, "stage IDs match the save contract")
	var ashford := State.new(fixture.world).progress()
	var accept := Story.transition("not_started", ACCEPT, ashford)
	_equal(accept, _candidate("investigating", true), "accept from Mara in Ashford")
	_equal(Story.transition(accept["quest_stage"], ACCEPT, ashford),
		_candidate("investigating"), "do not accept the same request again")

	var road := _progress("reedmarch")
	var old_road := road.duplicate(true)
	var enter_event := ENTER.duplicate()
	var entry := Story.transition(accept["quest_stage"], enter_event, road)
	var expected_mine := _progress("hollow_mine", true)
	var first_entry := {"progress": expected_mine, "spawn_id": "landing"}
	_equal(entry, _candidate("investigating", false, first_entry), "first entry unlocks and arrives in one candidate")
	_equal(road, old_road, "first entry leaves the input progress and opened chests intact")
	_equal(enter_event, ENTER, "first entry leaves the event untouched")
	_equal(Story.transition("investigating", ENTER, road), entry, "the same input yields the same candidate")
	if not _check(entry.get("arrival") is Dictionary, "arrival result present"):
		return

	var arrival: Dictionary = entry["arrival"]
	var entered: State = State.restore(fixture.world, arrival["progress"], arrival["spawn_id"])
	if not _check(entered != null, "first arrival accepted by State.restore"):
		return
	# Even editing the caller's candidate after preparing the state cannot mutate the input.
	arrival["progress"]["unlocked"].erase("ashford")
	arrival["progress"]["opened"].clear()
	_equal(road, old_road, "arrival dictionaries are detached")
	_equal(entered.progress(), expected_mine, "prepared arrival holds the mine, unlock and chest state")

	var stage: String = entry["quest_stage"]
	var restored := _reload(fixture, entered, stage)
	if restored.is_empty():
		return
	var mine: Dictionary = restored["state"].progress()
	_equal(mine, expected_mine, "006A reload preserves entry facts")
	_equal(restored["spawn_id"], "landing", "006A reload resumes at the landing")
	_equal(restored["quest_stage"], stage, "006A reload remains investigating")
	var revisit := mine.duplicate(true)
	revisit["map_id"] = "reedmarch"
	_equal(Story.transition(restored["quest_stage"], ENTER, revisit),
		_candidate("investigating"), "a restored unlock prevents another first-entry autosave")

	_check(Story.can_spawn_gate_warden(stage, mine), "warden is available in the opened mine")
	var defeat := VICTORY.duplicate()
	defeat["outcome"] = "defeat"
	_equal(Story.transition(stage, defeat, mine), _candidate("investigating"),
		"defeat has no progress, reward or autosave candidate")
	_check(Story.can_spawn_gate_warden(stage, mine), "warden remains available after defeat")
	var win := Story.transition(stage, VICTORY, mine)
	_equal(win, _candidate("defeated", true, null, "gate_warden_victory"), "victory return proposes boss reward once")
	var defeated := _reload(fixture, entered, win["quest_stage"])
	if defeated.is_empty():
		return
	_check(defeated["boss_defeated"], "006A reload derives boss defeat")
	_check(not Story.can_spawn_gate_warden(defeated["quest_stage"], mine), "warden absent after defeated reload")
	_equal(Story.transition(defeated["quest_stage"], VICTORY, mine),
		_candidate("defeated"), "a repeated victory return has no reward")
	var town: State = State.restore(fixture.world, _progress("ashford", true), "square")
	var report := Story.transition(defeated["quest_stage"], REPORT, town.progress())
	_equal(report, _candidate("complete", true, null, "mara_report"), "Mara report completes and proposes report reward")
	var complete := _reload(fixture, town, report["quest_stage"])
	if complete.is_empty():
		return
	_check(complete["boss_defeated"], "006A reload still derives boss defeat after reporting")
	_check(not Story.can_spawn_gate_warden(complete["quest_stage"], mine), "warden absent after complete reload")
	_equal(Story.transition(complete["quest_stage"], VICTORY, mine),
		_candidate("complete"), "victory after completion has no reward")
	_equal(Story.transition(complete["quest_stage"], REPORT, complete["state"].progress()),
		_candidate("complete"), "repeated report stays complete without another reward or autosave")


func _rejected_events() -> void:
	var ashford := _progress("ashford")
	var road := _progress("reedmarch")
	var mine := _progress("hollow_mine", true)
	var wrong_npc := {"kind": "accept", "event_id": "another_npc"}
	var wrong_exit := {"kind": "enter_mine", "event_id": "world_chart"}
	var wrong_fight := {"kind": "battle_return", "encounter_id": "shale_bat", "outcome": "victory"}
	var escape := {"kind": "battle_return", "encounter_id": "gate_warden", "outcome": "escaped"}
	var outcome_only := {"kind": "battle_result", "encounter_id": "gate_warden", "outcome": "victory"}
	var wrong_report := {"kind": "report", "event_id": "another_npc"}
	var cases := [
		["not_started", ACCEPT, road, "Mara event outside Ashford"],
		["not_started", wrong_npc, ashford, "accept from another NPC"],
		["not_started", ENTER, road, "entry before accepting"],
		["not_started", VICTORY, mine, "victory before accepting"],
		["not_started", REPORT, ashford, "report before accepting"],
		["investigating", ENTER, ashford, "entry outside Reedmarch"],
		["investigating", wrong_exit, road, "entry from another interaction"],
		["investigating", VICTORY, _progress("hollow_mine"), "victory with the mine locked"],
		["investigating", VICTORY, _progress("reedmarch", true), "victory outside Hollow Mine"],
		["investigating", wrong_fight, mine, "ordinary victory in Hollow Mine"],
		["investigating", escape, mine, "escape"],
		["investigating", outcome_only, mine, "battle outcome before exploration return"],
		["investigating", REPORT, _progress("ashford", true), "report before victory return"],
		["investigating", ENTER, {"map_id": "reedmarch"}, "missing unlock data"],
		["defeated", wrong_report, _progress("ashford", true), "report to another NPC"],
		["defeated", REPORT, mine, "report outside Ashford"],
		["defeated", REPORT, ashford, "report with the mine locked"],
		["defeated", ENTER, _progress("reedmarch", true), "entry after victory"],
		["complete", ENTER, _progress("reedmarch", true), "entry after report"],
		["unexpected", ACCEPT, ashford, "unknown stage"],
		["investigating", {}, road, "missing event kind"],
	]
	for row: Array in cases:
		_equal(Story.transition(row[0], row[1], row[2]), _candidate(row[0]), row[3])
	_check(not Story.can_spawn_gate_warden("not_started", mine), "warden unavailable before acceptance")
	_check(not Story.can_spawn_gate_warden("investigating", road), "warden unavailable outside the mine")
	_check(not Story.can_spawn_gate_warden("investigating", _progress("hollow_mine")), "warden unavailable without unlock")


func _text() -> void:
	var loaded := StoryText.load_text()
	if not _check(loaded.has("data"), "bundled story text loaded"):
		return
	var entries: Dictionary = loaded["data"]
	var cases := [
		["not_started", false, "Speak to Mara in Ashford."],
		["investigating", false, "Enter Hollow Mine from Reedmarch."],
		["investigating", true, "Defeat the Gate Warden in Hollow Mine."],
		["defeated", true, "Report to Mara in Ashford."],
		["complete", true, "Hollow Mine investigation complete."],
	]
	for row: Array in cases:
		var selected := StoryText.for_progress(entries, row[0], _progress("ashford", row[1]))
		_equal(selected.get("objective"), row[2], "objective for %s (unlocked %s)" % [row[0], row[1]])
		_check(not selected.get("mara_lines", []).is_empty(), "Mara has dialogue for %s" % row[0])
	var selected := StoryText.for_progress(entries, "complete", _progress("ashford", true))
	selected["mara_lines"].clear()
	_check(not entries["complete"]["mara_lines"].is_empty(), "caller can edit a detached dialogue")
	_equal(StoryText.for_progress(entries, "unexpected", {}), {}, "no text for an unknown stage")
	_check(StoryText.parse("{bad").has("error"), "malformed JSON is rejected")
	_check(StoryText.parse("[]").has("error"), "non-object JSON is rejected")
	_check(StoryText.load_text("res://data/story/nonexistent.json").has("error"), "missing file is rejected")
	var bad := entries.duplicate(true)
	bad.erase("complete")
	_check(StoryText.parse(JSON.stringify(bad)).has("error"), "missing stage text is rejected")
	bad = entries.duplicate(true)
	bad["complete"]["objective"] = " "
	_check(StoryText.parse(JSON.stringify(bad)).has("error"), "blank objective is rejected")
	bad = entries.duplicate(true)
	bad["complete"]["mara_lines"] = []
	_check(StoryText.parse(JSON.stringify(bad)).has("error"), "empty dialogue is rejected")
	bad["complete"]["mara_lines"] = [42]
	_check(StoryText.parse(JSON.stringify(bad)).has("error"), "non-text dialogue is rejected")


func _reload(fixture: SaveFixture, state: State, stage: String) -> Dictionary:
	var captured := fixture.snapshots.capture(state, fixture.initial_growth, stage, 0)
	if not _check(captured["status"] == "ok", "capture %s with 006A" % stage):
		return {}
	var snapshot: Dictionary = captured["snapshot"]
	snapshot["generation"] = 1
	var serialized: Variant = JSON.parse_string(JSON.stringify(snapshot))
	if not _check(fixture.snapshots.validate_file(serialized)["status"] == "ok",
			"serialized %s passes the 006A file contract" % stage):
		return {}
	var loaded := fixture.snapshots.prepare_restore(serialized)
	if not _check(loaded["status"] == "ok", "restore %s with 006A" % stage):
		return {}
	return loaded["candidate"]


func _progress(map_id: String, unlocked: bool = false) -> Dictionary:
	var progress := {
		"map_id": map_id,
		"unlocked": {"ashford": true, "reedmarch": true},
		"opened": {"roadside_chest": true},
	}
	if unlocked:
		progress["unlocked"]["hollow_mine"] = true
	return progress


func _candidate(stage: String, stage_changed: bool = false, arrival: Variant = null,
		reward_id: Variant = null) -> Dictionary:
	var changed := stage_changed or arrival != null
	return {
		"changed": changed,
		"stage_changed": stage_changed,
		"quest_stage": stage,
		"autosave_requested": changed,
		"completed": stage == "complete",
		"arrival": arrival,
		"reward_id": reward_id,
	}


func _equal(actual: Variant, expected: Variant, description: String) -> void:
	_check(actual == expected, "%s (expected %s, got %s)" % [description, expected, actual])


func _check(condition: bool, description: String) -> bool:
	_checks += 1
	if not condition:
		_failures += 1
		push_error(description)
	return condition
