class_name CombatResolver
extends RefCounted
## Deterministic combined-arms land and naval combat resolver.
## Feeds TechEngine modifiers directly into battles and outputs structured BattleReports.

const AMPHIBIOUS_PENALTY: float = 0.35

const TERRAIN_DEFENSE_MULT: Dictionary = {
	"plains": 1.00,
	"forest": 1.15,
	"hills": 1.25,
	"mountains": 1.40,
	"urban": 1.20,
	"marsh": 1.20,
	"desert": 1.05,
}


static func get_terrain_defense_multiplier(terrain: String) -> float:
	if TERRAIN_DEFENSE_MULT.has(terrain):
		return float(TERRAIN_DEFENSE_MULT[terrain])
	return 1.0


static func _get_unit_stat(world: WorldState, unit_type: String, stat_key: String, fallback: float) -> float:
	if world.unit_defs.has(unit_type):
		var def: Dictionary = world.unit_defs[unit_type] as Dictionary
		return float(def.get(stat_key, fallback))
	return fallback


static func _get_unit_strength_per_unit(world: WorldState, unit_type: String, fallback: float) -> float:
	if world.unit_defs.has(unit_type):
		var def: Dictionary = world.unit_defs[unit_type] as Dictionary
		return maxf(1.0, float(def.get("strength_per_unit", fallback)))
	return fallback


static func compute_army_raw_attack(world: WorldState, army: ArmyData) -> float:
	var inf_eq: float = float(army.infantry) / _get_unit_strength_per_unit(world, "infantry", 1500.0)
	var arm_eq: float = float(army.armor) / _get_unit_strength_per_unit(world, "armor", 750.0)
	var art_eq: float = float(army.artillery) / _get_unit_strength_per_unit(world, "artillery", 600.0)
	return (
		inf_eq * _get_unit_stat(world, "infantry", "attack", 10.0)
		+ arm_eq * _get_unit_stat(world, "armor", "attack", 22.0)
		+ art_eq * _get_unit_stat(world, "artillery", "attack", 16.0)
	)


static func compute_army_raw_defense(world: WorldState, army: ArmyData) -> float:
	var inf_eq: float = float(army.infantry) / _get_unit_strength_per_unit(world, "infantry", 1500.0)
	var arm_eq: float = float(army.armor) / _get_unit_strength_per_unit(world, "armor", 750.0)
	var art_eq: float = float(army.artillery) / _get_unit_strength_per_unit(world, "artillery", 600.0)
	return (
		inf_eq * _get_unit_stat(world, "infantry", "defense", 13.0)
		+ arm_eq * _get_unit_stat(world, "armor", "defense", 14.0)
		+ art_eq * _get_unit_stat(world, "artillery", "defense", 9.0)
	)


static func compute_army_fort_reduction(world: WorldState, army: ArmyData) -> float:
	var art_eq: float = float(army.artillery) / _get_unit_strength_per_unit(world, "artillery", 600.0)
	var arm_eq: float = float(army.armor) / _get_unit_strength_per_unit(world, "armor", 750.0)
	var tech_bonus: float = 0.0
	var nat: NationData = world.get_nation(army.nation_id)
	if nat != null:
		tech_bonus = float(TechEngine.get_nation_modifiers(world, nat).get("artillery_fort_damage_bonus", 0.0))
	var reduction: float = (
		art_eq * (_get_unit_stat(world, "artillery", "fort_damage", 0.45) + tech_bonus) * 0.55
		+ arm_eq * _get_unit_stat(world, "armor", "fort_damage", 0.15) * 0.25
	)
	return clampf(reduction, 0.0, 0.85)


static func compute_armor_breakthrough(world: WorldState, army: ArmyData) -> float:
	var arm_eq: float = float(army.armor) / _get_unit_strength_per_unit(world, "armor", 750.0)
	if arm_eq <= 0.0:
		return 0.0
	var tech_bonus: float = 0.0
	var nat: NationData = world.get_nation(army.nation_id)
	if nat != null:
		tech_bonus = float(TechEngine.get_nation_modifiers(world, nat).get("armor_breakthrough_bonus", 0.0))
	var bonus: float = arm_eq * (_get_unit_stat(world, "armor", "breakthrough", 0.25) + tech_bonus) * 0.50
	return clampf(bonus, 0.0, 0.55)


static func has_friendly_fleet_support(world: WorldState, nation_id: String, target_prov: ProvinceData) -> bool:
	if target_prov == null or (not target_prov.is_coastal):
		return false
	for s_id: int in target_prov.adjacent_sea_zones:
		if world.get_nation_fleet_in_sea_zone(nation_id, s_id) != null:
			return true
	return false


static func resolve_land_battle(
	world: WorldState,
	attacker: ArmyData,
	defender: ArmyData,
	target_prov: ProvinceData,
	is_amphibious: bool,
	attacker_air_bonus: float,
	defender_air_bonus: float,
	allow_capture: bool = true
) -> Dictionary:
	var atk_nat: NationData = world.get_nation(attacker.nation_id)
	var def_nat: NationData = world.get_nation(defender.nation_id)
	var atk_mods: Dictionary = TechEngine.get_nation_modifiers(world, atk_nat)
	var def_mods: Dictionary = TechEngine.get_nation_modifiers(world, def_nat)

	var terrain_mult: float = get_terrain_defense_multiplier(target_prov.terrain)
	var base_atk: float = compute_army_raw_attack(world, attacker)
	var base_def: float = compute_army_raw_defense(world, defender)

	# Attacker modifiers.
	var breakthrough_bonus: float = compute_armor_breakthrough(world, attacker)
	var atk_supply_mult: float = (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY) if attacker.out_of_supply else 1.0
	var naval_support: bool = is_amphibious and has_friendly_fleet_support(world, attacker.nation_id, target_prov)
	var air_negates_amphib: bool = is_amphibious and attacker_air_bonus > 0.0
	var amph_scale: float = float(atk_mods.get("amphibious_penalty_scale", 1.0))
	var amph_mult: float = 1.0
	if is_amphibious and (not naval_support) and (not air_negates_amphib):
		amph_mult = 1.0 - (AMPHIBIOUS_PENALTY * amph_scale)

	# Radar defense reduces enemy ground support bonus.
	var atk_radar_red: float = clampf(float(def_mods.get("enemy_air_support_reduction", 0.0)), 0.0, 0.75)
	var def_radar_red: float = clampf(float(atk_mods.get("enemy_air_support_reduction", 0.0)), 0.0, 0.75)
	var eff_atk_air: float = clampf(attacker_air_bonus * (1.0 - atk_radar_red), 0.0, 0.45)
	var eff_def_air: float = clampf(defender_air_bonus * (1.0 - def_radar_red), 0.0, 0.45)
	var atk_air_mult: float = 1.0 + eff_atk_air

	# Defender modifiers.
	var fort_reduction: float = compute_army_fort_reduction(world, attacker)
	var fort_bonus: float = float(target_prov.fort_lvl) * 0.12 * (1.0 - fort_reduction)
	var trench_tech: float = float(def_mods.get("max_entrench_bonus", 0.0))
	var entrench_bonus: float = float(clampi(defender.entrenchment, 0, 3)) * 0.10
	if defender.entrenchment > 0:
		entrench_bonus += trench_tech
	var def_supply_mult: float = (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY) if defender.out_of_supply else 1.0
	var def_air_mult: float = 1.0 + eff_def_air

	var effective_atk: float = maxf(1.0, base_atk * (1.0 + breakthrough_bonus) * atk_supply_mult * amph_mult * atk_air_mult)
	var effective_def: float = maxf(1.0, base_def * terrain_mult * (1.0 + fort_bonus + entrench_bonus) * def_supply_mult * def_air_mult)

	var ratio: float = effective_atk / effective_def
	var attacker_won: bool = ratio >= 1.0

	var atk_start: int = attacker.get_total_strength()
	var def_start: int = defender.get_total_strength()

	var atk_loss_frac: float = clampf(0.18 / maxf(ratio, 0.35), 0.05, 0.55)
	var def_loss_frac: float = clampf(0.22 * minf(ratio, 2.5), 0.06, 0.65)
	if defender.out_of_supply:
		def_loss_frac = clampf(def_loss_frac + 0.15, 0.0, 0.80)

	var atk_losses: int = attacker.apply_losses(int(round(float(atk_start) * atk_loss_frac)))
	var def_losses: int = defender.apply_losses(int(round(float(def_start) * def_loss_frac)))

	var captured: bool = false
	var defender_destroyed: bool = false

	if attacker_won:
		if defender.get_total_strength() > 0:
			var retreat_id: int = _find_retreat_province(world, defender.nation_id, target_prov)
			if retreat_id > 0:
				var existing: ArmyData = world.get_nation_army_in_province(defender.nation_id, retreat_id)
				if existing != null and existing.id != defender.id:
					existing.merge_from(defender)
					world.armies.erase(defender.id)
				else:
					defender.province_id = retreat_id
					defender.entrenchment = 0
					defender.moved_this_turn = true
			else:
				def_losses += defender.get_total_strength()
				defender.apply_losses(defender.get_total_strength())
				world.armies.erase(defender.id)
				defender_destroyed = true
		else:
			world.armies.erase(defender.id)
			defender_destroyed = true

		if attacker.get_total_strength() > 0:
			if allow_capture:
				var merge_target: ArmyData = world.get_nation_army_in_province(attacker.nation_id, target_prov.id)
				if merge_target != null and merge_target.id != attacker.id:
					merge_target.merge_from(attacker)
					merge_target.moved_this_turn = true
					world.armies.erase(attacker.id)
				else:
					attacker.province_id = target_prov.id
					attacker.entrenchment = 0
					attacker.moved_this_turn = true
				target_prov.controller_id = attacker.nation_id
				captured = true
		else:
			world.armies.erase(attacker.id)
	else:
		if attacker.get_total_strength() <= 0:
			world.armies.erase(attacker.id)
		else:
			attacker.moved_this_turn = true
		if defender.get_total_strength() <= 0:
			world.armies.erase(defender.id)
			defender_destroyed = true

	DiplomacyEngine.record_battle_outcome(world, attacker.nation_id if attacker_won else defender.nation_id, defender.nation_id if attacker_won else attacker.nation_id)

	if atk_nat != null:
		var atk_we_mult: float = float(PolicyEngine.get_nation_policy_modifiers(world, atk_nat).get("war_exhaustion_gain_mult", 1.0))
		atk_nat.war_exhaustion = clampf(atk_nat.war_exhaustion + (float(atk_losses) / 180000.0) * atk_we_mult, 0.0, 1.0)
	if def_nat != null:
		var def_we_mult: float = float(PolicyEngine.get_nation_policy_modifiers(world, def_nat).get("war_exhaustion_gain_mult", 1.0))
		def_nat.war_exhaustion = clampf(def_nat.war_exhaustion + (float(def_losses) / 150000.0) * def_we_mult, 0.0, 1.0)

	return {
		"domain": "land",
		"province_id": target_prov.id,
		"province_name": target_prov.name,
		"attacker_id": attacker.nation_id,
		"defender_id": defender.nation_id,
		"attacker_won": attacker_won,
		"captured": captured,
		"defender_destroyed": defender_destroyed,
		"attacker_losses": atk_losses,
		"defender_losses": def_losses,
		"effective_attack": snappedf(effective_atk, 0.1),
		"effective_defense": snappedf(effective_def, 0.1),
		"modifiers": {
			"terrain": target_prov.terrain,
			"terrain_mult": terrain_mult,
			"fort_lvl": target_prov.fort_lvl,
			"fort_bonus": snappedf(fort_bonus, 0.01),
			"fort_reduction": snappedf(fort_reduction, 0.01),
			"entrenchment": defender.entrenchment,
			"entrench_bonus": snappedf(entrench_bonus, 0.01),
			"breakthrough_bonus": snappedf(breakthrough_bonus, 0.01),
			"attacker_out_of_supply": attacker.out_of_supply,
			"attacker_supply_mult": atk_supply_mult,
			"defender_out_of_supply": defender.out_of_supply,
			"defender_supply_mult": def_supply_mult,
			"is_amphibious": is_amphibious,
			"amphibious_mult": amph_mult,
			"naval_support": naval_support,
			"attacker_air_bonus": snappedf(eff_atk_air, 0.01),
			"defender_air_bonus": snappedf(eff_def_air, 0.01),
		},
	}


static func resolve_naval_battle(
	world: WorldState,
	attacker: FleetData,
	defender: FleetData,
	sea_zone: ProvinceData,
	allow_advance: bool = true
) -> Dictionary:
	var atk_nat: NationData = world.get_nation(attacker.nation_id)
	var def_nat: NationData = world.get_nation(defender.nation_id)
	var atk_f_bonus: float = float(TechEngine.get_nation_modifiers(world, atk_nat).get("fleet_power_bonus", 0.0))
	var def_f_bonus: float = float(TechEngine.get_nation_modifiers(world, def_nat).get("fleet_power_bonus", 0.0))

	var atk_power: float = float(attacker.ships) * _get_unit_stat(world, "fleet", "attack", 18.0) * (1.0 + atk_f_bonus)
	var def_power: float = float(defender.ships) * _get_unit_stat(world, "fleet", "defense", 18.0) * (1.0 + def_f_bonus)
	if attacker.out_of_supply:
		atk_power *= (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY)
	if defender.out_of_supply:
		def_power *= (1.0 - SupplyEngine.OUT_OF_SUPPLY_PENALTY)

	var ratio: float = maxf(0.1, atk_power) / maxf(0.1, def_power)
	var attacker_won: bool = ratio >= 1.0
	var atk_losses: int = attacker.apply_losses(maxi(1, int(round(float(attacker.ships) * clampf(0.28 / maxf(ratio, 0.4), 0.1, 0.7)))))
	var def_losses: int = defender.apply_losses(maxi(1, int(round(float(defender.ships) * clampf(0.32 * minf(ratio, 2.2), 0.1, 0.8)))))

	if attacker_won:
		if defender.ships <= 0:
			world.fleets.erase(defender.id)
		else:
			var retreat_sea: int = _find_retreat_sea(world, defender.nation_id, sea_zone)
			if retreat_sea > 0:
				defender.sea_zone_id = retreat_sea
			else:
				world.fleets.erase(defender.id)
		if attacker.ships > 0:
			if allow_advance:
				var merge_f: FleetData = world.get_nation_fleet_in_sea_zone(attacker.nation_id, sea_zone.id)
				if merge_f != null and merge_f.id != attacker.id:
					merge_f.merge_from(attacker)
					merge_f.moved_this_turn = true
					world.fleets.erase(attacker.id)
				else:
					attacker.sea_zone_id = sea_zone.id
					attacker.moved_this_turn = true
		else:
			world.fleets.erase(attacker.id)
	else:
		if attacker.ships <= 0:
			world.fleets.erase(attacker.id)
		if defender.ships <= 0:
			world.fleets.erase(defender.id)

	DiplomacyEngine.record_battle_outcome(world, attacker.nation_id if attacker_won else defender.nation_id, defender.nation_id if attacker_won else attacker.nation_id)

	return {
		"domain": "naval",
		"province_id": sea_zone.id,
		"province_name": sea_zone.name,
		"attacker_id": attacker.nation_id,
		"defender_id": defender.nation_id,
		"attacker_won": attacker_won,
		"captured": false,
		"defender_destroyed": defender.ships <= 0,
		"attacker_losses": atk_losses,
		"defender_losses": def_losses,
		"effective_attack": snappedf(atk_power, 0.1),
		"effective_defense": snappedf(def_power, 0.1),
		"modifiers": {
			"terrain": sea_zone.terrain,
			"attacker_out_of_supply": attacker.out_of_supply,
			"defender_out_of_supply": defender.out_of_supply,
		},
	}


static func _find_retreat_province(world: WorldState, nation_id: String, from_prov: ProvinceData) -> int:
	for n_id: int in from_prov.neighbors:
		var nb: ProvinceData = world.get_province(n_id)
		if nb != null and (not nb.is_sea) and nb.controller_id == nation_id:
			return n_id
	return -1


static func _find_retreat_sea(world: WorldState, nation_id: String, from_sea: ProvinceData) -> int:
	for n_id: int in from_sea.neighbors:
		var nb: ProvinceData = world.get_province(n_id)
		if nb != null and nb.is_sea and (not SupplyEngine.is_sea_zone_blockaded_for(world, n_id, nation_id)):
			return n_id
	return -1
