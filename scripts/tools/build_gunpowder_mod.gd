extends SceneTree
## Deterministic generator for the "Gunpowder Empires: 1526" (Ottoman & Mughal Era)
## historical scenario mod. Reads res://scenarios/default/ and res://data/units.json,
## preserves exact geometry/IDs/neighbors/stats, and writes complete scenario files
## to BOTH res://scenarios/gunpowder_empires_1526/ and user://mods/gunpowder_empires_1526/.

const MOD_SLUG: String = "gunpowder_empires_1526"
const RES_OUT_DIR: String = "res://scenarios/gunpowder_empires_1526"
const USER_OUT_DIR: String = "user://mods/gunpowder_empires_1526"

const NATION_MAP: Dictionary = {
	"valoria": {
		"id": "ottoman",
		"name": "Ottoman Empire",
		"adjective": "Ottoman",
		"color_hex": "#B8292F",
		"ideology": "empire",
		"treasury": 620,
		"manpower": 28000,
		"flag_pattern": "bicolor_star",
		"flag_colors": ["#B8292F", "#8E1B22", "#F3E5AB"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Constantinople", "Edirne", "Belgrade", "Bursa", "Aleppo"],
	},
	"nordmark": {
		"id": "habsburg",
		"name": "Habsburg Archduchy",
		"adjective": "Habsburg",
		"color_hex": "#D4AF37",
		"ideology": "empire",
		"treasury": 540,
		"manpower": 22000,
		"flag_pattern": "tricolor_h",
		"flag_colors": ["#1B1E24", "#D4AF37", "#1B1E24"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Vienna", "Prague", "Buda", "Graz"],
	},
	"aurelia": {
		"id": "venice",
		"name": "Republic of Venice",
		"adjective": "Venetian",
		"color_hex": "#1F8A9C",
		"ideology": "republic",
		"treasury": 580,
		"manpower": 14000,
		"flag_pattern": "canton",
		"flag_colors": ["#9E2A2B", "#1F8A9C", "#E8C563"],
		"capital_regiments": 2,
		"border_regiments": 2,
		"cities": ["Venice", "Ragusa", "Candia", "Cyprus"],
	},
	"solaria": {
		"id": "safavid",
		"name": "Safavid Persia",
		"adjective": "Safavid",
		"color_hex": "#2E7D4F",
		"ideology": "autocracy",
		"treasury": 480,
		"manpower": 20000,
		"flag_pattern": "bicolor_star",
		"flag_colors": ["#2E7D4F", "#1B4D31", "#E9C46A"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Tabriz", "Isfahan", "Qazvin", "Herat"],
	},
	"myrthos": {
		"id": "mamluk",
		"name": "Cairo Sultanate",
		"adjective": "Mamluk",
		"color_hex": "#C78A32",
		"ideology": "autocracy",
		"treasury": 420,
		"manpower": 18000,
		"flag_pattern": "tricolor_h",
		"flag_colors": ["#C78A32", "#F1E3C6", "#8C5A1E"],
		"capital_regiments": 2,
		"border_regiments": 2,
		"cities": ["Cairo", "Damascus", "Alexandria", "Jeddah"],
	},
	"verdan": {
		"id": "mughal",
		"name": "Mughal Empire",
		"adjective": "Mughal",
		"color_hex": "#1B6B53",
		"ideology": "empire",
		"treasury": 560,
		"manpower": 25000,
		"flag_pattern": "bicolor_star",
		"flag_colors": ["#1B6B53", "#114636", "#E6B84C"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Delhi", "Agra", "Kabul", "Lahore", "Panipat"],
	},
	"iron_pact": {
		"id": "rajput",
		"name": "Rajput Confederacy",
		"adjective": "Rajput",
		"color_hex": "#D9682B",
		"ideology": "coalition",
		"treasury": 440,
		"manpower": 21000,
		"flag_pattern": "saltire",
		"flag_colors": ["#D9682B", "#F3E5AB", "#8E281C"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Chittor", "Jaipur", "Jodhpur", "Mewar"],
	},
	"obsidian": {
		"id": "deccan",
		"name": "Deccan Sultanates",
		"adjective": "Deccan",
		"color_hex": "#6E3F8F",
		"ideology": "coalition",
		"treasury": 460,
		"manpower": 19000,
		"flag_pattern": "tricolor_v",
		"flag_colors": ["#6E3F8F", "#EAE0CC", "#2A1F3D"],
		"capital_regiments": 2,
		"border_regiments": 2,
		"cities": ["Bijapur", "Golconda", "Ahmadnagar", "Bidar"],
	},
	"kaldor": {
		"id": "vijayanagara",
		"name": "Vijayanagara Empire",
		"adjective": "Vijayanagara",
		"color_hex": "#B85A3A",
		"ideology": "empire",
		"treasury": 520,
		"manpower": 22000,
		"flag_pattern": "canton",
		"flag_colors": ["#B85A3A", "#E2A83B", "#FFF1CC"],
		"capital_regiments": 3,
		"border_regiments": 2,
		"cities": ["Hampi", "Madurai", "Calicut", "Masulipatnam"],
	},
	"corsair": {
		"id": "portugal",
		"name": "Estado da India",
		"adjective": "Portuguese",
		"color_hex": "#2B5BA8",
		"ideology": "republic",
		"treasury": 500,
		"manpower": 12000,
		"flag_pattern": "nordic_cross",
		"flag_colors": ["#EDE6D6", "#2B5BA8", "#C8A44D"],
		"capital_regiments": 2,
		"border_regiments": 2,
		"cities": ["Goa", "Hormuz", "Diu", "Malacca"],
	},
}

const ORDERED_SOURCE_IDS: Array[String] = [
	"valoria",
	"nordmark",
	"aurelia",
	"solaria",
	"myrthos",
	"verdan",
	"iron_pact",
	"obsidian",
	"kaldor",
	"corsair",
]

const UNIT_OVERRIDES: Dictionary = {
	"infantry": {"display_name": "Matchlock Levy", "short_label": "MLV"},
	"armor": {"display_name": "Heavy Cavalry", "short_label": "CAV"},
	"artillery": {"display_name": "Siege Bombards", "short_label": "BMB"},
	"fleet": {"display_name": "War Galleys", "short_label": "GAL"},
	"air_wing": {"display_name": "Outriders", "short_label": "OUT"},
}


func _init() -> void:
	print("=== Building Historical Scenario Mod: Gunpowder Empires: 1526 ===")
	var default_scen: Dictionary = DataLoader.load_json_dict("res://scenarios/default/scenario.json")
	var default_provs: Dictionary = DataLoader.load_json_dict("res://scenarios/default/provinces.json")
	var default_units: Dictionary = DataLoader.load_json_dict("res://data/units.json")
	if default_scen.is_empty() or default_provs.is_empty() or default_units.is_empty():
		push_error("build_gunpowder_mod: Failed reading default source JSON files.")
		quit(1)
		return

	var source_nations_by_id: Dictionary = {}
	for item: Variant in (default_scen.get("nations", []) as Array):
		if item is Dictionary:
			var nd: Dictionary = item as Dictionary
			source_nations_by_id[String(nd.get("id", ""))] = nd

	# Build mod provinces.json preserving exact geometry/IDs/neighbors/stats.
	var mod_provs_doc: Dictionary = default_provs.duplicate(true)
	var prov_list: Array = mod_provs_doc.get("provinces", []) as Array
	var prov_by_id: Dictionary = {}
	for p_v: Variant in prov_list:
		if p_v is Dictionary:
			var pd: Dictionary = p_v as Dictionary
			prov_by_id[int(pd.get("id", -1))] = pd

	var nations_out: Array[Dictionary] = []
	var starting_armies: Dictionary = {}
	for src_id: String in ORDERED_SOURCE_IDS:
		if not source_nations_by_id.has(src_id):
			push_error("build_gunpowder_mod: Missing source nation '%s'." % src_id)
			quit(1)
			return
		var src_nat: Dictionary = source_nations_by_id[src_id] as Dictionary
		var spec: Dictionary = NATION_MAP[src_id] as Dictionary
		var cap_id: int = int(src_nat.get("capital_id", -1))
		var start_provs: Array[int] = []
		for pid_v: Variant in (src_nat.get("starting_provinces", []) as Array):
			start_provs.append(int(pid_v))
		start_provs.sort()

		nations_out.append({
			"id": String(spec["id"]),
			"name": String(spec["name"]),
			"adjective": String(spec["adjective"]),
			"color_hex": String(spec["color_hex"]),
			"ideology": String(spec["ideology"]),
			"capital_id": cap_id,
			"treasury": int(spec["treasury"]),
			"manpower": int(spec["manpower"]),
			"starting_provinces": start_provs,
			"flag_pattern": String(spec["flag_pattern"]),
			"flag_colors": (spec["flag_colors"] as Array).duplicate(),
		})
		starting_armies[String(spec["id"])] = {
			"capital_regiments": int(spec["capital_regiments"]),
			"border_regiments": int(spec["border_regiments"]),
		}

		# Rename capital first, then top VP/base_tax provinces deterministically.
		var city_names: Array = spec["cities"] as Array
		if not city_names.is_empty() and prov_by_id.has(cap_id):
			(prov_by_id[cap_id] as Dictionary)["name"] = String(city_names[0])
		var candidates: Array[Dictionary] = []
		for pid: int in start_provs:
			if pid == cap_id or (not prov_by_id.has(pid)):
				continue
			var pd_cand: Dictionary = prov_by_id[pid] as Dictionary
			if bool(pd_cand.get("is_sea", false)):
				continue
			candidates.append(pd_cand)
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var a_vp: int = 1 if bool(a.get("is_vp", false)) else 0
			var b_vp: int = 1 if bool(b.get("is_vp", false)) else 0
			if a_vp != b_vp:
				return a_vp > b_vp
			var a_tax: float = float(a.get("base_tax", 0.0))
			var b_tax: float = float(b.get("base_tax", 0.0))
			if not is_equal_approx(a_tax, b_tax):
				return a_tax > b_tax
			return int(a.get("id", 0)) < int(b.get("id", 0))
		)
		var name_idx: int = 1
		for cand: Dictionary in candidates:
			if name_idx >= city_names.size():
				break
			cand["name"] = String(city_names[name_idx])
			name_idx += 1

	var starting_diplomacy: Array[Dictionary] = [
		{"a": "ottoman", "b": "habsburg", "status": "AT_WAR", "relations": -85},
		{"a": "mughal", "b": "rajput", "status": "AT_WAR", "relations": -80},
		{"a": "mamluk", "b": "portugal", "status": "AT_WAR", "relations": -75},
		{"a": "ottoman", "b": "safavid", "status": "TRUCE", "relations": -70, "truce_until_turn": 5},
		{"a": "ottoman", "b": "mughal", "status": "NON_AGGRESSION", "relations": 50},
		{"a": "habsburg", "b": "venice", "status": "ALLIED", "relations": 60},
		{"a": "deccan", "b": "vijayanagara", "status": "NEUTRAL", "relations": -65},
	]

	var mod_meta: Dictionary = {
		"schema_version": "1.0.0",
		"slug": MOD_SLUG,
		"title": "Gunpowder Empires: 1526",
		"author": "Sovereign Front Historical Team",
		"description": "April 1526: Command the Ottoman, Mughal, Safavid, Habsburg, and Indian Ocean powers at the dawn of the gunpowder age.",
	}

	var scenario_doc: Dictionary = {
		"schema_version": "1.0.0",
		"scenario_id": MOD_SLUG,
		"name": "Gunpowder Empires: 1526",
		"start_turn": 1,
		"start_year": 1526,
		"start_month": 4,
		"player_nation_id": "ottoman",
		"nations": nations_out,
		"active_occupations": [],
		"starting_diplomacy": starting_diplomacy,
		"starting_armies": starting_armies,
	}

	# Build mod data/units.json preserving exact stats/buildings + era display_name overrides.
	var mod_units_doc: Dictionary = default_units.duplicate(true)
	var u_dict: Dictionary = mod_units_doc.get("units", {}) as Dictionary
	for u_id: Variant in UNIT_OVERRIDES.keys():
		var uid_str: String = String(u_id)
		if u_dict.has(uid_str) and (u_dict[uid_str] is Dictionary):
			var ov: Dictionary = UNIT_OVERRIDES[uid_str] as Dictionary
			var target_u: Dictionary = u_dict[uid_str] as Dictionary
			target_u["display_name"] = String(ov["display_name"])
			target_u["short_label"] = String(ov["short_label"])

	# Build mod data/events.json with 10 historical Ottoman, Mughal, Safavid & Indian Ocean events.
	var events_doc: Dictionary = {
		"schema_version": "1.0.0",
		"events": _build_historical_events(),
	}

	for out_root: String in [RES_OUT_DIR, USER_OUT_DIR]:
		var data_dir: String = "%s/data" % out_root
		DirAccess.make_dir_recursive_absolute(data_dir)
		_write_json("%s/mod_meta.json" % out_root, mod_meta)
		_write_json("%s/scenario.json" % out_root, scenario_doc)
		_write_json("%s/provinces.json" % out_root, mod_provs_doc)
		_write_json("%s/units.json" % data_dir, mod_units_doc)
		_write_json("%s/events.json" % data_dir, events_doc)
		print("[OK] Wrote Gunpowder Empires: 1526 files to %s" % out_root)

	print("USER_MOD_OS_PATH=%s" % ProjectSettings.globalize_path(USER_OUT_DIR))
	print("GUNPOWDER_MOD_BUILD_OK")
	quit(0)


func _build_historical_events() -> Array[Dictionary]:
	return [
		{
			"id": "imperial_janissary_levy",
			"title": "The Imperial Janissary Levy",
			"description": "Veteran commanders urge a fresh devshirme recruitment drive to bolster our matchlock corps along the contested frontier.",
			"triggers": {"min_turn": 2, "ideology": "empire", "at_war": true, "random_chance": 0.65, "once_per_campaign": true},
			"choices": [
				{
					"label": "Muster a Full Levy",
					"flavor": "Expand the elite corps immediately at steep cost.",
					"effects": {"treasury": -80, "manpower": 4500, "spawn_regiment": "infantry", "stability": -0.03}
				},
				{
					"label": "Drill Existing Garrisons",
					"flavor": "Preserve the treasury and steady imperial morale.",
					"effects": {"manpower": 1800, "stability": 0.05}
				}
			]
		},
		{
			"id": "tophane_cannon_foundry",
			"title": "The Great Tophane Cannon Foundry",
			"description": "Master bronze founders offer to cast heavy siege bombards capable of shattering stone citadels within days.",
			"triggers": {"min_turn": 2, "min_provinces": 4, "random_chance": 0.55, "once_per_campaign": true},
			"choices": [
				{
					"label": "Cast Imperial Bombards",
					"flavor": "Deploy a siege battery at the capital.",
					"effects": {"treasury": -95, "spawn_regiment": "artillery", "research_progress": 12}
				},
				{
					"label": "Document Metallurgical Tables",
					"flavor": "Advance gunnery research across the empire.",
					"effects": {"treasury": -40, "research_progress": 24, "stability": 0.02}
				}
			]
		},
		{
			"id": "tulughma_wagon_fort",
			"title": "Tulughma & Wagon-Fort Tactics",
			"description": "Field captains propose chaining baggage wagons behind bronze culverins while heavy cavalry sweep around enemy flanks.",
			"triggers": {"min_turn": 3, "at_war": true, "random_chance": 0.55, "once_per_campaign": true},
			"choices": [
				{
					"label": "Equip Heavy Cavalry Flankers",
					"flavor": "Form a shock squadron at the capital.",
					"effects": {"treasury": -90, "spawn_regiment": "armor", "research_progress": 15}
				},
				{
					"label": "Standardize the Wagon-Fort",
					"flavor": "Add bombards and refine field doctrine.",
					"effects": {"treasury": -65, "spawn_regiment": "artillery", "war_exhaustion": -0.02}
				}
			]
		},
		{
			"id": "grand_trunk_caravanserais",
			"title": "Caravanserais of the Grand Trunk Highway",
			"description": "Merchants petition the court to fortify waystations and wells linking river ports with inland capitals.",
			"triggers": {"min_turn": 3, "min_provinces": 5, "random_chance": 0.50, "once_per_campaign": true},
			"choices": [
				{
					"label": "Charter Imperial Waystations",
					"flavor": "Boost commerce, manpower, and public trust.",
					"effects": {"treasury": -70, "manpower": 3000, "stability": 0.06}
				},
				{
					"label": "Collect Emergency Road Tolls",
					"flavor": "Fill the coffers now at the expense of merchant goodwill.",
					"effects": {"treasury": 140, "stability": -0.03}
				}
			]
		},
		{
			"id": "qizilbash_frontier_council",
			"title": "Qizilbash Frontier Council",
			"description": "Tribal lords riding beneath crimson standards demand stipends and honor in exchange for guarding the mountain passes.",
			"triggers": {"min_turn": 2, "ideology": "autocracy", "at_war": true, "random_chance": 0.60, "once_per_campaign": true},
			"choices": [
				{
					"label": "Grant Frontier Land Tenures",
					"flavor": "Rally cavalry retainers to the royal banner.",
					"effects": {"treasury": -50, "manpower": 3500, "spawn_regiment": "armor", "war_exhaustion": -0.02}
				},
				{
					"label": "Enforce Court Discipline",
					"flavor": "Centralize authority and calm restless provinces.",
					"effects": {"stability": 0.06, "manpower": -1000, "relations_delta": 5}
				}
			]
		},
		{
			"id": "indian_ocean_spice_disruption",
			"title": "Indian Ocean Spice Disruption",
			"description": "Armed caravels and corsairs intercept pepper and clove convoys along the monsoon sea lanes, inflating port prices.",
			"triggers": {"min_turn": 3, "random_chance": 0.45, "once_per_campaign": true},
			"choices": [
				{
					"label": "Issue Safe-Conduct Charters",
					"flavor": "Pay escort duties to restore steady maritime trade.",
					"effects": {"treasury": -70, "stability": 0.04, "relations_delta": 12}
				},
				{
					"label": "License Privateer Corsairs",
					"flavor": "Seize rival cargoes at the risk of diplomatic anger.",
					"effects": {"treasury": 125, "relations_delta": -14, "war_exhaustion": 0.01}
				}
			]
		},
		{
			"id": "imperial_architecture_golden_age",
			"title": "Golden Age of Imperial Architecture",
			"description": "Court architects present blueprints for vaulted domes, marble courtyards, and grand aqueducts celebrating sovereign glory.",
			"triggers": {"min_turn": 4, "min_provinces": 6, "random_chance": 0.45, "once_per_campaign": true},
			"choices": [
				{
					"label": "Sponsor the Grand Mosque & Gardens",
					"flavor": "Lift stability and soothe a war-weary populace.",
					"effects": {"treasury": -85, "stability": 0.09, "war_exhaustion": -0.05}
				},
				{
					"label": "Prioritize Cisterns & Bridges",
					"flavor": "Modest cost with practical civic resilience.",
					"effects": {"treasury": -35, "stability": 0.04, "research_progress": 10}
				}
			]
		},
		{
			"id": "silk_textile_tariff_boom",
			"title": "Bumper Silk & Textile Tariff",
			"description": "Peaceful caravan seasons fill royal warehouses with raw silk, brocades, and indigo destined for distant fairs.",
			"triggers": {"min_turn": 2, "at_war": false, "random_chance": 0.55, "once_per_campaign": true},
			"choices": [
				{
					"label": "Levy Customhouse Duties",
					"flavor": "Direct windfall profits straight into the treasury.",
					"effects": {"treasury": 165, "stability": 0.02}
				},
				{
					"label": "Patronize Court Scholars & Astronomers",
					"flavor": "Turn prosperity into lasting technical mastery.",
					"effects": {"treasury": 55, "research_progress": 26, "stability": 0.04}
				}
			]
		},
		{
			"id": "rumi_artillery_advisors",
			"title": "Rumi Artillery Advisors Arrive",
			"description": "Foreign master gunners bearing precision brass quadrants and powder recipes seek patronage at the royal court.",
			"triggers": {"min_turn": 4, "random_chance": 0.50, "once_per_campaign": true},
			"choices": [
				{
					"label": "Retain the Foundry Masters",
					"flavor": "Accelerate military innovation and foreign ties.",
					"effects": {"treasury": -60, "research_progress": 22, "relations_delta": 10}
				},
				{
					"label": "Dismiss Foreign Entanglements",
					"flavor": "Please traditionalist nobles and save silver.",
					"effects": {"stability": 0.05, "relations_delta": -8}
				}
			]
		},
		{
			"id": "supply_road_exhaustion",
			"title": "Exhaustion Along the Supply Roads",
			"description": "Draft oxen collapse under heavy ammunition trains and provincial governors warn that granaries are running thin.",
			"triggers": {"min_turn": 4, "min_war_exhaustion": 0.08, "random_chance": 0.60, "once_per_campaign": true},
			"choices": [
				{
					"label": "Remit War Taxes & Distribute Grain",
					"flavor": "Ease unrest and restore stamina along the front.",
					"effects": {"treasury": -80, "war_exhaustion": -0.07, "stability": 0.05}
				},
				{
					"label": "Impose Emergency Requisitions",
					"flavor": "Keep the campaign funded despite mounting strain.",
					"effects": {"treasury": 90, "manpower": -1200, "war_exhaustion": 0.03, "stability": -0.04}
				}
			]
		},
	]


func _write_json(path: String, data: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("build_gunpowder_mod: Failed writing %s" % path)
		quit(1)
		return
	f.store_string(JSON.stringify(data, "\t", true) + "\n")
	f.flush()
	f.close()
