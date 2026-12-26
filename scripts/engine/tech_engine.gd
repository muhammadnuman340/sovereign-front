class_name TechEngine
extends RefCounted
## Pure headless research tech tree engine (4 branches x 4 tiers, 16 techs).

const BASE_RP_PER_TURN: float = 10.0
const RP_PER_INDUSTRY_LVL: float = 2.5


static func get_tech_def(world: WorldState, tech_id: String) -> Dictionary:
	if world == null or tech_id == "":
		return {}
	if world._tech_def_cache.is_empty():
		var raw_list: Variant = world.tech_defs.get("technologies", [])
		if raw_list is Array:
			for item: Variant in (raw_list as Array):
				if item is Dictionary:
					var d: Dictionary = item as Dictionary
					var tid: String = String(d.get("id", ""))
					if tid != "":
						world._tech_def_cache[tid] = d
	if world._tech_def_cache.has(tech_id):
		return world._tech_def_cache[tech_id] as Dictionary
	return {}


static func get_all_techs(world: WorldState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if world == null:
		return result
	var raw_list: Variant = world.tech_defs.get("technologies", [])
	if raw_list is Array:
		var arr: Array = raw_list as Array
		for item: Variant in arr:
			if item is Dictionary:
				result.append(item as Dictionary)
	return result


static func get_branches(world: WorldState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if world == null:
		return result
	var raw_b: Variant = world.tech_defs.get("branches", [])
	if raw_b is Array:
		var arr: Array = raw_b as Array
		for item: Variant in arr:
			if item is Dictionary:
				result.append(item as Dictionary)
	return result


static func compute_research_points(world: WorldState, nation_id: String) -> float:
	if world == null:
		return BASE_RP_PER_TURN
	var nat: NationData = world.get_nation(nation_id)
	if nat == null:
		return BASE_RP_PER_TURN

	var total_ind: int = 0
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov != null and (not prov.is_sea) and prov.controller_id == nation_id:
			total_ind += prov.industry_lvl

	var pol_mods: Dictionary = PolicyEngine.get_nation_policy_modifiers(world, nat)
	var r_bonus: float = float(pol_mods.get("research_bonus", 0.0))
	var rp: float = (BASE_RP_PER_TURN + float(total_ind) * RP_PER_INDUSTRY_LVL) * maxf(0.25, 1.0 + r_bonus)
	nat.research_points_per_turn = snappedf(rp, 0.1)
	return nat.research_points_per_turn


static func get_tech_state(world: WorldState, nation: NationData, tech_id: String) -> String:
	if nation == null:
		return "locked"
	if nation.completed_techs.has(tech_id):
		return "completed"
	if nation.active_tech_id == tech_id:
		return "researching"
	var def: Dictionary = get_tech_def(world, tech_id)
	if def.is_empty():
		return "locked"
	var raw_prereqs: Variant = def.get("prereqs", [])
	if raw_prereqs is Array:
		var prereqs: Array = raw_prereqs as Array
		for pr: Variant in prereqs:
			if not nation.completed_techs.has(String(pr)):
				return "locked"
	return "available"


static func start_research(world: WorldState, nation_id: String, tech_id: String) -> Dictionary:
	var nat: NationData = world.get_nation(nation_id)
	if nat == null:
		return {"ok": false, "reason": "Invalid nation."}
	var def: Dictionary = get_tech_def(world, tech_id)
	if def.is_empty():
		return {"ok": false, "reason": "Unknown technology."}
	var state: String = get_tech_state(world, nat, tech_id)
	if state == "completed":
		return {"ok": false, "reason": "Already researched."}
	if state == "locked":
		return {"ok": false, "reason": "Prerequisites not met."}
	if nat.active_tech_id != tech_id:
		nat.active_tech_id = tech_id
		nat.tech_progress = 0.0
	compute_research_points(world, nation_id)
	return {"ok": true, "reason": ""}


static func get_turns_remaining(world: WorldState, nation: NationData, tech_id: String) -> int:
	var def: Dictionary = get_tech_def(world, tech_id)
	if def.is_empty() or nation == null:
		return 99
	var cost: float = float(def.get("cost_rp", 30.0))
	var rp: float = maxf(1.0, compute_research_points(world, nation.id))
	var progress: float = nation.tech_progress if nation.active_tech_id == tech_id else 0.0
	var rem: float = maxf(0.0, cost - progress)
	return int(ceil(rem / rp))


static func get_nation_modifiers(world: WorldState, nation: NationData) -> Dictionary:
	var mods: Dictionary = {
		"max_entrench_bonus": 0.0,
		"armor_breakthrough_bonus": 0.0,
		"artillery_fort_damage_bonus": 0.0,
		"upkeep_discount": 0.0,
		"manpower_regen_bonus": 0.0,
		"tax_bonus": 0.0,
		"wartime_tax_bonus": 0.0,
		"supply_limit_bonus": 0.0,
		"fleet_power_bonus": 0.0,
		"amphibious_penalty_scale": 1.0,
		"blockade_tax_penalty_bonus": 0.0,
		"fleet_upkeep_discount": 0.0,
		"air_range_bonus": 0.0,
		"ground_support_bonus": 0.0,
		"enemy_air_support_reduction": 0.0,
		"air_superiority_bonus": 0.0,
	}
	if world == null or nation == null:
		return mods

	for tid: String in nation.completed_techs:
		var def: Dictionary = get_tech_def(world, tid)
		if def.is_empty():
			continue
		var raw_m: Variant = def.get("modifiers", {})
		if not (raw_m is Dictionary):
			continue
		var m_dict: Dictionary = raw_m as Dictionary
		for key_v: Variant in m_dict.keys():
			var key: String = String(key_v)
			var val: float = float(m_dict[key_v])
			if key == "amphibious_penalty_scale":
				mods[key] = minf(float(mods[key]), val)
			else:
				mods[key] = float(mods.get(key, 0.0)) + val
	return mods


static func process_turn_research(world: WorldState) -> Array[Dictionary]:
	var completed: Array[Dictionary] = []
	if world == null:
		return completed
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		var rp: float = compute_research_points(world, nat_id)
		if nat.active_tech_id == "":
			continue
		var def: Dictionary = get_tech_def(world, nat.active_tech_id)
		if def.is_empty():
			nat.active_tech_id = ""
			nat.tech_progress = 0.0
			continue
		nat.tech_progress += rp
		var cost: float = float(def.get("cost_rp", 30.0))
		if nat.tech_progress >= cost:
			var done_id: String = nat.active_tech_id
			if not nat.completed_techs.has(done_id):
				nat.completed_techs.append(done_id)
			nat.active_tech_id = ""
			nat.tech_progress = 0.0
			completed.append({
				"nation_id": nat_id,
				"tech_id": done_id,
				"tech_name": String(def.get("name", done_id)),
			})
	return completed
