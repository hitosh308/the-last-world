extends RefCounted

const NOT_STARTED := "not_started"
const INVESTIGATING := "investigating"
const DEFEATED := "defeated"
const COMPLETE := "complete"
const STAGES := [NOT_STARTED, INVESTIGATING, DEFEATED, COMPLETE]

const MINE := "hollow_mine"
const WARDEN := "gate_warden"

const _ASHFORD := "ashford"
const _MARA := "ashford_guide"
const _REEDMARCH := "reedmarch"
const _ENTRANCE := "mine_entrance"
const _LANDING := "landing"


## Evaluate a proposed event against committed State.progress() and quest_stage.
## Apply an accepted candidate once, together with its arrival or reward, before saving.
static func transition(stage: String, event: Dictionary, progress: Dictionary) -> Dictionary:
	var candidate := {
		"changed": false,
		"stage_changed": false,
		"quest_stage": stage,
		"autosave_requested": false,
		"completed": stage == COMPLETE,
		"arrival": null,
		"reward_id": null,
	}
	var unlocked: Variant = progress.get("unlocked")
	if not unlocked is Dictionary:
		return candidate

	var map_id: Variant = progress.get("map_id")
	var next_stage := stage
	match event.get("kind"):
		"accept":
			if stage == NOT_STARTED and map_id == _ASHFORD and event.get("event_id") == _MARA:
				next_stage = INVESTIGATING
		"enter_mine":
			if stage == INVESTIGATING and map_id == _REEDMARCH \
					and event.get("event_id") == _ENTRANCE and not unlocked.has(MINE):
				var arrival_progress := progress.duplicate(true)
				arrival_progress["map_id"] = MINE
				arrival_progress["unlocked"][MINE] = true
				candidate["arrival"] = {"progress": arrival_progress, "spawn_id": _LANDING}
		"battle_return":
			if event.get("encounter_id") == WARDEN and event.get("outcome") == "victory" \
					and can_spawn_gate_warden(stage, progress):
				next_stage = DEFEATED
				candidate["reward_id"] = "gate_warden_victory"
		"report":
			if stage == DEFEATED and map_id == _ASHFORD and event.get("event_id") == _MARA \
					and is_mine_unlocked(progress):
				next_stage = COMPLETE
				candidate["reward_id"] = "mara_report"

	candidate["stage_changed"] = next_stage != stage
	candidate["changed"] = candidate["stage_changed"] or candidate["arrival"] != null
	candidate["quest_stage"] = next_stage
	candidate["autosave_requested"] = candidate["changed"]
	candidate["completed"] = next_stage == COMPLETE
	return candidate


## Eligibility for the Hollow Mine fixed encounter.
static func can_spawn_gate_warden(stage: String, progress: Dictionary) -> bool:
	return stage == INVESTIGATING and progress.get("map_id") == MINE and is_mine_unlocked(progress)


static func is_mine_unlocked(progress: Dictionary) -> bool:
	var unlocked: Variant = progress.get("unlocked")
	return unlocked is Dictionary and unlocked.get(MINE) == true
