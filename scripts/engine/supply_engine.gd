class_name SupplyEngine
extends RefCounted
## Deterministic supply lines and encirclement BFS engine.
## Traces friendly-controlled land and un-blockaded coastal sea links from each nation's
## capital_id and any controlled province with infra_lvl >= 3.

const OUT_OF_SUPPLY_PENALTY: float = 0.40
const OUT_OF_SUPPLY_ATTRITION: float = 0.10
const SUPPLY_HUB_INFRA_LEVEL: int = 3


static func is_sea_zone_blockaded_for(world: WorldState, sea_zone_id: int, nation_id: String) -> bool:
	var friendly_ships: int = 0
	var hostile_ships: int = 0
	for fleet: FleetData in world.get_fleets_in_sea_zone(sea_zone_id):
		if fleet.nation_id == nation_id:
			friendly_ships += fleet.ships
		elif DiplomacyEngine.is_at_war(world, nation_id, fleet.nation_id):
			hostile_ships += fleet.ships
		else:
			var st: String = DiplomacyEngine.get_status(world, nation_id, fleet.nation_id)
			if st == DiplomacyEngine.STATUS_ALLIED or st == DiplomacyEngine.STATUS_VASSAL:
				friendly_ships += fleet.ships
	return hostile_ships > friendly_ships and hostile_ships > 0


static func is_province_blockaded(world: WorldState, prov: ProvinceData, nation_id: String) -> bool:
	if prov == null or prov.is_sea or (not prov.is_coastal):
		return false
	for s_id: int in prov.adjacent_sea_zones:
		if is_sea_zone_blockaded_for(world, s_id, nation_id):
			return true
	return false


static func get_effective_supply_limit(world: WorldState, prov: ProvinceData) -> int:
	if prov == null:
		return 0
	var bonus: int = 0
	if not prov.is_sea and prov.controller_id != "":
		var nat: NationData = world.get_nation(prov.controller_id)
		if nat != null:
			var t_mods: Dictionary = TechEngine.get_nation_modifiers(world, nat)
			bonus = int(round(float(t_mods.get("supply_limit_bonus", 0.0))))
	return prov.supply_limit + bonus


static func get_blockade_tax_penalty(world: WorldState, prov: ProvinceData, nation_id: String) -> float:
	if not is_province_blockaded(world, prov, nation_id):
		return 0.0
	var max_penalty: float = 0.25
	for s_id: int in prov.adjacent_sea_zones:
		for fleet: FleetData in world.get_fleets_in_sea_zone(s_id):
			if not DiplomacyEngine.is_at_war(world, nation_id, fleet.nation_id):
				continue
			var enemy_nat: NationData = world.get_nation(fleet.nation_id)
			if enemy_nat != null:
				var e_mods: Dictionary = TechEngine.get_nation_modifiers(world, enemy_nat)
				var extra: float = float(e_mods.get("blockade_tax_penalty_bonus", 0.0))
				max_penalty = maxf(max_penalty, minf(0.80, 0.25 + extra))
	return max_penalty


static func _can_supply_traverse(world: WorldState, nation_id: String, controller_id: String) -> bool:
	if controller_id == "":
		return false
	if controller_id == nation_id:
		return true
	var st: String = DiplomacyEngine.get_status(world, nation_id, controller_id)
	return (
		st == DiplomacyEngine.STATUS_ALLIED
		or st == DiplomacyEngine.STATUS_VASSAL
		or st == DiplomacyEngine.STATUS_MILITARY_ACCESS
	)


static func recompute_all_supply(world: WorldState) -> void:
	if world == null:
		return

	# Default all land provinces to out-of-supply; sea zones default to supplied.
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov != null:
			prov.in_supply = prov.is_sea

	var supplied_by_nation: Dictionary = {}
	for nat_id: String in world.ordered_nation_ids:
		var supplied: Dictionary = _compute_nation_supply(world, nat_id)
		supplied_by_nation[nat_id] = supplied
		for p_key: Variant in supplied.keys():
			var pid: int = int(p_key)
			var prov: ProvinceData = world.get_province(pid)
			if prov != null and prov.controller_id == nat_id:
				prov.in_supply = true

	# Update army out_of_supply flags.
	for key: Variant in world.armies.keys():
		var army: ArmyData = world.armies[key] as ArmyData
		if army == null:
			continue
		var sup_map: Dictionary = supplied_by_nation.get(army.nation_id, {}) as Dictionary
		army.out_of_supply = not sup_map.has(army.province_id)

	# Update fleet out_of_supply flags with per-nation reachable sea cache.
	var sea_sup_by_nation: Dictionary = {}
	for key: Variant in world.fleets.keys():
		var fleet: FleetData = world.fleets[key] as FleetData
		if fleet == null:
			continue
		if not sea_sup_by_nation.has(fleet.nation_id):
			sea_sup_by_nation[fleet.nation_id] = _compute_reachable_seas(
				world,
				fleet.nation_id,
				supplied_by_nation.get(fleet.nation_id, {}) as Dictionary
			)
		var sea_sup: Dictionary = sea_sup_by_nation[fleet.nation_id] as Dictionary
		fleet.out_of_supply = not sea_sup.has(fleet.sea_zone_id)


static func _compute_nation_supply(world: WorldState, nation_id: String) -> Dictionary:
	var visited_land: Dictionary = {}
	var visited_sea: Dictionary = {}
	var land_queue: Array[int] = []
	var sea_queue: Array[int] = []

	var nat: NationData = world.get_nation(nation_id)
	if nat != null and nat.capital_id > 0:
		var cap: ProvinceData = world.get_province(nat.capital_id)
		if cap != null and (not cap.is_sea) and cap.controller_id == nation_id:
			visited_land[cap.id] = true
			land_queue.append(cap.id)

	# Secondary supply hubs: controlled provinces with infra_lvl >= 3.
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov != null and (not prov.is_sea) and prov.controller_id == nation_id and prov.infra_lvl >= SUPPLY_HUB_INFRA_LEVEL:
			if not visited_land.has(prov.id):
				visited_land[prov.id] = true
				land_queue.append(prov.id)

	# Emergency temporary supply hub fallback when capital falls and no infra >= 3 hub exists.
	if land_queue.is_empty():
		var best_hub_id: int = -1
		var best_score: int = -1
		for p_id: int in world.ordered_province_ids:
			var prov: ProvinceData = world.get_province(p_id)
			if prov != null and (not prov.is_sea) and prov.controller_id == nation_id:
				var score: int = prov.base_tax * 10 + prov.infra_lvl
				if score > best_score:
					best_score = score
					best_hub_id = prov.id
		if best_hub_id > 0:
			visited_land[best_hub_id] = true
			land_queue.append(best_hub_id)

	var changed: bool = true
	while changed:
		changed = false
		var l_head: int = 0
		while l_head < land_queue.size():
			var curr_id: int = land_queue[l_head]
			l_head += 1
			var curr: ProvinceData = world.get_province(curr_id)
			if curr == null:
				continue
			for n_id: int in curr.neighbors:
				var nb: ProvinceData = world.get_province(n_id)
				if nb == null:
					continue
				if not nb.is_sea:
					if _can_supply_traverse(world, nation_id, nb.controller_id) and (not visited_land.has(n_id)):
						visited_land[n_id] = true
						land_queue.append(n_id)
						changed = true
				else:
					# Coastal supply bridge across un-blockaded sea zones.
					if curr.is_coastal and (not visited_sea.has(n_id)) and (not is_sea_zone_blockaded_for(world, n_id, nation_id)):
						visited_sea[n_id] = true
						sea_queue.append(n_id)
						changed = true
		land_queue.clear()

		var s_head: int = 0
		while s_head < sea_queue.size():
			var sea_id: int = sea_queue[s_head]
			s_head += 1
			var sea: ProvinceData = world.get_province(sea_id)
			if sea == null:
				continue
			for n_id: int in sea.neighbors:
				var nb: ProvinceData = world.get_province(n_id)
				if nb == null:
					continue
				if nb.is_sea:
					if (not visited_sea.has(n_id)) and (not is_sea_zone_blockaded_for(world, n_id, nation_id)):
						visited_sea[n_id] = true
						sea_queue.append(n_id)
						changed = true
				else:
					if _can_supply_traverse(world, nation_id, nb.controller_id) and nb.is_coastal and (not visited_land.has(n_id)):
						visited_land[n_id] = true
						land_queue.append(n_id)
						changed = true
		sea_queue.clear()

	return visited_land


static func _compute_reachable_seas(world: WorldState, nation_id: String, supplied_land: Dictionary) -> Dictionary:
	var visited_sea: Dictionary = {}
	var queue: Array[int] = []
	for p_key: Variant in supplied_land.keys():
		var prov: ProvinceData = world.get_province(int(p_key))
		if prov == null or (not prov.is_coastal):
			continue
		for s_id: int in prov.adjacent_sea_zones:
			if (not visited_sea.has(s_id)) and (not is_sea_zone_blockaded_for(world, s_id, nation_id)):
				visited_sea[s_id] = true
				queue.append(s_id)
	var head: int = 0
	while head < queue.size():
		var curr_id: int = queue[head]
		head += 1
		var sea: ProvinceData = world.get_province(curr_id)
		if sea == null:
			continue
		for n_id: int in sea.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and nb.is_sea and (not visited_sea.has(n_id)) and (not is_sea_zone_blockaded_for(world, n_id, nation_id)):
				visited_sea[n_id] = true
				queue.append(n_id)
	return visited_sea
