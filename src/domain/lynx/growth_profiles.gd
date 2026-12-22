extends RefCounted

const Rules := preload("res://src/domain/lynx/growth_rules.gd")


## Inputs were validated by GrowthState. The returned values do not share arrays with them.
static func build(state: Dictionary, growth: Dictionary, battle: Dictionary) -> Dictionary:
	var profiles := {}
	var strengths := {}
	var native_by_unit := {}
	for unit_id in state["roster"]:
		var member: Dictionary = state["members"][unit_id]
		var facts := Rules.member_facts(unit_id, state, growth, battle)
		var instance: Dictionary = state["owned_lynxes"][facts["instance_id"]]
		var job: Dictionary = growth["jobs"][facts["job_id"]]
		var native := Rules.native_arts(job, Rules.stage(instance, growth))
		var inherited := Rules.inheritance(member, job, native, facts["capacity"], growth)
		profiles[unit_id] = {
			"lynx_instance_id": facts["instance_id"], "job_id": facts["job_id"], "stats": facts["stats"],
			"art_ids": native + inherited["enabled"], "sync": facts["sync"], "link_gauge": member["link_gauge"],
			"link_art_candidate_ids": job["link_art_candidate_ids"].duplicate(), "support_ids": job["support_ids"].duplicate(),
		}
		strengths[unit_id] = facts["strength"]
		native_by_unit[unit_id] = native
	return {
		"context": {"version": 1, "party_by_unit": profiles},
		"strength_overrides": strengths, "native_art_ids_by_unit": native_by_unit, "error": null,
	}
