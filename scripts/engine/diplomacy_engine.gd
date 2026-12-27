class_name DiplomacyEngine
extends RefCounted
## Pure headless diplomacy, War Gating, War Score tracker, Peace Conference,
## reparations, vassalization, and truce engine.

const STATUS_NEUTRAL: String = "NEUTRAL"
const STATUS_NON_AGGRESSION: String = "NON_AGGRESSION"
const STATUS_ALLIED: String = "ALLIED"
const STATUS_MILITARY_ACCESS: String = "MILITARY_ACCESS"
const STATUS_VASSAL: String = "VASSAL"
const STATUS_AT_WAR: String = "AT_WAR"
const STATUS_TRUCE: String = "TRUCE"

const TRUCE_DURATION: int = 10
const REPARATIONS_RATE: float = 0.15
const REPARATIONS_DURATION: int = 12
const REPARATIONS_WS_COST: int = 20
const VASSALIZE_WS_COST: int = 60


static func pair_key(a: String, b: String) -> String:
	return "%s|%s" % [a, b] if a < b else "%s|%s" % [b, a]


static func get_relation_record(world: WorldState, a: String, b: String) -> Dictionary:
	var key: String = pair_key(a, b)
	if not world.diplomacy.has(key):
		world.diplomacy[key] = {
			"relations": 0,
			"status": STATUS_NEUTRAL,
			"truce_until_turn": 0,
			"war_start_turn": 0,
			"battles_won": {},
			"overlord_id": "",
			"reparations": {},
		}
	return world.diplomacy[key] as Dictionary


static func get_status(world: WorldState, a: String, b: String) -> String:
	if a == b:
		return STATUS_ALLIED
	return String(get_relation_record(world, a, b).get("status", STATUS_NEUTRAL))


static func is_at_war(world: WorldState, a: String, b: String) -> bool:
	if a == b or a == "" or b == "":
		return false
	return get_status(world, a, b) == STATUS_AT_WAR


static func is_nation_at_war(world: WorldState, nation_id: String) -> bool:
	for other_id: String in world.ordered_nation_ids:
		if other_id != nation_id and is_at_war(world, nation_id, other_id):
			return true
	return false


static func get_enemies(world: WorldState, nation_id: String) -> PackedStringArray:
	var result: PackedStringArray = PackedStringArray()
	for other_id: String in world.ordered_nation_ids:
		if other_id != nation_id and is_at_war(world, nation_id, other_id):
			result.append(other_id)
	return result


static func can_enter_province(world: WorldState, mover_id: String, target_prov: ProvinceData) -> Dictionary:
	if target_prov == null:
		return {"allowed": false, "reason": "Invalid target."}
	if target_prov.is_sea:
		return {"allowed": true, "needs_war": false, "target_nation": ""}
	var ctrl: String = target_prov.controller_id
	if ctrl == "" or ctrl == mover_id:
		return {"allowed": true, "needs_war": false, "target_nation": ""}
	var st: String = get_status(world, mover_id, ctrl)
	if st == STATUS_AT_WAR or st == STATUS_ALLIED or st == STATUS_MILITARY_ACCESS or st == STATUS_VASSAL:
		return {"allowed": true, "needs_war": false, "target_nation": ctrl}
	return {
		"allowed": false,
		"needs_war": true,
		"target_nation": ctrl,
		"reason": "Must declare war on %s first." % ctrl.to_upper(),
	}


static func adjust_relations(world: WorldState, a: String, b: String, delta: int) -> int:
	var rec: Dictionary = get_relation_record(world, a, b)
	var next_val: int = clampi(int(rec.get("relations", 0)) + delta, -100, 100)
	rec["relations"] = next_val
	return next_val


static func improve_relations(world: WorldState, actor_id: String, target_id: String) -> Dictionary:
	var nat: NationData = world.get_nation(actor_id)
	if nat == null or (not world.nations.has(target_id)) or actor_id == target_id:
		return {"ok": false, "reason": "Invalid nations."}
	if is_at_war(world, actor_id, target_id):
		return {"ok": false, "reason": "Cannot improve relations while at war."}
	var cost: int = 25
	if nat.treasury < cost:
		return {"ok": false, "reason": "Requires $%d." % cost}
	nat.treasury -= cost
	var new_rel: int = adjust_relations(world, actor_id, target_id, 20)
	return {"ok": true, "reason": "Relations improved to %d." % new_rel}


static func propose_pact(world: WorldState, actor_id: String, target_id: String, pact_status: String) -> Dictionary:
	if actor_id == target_id or (not world.nations.has(actor_id)) or (not world.nations.has(target_id)):
		return {"ok": false, "reason": "Invalid nations."}
	var rec: Dictionary = get_relation_record(world, actor_id, target_id)
	var curr: String = String(rec.get("status", STATUS_NEUTRAL))
	if curr == STATUS_AT_WAR:
		return {"ok": false, "reason": "Cannot sign pact during war."}
	if curr == STATUS_TRUCE and int(rec.get("truce_until_turn", 0)) > world.turn_number:
		return {"ok": false, "reason": "Active truce until Turn %d." % int(rec["truce_until_turn"])}

	var nat_a: NationData = world.get_nation(actor_id)
	var mods_a: Dictionary = PolicyEngine.get_nation_policy_modifiers(world, nat_a)
	var acceptance_bonus: int = int(round(float(mods_a.get("alliance_acceptance", 0.0))))
	var rel: int = int(rec.get("relations", 0)) + acceptance_bonus

	var req: int = 10
	if pact_status == STATUS_MILITARY_ACCESS:
		req = 20
	elif pact_status == STATUS_ALLIED:
		req = 40

	if rel < req:
		return {"ok": false, "reason": "Rejected (need effective relations >= %d, have %d)." % [req, rel]}
	rec["status"] = pact_status
	return {"ok": true, "reason": "Signed %s." % pact_status}


static func declare_war(world: WorldState, attacker_id: String, defender_id: String) -> Dictionary:
	if attacker_id == defender_id or (not world.nations.has(attacker_id)) or (not world.nations.has(defender_id)):
		return {"ok": false, "reason": "Invalid nations."}
	var rec: Dictionary = get_relation_record(world, attacker_id, defender_id)
	var curr: String = String(rec.get("status", STATUS_NEUTRAL))
	if curr == STATUS_AT_WAR:
		return {"ok": true, "reason": "Already at war."}
	if curr == STATUS_TRUCE and int(rec.get("truce_until_turn", 0)) > world.turn_number:
		return {"ok": false, "reason": "Truce active until Turn %d." % int(rec["truce_until_turn"])}
	rec["status"] = STATUS_AT_WAR
	rec["war_start_turn"] = world.turn_number
	rec["battles_won"] = {attacker_id: 0, defender_id: 0}
	rec["overlord_id"] = ""
	rec["relations"] = clampi(int(rec.get("relations", 0)) - 60, -100, 100)
	world.record_chronicle_event({
		"type": "war",
		"attacker_id": attacker_id,
		"defender_id": defender_id,
		"victor_id": "",
		"losses": 0,
	})
	return {"ok": true, "reason": "War declared on %s!" % defender_id.to_upper()}


static func record_battle_outcome(world: WorldState, winner_id: String, loser_id: String) -> void:
	if winner_id == "" or loser_id == "" or winner_id == loser_id:
		return
	var rec: Dictionary = get_relation_record(world, winner_id, loser_id)
	var raw_bw: Variant = rec.get("battles_won", {})
	var bw: Dictionary = raw_bw as Dictionary if raw_bw is Dictionary else {}
	bw[winner_id] = int(bw.get(winner_id, 0)) + 1
	rec["battles_won"] = bw


static func calculate_war_score(world: WorldState, nation_id: String, enemy_id: String) -> int:
	if not is_at_war(world, nation_id, enemy_id):
		return 0
	var rec: Dictionary = get_relation_record(world, nation_id, enemy_id)
	var raw_bw: Variant = rec.get("battles_won", {})
	var bw: Dictionary = raw_bw as Dictionary if raw_bw is Dictionary else {}
	var battle_delta: int = clampi((int(bw.get(nation_id, 0)) - int(bw.get(enemy_id, 0))) * 6, -30, 30)

	var occ_score: int = 0
	occ_score += _compute_side_occupation_score(world, nation_id, enemy_id)
	occ_score -= _compute_side_occupation_score(world, enemy_id, nation_id)

	return clampi(battle_delta + occ_score, -100, 100)


static func _compute_side_occupation_score(world: WorldState, holder_id: String, target_id: String) -> int:
	var target_nat: NationData = world.get_nation(target_id)
	var cap_bonus: int = 0
	var total_vp: int = 0
	var held_vp: int = 0
	var held_reg: int = 0

	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea or prov.owner_id != target_id:
			continue
		if prov.is_vp:
			total_vp += 1
			if prov.controller_id == holder_id:
				held_vp += 1
		if prov.controller_id == holder_id:
			held_reg += 1
		if target_nat != null and prov.id == target_nat.capital_id and prov.controller_id == holder_id:
			cap_bonus = 35

	var vp_score: int = 0
	if total_vp > 0:
		vp_score = int(round((float(held_vp) / float(total_vp)) * 45.0))
	var reg_score: int = mini(25, held_reg * 6)
	return cap_bonus + vp_score + reg_score


static func get_province_war_score_cost(world: WorldState, province_id: int) -> int:
	var prov: ProvinceData = world.get_province(province_id)
	if prov == null or prov.is_sea:
		return 999
	var owner: NationData = world.get_nation(prov.owner_id)
	if owner != null and owner.capital_id == province_id:
		return 35
	var cost: int = 20 if prov.is_vp else 10
	if prov.industry_lvl >= 2:
		cost += 5
	return cost


static func execute_peace_treaty(
	world: WorldState,
	victor_id: String,
	loser_id: String,
	annexed_provinces: PackedInt32Array,
	demand_reparations: bool,
	demand_vassalize: bool
) -> Dictionary:
	if not is_at_war(world, victor_id, loser_id):
		return {"ok": false, "reason": "Not currently at war."}

	var ws_budget: int = maxi(0, calculate_war_score(world, victor_id, loser_id))
	var total_cost: int = 0
	var valid_annex: Array[int] = []
	for p_id: int in annexed_provinces:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea or prov.owner_id != loser_id:
			continue
		valid_annex.append(p_id)
		total_cost += get_province_war_score_cost(world, p_id)

	if demand_reparations:
		total_cost += REPARATIONS_WS_COST
	if demand_vassalize:
		total_cost += VASSALIZE_WS_COST

	if total_cost > ws_budget and (not valid_annex.is_empty() or demand_reparations or demand_vassalize):
		return {"ok": false, "reason": "War Score cost (%d) exceeds budget (%d)." % [total_cost, ws_budget]}

	var loser_owned_cnt: int = world.get_nation_provinces(loser_id).size()
	if demand_vassalize and valid_annex.size() >= loser_owned_cnt:
		return {"ok": false, "reason": "Cannot vassalize a nation being completely annexed."}

	var loser_nat: NationData = world.get_nation(loser_id)
	var capital_taken: bool = false

	# Permanently transfer annexed provinces (owner_id + controller_id) so occupation stripes clear.
	for p_id: int in valid_annex:
		var prov: ProvinceData = world.get_province(p_id)
		prov.owner_id = victor_id
		prov.controller_id = victor_id
		prov.unrest = 0.25
		if loser_nat != null and loser_nat.capital_id == p_id:
			capital_taken = true

	# Relocate loser capital if annexed (clear to -1 if completely eliminated).
	if capital_taken and loser_nat != null:
		var found_cap: int = -1
		for p_id: int in world.ordered_province_ids:
			var p: ProvinceData = world.get_province(p_id)
			if p != null and (not p.is_sea) and p.owner_id == loser_id:
				found_cap = p.id
				break
		loser_nat.capital_id = found_cap

	# Revert all remaining mutually occupied provinces to their original owner.
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		var between_pair: bool = (
			(prov.owner_id == loser_id and prov.controller_id == victor_id)
			or (prov.owner_id == victor_id and prov.controller_id == loser_id)
		)
		if between_pair:
			prov.controller_id = prov.owner_id
			prov.unrest = maxf(0.0, prov.unrest - 0.30)

	# Relocate any displaced armies (belligerents or third-party) whose current province is no longer enterable.
	for key: Variant in world.armies.keys().duplicate():
		var army: ArmyData = world.armies[key] as ArmyData
		if army == null:
			continue
		var cur_p: ProvinceData = world.get_province(army.province_id)
		var must_relocate: bool = false
		if cur_p == null or cur_p.is_sea:
			must_relocate = true
		elif army.nation_id == victor_id or army.nation_id == loser_id:
			must_relocate = (cur_p.controller_id != army.nation_id)
		else:
			var st: String = get_status(world, army.nation_id, cur_p.controller_id)
			must_relocate = (cur_p.controller_id != army.nation_id and st != STATUS_ALLIED and st != STATUS_VASSAL and st != STATUS_MILITARY_ACCESS and st != STATUS_AT_WAR)

		if must_relocate:
			var nat: NationData = world.get_nation(army.nation_id)
			var dest_id: int = -1
			if nat != null and nat.capital_id > 0:
				var cap_p: ProvinceData = world.get_province(nat.capital_id)
				if cap_p != null and (not cap_p.is_sea) and cap_p.controller_id == army.nation_id:
					dest_id = cap_p.id
			if dest_id == -1:
				for p_id: int in world.ordered_province_ids:
					var fp: ProvinceData = world.get_province(p_id)
					if fp != null and (not fp.is_sea) and fp.controller_id == army.nation_id:
						dest_id = fp.id
						break
			if dest_id > 0:
				army.province_id = dest_id
			else:
				world.armies.erase(key)

	# Relocate any displaced air wings whose base province is no longer controlled by their nation.
	for key: Variant in world.air_wings.keys().duplicate():
		var wing: AirWingData = world.air_wings[key] as AirWingData
		if wing == null:
			continue
		var bp: ProvinceData = world.get_province(wing.base_province_id)
		if bp == null or bp.is_sea or bp.controller_id != wing.nation_id:
			var w_dest: int = TurnEngine._find_air_wing_fallback_base(world, wing.nation_id)
			if w_dest > 0:
				wing.base_province_id = w_dest
				wing.target_province_id = -1
			else:
				world.air_wings.erase(key)

	# Update diplomatic record with truce, reparations, or vassalization.
	var rec: Dictionary = get_relation_record(world, victor_id, loser_id)
	rec["status"] = STATUS_VASSAL if demand_vassalize else STATUS_TRUCE
	rec["truce_until_turn"] = world.turn_number + TRUCE_DURATION
	rec["war_start_turn"] = 0
	rec["battles_won"] = {}
	if demand_vassalize:
		rec["overlord_id"] = victor_id
	if demand_reparations:
		rec["reparations"] = {
			"payer_id": loser_id,
			"receiver_id": victor_id,
			"rate": REPARATIONS_RATE,
			"until_turn": world.turn_number + REPARATIONS_DURATION,
		}

	world.peace_treaties_signed += 1
	for ap_id: int in valid_annex:
		world.record_province_capture(ap_id, loser_id, victor_id, "treaty")
	world.record_chronicle_event({
		"type": "peace",
		"attacker_id": victor_id,
		"defender_id": loser_id,
		"victor_id": victor_id,
		"annexed_count": valid_annex.size(),
		"vassalized": demand_vassalize,
		"reparations": demand_reparations,
		"losses": 0,
	})
	SupplyEngine.recompute_all_supply(world)
	TurnEngine.compute_economy_preview(world)
	return {
		"ok": true,
		"annexed_count": valid_annex.size(),
		"reparations": demand_reparations,
		"vassalized": demand_vassalize,
		"truce_until": int(rec["truce_until_turn"]),
	}


static func get_net_reparations(world: WorldState, nation_id: String, gross_tax_by_nation: Dictionary) -> int:
	var net: int = 0
	for key_v: Variant in world.diplomacy.keys():
		var rec: Dictionary = world.diplomacy[key_v] as Dictionary
		var raw_rep: Variant = rec.get("reparations", {})
		if not (raw_rep is Dictionary):
			continue
		var rep: Dictionary = raw_rep as Dictionary
		if rep.is_empty():
			continue
		var until_turn: int = int(rep.get("until_turn", 0))
		if until_turn <= world.turn_number:
			continue
		var payer: String = String(rep.get("payer_id", ""))
		var receiver: String = String(rep.get("receiver_id", ""))
		var rate: float = float(rep.get("rate", REPARATIONS_RATE))
		var payer_tax: int = int(gross_tax_by_nation.get(payer, 0))
		var amount: int = int(round(float(payer_tax) * rate))
		if payer == nation_id:
			net -= amount
		elif receiver == nation_id:
			net += amount
	return net


static func process_turn_diplomacy(world: WorldState) -> void:
	for key_v: Variant in world.diplomacy.keys():
		var rec: Dictionary = world.diplomacy[key_v] as Dictionary
		if String(rec.get("status", STATUS_NEUTRAL)) == STATUS_TRUCE:
			if world.turn_number >= int(rec.get("truce_until_turn", 0)):
				rec["status"] = STATUS_NEUTRAL
				rec["truce_until_turn"] = 0
		var raw_rep: Variant = rec.get("reparations", {})
		if raw_rep is Dictionary:
			var rep: Dictionary = raw_rep as Dictionary
			if not rep.is_empty() and world.turn_number >= int(rep.get("until_turn", 0)):
				rec["reparations"] = {}

		# Diplomatic Corps policy passive relations boost.
		var parts: PackedStringArray = String(key_v).split("|")
		if parts.size() == 2 and String(rec.get("status", STATUS_NEUTRAL)) != STATUS_AT_WAR:
			var na: NationData = world.get_nation(parts[0])
			var nb: NationData = world.get_nation(parts[1])
			var ma: float = float(PolicyEngine.get_nation_policy_modifiers(world, na).get("relations_per_turn", 0.0))
			var mb: float = float(PolicyEngine.get_nation_policy_modifiers(world, nb).get("relations_per_turn", 0.0))
			if ma > 0.0 or mb > 0.0:
				rec["relations"] = clampi(int(rec.get("relations", 0)) + int(round(ma + mb)), -100, 100)

	# Prune stale peace offers whose sender is no longer at war with the player.
	var p_idx: int = world.pending_peace_offers.size() - 1
	while p_idx >= 0:
		var offer: Dictionary = world.pending_peace_offers[p_idx]
		var sender: String = String(offer.get("nation_id", ""))
		if world.player_nation_id == "" or (not is_at_war(world, world.player_nation_id, sender)):
			world.pending_peace_offers.remove_at(p_idx)
		p_idx -= 1
