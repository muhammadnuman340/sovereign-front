class_name TurnEngine
extends RefCounted
## Deterministic 6-phase turn processor integrating Economy, Tech Tree, Ideology/Policies,
## Diplomacy War Gating & Reparations, Air/Naval/Land Combat, Unrest, and Branching Events.

const INDUSTRY_TAX_BONUS: int = 3
const MANPOWER_REGEN_PER_BASE: int = 120
const BANKRUPTCY_ATTRITION: float = 0.05
const REINFORCE_FRACTION: float = 0.20


static func compute_economy_preview(world: WorldState) -> void:
	if world == null:
		return
	var gross_tax_by_nation: Dictionary = {}
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		var tech_mods: Dictionary = TechEngine.get_nation_modifiers(world, nat)
		var pol_mods: Dictionary = PolicyEngine.get_nation_policy_modifiers(world, nat)
		var at_war: bool = DiplomacyEngine.is_nation_at_war(world, nat_id)

		var tax_bonus: float = float(tech_mods.get("tax_bonus", 0.0)) + float(pol_mods.get("tax_bonus", 0.0))
		if at_war:
			tax_bonus += float(tech_mods.get("wartime_tax_bonus", 0.0))
		var mp_bonus: float = float(tech_mods.get("manpower_regen_bonus", 0.0)) + float(pol_mods.get("manpower_regen_bonus", 0.0))
		var stability_mult: float = clampf(0.65 + nat.stability * 0.45 - nat.war_exhaustion * 0.35, 0.35, 1.25)

		var gross_tax: int = 0
		var mp_regen: int = 0
		for p_id: int in world.ordered_province_ids:
			var prov: ProvinceData = world.get_province(p_id)
			if prov == null or prov.is_sea or prov.controller_id != nat_id:
				continue
			var prov_tax: float = float(prov.base_tax + prov.industry_lvl * INDUSTRY_TAX_BONUS)
			if prov.is_occupied():
				prov_tax *= 0.65
			var block_pen: float = SupplyEngine.get_blockade_tax_penalty(world, prov, nat_id)
			if block_pen > 0.0:
				prov_tax *= (1.0 - block_pen)
			if prov.unrest >= 0.70:
				prov_tax *= 0.60
			elif prov.unrest >= 0.40:
				prov_tax *= 0.85
			gross_tax += int(round(prov_tax * stability_mult * maxf(0.25, 1.0 + tax_bonus)))

			var prov_mp: float = float(prov.base_manpower * MANPOWER_REGEN_PER_BASE)
			if prov.is_occupied():
				prov_mp *= 0.40
			mp_regen += int(round(prov_mp * stability_mult * maxf(0.25, 1.0 + mp_bonus)))

		gross_tax_by_nation[nat_id] = gross_tax
		var upkeep: int = _compute_nation_upkeep(world, nat, tech_mods, pol_mods)
		nat.last_gross_tax = gross_tax
		nat.last_upkeep = upkeep
		nat.last_net_treasury = gross_tax - upkeep
		nat.last_net_manpower = mp_regen
		TechEngine.compute_research_points(world, nat_id)

	# Apply active War Reparations transfers.
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat != null:
			var rep_net: int = DiplomacyEngine.get_net_reparations(world, nat_id, gross_tax_by_nation)
			nat.last_net_treasury += rep_net


static func _compute_nation_upkeep(
	world: WorldState,
	nat: NationData,
	tech_mods: Dictionary,
	pol_mods: Dictionary
) -> int:
	var nation_id: String = nat.id
	var land_upkeep: float = 0.0
	var naval_upkeep: float = 0.0
	var air_upkeep: float = 0.0

	var inf_up: int = _unit_int(world, "infantry", "upkeep", 3)
	var arm_up: int = _unit_int(world, "armor", "upkeep", 7)
	var art_up: int = _unit_int(world, "artillery", "upkeep", 5)
	var flt_up: int = _unit_int(world, "fleet", "upkeep", 9)
	var air_up: int = _unit_int(world, "air_wing", "upkeep", 8)

	var inf_spu: float = maxf(1.0, float(_unit_int(world, "infantry", "strength_per_unit", 1500)))
	var arm_spu: float = maxf(1.0, float(_unit_int(world, "armor", "strength_per_unit", 750)))
	var art_spu: float = maxf(1.0, float(_unit_int(world, "artillery", "strength_per_unit", 600)))
	var flt_spu: float = maxf(1.0, float(_unit_int(world, "fleet", "strength_per_unit", 5)))
	var air_spu: float = maxf(1.0, float(_unit_int(world, "air_wing", "strength_per_unit", 25)))

	for key: Variant in world.armies.keys():
		var a: ArmyData = world.armies[key] as ArmyData
		if a == null or a.nation_id != nation_id:
			continue
		land_upkeep += float(int(ceil(float(a.infantry) / inf_spu)) * inf_up)
		land_upkeep += float(int(ceil(float(a.armor) / arm_spu)) * arm_up)
		land_upkeep += float(int(ceil(float(a.artillery) / art_spu)) * art_up)

	for key: Variant in world.fleets.keys():
		var f: FleetData = world.fleets[key] as FleetData
		if f == null or f.nation_id != nation_id:
			continue
		naval_upkeep += float(int(ceil(float(f.ships) / flt_spu)) * flt_up)

	for key: Variant in world.air_wings.keys():
		var w: AirWingData = world.air_wings[key] as AirWingData
		if w == null or w.nation_id != nation_id:
			continue
		air_upkeep += float(int(ceil(float(w.aircraft) / air_spu)) * air_up)

	var total_disc: float = clampf(float(tech_mods.get("upkeep_discount", 0.0)) + float(pol_mods.get("upkeep_discount", 0.0)), 0.0, 0.50)
	var fleet_disc: float = clampf(total_disc + float(tech_mods.get("fleet_upkeep_discount", 0.0)), 0.0, 0.60)
	var final_upkeep: float = (land_upkeep + air_upkeep) * (1.0 - total_disc) + naval_upkeep * (1.0 - fleet_disc)
	return int(round(final_upkeep))


static func recruit_unit(
	world: WorldState,
	nation_id: String,
	province_id: int,
	unit_type: String,
	defer_recompute: bool = false
) -> Dictionary:
	var nat: NationData = world.get_nation(nation_id)
	var prov: ProvinceData = world.get_province(province_id)
	if nat == null or prov == null or prov.is_sea:
		return {"ok": false, "reason": "Invalid nation or province."}
	if prov.controller_id != nation_id:
		return {"ok": false, "reason": "Must control this province."}
	if not world.unit_defs.has(unit_type):
		return {"ok": false, "reason": "Unknown unit type."}

	var def: Dictionary = world.unit_defs[unit_type] as Dictionary
	var cost_t: int = int(def.get("cost_treasury", 50))
	var cost_m: int = int(def.get("cost_manpower", 1000))
	var spu: int = int(def.get("strength_per_unit", 1000))

	if nat.treasury < cost_t:
		return {"ok": false, "reason": "Insufficient treasury."}
	if nat.manpower < cost_m:
		return {"ok": false, "reason": "Insufficient manpower."}

	if unit_type == "fleet":
		if not prov.is_coastal or prov.port_lvl < 1:
			return {"ok": false, "reason": "Requires coastal Port (Lvl 1+)."}
		if prov.adjacent_sea_zones.is_empty():
			return {"ok": false, "reason": "No adjacent sea zone."}
		var sea_id: int = prov.adjacent_sea_zones[0]
		var fleet: FleetData = world.get_nation_fleet_in_sea_zone(nation_id, sea_id)
		if fleet == null:
			fleet = FleetData.new()
			fleet.id = world.allocate_uid("flt")
			fleet.nation_id = nation_id
			fleet.sea_zone_id = sea_id
			world.fleets[fleet.id] = fleet
		fleet.add_ships(spu)
	elif unit_type == "air_wing":
		if prov.airbase_lvl < 1:
			return {"ok": false, "reason": "Requires Airbase (Lvl 1+)."}
		var wing: AirWingData = world.get_nation_air_wing_in_province(nation_id, province_id)
		if wing == null:
			wing = AirWingData.new()
			wing.id = world.allocate_uid("air")
			wing.nation_id = nation_id
			wing.base_province_id = province_id
			world.air_wings[wing.id] = wing
		wing.add_aircraft(spu)
	else:
		var army: ArmyData = world.get_nation_army_in_province(nation_id, province_id)
		if army == null:
			army = ArmyData.new()
			army.id = world.allocate_uid("arm")
			army.nation_id = nation_id
			army.province_id = province_id
			world.armies[army.id] = army
		army.add_regiment(unit_type, spu)

	nat.treasury -= cost_t
	nat.manpower -= cost_m
	if not defer_recompute:
		SupplyEngine.recompute_all_supply(world)
		compute_economy_preview(world)
	return {"ok": true, "reason": ""}


static func construct_building(
	world: WorldState,
	nation_id: String,
	province_id: int,
	building_type: String,
	defer_recompute: bool = false
) -> Dictionary:
	var nat: NationData = world.get_nation(nation_id)
	var prov: ProvinceData = world.get_province(province_id)
	if nat == null or prov == null or prov.is_sea:
		return {"ok": false, "reason": "Invalid nation or province."}
	if prov.controller_id != nation_id:
		return {"ok": false, "reason": "Must control this province."}
	if building_type == "port" and (not prov.is_coastal):
		return {"ok": false, "reason": "Ports require a coastal province."}
	var curr_lvl: int = prov.get_building_level(building_type)
	if curr_lvl >= 5:
		return {"ok": false, "reason": "Already max level (5)."}
	var cost: int = world.get_building_cost(building_type, curr_lvl)
	if nat.treasury < cost:
		return {"ok": false, "reason": "Insufficient treasury."}

	nat.treasury -= cost
	prov.set_building_level(building_type, curr_lvl + 1)
	if not defer_recompute:
		SupplyEngine.recompute_all_supply(world)
		compute_economy_preview(world)
	return {"ok": true, "reason": "", "new_level": curr_lvl + 1}


static func execute_turn(world: WorldState) -> Array[Dictionary]:
	var reports: Array[Dictionary] = []
	if world == null:
		return reports

	for key: Variant in world.armies.keys():
		var a: ArmyData = world.armies[key] as ArmyData
		if a != null:
			a.moved_this_turn = false
	for key: Variant in world.fleets.keys():
		var f: FleetData = world.fleets[key] as FleetData
		if f != null:
			f.moved_this_turn = false

	# Phase 1: Economy, Upkeep, Reparations & Research progression.
	compute_economy_preview(world)
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		nat.treasury = clampi(nat.treasury + nat.last_net_treasury, -50000, 9999999)
		nat.manpower = maxi(0, nat.manpower + nat.last_net_manpower)
		if nat.treasury < 0:
			_apply_bankruptcy_attrition(world, nat_id)

	TechEngine.process_turn_research(world)

	# Phase 1.5: Multi-layer Strategic AI (never controls player_nation_id).
	if world.ai_enabled:
		AIController.run_ai_turn(world)
		SupplyEngine.recompute_all_supply(world)

	# Phase 2: Air Missions.
	var air_support_map: Dictionary = _resolve_air_missions(world, reports)

	# Phase 3, 4 & 5: Movement, Amphibious Assaults, Combat Resolution & Occupation.
	var orders_to_run: Array[OrderData] = world.pending_orders.duplicate()
	world.pending_orders.clear()

	for ord: OrderData in orders_to_run:
		if ord.order_type == OrderData.TYPE_MOVE_FLEET:
			_execute_fleet_order(world, ord, reports)

	for ord: OrderData in orders_to_run:
		if ord.order_type == OrderData.TYPE_MOVE_ARMY or ord.order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT:
			_execute_army_order(world, ord, air_support_map, reports)

	SupplyEngine.recompute_all_supply(world)

	# Phase 6: Supply attrition, Entrenchment, Reinforcement, Cleanup, Policies/Unrest, Diplomacy & Events.
	for key: Variant in world.armies.keys().duplicate():
		if not world.armies.has(key):
			continue
		var army: ArmyData = world.armies[key] as ArmyData
		if army == null:
			continue
		if army.out_of_supply:
			var attr_loss: int = maxi(1, int(round(float(army.get_total_strength()) * SupplyEngine.OUT_OF_SUPPLY_ATTRITION)))
			army.apply_losses(attr_loss)
			army.entrenchment = maxi(0, army.entrenchment - 1)
			if army.get_total_strength() <= 0:
				world.armies.erase(key)
				continue
		else:
			if not army.moved_this_turn:
				army.entrenchment = mini(3, army.entrenchment + 1)
			_reinforce_army(world, army)

	_cleanup_eliminated_and_orphans(world)
	PolicyEngine.process_turn_policies_and_unrest(world)

	world.turn_number += 1
	world.month += 1
	if world.month > 12:
		world.month = 1
		world.year += 1

	DiplomacyEngine.process_turn_diplomacy(world)
	_evaluate_campaign_outcome(world)
	if world.player_nation_id != "" and world.campaign_outcome == "":
		EventEngine.evaluate_triggers_for_nation(world, world.player_nation_id)

	world.total_battles_fought += reports.size()
	world.battle_reports = reports
	compute_economy_preview(world)
	FogEngine.compute_visibility(world, world.player_nation_id)
	world.record_history_snapshot()
	return reports


static func _evaluate_campaign_outcome(world: WorldState) -> void:
	if world == null or world.player_nation_id == "" or world.campaign_outcome != "":
		return
	var p_id: String = world.player_nation_id
	var total_land: int = 0
	var player_owned: int = 0
	var player_ctrl: int = 0
	var friendly_ctrl: int = 0
	for prov_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(prov_id)
		if prov == null or prov.is_sea:
			continue
		total_land += 1
		if prov.owner_id == p_id:
			player_owned += 1
		if prov.controller_id == p_id:
			player_ctrl += 1
			friendly_ctrl += 1
		elif prov.controller_id != "":
			var st: String = DiplomacyEngine.get_status(world, p_id, prov.controller_id)
			if st == DiplomacyEngine.STATUS_ALLIED or st == DiplomacyEngine.STATUS_VASSAL:
				friendly_ctrl += 1
	if player_owned == 0 and player_ctrl == 0:
		world.campaign_outcome = "defeat"
	elif total_land > 0 and friendly_ctrl == total_land:
		world.campaign_outcome = "victory"


static func _cleanup_eliminated_and_orphans(world: WorldState) -> void:
	var owned_cnt: Dictionary = {}
	var ctrl_cnt: Dictionary = {}
	for nat_id: String in world.ordered_nation_ids:
		owned_cnt[nat_id] = 0
		ctrl_cnt[nat_id] = 0

	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		if owned_cnt.has(prov.owner_id):
			owned_cnt[prov.owner_id] = int(owned_cnt[prov.owner_id]) + 1
		if ctrl_cnt.has(prov.controller_id):
			ctrl_cnt[prov.controller_id] = int(ctrl_cnt[prov.controller_id]) + 1

	var eliminated: Dictionary = {}
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		if is_nan(nat.stability) or is_inf(nat.stability):
			nat.stability = 0.5
		if is_nan(nat.war_exhaustion) or is_inf(nat.war_exhaustion):
			nat.war_exhaustion = 0.0
		if is_nan(nat.tech_progress) or is_inf(nat.tech_progress):
			nat.tech_progress = 0.0
		if is_nan(nat.research_points_per_turn) or is_inf(nat.research_points_per_turn):
			nat.research_points_per_turn = 10.0
		nat.stability = clampf(nat.stability, 0.0, 1.0)
		nat.war_exhaustion = clampf(nat.war_exhaustion, 0.0, 1.0)
		nat.treasury = clampi(nat.treasury, -50000, 9999999)
		nat.manpower = maxi(0, nat.manpower)

		if int(owned_cnt.get(nat_id, 0)) == 0 and int(ctrl_cnt.get(nat_id, 0)) == 0:
			eliminated[nat_id] = true
			nat.capital_id = -1

	if not eliminated.is_empty():
		var k_i: int = world.pending_orders.size() - 1
		while k_i >= 0:
			if eliminated.has(world.pending_orders[k_i].nation_id):
				world.pending_orders.remove_at(k_i)
			k_i -= 1
		var po_i: int = world.pending_peace_offers.size() - 1
		while po_i >= 0:
			if eliminated.has(String(world.pending_peace_offers[po_i].get("nation_id", ""))):
				world.pending_peace_offers.remove_at(po_i)
			po_i -= 1
		for dk: Variant in world.diplomacy.keys():
			var parts: PackedStringArray = String(dk).split("|")
			if parts.size() == 2 and (eliminated.has(parts[0]) or eliminated.has(parts[1])):
				var rec: Dictionary = world.diplomacy[dk] as Dictionary
				if String(rec.get("status", "")) == DiplomacyEngine.STATUS_AT_WAR:
					rec["status"] = DiplomacyEngine.STATUS_NEUTRAL
					rec["war_start_turn"] = 0
					rec["battles_won"] = {}
				rec["reparations"] = {}

	# Erase orphaned or dead-nation armies.
	for key: Variant in world.armies.keys().duplicate():
		var army: ArmyData = world.armies[key] as ArmyData
		if army == null or army.get_total_strength() <= 0 or eliminated.has(army.nation_id) or (not world.nations.has(army.nation_id)):
			world.armies.erase(key)
			continue
		var ap: ProvinceData = world.get_province(army.province_id)
		if ap == null or ap.is_sea:
			world.armies.erase(key)

	# Erase orphaned or dead-nation fleets.
	for key: Variant in world.fleets.keys().duplicate():
		var fleet: FleetData = world.fleets[key] as FleetData
		if fleet == null or fleet.ships <= 0 or eliminated.has(fleet.nation_id) or (not world.nations.has(fleet.nation_id)):
			world.fleets.erase(key)
			continue
		var fp: ProvinceData = world.get_province(fleet.sea_zone_id)
		if fp == null or (not fp.is_sea):
			world.fleets.erase(key)

	# Erase or relocate orphaned/displaced air wings.
	for key: Variant in world.air_wings.keys().duplicate():
		var wing: AirWingData = world.air_wings[key] as AirWingData
		if wing == null or wing.aircraft <= 0 or eliminated.has(wing.nation_id) or (not world.nations.has(wing.nation_id)):
			world.air_wings.erase(key)
			continue
		var bp: ProvinceData = world.get_province(wing.base_province_id)
		if bp == null or bp.is_sea or bp.controller_id != wing.nation_id:
			var relocated: int = _find_air_wing_fallback_base(world, wing.nation_id)
			if relocated > 0:
				wing.base_province_id = relocated
				wing.target_province_id = -1
			else:
				world.air_wings.erase(key)


static func _find_air_wing_fallback_base(world: WorldState, nation_id: String) -> int:
	var fallback_ctrl: int = -1
	var nat: NationData = world.get_nation(nation_id)
	if nat != null and nat.capital_id > 0:
		var cap: ProvinceData = world.get_province(nat.capital_id)
		if cap != null and (not cap.is_sea) and cap.controller_id == nation_id:
			if cap.airbase_lvl >= 1:
				return cap.id
			fallback_ctrl = cap.id
	for p_id: int in world.ordered_province_ids:
		var p: ProvinceData = world.get_province(p_id)
		if p != null and (not p.is_sea) and p.controller_id == nation_id:
			if p.airbase_lvl >= 1:
				return p.id
			if fallback_ctrl == -1:
				fallback_ctrl = p.id
	return fallback_ctrl


static func _resolve_air_missions(world: WorldState, reports: Array[Dictionary]) -> Dictionary:
	for ord: OrderData in world.pending_orders:
		if ord.order_type != OrderData.TYPE_AIR_MISSION:
			continue
		if not world.air_wings.has(ord.unit_id):
			continue
		var wing: AirWingData = world.air_wings[ord.unit_id] as AirWingData
		if wing != null and wing.nation_id == ord.nation_id:
			wing.mission = ord.mission if ord.mission != "" else AirWingData.MISSION_GROUND_SUPPORT
			wing.target_province_id = ord.to_province_id

	var sup_by_prov: Dictionary = {}
	var gnd_by_prov: Dictionary = {}
	for key: Variant in world.air_wings.keys():
		var wing: AirWingData = world.air_wings[key] as AirWingData
		if wing == null or wing.aircraft <= 0 or wing.target_province_id <= 0:
			continue
		if wing.mission == AirWingData.MISSION_AIR_SUPERIORITY:
			if not sup_by_prov.has(wing.target_province_id):
				sup_by_prov[wing.target_province_id] = {}
			var sm: Dictionary = sup_by_prov[wing.target_province_id] as Dictionary
			sm[wing.nation_id] = int(sm.get(wing.nation_id, 0)) + wing.aircraft
		elif wing.mission == AirWingData.MISSION_GROUND_SUPPORT:
			if not gnd_by_prov.has(wing.target_province_id):
				gnd_by_prov[wing.target_province_id] = {}
			var gm: Dictionary = gnd_by_prov[wing.target_province_id] as Dictionary
			gm[wing.nation_id] = int(gm.get(wing.nation_id, 0)) + wing.aircraft

	for p_key: Variant in sup_by_prov.keys():
		var p_id: int = int(p_key)
		var sm: Dictionary = sup_by_prov[p_key] as Dictionary
		if sm.size() < 2:
			continue
		var nations_present: Array = sm.keys()
		var n_a: String = String(nations_present[0])
		var n_b: String = String(nations_present[1])
		var a_cnt: float = float(sm[n_a]) * (1.0 + float(TechEngine.get_nation_modifiers(world, world.get_nation(n_a)).get("air_superiority_bonus", 0.0)))
		var b_cnt: float = float(sm[n_b]) * (1.0 + float(TechEngine.get_nation_modifiers(world, world.get_nation(n_b)).get("air_superiority_bonus", 0.0)))
		var loss_a: int = maxi(1, int(round(b_cnt * 0.12)))
		var loss_b: int = maxi(1, int(round(a_cnt * 0.12)))
		_apply_air_losses(world, n_a, p_id, loss_a)
		_apply_air_losses(world, n_b, p_id, loss_b)
		var prov: ProvinceData = world.get_province(p_id)
		reports.append({
			"domain": "air",
			"province_id": p_id,
			"province_name": prov.name if prov != null else "#%d" % p_id,
			"attacker_id": n_a,
			"defender_id": n_b,
			"attacker_won": a_cnt >= b_cnt,
			"captured": false,
			"defender_destroyed": false,
			"attacker_losses": loss_a,
			"defender_losses": loss_b,
			"effective_attack": a_cnt,
			"effective_defense": b_cnt,
			"modifiers": {"mission": AirWingData.MISSION_AIR_SUPERIORITY},
		})

	var bonus_out: Dictionary = {}
	for p_key: Variant in gnd_by_prov.keys():
		var gm: Dictionary = gnd_by_prov[p_key] as Dictionary
		var per_nat: Dictionary = {}
		for n_key: Variant in gm.keys():
			var nat_id: String = String(n_key)
			var count: int = int(gm[n_key])
			var dive_bonus: float = float(TechEngine.get_nation_modifiers(world, world.get_nation(nat_id)).get("ground_support_bonus", 0.0))
			var bonus: float = clampf(0.08 + float(count) * 0.004 + dive_bonus, 0.10, 0.40)
			per_nat[nat_id] = bonus
		bonus_out[int(p_key)] = per_nat
	return bonus_out


static func _apply_air_losses(world: WorldState, nation_id: String, target_id: int, losses: int) -> void:
	var rem: int = losses
	for key: Variant in world.air_wings.keys().duplicate():
		if rem <= 0:
			break
		var w: AirWingData = world.air_wings[key] as AirWingData
		if w != null and w.nation_id == nation_id and w.target_province_id == target_id:
			var applied: int = w.apply_losses(rem)
			rem -= applied
			if w.aircraft <= 0:
				world.air_wings.erase(key)


static func _execute_fleet_order(world: WorldState, ord: OrderData, reports: Array[Dictionary]) -> void:
	if not world.fleets.has(ord.unit_id):
		return
	var fleet: FleetData = world.fleets[ord.unit_id] as FleetData
	if fleet == null or fleet.ships <= 0 or fleet.moved_this_turn:
		return
	var sea: ProvinceData = world.get_province(ord.to_province_id)
	if sea == null or (not sea.is_sea):
		return
	# Re-validate reachability so fleets forced to retreat earlier this turn cannot teleport.
	if not world.get_valid_move_targets_for_fleet(fleet.id).has(sea.id):
		return

	var enemies: Array[FleetData] = []
	for other: FleetData in world.get_fleets_in_sea_zone(sea.id):
		if other.nation_id != fleet.nation_id and DiplomacyEngine.is_at_war(world, fleet.nation_id, other.nation_id):
			enemies.append(other)
	enemies.sort_custom(func(a: FleetData, b: FleetData) -> bool: return a.id < b.id)

	if not enemies.is_empty():
		for e_idx: int in range(enemies.size()):
			if not world.fleets.has(fleet.id) or fleet.ships <= 0:
				break
			var enemy_f: FleetData = enemies[e_idx]
			if not world.fleets.has(enemy_f.id) or enemy_f.ships <= 0 or enemy_f.sea_zone_id != sea.id:
				continue
			var is_last_enemy: bool = (e_idx == enemies.size() - 1)
			var report: Dictionary = CombatResolver.resolve_naval_battle(world, fleet, enemy_f, sea, is_last_enemy)
			reports.append(report)
			if not bool(report.get("attacker_won", false)):
				break
	else:
		var merge_target: FleetData = world.get_nation_fleet_in_sea_zone(fleet.nation_id, sea.id)
		if merge_target != null and merge_target.id != fleet.id:
			merge_target.merge_from(fleet)
			merge_target.moved_this_turn = true
			world.fleets.erase(fleet.id)
		else:
			fleet.sea_zone_id = sea.id
			fleet.moved_this_turn = true


static func _execute_army_order(
	world: WorldState,
	ord: OrderData,
	air_support_map: Dictionary,
	reports: Array[Dictionary]
) -> void:
	if not world.armies.has(ord.unit_id):
		return
	var army: ArmyData = world.armies[ord.unit_id] as ArmyData
	if army == null or army.get_total_strength() <= 0 or army.moved_this_turn:
		return
	var target: ProvinceData = world.get_province(ord.to_province_id)
	if target == null or target.is_sea:
		return
	# Re-validate reachability so armies forced to retreat earlier this turn cannot teleport.
	if not world.get_valid_move_targets_for_army(army.id).has(target.id):
		return

	# War Gating: reject moving into non-allied territory without a declaration of war.
	var access: Dictionary = DiplomacyEngine.can_enter_province(world, army.nation_id, target)
	if not bool(access.get("allowed", false)):
		return

	var defenders: Array[ArmyData] = []
	for other: ArmyData in world.get_armies_in_province(target.id):
		if other.nation_id != army.nation_id and DiplomacyEngine.is_at_war(world, army.nation_id, other.nation_id):
			defenders.append(other)
	defenders.sort_custom(func(a: ArmyData, b: ArmyData) -> bool: return a.id < b.id)

	var is_amphib: bool = ord.order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT
	if not defenders.is_empty():
		var prov_air: Dictionary = air_support_map.get(target.id, {}) as Dictionary
		var atk_air: float = float(prov_air.get(army.nation_id, 0.0))
		for d_idx: int in range(defenders.size()):
			if not world.armies.has(army.id) or army.get_total_strength() <= 0:
				break
			var dfd: ArmyData = defenders[d_idx]
			if not world.armies.has(dfd.id) or dfd.get_total_strength() <= 0 or dfd.province_id != target.id:
				continue
			var def_air: float = float(prov_air.get(dfd.nation_id, 0.0))
			var is_last_def: bool = (d_idx == defenders.size() - 1)
			var report: Dictionary = CombatResolver.resolve_land_battle(
				world, army, dfd, target, is_amphib, atk_air, def_air, is_last_def
			)
			reports.append(report)
			if not bool(report.get("attacker_won", false)):
				break
	elif target.controller_id != army.nation_id and DiplomacyEngine.is_at_war(world, army.nation_id, target.controller_id):
		var merge_t: ArmyData = world.get_nation_army_in_province(army.nation_id, target.id)
		if merge_t != null and merge_t.id != army.id:
			merge_t.merge_from(army)
			merge_t.moved_this_turn = true
			world.armies.erase(army.id)
		else:
			army.province_id = target.id
			army.entrenchment = 0
			army.moved_this_turn = true
		var prev_ctrl_u: String = target.controller_id
		target.controller_id = army.nation_id
		world.record_province_capture(target.id, prev_ctrl_u, army.nation_id, "occupation")
		reports.append({
			"domain": "land",
			"province_id": target.id,
			"province_name": target.name,
			"attacker_id": army.nation_id,
			"defender_id": target.owner_id,
			"attacker_won": true,
			"captured": true,
			"defender_destroyed": false,
			"attacker_losses": 0,
			"defender_losses": 0,
			"effective_attack": snappedf(CombatResolver.compute_army_raw_attack(world, army), 0.1),
			"effective_defense": 0.0,
			"modifiers": {"uncontested": true, "is_amphibious": is_amphib},
		})
	else:
		var existing: ArmyData = world.get_nation_army_in_province(army.nation_id, target.id)
		if existing != null and existing.id != army.id:
			existing.merge_from(army)
			existing.moved_this_turn = true
			world.armies.erase(army.id)
		else:
			army.province_id = target.id
			army.entrenchment = 0
			army.moved_this_turn = true


static func _apply_bankruptcy_attrition(world: WorldState, nation_id: String) -> void:
	for key: Variant in world.armies.keys().duplicate():
		var a: ArmyData = world.armies[key] as ArmyData
		if a != null and a.nation_id == nation_id:
			var loss: int = maxi(1, int(round(float(a.get_total_strength()) * BANKRUPTCY_ATTRITION)))
			a.apply_losses(loss)
			if a.get_total_strength() <= 0:
				world.armies.erase(key)


static func _reinforce_army(world: WorldState, army: ArmyData) -> void:
	var nat: NationData = world.get_nation(army.nation_id)
	if nat == null or nat.manpower <= 0:
		return
	var inf_miss: int = maxi(0, army.max_infantry - army.infantry)
	var arm_miss: int = maxi(0, army.max_armor - army.armor)
	var art_miss: int = maxi(0, army.max_artillery - army.artillery)

	var inf_add: int = mini(nat.manpower, mini(inf_miss, int(ceil(float(inf_miss) * REINFORCE_FRACTION))))
	army.infantry += inf_add
	nat.manpower -= inf_add

	var arm_add: int = mini(nat.manpower, mini(arm_miss, int(ceil(float(arm_miss) * REINFORCE_FRACTION))))
	army.armor += arm_add
	nat.manpower -= arm_add

	var art_add: int = mini(nat.manpower, mini(art_miss, int(ceil(float(art_miss) * REINFORCE_FRACTION))))
	army.artillery += art_add
	nat.manpower -= art_add


static func _unit_int(world: WorldState, unit_type: String, key: String, fallback: int) -> int:
	if world.unit_defs.has(unit_type):
		var def: Dictionary = world.unit_defs[unit_type] as Dictionary
		return int(def.get(key, fallback))
	return fallback


static func split_army(world: WorldState, army_id: String) -> Dictionary:
	if world == null or (not world.armies.has(army_id)):
		return {"ok": false, "reason": "Army not found."}
	var src: ArmyData = world.armies[army_id] as ArmyData
	if src == null or src.get_total_strength() < 1200:
		return {"ok": false, "reason": "Need at least 1,200 troops to split."}
	var half_inf: int = src.infantry / 2
	var half_arm: int = src.armor / 2
	var half_art: int = src.artillery / 2
	if half_inf + half_arm + half_art <= 0:
		return {"ok": false, "reason": "Army too small to split."}
	var detached: ArmyData = ArmyData.new()
	detached.id = world.allocate_uid("arm")
	detached.nation_id = src.nation_id
	detached.province_id = src.province_id
	detached.infantry = half_inf
	detached.max_infantry = half_inf
	detached.armor = half_arm
	detached.max_armor = half_arm
	detached.artillery = half_art
	detached.max_artillery = half_art
	detached.entrenchment = src.entrenchment
	detached.out_of_supply = src.out_of_supply
	detached.moved_this_turn = src.moved_this_turn
	src.infantry -= half_inf
	src.max_infantry = maxi(src.infantry, src.max_infantry - half_inf)
	src.armor -= half_arm
	src.max_armor = maxi(src.armor, src.max_armor - half_arm)
	src.artillery -= half_art
	src.max_artillery = maxi(src.artillery, src.max_artillery - half_art)
	world.armies[detached.id] = detached
	compute_economy_preview(world)
	return {"ok": true, "new_army_id": detached.id}


static func disband_army(world: WorldState, army_id: String) -> Dictionary:
	if world == null or (not world.armies.has(army_id)):
		return {"ok": false, "reason": "Army not found."}
	var army: ArmyData = world.armies[army_id] as ArmyData
	if army == null:
		return {"ok": false, "reason": "Army not found."}
	var nat: NationData = world.get_nation(army.nation_id)
	var refund_mp: int = int(round(float(army.get_total_strength()) * 0.50))
	var refund_t: int = maxi(10, int(round(float(army.get_total_strength()) / 150.0)))
	if nat != null:
		nat.manpower += refund_mp
		nat.treasury += refund_t
	world.cancel_order_for_unit(army_id)
	world.armies.erase(army_id)
	compute_economy_preview(world)
	return {"ok": true, "refund_manpower": refund_mp, "refund_treasury": refund_t}
