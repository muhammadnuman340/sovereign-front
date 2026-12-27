class_name WorldState
extends RefCounted
## Headless simulation container owning all provinces, nations, units, orders,
## battle reports, topology queries, and lossless save/load serialization.

const MONTH_NAMES: Array[String] = [
	"JAN", "FEB", "MAR", "APR", "MAY", "JUN",
	"JUL", "AUG", "SEP", "OCT", "NOV", "DEC"
]

var schema_version: String = "1.0.0"
var scenario_id: String = "default"
var scenario_name: String = ""
var map_width: int = 2048
var map_height: int = 1024

var turn_number: int = 1
var turn: int:
	get:
		return turn_number
	set(value):
		turn_number = value

var year: int = 1936
var month: int = 1
var player_nation_id: String = "valoria"

var provinces: Dictionary = {}
var nations: Dictionary = {}
var ordered_province_ids: PackedInt32Array = PackedInt32Array()
var ordered_nation_ids: PackedStringArray = PackedStringArray()

## Phase 2 military, order, report, and definition registries.
var armies: Dictionary = {}
var fleets: Dictionary = {}
var air_wings: Dictionary = {}
var pending_orders: Array[OrderData] = []
var battle_reports: Array[Dictionary] = []
var unit_defs: Dictionary = {}
var building_defs: Dictionary = {}
var _next_uid: int = 1

## Phase 3 tech, ideology/policy, diplomacy, and event registries.
var tech_defs: Dictionary = {}
var ideology_defs: Dictionary = {}
var policy_defs: Dictionary = {}
var event_defs: Array[Dictionary] = []
var diplomacy: Dictionary = {}
var triggered_events: Array[String] = []
var pending_events: Array[Dictionary] = []

## Phase 4 AI, Fog of War, Peace Offers & Campaign History Ledger.
var ai_enabled: bool = false
var ai_difficulty: String = "balanced"
var fog_of_war_enabled: bool = true
var visible_provinces: Dictionary = {}
const MAX_HISTORY_SNAPSHOTS: int = 120

var pending_peace_offers: Array[Dictionary] = []
var history_snapshots: Array[Dictionary] = []
var peace_treaties_signed: int = 0
var campaign_outcome: String = "" # "", "victory", "defeat"
var total_battles_fought: int = 0
var _tech_def_cache: Dictionary = {}

## v2.5 Living Atlas: Scenario Era Lore, Historical Wars, Chronicle Log & Province Capture History.
const MAX_CHRONICLE_ENTRIES: int = 240
const MAX_PROVINCE_HISTORY: int = 8
var era_summary: String = ""
var historical_wars: Array[Dictionary] = []
var war_chronicle: Array[Dictionary] = []
var province_history: Dictionary = {} # String(province_id) -> Array[Dictionary]


func allocate_uid(prefix: String) -> String:
	var uid: String = "%s_%d" % [prefix, _next_uid]
	_next_uid += 1
	return uid


func get_date_string() -> String:
	var m_idx: int = clampi(month - 1, 0, 11)
	return "%s %d" % [MONTH_NAMES[m_idx], year]


func get_season_name() -> String:
	if month == 12 or month <= 2:
		return "Winter"
	if month <= 5:
		return "Spring"
	if month <= 8:
		return "Summer"
	return "Autumn"


func get_season_short() -> String:
	return get_season_name().substr(0, 3).to_upper()


func get_season_combat_note(terrain: String) -> String:
	var s: String = get_season_name()
	if s == "Winter":
		if terrain == "mountains" or terrain == "hills":
			return "Winter Snow (-15% ATK)"
		if terrain == "forest" or terrain == "marsh":
			return "Winter Frost (-10% ATK)"
		return "Winter (-6% ATK)"
	if s == "Summer":
		if terrain == "plains" or terrain == "desert":
			return "Summer Dry (+6% ATK)"
	return ""


func record_chronicle_event(entry: Dictionary) -> void:
	var rec: Dictionary = entry.duplicate(true)
	if not rec.has("turn"):
		rec["turn"] = turn_number
	if not rec.has("date"):
		rec["date"] = get_date_string()
	war_chronicle.append(rec)
	while war_chronicle.size() > MAX_CHRONICLE_ENTRIES:
		war_chronicle.remove_at(0)


func record_province_capture(province_id: int, from_nation_id: String, to_nation_id: String, cause: String = "battle") -> void:
	if province_id <= 0 or from_nation_id == to_nation_id:
		return
	var key: String = str(province_id)
	var arr: Array = province_history.get(key, []) as Array if province_history.has(key) else []
	arr.append({
		"turn": turn_number,
		"date": get_date_string(),
		"from": from_nation_id,
		"to": to_nation_id,
		"cause": cause,
	})
	while arr.size() > MAX_PROVINCE_HISTORY:
		arr.remove_at(0)
	province_history[key] = arr


func get_province_history(province_id: int) -> Array:
	var key: String = str(province_id)
	if province_history.has(key):
		return province_history[key] as Array
	return []


func get_province(province_id: int) -> ProvinceData:
	if provinces.has(province_id):
		return provinces[province_id] as ProvinceData
	return null


func get_nation(nation_id: String) -> NationData:
	if nations.has(nation_id):
		return nations[nation_id] as NationData
	return null


func get_nation_provinces(nation_id: String) -> Array[ProvinceData]:
	var result: Array[ProvinceData] = []
	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		if (not prov.is_sea) and prov.owner_id == nation_id:
			result.append(prov)
	return result


func get_controlled_provinces(nation_id: String) -> Array[ProvinceData]:
	var result: Array[ProvinceData] = []
	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		if (not prov.is_sea) and prov.controller_id == nation_id:
			result.append(prov)
	return result


func get_land_count() -> int:
	var count: int = 0
	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		if not prov.is_sea:
			count += 1
	return count


func get_sea_count() -> int:
	var count: int = 0
	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		if prov.is_sea:
			count += 1
	return count


func set_owner(province_id: int, nation_id: String) -> bool:
	var prov: ProvinceData = get_province(province_id)
	if prov == null or prov.is_sea:
		return false
	if nation_id != "" and (not nations.has(nation_id)):
		return false
	prov.owner_id = nation_id
	if prov.occupier_id == "":
		prov.occupier_id = nation_id
	return true


func set_occupier(province_id: int, nation_id: String) -> bool:
	var prov: ProvinceData = get_province(province_id)
	if prov == null or prov.is_sea:
		return false
	if nation_id != "" and (not nations.has(nation_id)):
		return false
	prov.occupier_id = nation_id
	return true


func set_controller(province_id: int, nation_id: String) -> bool:
	return set_occupier(province_id, nation_id)


func are_neighbors(prov_a: int, prov_b: int) -> bool:
	var a: ProvinceData = get_province(prov_a)
	if a == null:
		return false
	return a.neighbors.has(prov_b)


func pick_rival_occupier(province_id: int) -> String:
	var prov: ProvinceData = get_province(province_id)
	if prov == null or prov.is_sea:
		return ""
	for n_id: int in prov.neighbors:
		var neighbor: ProvinceData = get_province(n_id)
		if neighbor != null and (not neighbor.is_sea) and neighbor.owner_id != "" and neighbor.owner_id != prov.owner_id:
			return neighbor.owner_id
	for nat_id: String in ordered_nation_ids:
		if nat_id != prov.owner_id:
			return nat_id
	return ""


## --- Unit & Order Queries ---

func get_armies_in_province(province_id: int) -> Array[ArmyData]:
	var result: Array[ArmyData] = []
	for key: Variant in armies.keys():
		var army: ArmyData = armies[key] as ArmyData
		if army != null and army.province_id == province_id and army.get_total_strength() > 0:
			result.append(army)
	return result


func get_nation_army_in_province(nation_id: String, province_id: int) -> ArmyData:
	for key: Variant in armies.keys():
		var army: ArmyData = armies[key] as ArmyData
		if army != null and army.nation_id == nation_id and army.province_id == province_id and army.get_total_strength() > 0:
			return army
	return null


func get_fleets_in_sea_zone(sea_zone_id: int) -> Array[FleetData]:
	var result: Array[FleetData] = []
	for key: Variant in fleets.keys():
		var fleet: FleetData = fleets[key] as FleetData
		if fleet != null and fleet.sea_zone_id == sea_zone_id and fleet.ships > 0:
			result.append(fleet)
	return result


func get_nation_fleet_in_sea_zone(nation_id: String, sea_zone_id: int) -> FleetData:
	for key: Variant in fleets.keys():
		var fleet: FleetData = fleets[key] as FleetData
		if fleet != null and fleet.nation_id == nation_id and fleet.sea_zone_id == sea_zone_id and fleet.ships > 0:
			return fleet
	return null


func get_air_wings_in_province(province_id: int) -> Array[AirWingData]:
	var result: Array[AirWingData] = []
	for key: Variant in air_wings.keys():
		var wing: AirWingData = air_wings[key] as AirWingData
		if wing != null and wing.base_province_id == province_id and wing.aircraft > 0:
			result.append(wing)
	return result


func get_nation_air_wing_in_province(nation_id: String, province_id: int) -> AirWingData:
	for key: Variant in air_wings.keys():
		var wing: AirWingData = air_wings[key] as AirWingData
		if wing != null and wing.nation_id == nation_id and wing.base_province_id == province_id and wing.aircraft > 0:
			return wing
	return null


func get_orders_for_nation(nation_id: String) -> Array[OrderData]:
	var result: Array[OrderData] = []
	for o: OrderData in pending_orders:
		if o.nation_id == nation_id:
			result.append(o)
	return result


func get_order_for_unit(unit_id: String) -> OrderData:
	for o: OrderData in pending_orders:
		if o.unit_id == unit_id:
			return o
	return null


func cancel_order_for_unit(unit_id: String) -> bool:
	var removed: bool = false
	var i: int = pending_orders.size() - 1
	while i >= 0:
		if pending_orders[i].unit_id == unit_id:
			pending_orders.remove_at(i)
			removed = true
		i -= 1
	return removed


func queue_order(order: OrderData) -> bool:
	if order == null or order.unit_id == "":
		return false
	# Validate unit exists and belongs to nation_id.
	var valid: bool = false
	var from_id: int = order.from_province_id
	if order.order_type == OrderData.TYPE_MOVE_ARMY or order.order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT:
		if armies.has(order.unit_id):
			var army: ArmyData = armies[order.unit_id] as ArmyData
			if army.nation_id == order.nation_id and army.get_total_strength() > 0:
				from_id = army.province_id
				var targets: PackedInt32Array = get_valid_move_targets_for_army(army.id)
				if targets.has(order.to_province_id):
					valid = true
					var src: ProvinceData = get_province(from_id)
					var dst: ProvinceData = get_province(order.to_province_id)
					if src != null and dst != null and (not src.neighbors.has(dst.id)) and src.is_coastal and dst.is_coastal:
						order.order_type = OrderData.TYPE_AMPHIBIOUS_ASSAULT
					else:
						order.order_type = OrderData.TYPE_MOVE_ARMY
	elif order.order_type == OrderData.TYPE_MOVE_FLEET:
		if fleets.has(order.unit_id):
			var fleet: FleetData = fleets[order.unit_id] as FleetData
			if fleet.nation_id == order.nation_id and fleet.ships > 0:
				from_id = fleet.sea_zone_id
				var targets_f: PackedInt32Array = get_valid_move_targets_for_fleet(fleet.id)
				valid = targets_f.has(order.to_province_id)
	elif order.order_type == OrderData.TYPE_AIR_MISSION:
		if air_wings.has(order.unit_id):
			var wing: AirWingData = air_wings[order.unit_id] as AirWingData
			if wing.nation_id == order.nation_id and wing.aircraft > 0:
				from_id = wing.base_province_id
				var air_range: int = get_nation_air_range(wing.nation_id)
				var reachable: PackedInt32Array = get_provinces_within_hops(from_id, air_range, false)
				valid = reachable.has(order.to_province_id)
	if not valid:
		return false

	order.from_province_id = from_id
	if order.id == "":
		order.id = allocate_uid("ord")
	cancel_order_for_unit(order.unit_id)
	pending_orders.append(order)
	return true


func get_unit_air_range(unit_type: String) -> int:
	if unit_defs.has(unit_type):
		var def: Dictionary = unit_defs[unit_type] as Dictionary
		return int(def.get("air_range", 3))
	return 3


func get_unit_display_name(unit_type: String) -> String:
	if unit_defs.has(unit_type):
		var def: Dictionary = unit_defs[unit_type] as Dictionary
		var disp: String = String(def.get("display_name", "")).strip_edges()
		if disp != "":
			return disp
		var nm: String = String(def.get("name", "")).strip_edges()
		if nm != "":
			return nm
	return unit_type.replace("_", " ").capitalize()


func get_unit_short_label(unit_type: String, default_tag: String) -> String:
	if unit_defs.has(unit_type):
		var def: Dictionary = unit_defs[unit_type] as Dictionary
		var sl: String = String(def.get("short_label", "")).strip_edges()
		if sl != "":
			return sl.to_upper()
		var disp: String = String(def.get("display_name", "")).strip_edges()
		if disp != "":
			return disp.substr(0, mini(3, disp.length())).to_upper()
	return default_tag


func has_custom_unit_labels() -> bool:
	for k: Variant in unit_defs.keys():
		var v: Variant = unit_defs[k]
		if v is Dictionary and String((v as Dictionary).get("display_name", "")).strip_edges() != "":
			return true
	return false


func get_nation_air_range(nation_id: String) -> int:
	var base_r: int = get_unit_air_range("air_wing")
	var nat: NationData = get_nation(nation_id)
	if nat != null:
		var bonus: int = int(round(float(TechEngine.get_nation_modifiers(self, nat).get("air_range_bonus", 0.0))))
		base_r += bonus
	return base_r


func get_provinces_within_hops(start_id: int, max_hops: int, sea_only: bool = false) -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array()
	if not provinces.has(start_id) or max_hops < 0:
		return result
	var visited: Dictionary = {start_id: 0}
	var queue: Array[int] = [start_id]
	var head: int = 0
	while head < queue.size():
		var curr_id: int = queue[head]
		head += 1
		var dist: int = int(visited[curr_id])
		if dist >= max_hops:
			continue
		var curr: ProvinceData = get_province(curr_id)
		if curr == null:
			continue
		for n_id: int in curr.neighbors:
			if visited.has(n_id):
				continue
			var nb: ProvinceData = get_province(n_id)
			if nb == null:
				continue
			if sea_only and (not nb.is_sea):
				continue
			visited[n_id] = dist + 1
			queue.append(n_id)
			if not nb.is_sea or sea_only:
				result.append(n_id)
	result.sort()
	return result


func get_valid_move_targets_for_army(army_id: String) -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array()
	if not armies.has(army_id):
		return result
	var army: ArmyData = armies[army_id] as ArmyData
	var src: ProvinceData = get_province(army.province_id)
	if src == null or src.is_sea:
		return result

	var seen: Dictionary = {}
	# Direct orthogonal land neighbors.
	for n_id: int in src.neighbors:
		var nb: ProvinceData = get_province(n_id)
		if nb != null and (not nb.is_sea):
			result.append(n_id)
			seen[n_id] = true

	# Amphibious invasions across 1 adjacent sea zone from coastal provinces.
	if src.is_coastal:
		for s_id: int in src.adjacent_sea_zones:
			var sea: ProvinceData = get_province(s_id)
			if sea == null:
				continue
			for n_id: int in sea.neighbors:
				if n_id == src.id or seen.has(n_id):
					continue
				var coast: ProvinceData = get_province(n_id)
				if coast != null and (not coast.is_sea):
					# Allow amphibious launch if we control the port (port_lvl >= 1) OR have a friendly fleet in the sea zone.
					var has_fleet: bool = get_nation_fleet_in_sea_zone(army.nation_id, s_id) != null
					if src.port_lvl >= 1 or has_fleet:
						result.append(n_id)
						seen[n_id] = true
	result.sort()
	return result


func get_valid_move_targets_for_fleet(fleet_id: String) -> PackedInt32Array:
	var result: PackedInt32Array = PackedInt32Array()
	if not fleets.has(fleet_id):
		return result
	var fleet: FleetData = fleets[fleet_id] as FleetData
	var src: ProvinceData = get_province(fleet.sea_zone_id)
	if src == null or (not src.is_sea):
		return result
	for n_id: int in src.neighbors:
		var nb: ProvinceData = get_province(n_id)
		if nb != null and nb.is_sea:
			result.append(n_id)
	result.sort()
	return result


func get_building_cost(building_type: String, current_level: int) -> int:
	if building_defs.has(building_type):
		var bdef: Dictionary = building_defs[building_type] as Dictionary
		var base: int = int(bdef.get("base_cost", 60))
		var step: int = int(bdef.get("cost_step", 40))
		return base + current_level * step
	return 60 + current_level * 40


## --- Visual Label Center Computation ---

func get_nation_visual_center(nation_id: String) -> Vector2:
	var core: Array[ProvinceData] = _get_largest_component(nation_id)
	if core.is_empty():
		var nat: NationData = get_nation(nation_id)
		if nat != null:
			var cap: ProvinceData = get_province(nat.capital_id)
			if cap != null:
				return cap.get_center()
		return Vector2.ZERO
	var sum: Vector2 = Vector2.ZERO
	for prov: ProvinceData in core:
		sum += prov.get_center()
	return sum / float(core.size())


func get_nation_visual_span(nation_id: String) -> float:
	var core: Array[ProvinceData] = _get_largest_component(nation_id)
	if core.is_empty():
		return 80.0
	var min_x: float = core[0].center_x
	var max_x: float = core[0].center_x
	var min_y: float = core[0].center_y
	var max_y: float = core[0].center_y
	for prov: ProvinceData in core:
		min_x = minf(min_x, prov.center_x)
		max_x = maxf(max_x, prov.center_x)
		min_y = minf(min_y, prov.center_y)
		max_y = maxf(max_y, prov.center_y)
	var span_x: float = max_x - min_x + 70.0
	var span_y: float = max_y - min_y + 70.0
	return maxf(span_x, span_y * 1.35)


func _get_largest_component(nation_id: String) -> Array[ProvinceData]:
	var owned: Array[ProvinceData] = get_nation_provinces(nation_id)
	if owned.size() <= 1:
		return owned

	var owned_set: Dictionary = {}
	for prov: ProvinceData in owned:
		owned_set[prov.id] = true

	var visited: Dictionary = {}
	var best_component: Array[ProvinceData] = []
	var nat: NationData = get_nation(nation_id)
	var capital_id: int = nat.capital_id if nat != null else -1

	for start_prov: ProvinceData in owned:
		if visited.has(start_prov.id):
			continue
		var queue: Array[int] = [start_prov.id]
		visited[start_prov.id] = true
		var comp: Array[ProvinceData] = []
		var contains_capital: bool = false
		var head: int = 0
		while head < queue.size():
			var curr_id: int = queue[head]
			head += 1
			var curr: ProvinceData = get_province(curr_id)
			if curr == null:
				continue
			comp.append(curr)
			if curr_id == capital_id:
				contains_capital = true
			for n_id: int in curr.neighbors:
				if owned_set.has(n_id) and (not visited.has(n_id)):
					visited[n_id] = true
					queue.append(n_id)
		var comp_better: bool = comp.size() > best_component.size()
		if (not comp_better) and comp.size() == best_component.size() and contains_capital:
			comp_better = true
		if comp_better:
			best_component = comp

	return best_component


## --- Graph Validation ---

func validate_graph() -> Dictionary:
	var errors: Array[String] = []
	var isolated_land: Array[int] = []
	var isolated_sea: Array[int] = []
	var asymmetric_pairs: Array[String] = []
	var invalid_owners: Array[int] = []
	var unowned_land: Array[int] = []
	var sea_ids: Array[int] = []

	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		if prov.neighbors.is_empty():
			if prov.is_sea:
				isolated_sea.append(p_id)
			else:
				isolated_land.append(p_id)
		if prov.is_sea:
			sea_ids.append(p_id)
		else:
			var has_land_neighbor: bool = false
			for n_id: int in prov.neighbors:
				var nb: ProvinceData = get_province(n_id)
				if nb != null and (not nb.is_sea):
					has_land_neighbor = true
					break
			if (not has_land_neighbor) and prov.adjacent_sea_zones.is_empty():
				isolated_land.append(p_id)
			if prov.owner_id == "":
				unowned_land.append(p_id)
			elif not nations.has(prov.owner_id):
				invalid_owners.append(p_id)
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = get_province(n_id)
			if nb == null:
				errors.append("Province %d references missing neighbor %d" % [p_id, n_id])
			elif not nb.neighbors.has(p_id):
				asymmetric_pairs.append("%d->%d" % [p_id, n_id])

	var sea_connected: bool = true
	if not sea_ids.is_empty():
		var sea_visited: Dictionary = {}
		var queue: Array[int] = [sea_ids[0]]
		sea_visited[sea_ids[0]] = true
		var head: int = 0
		while head < queue.size():
			var curr_id: int = queue[head]
			head += 1
			var curr: ProvinceData = get_province(curr_id)
			if curr == null:
				continue
			for n_id: int in curr.neighbors:
				var nb: ProvinceData = get_province(n_id)
				if nb != null and nb.is_sea and (not sea_visited.has(n_id)):
					sea_visited[n_id] = true
					queue.append(n_id)
		if sea_visited.size() != sea_ids.size():
			sea_connected = false
			errors.append("Sea network disconnected: reached %d/%d sea zones" % [sea_visited.size(), sea_ids.size()])

	for nat_id: String in ordered_nation_ids:
		var nat: NationData = nations[nat_id] as NationData
		var cap: ProvinceData = get_province(nat.capital_id)
		if cap == null or cap.is_sea:
			errors.append("Nation '%s' has invalid capital_id %d" % [nat_id, nat.capital_id])
		elif cap.owner_id != nat_id:
			errors.append("Nation '%s' capital %d is owned by '%s'" % [nat_id, nat.capital_id, cap.owner_id])

	if not isolated_land.is_empty():
		errors.append("Isolated land provinces: %s" % [str(isolated_land)])
	if not isolated_sea.is_empty():
		errors.append("Isolated sea zones: %s" % [str(isolated_sea)])
	if not asymmetric_pairs.is_empty():
		errors.append("Asymmetric neighbor pairs: %s" % [str(asymmetric_pairs)])
	if not unowned_land.is_empty():
		errors.append("Unowned land provinces: %s" % [str(unowned_land)])
	if not invalid_owners.is_empty():
		errors.append("Invalid owners on provinces: %s" % [str(invalid_owners)])

	return {
		"valid": errors.is_empty(),
		"errors": errors,
		"land_count": get_land_count(),
		"sea_count": get_sea_count(),
		"nation_count": ordered_nation_ids.size(),
		"sea_connected": sea_connected,
		"isolated_land": isolated_land,
		"isolated_sea": isolated_sea,
		"asymmetric_pairs": asymmetric_pairs,
	}


## --- Full State Serialization ---

func to_dict() -> Dictionary:
	var provs_arr: Array[Dictionary] = []
	for p_id: int in ordered_province_ids:
		var prov: ProvinceData = provinces[p_id] as ProvinceData
		provs_arr.append(prov.to_dict())

	var nations_arr: Array[Dictionary] = []
	for n_id: String in ordered_nation_ids:
		var nat: NationData = nations[n_id] as NationData
		nations_arr.append(nat.to_dict())

	var armies_arr: Array[Dictionary] = []
	for key: Variant in armies.keys():
		var army: ArmyData = armies[key] as ArmyData
		armies_arr.append(army.to_dict())
	armies_arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id", "")) < String(b.get("id", "")))

	var fleets_arr: Array[Dictionary] = []
	for key: Variant in fleets.keys():
		var fleet: FleetData = fleets[key] as FleetData
		fleets_arr.append(fleet.to_dict())
	fleets_arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id", "")) < String(b.get("id", "")))

	var wings_arr: Array[Dictionary] = []
	for key: Variant in air_wings.keys():
		var wing: AirWingData = air_wings[key] as AirWingData
		wings_arr.append(wing.to_dict())
	wings_arr.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.get("id", "")) < String(b.get("id", "")))

	var orders_arr: Array[Dictionary] = []
	for o: OrderData in pending_orders:
		orders_arr.append(o.to_dict())

	return {
		"schema_version": schema_version,
		"scenario_id": scenario_id,
		"scenario_name": scenario_name,
		"map_width": map_width,
		"map_height": map_height,
		"turn_number": turn_number,
		"year": year,
		"month": month,
		"player_nation_id": player_nation_id,
		"next_uid": _next_uid,
		"provinces": provs_arr,
		"nations": nations_arr,
		"armies": armies_arr,
		"fleets": fleets_arr,
		"air_wings": wings_arr,
		"pending_orders": orders_arr,
		"battle_reports": battle_reports.duplicate(true),
		"unit_defs": unit_defs.duplicate(true),
		"building_defs": building_defs.duplicate(true),
		"tech_defs": tech_defs.duplicate(true),
		"ideology_defs": ideology_defs.duplicate(true),
		"policy_defs": policy_defs.duplicate(true),
		"event_defs": event_defs.duplicate(true),
		"diplomacy": diplomacy.duplicate(true),
		"triggered_events": triggered_events.duplicate(),
		"pending_events": pending_events.duplicate(true),
		"ai_enabled": ai_enabled,
		"ai_difficulty": ai_difficulty,
		"fog_of_war_enabled": fog_of_war_enabled,
		"visible_provinces": visible_provinces.duplicate(true),
		"pending_peace_offers": pending_peace_offers.duplicate(true),
		"history_snapshots": history_snapshots.duplicate(true),
		"peace_treaties_signed": peace_treaties_signed,
		"campaign_outcome": campaign_outcome,
		"total_battles_fought": total_battles_fought,
		"era_summary": era_summary,
		"historical_wars": historical_wars.duplicate(true),
		"war_chronicle": war_chronicle.duplicate(true),
		"province_history": province_history.duplicate(true),
	}


func get_nation_total_army_strength(nation_id: String) -> int:
	var total: int = 0
	for key: Variant in armies.keys():
		var army: ArmyData = armies[key] as ArmyData
		if army != null and army.nation_id == nation_id:
			total += army.get_total_strength()
	return total


func record_history_snapshot() -> void:
	var nations_snap: Dictionary = {}
	for nat_id: String in ordered_nation_ids:
		var nat: NationData = get_nation(nat_id)
		if nat == null:
			continue
		nations_snap[nat_id] = {
			"provinces": get_controlled_provinces(nat_id).size(),
			"army_strength": get_nation_total_army_strength(nat_id),
			"treasury": nat.treasury,
			"techs": nat.completed_techs.size(),
		}
	var snap: Dictionary = {
		"turn": turn_number,
		"date": get_date_string(),
		"nations": nations_snap,
	}
	if not history_snapshots.is_empty() and int(history_snapshots[history_snapshots.size() - 1].get("turn", -1)) == turn_number:
		history_snapshots[history_snapshots.size() - 1] = snap
	else:
		history_snapshots.append(snap)
	while history_snapshots.size() > MAX_HISTORY_SNAPSHOTS:
		history_snapshots.remove_at(0)


static func from_dict(data: Dictionary) -> WorldState:
	var world: WorldState = WorldState.new()
	world.schema_version = String(data.get("schema_version", "1.0.0"))
	world.scenario_id = String(data.get("scenario_id", "default"))
	world.scenario_name = String(data.get("scenario_name", ""))
	world.map_width = int(data.get("map_width", 2048))
	world.map_height = int(data.get("map_height", 1024))
	world.turn_number = int(data.get("turn_number", data.get("turn", 1)))
	world.year = int(data.get("year", 1936))
	world.month = clampi(int(data.get("month", 1)), 1, 12)
	world.player_nation_id = String(data.get("player_nation_id", "valoria"))
	world._next_uid = int(data.get("next_uid", 1))

	var raw_provs: Variant = data.get("provinces", [])
	if raw_provs is Array:
		var arr_p: Array = raw_provs as Array
		for item: Variant in arr_p:
			if item is Dictionary:
				var p: ProvinceData = ProvinceData.from_dict(item as Dictionary)
				world.provinces[p.id] = p
				world.ordered_province_ids.append(p.id)
	world.ordered_province_ids.sort()

	var raw_nats: Variant = data.get("nations", [])
	if raw_nats is Array:
		var arr_n: Array = raw_nats as Array
		for item: Variant in arr_n:
			if item is Dictionary:
				var n: NationData = NationData.from_dict(item as Dictionary)
				world.nations[n.id] = n
				world.ordered_nation_ids.append(n.id)

	var raw_armies: Variant = data.get("armies", [])
	if raw_armies is Array:
		var arr_a: Array = raw_armies as Array
		for item: Variant in arr_a:
			if item is Dictionary:
				var a: ArmyData = ArmyData.from_dict(item as Dictionary)
				world.armies[a.id] = a

	var raw_fleets: Variant = data.get("fleets", [])
	if raw_fleets is Array:
		var arr_f: Array = raw_fleets as Array
		for item: Variant in arr_f:
			if item is Dictionary:
				var f: FleetData = FleetData.from_dict(item as Dictionary)
				world.fleets[f.id] = f

	var raw_wings: Variant = data.get("air_wings", [])
	if raw_wings is Array:
		var arr_w: Array = raw_wings as Array
		for item: Variant in arr_w:
			if item is Dictionary:
				var w: AirWingData = AirWingData.from_dict(item as Dictionary)
				world.air_wings[w.id] = w

	var raw_orders: Variant = data.get("pending_orders", [])
	if raw_orders is Array:
		var arr_o: Array = raw_orders as Array
		for item: Variant in arr_o:
			if item is Dictionary:
				world.pending_orders.append(OrderData.from_dict(item as Dictionary))

	var raw_reports: Variant = data.get("battle_reports", [])
	if raw_reports is Array:
		var arr_r: Array = raw_reports as Array
		for item: Variant in arr_r:
			if item is Dictionary:
				world.battle_reports.append((item as Dictionary).duplicate(true))

	var raw_ud: Variant = data.get("unit_defs", {})
	if raw_ud is Dictionary:
		world.unit_defs = (raw_ud as Dictionary).duplicate(true)

	var raw_bd: Variant = data.get("building_defs", {})
	if raw_bd is Dictionary:
		world.building_defs = (raw_bd as Dictionary).duplicate(true)

	var raw_td: Variant = data.get("tech_defs", {})
	if raw_td is Dictionary:
		world.tech_defs = (raw_td as Dictionary).duplicate(true)

	var raw_id: Variant = data.get("ideology_defs", {})
	if raw_id is Dictionary:
		world.ideology_defs = (raw_id as Dictionary).duplicate(true)

	var raw_pd: Variant = data.get("policy_defs", {})
	if raw_pd is Dictionary:
		world.policy_defs = (raw_pd as Dictionary).duplicate(true)

	var raw_ed: Variant = data.get("event_defs", [])
	if raw_ed is Array:
		for item: Variant in (raw_ed as Array):
			if item is Dictionary:
				world.event_defs.append((item as Dictionary).duplicate(true))

	var raw_dip: Variant = data.get("diplomacy", {})
	if raw_dip is Dictionary:
		var src_dip: Dictionary = raw_dip as Dictionary
		for dk: Variant in src_dip.keys():
			if src_dip[dk] is Dictionary:
				var rec: Dictionary = (src_dip[dk] as Dictionary).duplicate(true)
				rec["relations"] = int(rec.get("relations", 0))
				rec["truce_until_turn"] = int(rec.get("truce_until_turn", 0))
				rec["war_start_turn"] = int(rec.get("war_start_turn", 0))
				world.diplomacy[String(dk)] = rec

	var raw_te: Variant = data.get("triggered_events", [])
	if raw_te is Array:
		for item: Variant in (raw_te as Array):
			world.triggered_events.append(String(item))

	var raw_pe: Variant = data.get("pending_events", [])
	if raw_pe is Array:
		for item: Variant in (raw_pe as Array):
			if item is Dictionary:
				world.pending_events.append((item as Dictionary).duplicate(true))

	world.ai_enabled = bool(data.get("ai_enabled", false))
	world.ai_difficulty = String(data.get("ai_difficulty", "balanced"))
	world.fog_of_war_enabled = bool(data.get("fog_of_war_enabled", true))

	var raw_vis: Variant = data.get("visible_provinces", {})
	if raw_vis is Dictionary:
		var vd: Dictionary = raw_vis as Dictionary
		for kv: Variant in vd.keys():
			world.visible_provinces[int(kv)] = bool(vd[kv])

	var raw_ppo: Variant = data.get("pending_peace_offers", [])
	if raw_ppo is Array:
		for item: Variant in (raw_ppo as Array):
			if item is Dictionary:
				var po: Dictionary = (item as Dictionary).duplicate(true)
				po["turn"] = int(po.get("turn", 1))
				po["ai_war_score"] = int(po.get("ai_war_score", 0))
				po["player_war_score"] = int(po.get("player_war_score", 0))
				world.pending_peace_offers.append(po)

	var raw_hs: Variant = data.get("history_snapshots", [])
	if raw_hs is Array:
		for item: Variant in (raw_hs as Array):
			if item is Dictionary:
				var snap: Dictionary = (item as Dictionary).duplicate(true)
				snap["turn"] = int(snap.get("turn", 1))
				var raw_ns: Variant = snap.get("nations", {})
				if raw_ns is Dictionary:
					var ns: Dictionary = raw_ns as Dictionary
					for n_key: Variant in ns.keys():
						if ns[n_key] is Dictionary:
							var n_entry: Dictionary = ns[n_key] as Dictionary
							n_entry["provinces"] = int(n_entry.get("provinces", 0))
							n_entry["army_strength"] = int(n_entry.get("army_strength", 0))
							n_entry["treasury"] = int(n_entry.get("treasury", 0))
							n_entry["techs"] = int(n_entry.get("techs", 0))
				world.history_snapshots.append(snap)

	world.peace_treaties_signed = int(data.get("peace_treaties_signed", 0))
	world.campaign_outcome = String(data.get("campaign_outcome", ""))
	world.total_battles_fought = int(data.get("total_battles_fought", 0))
	world.era_summary = String(data.get("era_summary", ""))

	var raw_hw: Variant = data.get("historical_wars", [])
	if raw_hw is Array:
		for item: Variant in (raw_hw as Array):
			if item is Dictionary:
				world.historical_wars.append((item as Dictionary).duplicate(true))

	var raw_wc: Variant = data.get("war_chronicle", [])
	if raw_wc is Array:
		for item: Variant in (raw_wc as Array):
			if item is Dictionary:
				var c_rec: Dictionary = (item as Dictionary).duplicate(true)
				if c_rec.has("turn"):
					c_rec["turn"] = int(c_rec["turn"])
				if c_rec.has("province_id"):
					c_rec["province_id"] = int(c_rec["province_id"])
				if c_rec.has("losses"):
					c_rec["losses"] = int(c_rec["losses"])
				if c_rec.has("annexed_count"):
					c_rec["annexed_count"] = int(c_rec["annexed_count"])
				world.war_chronicle.append(c_rec)

	var raw_ph: Variant = data.get("province_history", {})
	if raw_ph is Dictionary:
		var ph_dict: Dictionary = raw_ph as Dictionary
		for pk_v: Variant in ph_dict.keys():
			if ph_dict[pk_v] is Array:
				var p_arr: Array = []
				for h_v: Variant in (ph_dict[pk_v] as Array):
					if h_v is Dictionary:
						var h_rec: Dictionary = (h_v as Dictionary).duplicate(true)
						if h_rec.has("turn"):
							h_rec["turn"] = int(h_rec["turn"])
						p_arr.append(h_rec)
				world.province_history[String(pk_v)] = p_arr

	world._tech_def_cache.clear()
	return world
