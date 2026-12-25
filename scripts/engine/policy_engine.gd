class_name PolicyEngine
extends RefCounted
## Pure headless ideology, stability, war exhaustion, partisan unrest, and national policy engine.


static func normalize_ideology(raw: String) -> String:
	var low: String = raw.strip_edges().to_lower()
	match low:
		"autocracy", "stratocracy", "monarchy", "principality", "sultanate":
			return "autocracy"
		"republic", "commonwealth":
			return "republic"
		"empire":
			return "empire"
		"coalition", "merchant league", "maritime federation":
			return "coalition"
		_:
			return "republic"


static func get_ideology_def(world: WorldState, ideology_id: String) -> Dictionary:
	if world == null:
		return {}
	var norm: String = normalize_ideology(ideology_id)
	if world.ideology_defs.has(norm):
		return world.ideology_defs[norm] as Dictionary
	return {}


static func get_all_policies(world: WorldState) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if world == null:
		return result
	for key: Variant in world.policy_defs.keys():
		var item: Variant = world.policy_defs[key]
		if item is Dictionary:
			result.append(item as Dictionary)
	result.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a.get("id", "")) < String(b.get("id", ""))
	)
	return result


static func get_nation_policy_modifiers(world: WorldState, nation: NationData) -> Dictionary:
	var mods: Dictionary = {
		"tax_bonus": 0.0,
		"manpower_regen_bonus": 0.0,
		"upkeep_discount": 0.0,
		"alliance_acceptance": 0.0,
		"stability_per_turn": 0.0,
		"war_exhaustion_gain_mult": 1.0,
		"war_exhaustion_per_turn": 0.0,
		"unrest_per_turn": 0.0,
		"research_bonus": 0.0,
		"relations_per_turn": 0.0,
		"prevent_partisans": 0.0,
	}
	if world == null or nation == null:
		return mods

	# Passive ideology modifiers.
	var ideo_def: Dictionary = get_ideology_def(world, nation.ideology)
	var raw_im: Variant = ideo_def.get("modifiers", {})
	if raw_im is Dictionary:
		_merge_mods(mods, raw_im as Dictionary)

	# Active timed policy modifiers.
	for pid_v: Variant in nation.active_policies.keys():
		var pid: String = String(pid_v)
		var rem: int = int(nation.active_policies[pid_v])
		if rem <= 0 or (not world.policy_defs.has(pid)):
			continue
		var p_def: Dictionary = world.policy_defs[pid] as Dictionary
		var raw_pm: Variant = p_def.get("modifiers", {})
		if raw_pm is Dictionary:
			_merge_mods(mods, raw_pm as Dictionary)

	return mods


static func _merge_mods(target: Dictionary, src: Dictionary) -> void:
	for k_v: Variant in src.keys():
		var key: String = String(k_v)
		var val: float = float(src[k_v])
		if key == "war_exhaustion_gain_mult":
			target[key] = float(target[key]) * val
		elif key == "prevent_partisans":
			target[key] = maxf(float(target[key]), val)
		else:
			target[key] = float(target.get(key, 0.0)) + val


static func can_activate_policy(world: WorldState, nation_id: String, policy_id: String) -> Dictionary:
	var nat: NationData = world.get_nation(nation_id)
	if nat == null or (not world.policy_defs.has(policy_id)):
		return {"ok": false, "reason": "Unknown policy."}
	if int(nat.active_policies.get(policy_id, 0)) > 0:
		return {"ok": false, "reason": "Already active."}
	var cd: int = int(nat.policy_cooldowns.get(policy_id, 0))
	if cd > 0:
		return {"ok": false, "reason": "Cooldown: %d turn(s)." % cd}
	var def: Dictionary = world.policy_defs[policy_id] as Dictionary
	var cost_t: int = int(def.get("cost_treasury", 0))
	if nat.treasury < cost_t:
		return {"ok": false, "reason": "Requires $%d." % cost_t}
	return {"ok": true, "reason": ""}


static func activate_policy(world: WorldState, nation_id: String, policy_id: String) -> Dictionary:
	var chk: Dictionary = can_activate_policy(world, nation_id, policy_id)
	if not bool(chk.get("ok", false)):
		return chk
	var nat: NationData = world.get_nation(nation_id)
	var def: Dictionary = world.policy_defs[policy_id] as Dictionary
	var cost_t: int = int(def.get("cost_treasury", 0))
	var cost_s: float = float(def.get("cost_stability", 0.0))
	var duration: int = int(def.get("duration_turns", 5))
	var cooldown: int = int(def.get("cooldown_turns", 8))

	nat.treasury -= cost_t
	nat.stability = clampf(nat.stability - cost_s, 0.0, 1.0)
	nat.active_policies[policy_id] = duration
	nat.policy_cooldowns[policy_id] = cooldown
	return {"ok": true, "reason": ""}


static func process_turn_policies_and_unrest(world: WorldState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if world == null:
		return events

	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue

		var mods: Dictionary = get_nation_policy_modifiers(world, nat)
		var at_war: bool = DiplomacyEngine.is_nation_at_war(world, nat_id)

		# War exhaustion drift: rises slightly while at war, decays naturally at peace.
		var ex_delta: float = float(mods.get("war_exhaustion_per_turn", 0.0))
		if at_war:
			ex_delta += 0.015 * float(mods.get("war_exhaustion_gain_mult", 1.0))
		else:
			ex_delta -= 0.03
		nat.war_exhaustion = clampf(nat.war_exhaustion + ex_delta, 0.0, 1.0)

		# Stability drift toward baseline adjusted by policies and war exhaustion.
		var stab_delta: float = float(mods.get("stability_per_turn", 0.0))
		if nat.war_exhaustion > 0.40:
			stab_delta -= 0.015
		elif not at_war and nat.stability < 0.78:
			stab_delta += 0.005
		nat.stability = clampf(nat.stability + stab_delta, 0.0, 1.0)

		# Tick active policy durations and cooldowns.
		for pid_v: Variant in nat.active_policies.keys().duplicate():
			var pid: String = String(pid_v)
			var rem: int = int(nat.active_policies[pid]) - 1
			if rem <= 0:
				nat.active_policies.erase(pid)
			else:
				nat.active_policies[pid] = rem

		for cid_v: Variant in nat.policy_cooldowns.keys().duplicate():
			var cid: String = String(cid_v)
			var cd_rem: int = int(nat.policy_cooldowns[cid]) - 1
			if cd_rem <= 0:
				nat.policy_cooldowns.erase(cid)
			else:
				nat.policy_cooldowns[cid] = cd_rem

	# Province unrest & partisan garrison attrition on occupied provinces.
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		var ctrl_nat: NationData = world.get_nation(prov.controller_id)
		var ctrl_mods: Dictionary = get_nation_policy_modifiers(world, ctrl_nat) if ctrl_nat != null else {}
		var unrest_mod: float = float(ctrl_mods.get("unrest_per_turn", 0.0))
		var prevent_partisans: bool = float(ctrl_mods.get("prevent_partisans", 0.0)) >= 0.5

		if prov.is_occupied():
			var growth: float = 0.06 + (ctrl_nat.war_exhaustion * 0.10 if ctrl_nat != null else 0.0)
			prov.unrest = clampf(prov.unrest + growth + unrest_mod, 0.0, 1.0)
			if prov.unrest >= 0.70 and (not prevent_partisans):
				var garrison: ArmyData = world.get_nation_army_in_province(prov.controller_id, prov.id)
				if garrison != null:
					var loss: int = maxi(1, int(round(float(garrison.get_total_strength()) * 0.08)))
					garrison.apply_losses(loss)
					events.append({
						"type": "partisan_attrition",
						"province_id": prov.id,
						"nation_id": prov.controller_id,
						"losses": loss,
					})
					if garrison.get_total_strength() <= 0:
						world.armies.erase(garrison.id)
		else:
			prov.unrest = clampf(prov.unrest - 0.10 + minf(0.0, unrest_mod), 0.0, 1.0)

	return events
