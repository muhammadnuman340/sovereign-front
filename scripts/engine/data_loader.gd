class_name DataLoader
extends RefCounted
## Mod-ready, data-driven loader for scenario JSON, unit/tech/policy/event definitions,
## and binary map assets. Checks user://mods/<mod>/ overrides before falling back to res://.

const MODS_ROOT: String = "user://mods"
const SCENARIOS_ROOT: String = "res://scenarios"
const DATA_ROOT: String = "res://data"


static func resolve_asset_path(
	filename: String,
	scenario_id: String = "default",
	active_mods: PackedStringArray = PackedStringArray()
) -> String:
	var i: int = active_mods.size() - 1
	while i >= 0:
		var mod_id: String = active_mods[i]
		var scenario_override: String = "%s/%s/scenarios/%s/%s" % [MODS_ROOT, mod_id, scenario_id, filename]
		if FileAccess.file_exists(scenario_override):
			return scenario_override
		var root_override: String = "%s/%s/%s" % [MODS_ROOT, mod_id, filename]
		if FileAccess.file_exists(root_override):
			return root_override
		i -= 1
	return "%s/%s/%s" % [SCENARIOS_ROOT, scenario_id, filename]


static func resolve_data_path(
	filename: String,
	active_mods: PackedStringArray = PackedStringArray()
) -> String:
	var i: int = active_mods.size() - 1
	while i >= 0:
		var mod_id: String = active_mods[i]
		var mod_override: String = "%s/%s/data/%s" % [MODS_ROOT, mod_id, filename]
		if FileAccess.file_exists(mod_override):
			return mod_override
		i -= 1
	return "%s/%s" % [DATA_ROOT, filename]


static func discover_mods() -> Array[Dictionary]:
	var mods: Array[Dictionary] = []
	if not DirAccess.dir_exists_absolute(MODS_ROOT):
		return mods
	var dir: DirAccess = DirAccess.open(MODS_ROOT)
	if dir == null:
		return mods
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and (not entry.begins_with(".")):
			var manifest_path: String = "%s/%s/mod.json" % [MODS_ROOT, entry]
			var display_name: String = entry
			var version: String = "1.0.0"
			if FileAccess.file_exists(manifest_path):
				var manifest: Dictionary = load_json_dict(manifest_path)
				display_name = String(manifest.get("name", entry))
				version = String(manifest.get("version", "1.0.0"))
			mods.append({
				"id": entry,
				"name": display_name,
				"version": version,
				"path": "%s/%s" % [MODS_ROOT, entry],
			})
		entry = dir.get_next()
	dir.list_dir_end()
	return mods


static func load_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		push_error("DataLoader: Missing JSON file at %s" % path)
		return {}
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("DataLoader: Unable to open JSON file at %s" % path)
		return {}
	var text: String = file.get_as_text()
	file.close()
	var json: JSON = JSON.new()
	var err: Error = json.parse(text)
	if err != OK:
		push_error("DataLoader: JSON parse error in %s at line %d: %s" % [path, json.get_error_line(), json.get_error_message()])
		return {}
	var parsed: Variant = json.data
	if parsed is Dictionary:
		return parsed as Dictionary
	push_error("DataLoader: Root JSON value in %s is not a Dictionary" % path)
	return {}


static func load_world_state(
	scenario_id: String = "default",
	active_mods: PackedStringArray = PackedStringArray()
) -> WorldState:
	var prov_path: String = resolve_asset_path("provinces.json", scenario_id, active_mods)
	var scen_path: String = resolve_asset_path("scenario.json", scenario_id, active_mods)
	var units_path: String = resolve_data_path("units.json", active_mods)
	var tech_path: String = resolve_data_path("tech_tree.json", active_mods)
	var policies_path: String = resolve_data_path("policies.json", active_mods)
	var events_path: String = resolve_data_path("events.json", active_mods)

	var prov_doc: Dictionary = load_json_dict(prov_path)
	var scen_doc: Dictionary = load_json_dict(scen_path)
	if prov_doc.is_empty() or scen_doc.is_empty():
		return null

	var world: WorldState = WorldState.new()
	world.schema_version = String(scen_doc.get("schema_version", prov_doc.get("schema_version", "1.0.0")))
	world.scenario_id = String(scen_doc.get("scenario_id", scenario_id))
	world.scenario_name = String(scen_doc.get("name", scenario_id))
	world.map_width = int(prov_doc.get("map_width", 2048))
	world.map_height = int(prov_doc.get("map_height", 1024))
	world.turn_number = int(scen_doc.get("start_turn", 1))
	world.year = int(scen_doc.get("start_year", 1936))
	world.month = int(scen_doc.get("start_month", 1))
	world.player_nation_id = String(scen_doc.get("player_nation_id", "valoria"))

	if FileAccess.file_exists(units_path):
		var units_doc: Dictionary = load_json_dict(units_path)
		var raw_ud: Variant = units_doc.get("units", {})
		if raw_ud is Dictionary:
			world.unit_defs = raw_ud as Dictionary
		var raw_bd: Variant = units_doc.get("buildings", {})
		if raw_bd is Dictionary:
			world.building_defs = raw_bd as Dictionary

	if FileAccess.file_exists(tech_path):
		world.tech_defs = load_json_dict(tech_path)

	if FileAccess.file_exists(policies_path):
		var pol_doc: Dictionary = load_json_dict(policies_path)
		var raw_id: Variant = pol_doc.get("ideologies", {})
		if raw_id is Dictionary:
			world.ideology_defs = raw_id as Dictionary
		var raw_pols: Variant = pol_doc.get("policies", [])
		if raw_pols is Array:
			for item: Variant in (raw_pols as Array):
				if item is Dictionary:
					var pd: Dictionary = item as Dictionary
					var pid: String = String(pd.get("id", ""))
					if pid != "":
						world.policy_defs[pid] = pd

	if FileAccess.file_exists(events_path):
		var ev_doc: Dictionary = load_json_dict(events_path)
		var raw_evs: Variant = ev_doc.get("events", [])
		if raw_evs is Array:
			for item: Variant in (raw_evs as Array):
				if item is Dictionary:
					world.event_defs.append(item as Dictionary)

	var raw_provinces: Variant = prov_doc.get("provinces", [])
	if raw_provinces is Array:
		for item: Variant in (raw_provinces as Array):
			if item is Dictionary:
				var p_data: ProvinceData = ProvinceData.from_dict(item as Dictionary)
				world.provinces[p_data.id] = p_data
				world.ordered_province_ids.append(p_data.id)
	world.ordered_province_ids.sort()

	var raw_nations: Variant = scen_doc.get("nations", [])
	if raw_nations is Array:
		for item: Variant in (raw_nations as Array):
			if item is Dictionary:
				var n_data: NationData = NationData.from_dict(item as Dictionary)
				n_data.ideology = PolicyEngine.normalize_ideology(n_data.ideology)
				world.nations[n_data.id] = n_data
				world.ordered_nation_ids.append(n_data.id)
				for p_id: int in n_data.starting_provinces:
					var prov: ProvinceData = world.get_province(p_id)
					if prov != null and (not prov.is_sea):
						prov.owner_id = n_data.id
						prov.occupier_id = n_data.id

	# Initialize pairwise diplomacy records before applying starting wars/occupations.
	for i: int in range(world.ordered_nation_ids.size()):
		for j: int in range(i + 1, world.ordered_nation_ids.size()):
			DiplomacyEngine.get_relation_record(world, world.ordered_nation_ids[i], world.ordered_nation_ids[j])

	var raw_occupations: Variant = scen_doc.get("active_occupations", [])
	if raw_occupations is Array:
		for item: Variant in (raw_occupations as Array):
			if item is Dictionary:
				var occ_dict: Dictionary = item as Dictionary
				var p_id: int = int(occ_dict.get("province_id", -1))
				var occ_id: String = String(occ_dict.get("occupier_id", ""))
				if p_id > 0 and occ_id != "":
					var prov: ProvinceData = world.get_province(p_id)
					if prov != null and prov.owner_id != "" and prov.owner_id != occ_id:
						DiplomacyEngine.declare_war(world, occ_id, prov.owner_id)
					world.set_occupier(p_id, occ_id)

	if not world.nations.has(world.player_nation_id) and (not world.ordered_nation_ids.is_empty()):
		world.player_nation_id = world.ordered_nation_ids[0]

	_seed_starting_infrastructure_and_forces(world)
	world.ai_enabled = true
	SupplyEngine.recompute_all_supply(world)
	for nat_id: String in world.ordered_nation_ids:
		TechEngine.compute_research_points(world, nat_id)
	TurnEngine.compute_economy_preview(world)
	FogEngine.compute_visibility(world, world.player_nation_id)
	world.record_history_snapshot()
	return world


static func load_world(
	scenario_id: String = "default",
	active_mods: PackedStringArray = PackedStringArray()
) -> WorldState:
	return load_world_state(scenario_id, active_mods)


static func _seed_starting_infrastructure_and_forces(world: WorldState) -> void:
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		var cap: ProvinceData = world.get_province(nat.capital_id)
		if cap != null and (not cap.is_sea):
			cap.industry_lvl = 2
			cap.infra_lvl = 3
			cap.fort_lvl = 1
			cap.airbase_lvl = 1
			if cap.is_coastal:
				cap.port_lvl = 1

			var cap_army: ArmyData = ArmyData.new()
			cap_army.id = world.allocate_uid("arm")
			cap_army.nation_id = nat_id
			cap_army.province_id = cap.id
			cap_army.add_regiment("infantry", 3000)
			if nat_id == world.player_nation_id or nat_id in ["solaria", "iron_pact", "aurelia"]:
				cap_army.add_regiment("armor", 750)
				cap_army.add_regiment("artillery", 600)
			cap_army.entrenchment = 1
			world.armies[cap_army.id] = cap_army

			if nat_id == world.player_nation_id or nat_id in ["solaria", "iron_pact", "aurelia"]:
				var wing: AirWingData = AirWingData.new()
				wing.id = world.allocate_uid("air")
				wing.nation_id = nat_id
				wing.base_province_id = cap.id
				wing.add_aircraft(25)
				world.air_wings[wing.id] = wing

		var front_id: int = _find_border_province(world, nat_id, nat.capital_id)
		if front_id > 0:
			var front_army: ArmyData = ArmyData.new()
			front_army.id = world.allocate_uid("arm")
			front_army.nation_id = nat_id
			front_army.province_id = front_id
			front_army.add_regiment("infantry", 3000)
			if nat_id == world.player_nation_id:
				front_army.add_regiment("artillery", 600)
			world.armies[front_army.id] = front_army

		var coastal_id: int = _find_coastal_province(world, nat_id, cap.id if cap != null else -1)
		if coastal_id > 0:
			var c_prov: ProvinceData = world.get_province(coastal_id)
			if c_prov != null and c_prov.port_lvl < 1:
				c_prov.port_lvl = 1
			if nat_id in [world.player_nation_id, "nordmark", "aurelia", "corsair", "myrthos"]:
				if c_prov != null and (not c_prov.adjacent_sea_zones.is_empty()):
					var sea_id: int = c_prov.adjacent_sea_zones[0]
					if world.get_nation_fleet_in_sea_zone(nat_id, sea_id) == null:
						var fleet: FleetData = FleetData.new()
						fleet.id = world.allocate_uid("flt")
						fleet.nation_id = nat_id
						fleet.sea_zone_id = sea_id
						fleet.add_ships(5)
						world.fleets[fleet.id] = fleet


static func _find_border_province(world: WorldState, nation_id: String, exclude_id: int) -> int:
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea or prov.controller_id != nation_id or prov.id == exclude_id:
			continue
		for n_id: int in prov.neighbors:
			var nb: ProvinceData = world.get_province(n_id)
			if nb != null and (not nb.is_sea) and nb.controller_id != nation_id:
				return prov.id
	return -1


static func _find_coastal_province(world: WorldState, nation_id: String, prefer_id: int) -> int:
	if prefer_id > 0:
		var pref: ProvinceData = world.get_province(prefer_id)
		if pref != null and pref.controller_id == nation_id and pref.is_coastal and (not pref.adjacent_sea_zones.is_empty()):
			return pref.id
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov != null and (not prov.is_sea) and prov.controller_id == nation_id and prov.is_coastal and (not prov.adjacent_sea_zones.is_empty()):
			return prov.id
	return -1
