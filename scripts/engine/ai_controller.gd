class_name AIController
extends RefCounted
## Multi-Layer Strategic AI (pure RefCounted, deterministic, zero invalid moves/cheats).
## Runs 4 passes per living AI nation right before order resolution:
##   1. Grand Strategy & Diplomacy (coalitions, opportunistic wars, peace treaties)
##   2. Economy, Tech & Policy AI (ideology-matched techs, crisis policies, buildings, recruiting)
##   3. Frontline & Encirclement Planner (border balance, VP/cutoff scoring, no suicidal attacks)
##   4. Naval & Air AI (ground support, air superiority, coastal blockades, amphibious strikes)

const DIFFICULTY_PROFILES: Dictionary = {
	"casual": {
		"aggression": 0.45,
		"min_attack_ratio": 1.30,
		"econ_discount": 0.0,
		"max_orders": 3,
		"max_recruits": 1,
		"max_builds": 1,
	},
	"balanced": {
		"aggression": 0.72,
		"min_attack_ratio": 1.08,
		"econ_discount": 0.08,
		"max_orders": 6,
		"max_recruits": 2,
		"max_builds": 1,
	},
	"grandmaster": {
		"aggression": 0.92,
		"min_attack_ratio": 0.98,
		"econ_discount": 0.16,
		"max_orders": 10,
		"max_recruits": 3,
		"max_builds": 2,
	},
}


static func get_profile(difficulty: String) -> Dictionary:
	var key: String = difficulty.strip_edges().to_lower()
	if DIFFICULTY_PROFILES.has(key):
		return DIFFICULTY_PROFILES[key] as Dictionary
	return DIFFICULTY_PROFILES["balanced"] as Dictionary


static func run_ai_turn(world: WorldState) -> void:
	if world == null or (not world.ai_enabled):
		return
	var profile: Dictionary = get_profile(world.ai_difficulty)

	for nat_id: String in world.ordered_nation_ids:
		if nat_id == world.player_nation_id:
			continue
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		var controlled: Array[ProvinceData] = world.get_controlled_provinces(nat_id)
		if controlled.is_empty():
			continue

		# Pass 1: Grand Strategy & Diplomacy.
		_pass_diplomacy(world, nat, controlled, profile)

		# Pass 2: Economy, Tech & Policy AI.
		_pass_economy_tech_policy(world, nat, controlled, profile)

		# Pass 3: Frontline & Encirclement Planner.
		var planned_attacks: Array[int] = _pass_frontline_and_encirclement(world, nat, controlled, profile)

		# Pass 4: Naval & Air AI.
		_pass_naval_and_air(world, nat, controlled, planned_attacks, profile)


## --- Pass 1: Grand Strategy & Diplomacy ---

static func _pass_diplomacy(
	world: WorldState,
	nat: NationData,
	controlled: Array[ProvinceData],
	profile: Dictionary
) -> void:
	var my_power: float = _estimate_nation_power(world, nat.id)

	# 1A. Handle active wars: negotiate peace when War Score is decisive or exhaustion is high.
	for enemy_id: String in DiplomacyEngine.get_enemies(world, nat.id):
		var ws: int = DiplomacyEngine.calculate_war_score(world, nat.id, enemy_id)
		var enemy_nat: NationData = world.get_nation(enemy_id)
		var enemy_exh: float = enemy_nat.war_exhaustion if enemy_nat != null else 0.0

		var wants_peace: bool = (ws >= 50) or (ws <= -50) or (nat.war_exhaustion >= 0.70) or (enemy_exh >= 0.75)
		if not wants_peace:
			continue

		if enemy_id == world.player_nation_id:
			_queue_peace_offer_for_player(world, nat.id, ws)
			continue

		# AI vs AI peace treaty.
		var victor_id: String = nat.id if ws >= 0 else enemy_id
		var loser_id: String = enemy_id if ws >= 0 else nat.id
		var budget: int = maxi(0, absi(ws))
		var annex: PackedInt32Array = PackedInt32Array()
		var spent: int = 0

		# Prioritize annexing already-occupied enemy provinces within War Score budget.
		var occ_list: Array[ProvinceData] = []
		for prov: ProvinceData in world.get_nation_provinces(loser_id):
			if prov.controller_id == victor_id:
				occ_list.append(prov)
		occ_list.sort_custom(func(a: ProvinceData, b: ProvinceData) -> bool:
			var va: int = 1 if a.is_vp else 0
			var vb: int = 1 if b.is_vp else 0
			if va != vb:
				return va > vb
			return a.id < b.id
		)
		for prov: ProvinceData in occ_list:
			var cost: int = DiplomacyEngine.get_province_war_score_cost(world, prov.id)
			if spent + cost <= budget:
				annex.append(prov.id)
				spent += cost

		var demand_reps: bool = (budget - spent) >= DiplomacyEngine.REPARATIONS_WS_COST and budget >= 35
		DiplomacyEngine.execute_peace_treaty(world, victor_id, loser_id, annex, demand_reps, false)

	# 1B. Seek coalition alliances against runaway threats.
	var runaway_id: String = _find_runaway_threat(world, nat.id, my_power)
	if runaway_id != "":
		for other_id: String in world.ordered_nation_ids:
			if other_id == nat.id or other_id == runaway_id or other_id == world.player_nation_id:
				continue
			if DiplomacyEngine.is_at_war(world, nat.id, other_id):
				continue
			var st: String = DiplomacyEngine.get_status(world, nat.id, other_id)
			if st == DiplomacyEngine.STATUS_ALLIED or st == DiplomacyEngine.STATUS_VASSAL:
				continue
			var rel: int = int(DiplomacyEngine.get_relation_record(world, nat.id, other_id).get("relations", 0))
			if rel < 40 and nat.treasury >= 60:
				DiplomacyEngine.improve_relations(world, nat.id, other_id)
			elif rel >= 40:
				DiplomacyEngine.propose_pact(world, nat.id, other_id, DiplomacyEngine.STATUS_ALLIED)
				break

	# 1C. Opportunistic war declaration when idle, strong, and not in truce.
	var current_enemies: PackedStringArray = DiplomacyEngine.get_enemies(world, nat.id)
	if current_enemies.is_empty() and nat.war_exhaustion < 0.35 and world.turn_number >= 2:
		var agg: float = float(profile.get("aggression", 0.72))
		var roll: float = _det_roll(world.turn_number, nat.id, "war_check")
		if roll <= agg * 0.45:
			var border_neighbors: Array[String] = _get_neighbor_nations(world, nat.id, controlled)
			for nb_id: String in border_neighbors:
				if nb_id == world.player_nation_id and world.turn_number < 4:
					continue
				var rec: Dictionary = DiplomacyEngine.get_relation_record(world, nat.id, nb_id)
				var st: String = String(rec.get("status", DiplomacyEngine.STATUS_NEUTRAL))
				if st == DiplomacyEngine.STATUS_ALLIED or st == DiplomacyEngine.STATUS_VASSAL:
					continue
				if st == DiplomacyEngine.STATUS_TRUCE and int(rec.get("truce_until_turn", 0)) > world.turn_number:
					continue
				var nb_power: float = _estimate_nation_power(world, nb_id)
				if my_power >= nb_power * 1.25:
					DiplomacyEngine.declare_war(world, nat.id, nb_id)
					break


static func _queue_peace_offer_for_player(world: WorldState, ai_id: String, ai_ws: int) -> void:
	for offer: Dictionary in world.pending_peace_offers:
		if String(offer.get("nation_id", "")) == ai_id:
			return
	world.pending_peace_offers.append({
		"nation_id": ai_id,
		"turn": world.turn_number,
		"ai_war_score": ai_ws,
		"player_war_score": -ai_ws,
	})


## --- Pass 2: Economy, Tech & Policy AI ---

static func _pass_economy_tech_policy(
	world: WorldState,
	nat: NationData,
	controlled: Array[ProvinceData],
	profile: Dictionary
) -> void:
	var at_war: bool = DiplomacyEngine.is_nation_at_war(world, nat.id)

	# 2A. Select tech matching ideology and war state.
	if nat.active_tech_id == "":
		var best_tech: String = ""
		var best_score: float = -1.0
		var norm_ideo: String = PolicyEngine.normalize_ideology(nat.ideology)
		for t_def: Dictionary in TechEngine.get_all_techs(world):
			var tid: String = String(t_def.get("id", ""))
			if TechEngine.get_tech_state(world, nat, tid) != "available":
				continue
			var branch: String = String(t_def.get("branch", ""))
			var score: float = 10.0 - float(int(t_def.get("tier", 1)))
			if at_war and branch == "military":
				score += 8.0
			elif at_war and branch == "aviation":
				score += 5.0
			elif (not at_war) and branch == "industrial":
				score += 8.0
			elif norm_ideo == "autocracy" and branch == "military":
				score += 4.0
			elif norm_ideo == "coalition" and branch == "naval":
				score += 4.0
			if score > best_score:
				best_score = score
				best_tech = tid
		if best_tech != "":
			TechEngine.start_research(world, nat.id, best_tech)

	# 2B. Activate policies cleanly when conditions trigger.
	if nat.war_exhaustion >= 0.30 and bool(PolicyEngine.can_activate_policy(world, nat.id, "propaganda_campaign")["ok"]):
		PolicyEngine.activate_policy(world, nat.id, "propaganda_campaign")
	elif nat.stability < 0.55 and bool(PolicyEngine.can_activate_policy(world, nat.id, "war_tax_relief")["ok"]):
		PolicyEngine.activate_policy(world, nat.id, "war_tax_relief")
	elif at_war and _has_high_unrest_occupied(controlled) and bool(PolicyEngine.can_activate_policy(world, nat.id, "martial_law")["ok"]):
		PolicyEngine.activate_policy(world, nat.id, "martial_law")
	elif at_war and nat.manpower < 12000 and bool(PolicyEngine.can_activate_policy(world, nat.id, "mass_conscription")["ok"]):
		PolicyEngine.activate_policy(world, nat.id, "mass_conscription")
	elif (not at_war) and nat.treasury >= 240 and bool(PolicyEngine.can_activate_policy(world, nat.id, "industrial_mobilization")["ok"]):
		PolicyEngine.activate_policy(world, nat.id, "industrial_mobilization")

	# 2C. Buildings: Industry in safe interior during peace; Forts on threatened borders during/near war.
	var discount: float = float(profile.get("econ_discount", 0.0))
	var max_builds: int = int(profile.get("max_builds", 1))
	var builds_done: int = 0
	for _b: int in range(max_builds):
		var target_prov: ProvinceData = null
		var build_type: String = "industry"
		if at_war:
			build_type = "fort"
			target_prov = _pick_border_build_target(world, nat.id, controlled, "fort")
		else:
			target_prov = _pick_safe_interior_province(world, nat.id, controlled, "industry")
			if target_prov == null:
				build_type = "fort"
				target_prov = _pick_border_build_target(world, nat.id, controlled, "fort")
		if target_prov == null:
			break
		var raw_cost: int = world.get_building_cost(build_type, target_prov.get_building_level(build_type))
		var eff_cost: int = int(round(float(raw_cost) * (1.0 - discount)))
		if nat.treasury >= eff_cost + 25:
			var rebate: int = raw_cost - eff_cost
			if rebate > 0:
				nat.treasury += rebate
			var res: Dictionary = TurnEngine.construct_building(world, nat.id, target_prov.id, build_type, true)
			if bool(res.get("ok", false)):
				builds_done += 1
			elif rebate > 0:
				nat.treasury -= rebate
		else:
			break

	# 2D. Recruiting: reinforce threatened borders (or capital fallback).
	var max_recruits: int = int(profile.get("max_recruits", 2))
	var recruit_prov: ProvinceData = _pick_border_recruit_target(world, nat.id, controlled)
	if recruit_prov == null:
		recruit_prov = world.get_province(nat.capital_id)
	if recruit_prov != null and recruit_prov.controller_id == nat.id:
		for r_idx: int in range(max_recruits):
			var u_type: String = "infantry"
			if r_idx == 1 and nat.treasury >= 130:
				u_type = "artillery" if at_war else "armor"
			var def: Dictionary = world.unit_defs.get(u_type, {}) as Dictionary
			if def.is_empty():
				break
			var cost_t: int = int(def.get("cost_treasury", 45))
			var cost_m: int = int(def.get("cost_manpower", 1500))
			var eff_t: int = int(round(float(cost_t) * (1.0 - discount)))
			if nat.treasury >= eff_t + 15 and nat.manpower >= cost_m:
				var rebate_t: int = cost_t - eff_t
				if rebate_t > 0:
					nat.treasury += rebate_t
				var r_res: Dictionary = TurnEngine.recruit_unit(world, nat.id, recruit_prov.id, u_type, true)
				if (not bool(r_res.get("ok", false))) and rebate_t > 0:
					nat.treasury -= rebate_t
			else:
				break


## --- Pass 3: Frontline & Encirclement Planner ---

static func _pass_frontline_and_encirclement(
	world: WorldState,
	nat: NationData,
	controlled: Array[ProvinceData],
	profile: Dictionary
) -> Array[int]:
	var planned_attacks: Array[int] = []
	var enemies: PackedStringArray = DiplomacyEngine.get_enemies(world, nat.id)
	var min_ratio: float = float(profile.get("min_attack_ratio", 1.08))
	var max_orders: int = int(profile.get("max_orders", 6))
	var orders_issued: int = 0

	var border_provs: Array[int] = _get_hostile_border_provinces(world, nat.id, controlled, enemies)

	# Collect this nation's armies.
	var my_armies: Array[ArmyData] = []
	for key: Variant in world.armies.keys():
		var a: ArmyData = world.armies[key] as ArmyData
		if a != null and a.nation_id == nat.id and a.get_total_strength() > 0:
			my_armies.append(a)
	my_armies.sort_custom(func(a: ArmyData, b: ArmyData) -> bool:
		return a.get_total_strength() > b.get_total_strength()
	)

	var claimed_targets: Dictionary = {}

	for army: ArmyData in my_armies:
		if orders_issued >= max_orders:
			break
		if world.get_order_for_unit(army.id) != null:
			continue

		var targets: PackedInt32Array = world.get_valid_move_targets_for_army(army.id)
		if targets.is_empty():
			continue

		var best_target: int = -1
		var best_score: float = -9999.0
		var is_attack_choice: bool = false

		for tid: int in targets:
			var t_prov: ProvinceData = world.get_province(tid)
			if t_prov == null or t_prov.is_sea:
				continue

			# Hostile attack evaluation.
			if t_prov.controller_id != nat.id and DiplomacyEngine.is_at_war(world, nat.id, t_prov.controller_id):
				var atk_pow: float = CombatResolver.compute_army_raw_attack(world, army) * (1.0 + CombatResolver.compute_armor_breakthrough(world, army))
				if army.out_of_supply:
					atk_pow *= (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY)
				var def_armies: Array[ArmyData] = world.get_armies_in_province(tid)
				var def_pow: float = 0.0
				var def_ent: int = 0
				var def_oos: bool = false
				for da: ArmyData in def_armies:
					if da.nation_id != nat.id:
						def_pow += CombatResolver.compute_army_raw_defense(world, da)
						def_ent = maxi(def_ent, da.entrenchment)
						def_oos = def_oos or da.out_of_supply

				var terr_mult: float = CombatResolver.get_terrain_defense_multiplier(t_prov.terrain)
				var fort_red: float = CombatResolver.compute_army_fort_reduction(world, army)
				var fort_mult: float = 1.0 + float(t_prov.fort_lvl) * 0.12 * (1.0 - fort_red) + float(def_ent) * 0.10
				if def_oos:
					fort_mult *= (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY)
				var eff_def: float = maxf(1.0, def_pow * terr_mult * fort_mult)
				var ratio: float = atk_pow / eff_def if def_pow > 0.0 else 9.0

				# Avoid suicidal assaults against entrenched mountain forts.
				if t_prov.terrain == "mountains" and t_prov.fort_lvl >= 2 and ratio < 1.35:
					continue
				if def_pow > 0.0 and ratio < min_ratio:
					continue

				var score: float = 20.0 + minf(ratio, 4.0) * 12.0
				if t_prov.is_vp:
					score += 24.0
				var e_nat: NationData = world.get_nation(t_prov.owner_id)
				if e_nat != null and e_nat.capital_id == tid:
					score += 40.0
				if def_pow <= 0.0:
					score += 28.0
				if def_oos:
					score += 18.0
				# Encirclement / chokepoint bonus: count friendly neighbors around target.
				var surround_cnt: int = _count_friendly_neighbors(world, nat.id, t_prov)
				if surround_cnt >= 2:
					score += float(surround_cnt) * 8.0
				# Prefer amphibious only if fleet supported.
				var src_p: ProvinceData = world.get_province(army.province_id)
				var is_amph: bool = src_p != null and (not src_p.neighbors.has(tid))
				if is_amph:
					if CombatResolver.has_friendly_fleet_support(world, nat.id, t_prov) and ratio >= 1.25:
						score += 4.0
					else:
						continue
				if claimed_targets.has(tid):
					score -= 10.0

				if score > best_score:
					best_score = score
					best_target = tid
					is_attack_choice = true
			# Friendly redeployment: move interior idle armies toward hostile borders.
			elif (not border_provs.has(army.province_id)) and t_prov.controller_id == nat.id and (not border_provs.is_empty()):
				var cur_dist: int = _min_dist_to_any(world, army.province_id, border_provs)
				var next_dist: int = _min_dist_to_any(world, tid, border_provs)
				if next_dist < cur_dist:
					var move_score: float = 8.0 - float(next_dist)
					if move_score > best_score:
						best_score = move_score
						best_target = tid
						is_attack_choice = false

		if best_target > 0:
			var ord: OrderData = OrderData.new()
			ord.nation_id = nat.id
			ord.unit_id = army.id
			ord.order_type = OrderData.TYPE_MOVE_ARMY
			ord.to_province_id = best_target
			if world.queue_order(ord):
				orders_issued += 1
				claimed_targets[best_target] = true
				if is_attack_choice and (not planned_attacks.has(best_target)):
					planned_attacks.append(best_target)

	return planned_attacks


## --- Pass 4: Naval & Air AI ---

static func _pass_naval_and_air(
	world: WorldState,
	nat: NationData,
	controlled: Array[ProvinceData],
	planned_attacks: Array[int],
	_profile: Dictionary
) -> void:
	var enemies: PackedStringArray = DiplomacyEngine.get_enemies(world, nat.id)
	var air_range: int = world.get_nation_air_range(nat.id)

	# 4A. Air Wings: ground support on planned attacks, else air superiority on active fronts.
	for key: Variant in world.air_wings.keys():
		var wing: AirWingData = world.air_wings[key] as AirWingData
		if wing == null or wing.nation_id != nat.id or wing.aircraft <= 0:
			continue
		if world.get_order_for_unit(wing.id) != null:
			continue
		var reachable: PackedInt32Array = world.get_provinces_within_hops(wing.base_province_id, air_range, false)
		if reachable.is_empty():
			continue

		var target_id: int = -1
		var mission: String = AirWingData.MISSION_GROUND_SUPPORT
		for p_id: int in planned_attacks:
			if reachable.has(p_id):
				target_id = p_id
				mission = AirWingData.MISSION_GROUND_SUPPORT
				break
		if target_id == -1 and (not enemies.is_empty()):
			for r_id: int in reachable:
				var rp: ProvinceData = world.get_province(r_id)
				if rp != null and (not rp.is_sea) and enemies.has(rp.controller_id):
					target_id = r_id
					mission = AirWingData.MISSION_AIR_SUPERIORITY
					break
		if target_id > 0:
			var a_ord: OrderData = OrderData.new()
			a_ord.nation_id = nat.id
			a_ord.unit_id = wing.id
			a_ord.order_type = OrderData.TYPE_AIR_MISSION
			a_ord.to_province_id = target_id
			a_ord.mission = mission
			world.queue_order(a_ord)

	# 4B. Fleets: blockade hostile coasts where friendly ships >= hostile ships.
	if enemies.is_empty():
		return
	for key: Variant in world.fleets.keys():
		var fleet: FleetData = world.fleets[key] as FleetData
		if fleet == null or fleet.nation_id != nat.id or fleet.ships <= 0:
			continue
		if world.get_order_for_unit(fleet.id) != null:
			continue
		var s_targets: PackedInt32Array = world.get_valid_move_targets_for_fleet(fleet.id)
		var best_sea: int = -1
		var best_s_score: int = 0
		for sid: int in s_targets:
			var sea: ProvinceData = world.get_province(sid)
			if sea == null or (not sea.is_sea):
				continue
			var enemy_ships: int = 0
			for other: FleetData in world.get_fleets_in_sea_zone(sid):
				if enemies.has(other.nation_id):
					enemy_ships += other.ships
			if enemy_ships > fleet.ships:
				continue
			var hostile_coasts: int = 0
			for n_id: int in sea.neighbors:
				var coast: ProvinceData = world.get_province(n_id)
				if coast != null and (not coast.is_sea) and enemies.has(coast.controller_id):
					hostile_coasts += 1
			if hostile_coasts > best_s_score:
				best_s_score = hostile_coasts
				best_sea = sid
		if best_sea > 0:
			var f_ord: OrderData = OrderData.new()
			f_ord.nation_id = nat.id
			f_ord.unit_id = fleet.id
			f_ord.order_type = OrderData.TYPE_MOVE_FLEET
			f_ord.to_province_id = best_sea
			world.queue_order(f_ord)


## --- Helpers ---

static func _estimate_nation_power(world: WorldState, nation_id: String) -> float:
	var prov_cnt: int = world.get_controlled_provinces(nation_id).size()
	var army_str: int = world.get_nation_total_army_strength(nation_id)
	return float(prov_cnt) * 600.0 + float(army_str)


static func _find_runaway_threat(world: WorldState, my_id: String, my_power: float) -> String:
	var best_id: String = ""
	var best_pow: float = 0.0
	for other_id: String in world.ordered_nation_ids:
		if other_id == my_id:
			continue
		var cnt: int = world.get_controlled_provinces(other_id).size()
		var pwr: float = _estimate_nation_power(world, other_id)
		if (cnt >= 26 or pwr > my_power * 1.9) and pwr > best_pow:
			best_pow = pwr
			best_id = other_id
	return best_id


static func _get_neighbor_nations(world: WorldState, nation_id: String, controlled: Array[ProvinceData]) -> Array[String]:
	var seen: Dictionary = {}
	var out: Array[String] = []
	for prov: ProvinceData in controlled:
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and nb.controller_id != "" and nb.controller_id != nation_id:
				if not seen.has(nb.controller_id):
					seen[nb.controller_id] = true
					out.append(nb.controller_id)
	return out


static func _get_hostile_border_provinces(
	world: WorldState,
	nation_id: String,
	controlled: Array[ProvinceData],
	enemies: PackedStringArray
) -> Array[int]:
	var out: Array[int] = []
	for prov: ProvinceData in controlled:
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and nb.controller_id != nation_id:
				if enemies.is_empty() or enemies.has(nb.controller_id):
					out.append(prov.id)
					break
	return out


static func _count_friendly_neighbors(world: WorldState, nation_id: String, prov: ProvinceData) -> int:
	var cnt: int = 0
	for n_id: int in prov.neighbors:
		var nb: ProvinceData = world.get_province(n_id)
		if nb != null and (not nb.is_sea) and nb.controller_id == nation_id:
			cnt += 1
	return cnt


static func _has_high_unrest_occupied(controlled: Array[ProvinceData]) -> bool:
	for prov: ProvinceData in controlled:
		if prov.is_occupied() and prov.unrest >= 0.55:
			return true
	return false


static func _pick_safe_interior_province(
	world: WorldState,
	nation_id: String,
	controlled: Array[ProvinceData],
	building_type: String
) -> ProvinceData:
	for prov: ProvinceData in controlled:
		if prov.get_building_level(building_type) >= 5:
			continue
		var is_border: bool = false
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and nb.controller_id != nation_id:
				is_border = true
				break
		if not is_border:
			return prov
	return null


static func _pick_border_build_target(
	world: WorldState,
	nation_id: String,
	controlled: Array[ProvinceData],
	building_type: String
) -> ProvinceData:
	for prov: ProvinceData in controlled:
		if prov.get_building_level(building_type) >= 5:
			continue
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and DiplomacyEngine.is_at_war(world, nation_id, nb.controller_id):
				return prov
	return null


static func _pick_border_recruit_target(
	world: WorldState,
	nation_id: String,
	controlled: Array[ProvinceData]
) -> ProvinceData:
	for prov: ProvinceData in controlled:
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and DiplomacyEngine.is_at_war(world, nation_id, nb.controller_id):
				return prov
	for prov: ProvinceData in controlled:
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and nb.controller_id != nation_id:
				return prov
	return null


static func _min_dist_to_any(world: WorldState, start_id: int, goals: Array[int]) -> int:
	var start: ProvinceData = world.get_province(start_id)
	if start == null:
		return 99999
	var best: float = 1e12
	var sc: Vector2 = start.get_center()
	for gid: int in goals:
		var gp: ProvinceData = world.get_province(gid)
		if gp != null:
			best = minf(best, sc.distance_to(gp.get_center()))
	return int(round(best))


static func _det_roll(turn_num: int, nation_id: String, salt: String) -> float:
	var h: int = (turn_num * 2246822519 + nation_id.hash() + salt.hash()) & 0x7FFFFFFF
	return float(h % 1000) / 1000.0
