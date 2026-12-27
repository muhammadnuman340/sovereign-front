class_name DataLoader
extends RefCounted
## Mod-ready, data-driven loader for scenario JSON, unit/tech/policy/event definitions,
## and binary map assets. Checks user://mods/<mod>/ overrides before falling back to res://.

const MODS_ROOT: String = "user://mods"
const SCENARIOS_ROOT: String = "res://scenarios"
const DATA_ROOT: String = "res://data"
const BUILTIN_SCENARIO_FALLBACKS: Array[String] = ["world_1936", "europe_1936", "americas_1861", "east_asia_1860", "gunpowder_empires_1526"]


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
	var scen_path: String = "%s/%s/%s" % [SCENARIOS_ROOT, scenario_id, filename]
	if FileAccess.file_exists(scen_path) or scenario_id == "default":
		return scen_path
	return "%s/default/%s" % [SCENARIOS_ROOT, filename]


static func resolve_data_path(
	filename: String,
	active_mods: PackedStringArray = PackedStringArray(),
	scenario_id: String = "default"
) -> String:
	var i: int = active_mods.size() - 1
	while i >= 0:
		var mod_id: String = active_mods[i]
		var scen_mod_override: String = "%s/%s/scenarios/%s/data/%s" % [MODS_ROOT, mod_id, scenario_id, filename]
		if FileAccess.file_exists(scen_mod_override):
			return scen_mod_override
		var mod_override: String = "%s/%s/data/%s" % [MODS_ROOT, mod_id, filename]
		if FileAccess.file_exists(mod_override):
			return mod_override
		i -= 1
	var scen_data_path: String = "%s/%s/data/%s" % [SCENARIOS_ROOT, scenario_id, filename]
	if FileAccess.file_exists(scen_data_path):
		return scen_data_path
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


static func discover_scenarios() -> Dictionary:
	var scenarios: Array[Dictionary] = [{
		"id": "default",
		"title": "Shattered Crowns — 1936",
		"author": "Core Campaign",
		"description": "Default 10-nation 1936 grand strategy scenario.",
		"mod_id": "",
		"active_mods": PackedStringArray(),
		"builtin": true,
	}]
	var warnings: Array[String] = []
	var builtin_index_by_id: Dictionary = {}

	# 1. Discover built-in scenarios in res://scenarios/ (excluding "default").
	var builtin_slugs: Array[String] = []
	if DirAccess.dir_exists_absolute(SCENARIOS_ROOT):
		var sdir: DirAccess = DirAccess.open(SCENARIOS_ROOT)
		if sdir != null:
			sdir.list_dir_begin()
			var sentry: String = sdir.get_next()
			while sentry != "":
				if sdir.current_is_dir() and (not sentry.begins_with(".")) and sentry != "default":
					if not builtin_slugs.has(sentry):
						builtin_slugs.append(sentry)
				sentry = sdir.get_next()
			sdir.list_dir_end()
	var ordered_builtin: Array[String] = []
	for fb_slug: String in BUILTIN_SCENARIO_FALLBACKS:
		if builtin_slugs.has(fb_slug) or FileAccess.file_exists("%s/%s/scenario.json" % [SCENARIOS_ROOT, fb_slug]):
			if not ordered_builtin.has(fb_slug):
				ordered_builtin.append(fb_slug)
	for extra_slug: String in builtin_slugs:
		if not ordered_builtin.has(extra_slug):
			ordered_builtin.append(extra_slug)
	builtin_slugs = ordered_builtin

	for b_slug: String in builtin_slugs:
		var b_scen_path: String = "%s/%s/scenario.json" % [SCENARIOS_ROOT, b_slug]
		if not FileAccess.file_exists(b_scen_path):
			continue
		var bf: FileAccess = FileAccess.open(b_scen_path, FileAccess.READ)
		if bf == null:
			warnings.append("Skipped built-in scenario '%s': unreadable scenario.json" % b_slug)
			continue
		var btext: String = bf.get_as_text()
		bf.close()
		var bjson: JSON = JSON.new()
		if bjson.parse(btext) != OK or (not (bjson.data is Dictionary)):
			warnings.append("Skipped built-in scenario '%s': malformed JSON" % b_slug)
			continue
		var bdoc: Dictionary = bjson.data as Dictionary
		var b_err: String = _validate_scenario_mod_doc(bdoc)
		if b_err != "":
			warnings.append("Skipped built-in scenario '%s': %s" % [b_slug, b_err])
			continue
		var b_title: String = String(bdoc.get("name", b_slug))
		var b_author: String = "Sovereign Front"
		var b_desc: String = "Built-in historical scenario."
		var b_meta_path: String = "%s/%s/mod_meta.json" % [SCENARIOS_ROOT, b_slug]
		if FileAccess.file_exists(b_meta_path):
			var bmf: FileAccess = FileAccess.open(b_meta_path, FileAccess.READ)
			if bmf != null:
				var bmj: JSON = JSON.new()
				if bmj.parse(bmf.get_as_text()) == OK and (bmj.data is Dictionary):
					var bmd: Dictionary = bmj.data as Dictionary
					b_title = String(bmd.get("title", b_title))
					b_author = String(bmd.get("author", b_author))
					b_desc = String(bmd.get("description", b_desc))
				bmf.close()
		builtin_index_by_id[b_slug] = scenarios.size()
		scenarios.append({
			"id": b_slug,
			"title": b_title,
			"author": b_author,
			"description": b_desc,
			"mod_id": "",
			"active_mods": PackedStringArray(),
			"builtin": true,
		})

	# 2. Discover custom mods in user://mods/.
	if not DirAccess.dir_exists_absolute(MODS_ROOT):
		return {"scenarios": scenarios, "warnings": warnings}
	var dir: DirAccess = DirAccess.open(MODS_ROOT)
	if dir == null:
		return {"scenarios": scenarios, "warnings": warnings}
	var mod_entries: Array[String] = []
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if dir.current_is_dir() and (not entry.begins_with(".")):
			mod_entries.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	mod_entries.sort()

	for m_entry: String in mod_entries:
		var scen_path: String = "%s/%s/scenario.json" % [MODS_ROOT, m_entry]
		if not FileAccess.file_exists(scen_path):
			scen_path = "%s/%s/scenarios/default/scenario.json" % [MODS_ROOT, m_entry]
		if not FileAccess.file_exists(scen_path):
			continue
		var f: FileAccess = FileAccess.open(scen_path, FileAccess.READ)
		if f == null:
			warnings.append("Skipped invalid mod '%s': unreadable scenario.json" % m_entry)
			continue
		var text: String = f.get_as_text()
		f.close()
		var json: JSON = JSON.new()
		if json.parse(text) != OK or (not (json.data is Dictionary)):
			warnings.append("Skipped invalid mod '%s': malformed JSON" % m_entry)
			continue
		var doc: Dictionary = json.data as Dictionary
		var valid_err: String = _validate_scenario_mod_doc(doc)
		if valid_err != "":
			warnings.append("Skipped invalid mod '%s': %s" % [m_entry, valid_err])
			continue
		if builtin_index_by_id.has(m_entry):
			var b_idx: int = int(builtin_index_by_id[m_entry])
			scenarios[b_idx]["active_mods"] = PackedStringArray([m_entry])
			continue
		var meta_title: String = String(doc.get("name", m_entry))
		var meta_author: String = "Community Mod"
		var meta_desc: String = "Custom scenario loaded from user://mods/%s" % m_entry
		var meta_path: String = "%s/%s/mod_meta.json" % [MODS_ROOT, m_entry]
		if FileAccess.file_exists(meta_path):
			var mf: FileAccess = FileAccess.open(meta_path, FileAccess.READ)
			if mf != null:
				var mj: JSON = JSON.new()
				if mj.parse(mf.get_as_text()) == OK and (mj.data is Dictionary):
					var md: Dictionary = mj.data as Dictionary
					meta_title = String(md.get("title", meta_title))
					meta_author = String(md.get("author", meta_author))
					meta_desc = String(md.get("description", meta_desc))
				mf.close()
		scenarios.append({
			"id": "default",
			"title": meta_title,
			"author": meta_author,
			"description": meta_desc,
			"mod_id": m_entry,
			"active_mods": PackedStringArray([m_entry]),
			"builtin": false,
		})
	return {"scenarios": scenarios, "warnings": warnings}


static func _validate_scenario_mod_doc(doc: Dictionary) -> String:
	var raw_nations: Variant = doc.get("nations", null)
	if not (raw_nations is Array) or (raw_nations as Array).is_empty():
		return "missing non-empty nations array"
	for item: Variant in (raw_nations as Array):
		if not (item is Dictionary):
			return "invalid nation entry"
		var nd: Dictionary = item as Dictionary
		if String(nd.get("id", "")).strip_edges() == "":
			return "nation missing id"
		if String(nd.get("name", "")).strip_edges() == "":
			return "nation '%s' missing name" % String(nd.get("id", "?"))
		var c_hex: String = String(nd.get("color_hex", ""))
		if c_hex == "" or (not Color.html_is_valid(c_hex)):
			return "nation '%s' has invalid color_hex '%s'" % [String(nd.get("id", "?")), c_hex]
		var raw_fc: Variant = nd.get("flag_colors", [])
		if raw_fc is Array:
			for fh_v: Variant in (raw_fc as Array):
				var fh: String = String(fh_v)
				if fh != "" and (not Color.html_is_valid(fh)):
					return "nation '%s' has invalid flag color '%s'" % [String(nd.get("id", "?")), fh]
		var raw_p: Variant = nd.get("starting_provinces", null)
		if not (raw_p is Array) or (raw_p as Array).is_empty():
			return "nation '%s' has no starting provinces" % String(nd.get("id", "?"))
	return ""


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
	var units_path: String = resolve_data_path("units.json", active_mods, scenario_id)
	var tech_path: String = resolve_data_path("tech_tree.json", active_mods, scenario_id)
	var policies_path: String = resolve_data_path("policies.json", active_mods, scenario_id)
	var events_path: String = resolve_data_path("events.json", active_mods, scenario_id)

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
	world.month = clampi(int(scen_doc.get("start_month", 1)), 1, 12)
	world.player_nation_id = String(scen_doc.get("player_nation_id", "valoria"))
	world.era_summary = String(scen_doc.get("era_summary", scen_doc.get("description", "")))
	var raw_hw: Variant = scen_doc.get("historical_wars", [])
	if raw_hw is Array:
		for hw_v: Variant in (raw_hw as Array):
			if hw_v is Dictionary:
				world.historical_wars.append((hw_v as Dictionary).duplicate(true))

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

	var raw_dip_init: Variant = scen_doc.get("starting_diplomacy", [])
	if raw_dip_init is Array:
		for item: Variant in (raw_dip_init as Array):
			if item is Dictionary:
				var dd: Dictionary = item as Dictionary
				var a_id: String = String(dd.get("a", ""))
				var b_id: String = String(dd.get("b", ""))
				var st: String = String(dd.get("status", DiplomacyEngine.STATUS_NEUTRAL))
				if a_id == "" or b_id == "" or a_id == b_id:
					continue
				if not world.nations.has(a_id) or (not world.nations.has(b_id)):
					continue
				if st == DiplomacyEngine.STATUS_AT_WAR:
					DiplomacyEngine.declare_war(world, a_id, b_id)
					if dd.has("relations"):
						var rec_w: Dictionary = DiplomacyEngine.get_relation_record(world, a_id, b_id)
						rec_w["relations"] = clampi(int(dd["relations"]), -100, 100)
				elif st == DiplomacyEngine.STATUS_ALLIED:
					var rec_a: Dictionary = DiplomacyEngine.get_relation_record(world, a_id, b_id)
					rec_a["status"] = DiplomacyEngine.STATUS_ALLIED
					rec_a["relations"] = clampi(int(dd.get("relations", maxi(int(rec_a.get("relations", 0)), 60))), -100, 100)
				elif st == DiplomacyEngine.STATUS_TRUCE:
					var rec_t: Dictionary = DiplomacyEngine.get_relation_record(world, a_id, b_id)
					rec_t["status"] = DiplomacyEngine.STATUS_TRUCE
					rec_t["truce_until_turn"] = int(dd.get("truce_until_turn", world.turn_number + DiplomacyEngine.TRUCE_DURATION))
					if dd.has("relations"):
						rec_t["relations"] = clampi(int(dd["relations"]), -100, 100)
				elif st == DiplomacyEngine.STATUS_NON_AGGRESSION or st == DiplomacyEngine.STATUS_MILITARY_ACCESS or st == DiplomacyEngine.STATUS_NEUTRAL:
					var rec_o: Dictionary = DiplomacyEngine.get_relation_record(world, a_id, b_id)
					rec_o["status"] = st
					if dd.has("relations"):
						rec_o["relations"] = clampi(int(dd["relations"]), -100, 100)

	if not world.nations.has(world.player_nation_id) and (not world.ordered_nation_ids.is_empty()):
		world.player_nation_id = world.ordered_nation_ids[0]

	var custom_armies: Dictionary = {}
	var raw_sa: Variant = scen_doc.get("starting_armies", {})
	if raw_sa is Dictionary:
		custom_armies = raw_sa as Dictionary

	_seed_starting_infrastructure_and_forces(world, custom_armies)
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


static func validate_and_export_scenario_mod(
	world: WorldState,
	slug: String,
	meta: Dictionary,
	diplomacy_pairs: Array[Dictionary],
	starting_armies: Dictionary,
	mods_root: String = MODS_ROOT
) -> Dictionary:
	var errors: Array[String] = []
	if world == null:
		return {"ok": false, "slug": "", "path": "", "errors": ["World state is null."]}

	var clean_slug: String = _sanitize_slug(slug)
	var owned_by_nation: Dictionary = {}
	for nat_id: String in world.ordered_nation_ids:
		owned_by_nation[nat_id] = []

	var unowned_land: int = 0
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		if owned_by_nation.has(prov.owner_id):
			(owned_by_nation[prov.owner_id] as Array).append(p_id)
		else:
			unowned_land += 1

	if unowned_land > 0:
		errors.append("%d land province(s) have no valid owner." % unowned_land)

	var valid_nation_ids: Dictionary = {}
	var nations_arr: Array[Dictionary] = []
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		if nat.name.strip_edges() == "":
			errors.append("Nation '%s' must have a non-empty name." % nat.id)
			continue
		if nat.color_hex == "" or (not Color.html_is_valid(nat.color_hex)):
			errors.append("Nation '%s' has invalid color '%s'." % [nat.name, nat.color_hex])
			continue
		var p_list: Array = owned_by_nation.get(nat_id, []) as Array
		if p_list.is_empty():
			errors.append("Nation '%s' must own at least 1 land province." % nat.name)
			continue
		var cap: ProvinceData = world.get_province(nat.capital_id)
		if cap == null or cap.is_sea or cap.owner_id != nat_id:
			errors.append("Nation '%s' needs a valid capital province it owns." % nat.name)
			continue

		var f_colors: Array[String] = []
		for ch: String in nat.flag_colors:
			if ch != "" and Color.html_is_valid(ch):
				f_colors.append(ch)
		if f_colors.is_empty():
			f_colors = [nat.color_hex, "#EDE2C8", "#1E2531"]

		var sorted_provs: Array[int] = []
		for pid_v: Variant in p_list:
			sorted_provs.append(int(pid_v))
		sorted_provs.sort()

		valid_nation_ids[nat.id] = true
		nations_arr.append({
			"id": nat.id,
			"name": nat.name.strip_edges(),
			"adjective": nat.adjective.strip_edges() if nat.adjective.strip_edges() != "" else nat.name.strip_edges(),
			"color_hex": nat.color_hex,
			"ideology": PolicyEngine.normalize_ideology(nat.ideology),
			"capital_id": nat.capital_id,
			"treasury": maxi(0, nat.treasury),
			"manpower": maxi(0, nat.manpower),
			"starting_provinces": sorted_provs,
			"flag_pattern": nat.flag_pattern if nat.flag_pattern != "" else "tricolor_v",
			"flag_colors": f_colors,
		})

	if nations_arr.is_empty():
		errors.append("Scenario must contain at least one valid nation.")

	if not errors.is_empty():
		return {"ok": false, "slug": clean_slug, "path": "", "errors": errors}

	# Prune diplomacy pairs and starting armies to only valid nations.
	var pruned_diplo: Array[Dictionary] = []
	for dp: Dictionary in diplomacy_pairs:
		var da: String = String(dp.get("a", ""))
		var db: String = String(dp.get("b", ""))
		if valid_nation_ids.has(da) and valid_nation_ids.has(db) and da != db:
			pruned_diplo.append(dp)
	var pruned_armies: Dictionary = {}
	for ak: Variant in starting_armies.keys():
		var aks: String = String(ak)
		if valid_nation_ids.has(aks):
			pruned_armies[aks] = starting_armies[ak]

	var dir_path: String = "%s/%s" % [mods_root, clean_slug]
	var mk_err: Error = DirAccess.make_dir_recursive_absolute(dir_path)
	if mk_err != OK and (not DirAccess.dir_exists_absolute(dir_path)):
		return {"ok": false, "slug": clean_slug, "path": dir_path, "errors": ["Failed creating mod directory: %s" % dir_path]}

	var title_str: String = String(meta.get("title", clean_slug.replace("_", " ").capitalize())).strip_edges()
	if title_str == "":
		title_str = clean_slug.replace("_", " ").capitalize()

	var scenario_doc: Dictionary = {
		"schema_version": "1.0.0",
		"scenario_id": "default",
		"name": title_str,
		"start_turn": 1,
		"start_year": world.year,
		"start_month": world.month,
		"player_nation_id": nations_arr[0]["id"],
		"nations": nations_arr,
		"active_occupations": [],
		"starting_diplomacy": pruned_diplo,
		"starting_armies": pruned_armies,
	}
	var mod_meta_doc: Dictionary = {
		"schema_version": "1.0.0",
		"slug": clean_slug,
		"title": title_str,
		"author": String(meta.get("author", "Player Editor")),
		"description": String(meta.get("description", "Custom scenario created in Sovereign Front Scenario Editor.")),
	}

	var scen_path: String = "%s/scenario.json" % dir_path
	var sf: FileAccess = FileAccess.open(scen_path, FileAccess.WRITE)
	if sf == null:
		return {"ok": false, "slug": clean_slug, "path": dir_path, "errors": ["Cannot write %s" % scen_path]}
	sf.store_string(JSON.stringify(scenario_doc, "\t", true))
	sf.flush()
	sf.close()

	var meta_path: String = "%s/mod_meta.json" % dir_path
	var mf: FileAccess = FileAccess.open(meta_path, FileAccess.WRITE)
	if mf == null:
		return {"ok": false, "slug": clean_slug, "path": dir_path, "errors": ["Cannot write %s" % meta_path]}
	mf.store_string(JSON.stringify(mod_meta_doc, "\t", true))
	mf.flush()
	mf.close()

	return {"ok": true, "slug": clean_slug, "path": dir_path, "scenario_path": scen_path, "errors": []}


static func _sanitize_slug(raw: String) -> String:
	var s: String = raw.strip_edges().to_lower()
	var out: String = ""
	var has_alnum: bool = false
	for i: int in range(s.length()):
		var ch: String = s.substr(i, 1)
		if (ch >= "a" and ch <= "z") or (ch >= "0" and ch <= "9"):
			out += ch
			has_alnum = true
		elif ch == "_" or ch == "-" or ch == " ":
			if out != "" and (not out.ends_with("_")):
				out += "_"
	while out.ends_with("_") or out.ends_with("-"):
		out = out.substr(0, out.length() - 1)
	if (not has_alnum) or out == "":
		return "custom_scenario"
	return out


static func _seed_starting_infrastructure_and_forces(world: WorldState, custom_armies: Dictionary = {}) -> void:
	for nat_id: String in world.ordered_nation_ids:
		var nat: NationData = world.get_nation(nat_id)
		if nat == null:
			continue
		var has_custom: bool = custom_armies.has(nat_id) and (custom_armies[nat_id] is Dictionary)
		var custom_cfg: Dictionary = (custom_armies[nat_id] as Dictionary) if has_custom else {}
		var owned_cnt: int = world.get_nation_provinces(nat_id).size()
		var is_major: bool = (owned_cnt >= 9)
		var default_cap_regs: int = 2 if is_major else 3
		var cap_regs: int = int(custom_cfg.get("capital_regiments", default_cap_regs)) if has_custom else default_cap_regs
		var border_regs: int = int(custom_cfg.get("border_regiments", 2)) if has_custom else 2

		var cap: ProvinceData = world.get_province(nat.capital_id)
		if cap != null and (not cap.is_sea):
			cap.industry_lvl = 2
			cap.infra_lvl = 3
			cap.fort_lvl = 1
			cap.airbase_lvl = 1
			if cap.is_coastal:
				cap.port_lvl = 1

			if cap_regs > 0:
				var cap_army: ArmyData = ArmyData.new()
				cap_army.id = world.allocate_uid("arm")
				cap_army.nation_id = nat_id
				cap_army.province_id = cap.id
				cap_army.add_regiment("infantry", cap_regs * 1500)
				if is_major:
					cap_army.add_regiment("armor", 750)
				cap_army.add_regiment("artillery", 600)
				cap_army.entrenchment = 1
				world.armies[cap_army.id] = cap_army

			if is_major:
				var wing: AirWingData = AirWingData.new()
				wing.id = world.allocate_uid("air")
				wing.nation_id = nat_id
				wing.base_province_id = cap.id
				wing.add_aircraft(25)
				world.air_wings[wing.id] = wing

		var front_id: int = _find_border_province(world, nat_id, nat.capital_id)
		if front_id > 0 and border_regs > 0:
			var front_army: ArmyData = ArmyData.new()
			front_army.id = world.allocate_uid("arm")
			front_army.nation_id = nat_id
			front_army.province_id = front_id
			front_army.add_regiment("infantry", border_regs * 1500)
			if not is_major:
				front_army.entrenchment = 1
			world.armies[front_army.id] = front_army

		var coastal_cnt: int = 0
		for p_info: ProvinceData in world.get_nation_provinces(nat_id):
			if p_info.is_coastal:
				coastal_cnt += 1
		var coastal_id: int = _find_coastal_province(world, nat_id, cap.id if cap != null else -1)
		if coastal_id > 0:
			var c_prov: ProvinceData = world.get_province(coastal_id)
			if c_prov != null and c_prov.port_lvl < 1:
				c_prov.port_lvl = 1
			if coastal_cnt >= 2 or (cap != null and cap.is_coastal):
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
