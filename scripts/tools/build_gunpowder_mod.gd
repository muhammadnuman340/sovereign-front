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

	# Build mod data/tech_tree.json preserving exact 4x4 structure, prereqs, costs & modifier math.
	var default_tech: Dictionary = DataLoader.load_json_dict("res://data/tech_tree.json")
	if default_tech.is_empty():
		push_error("build_gunpowder_mod: Failed reading res://data/tech_tree.json.")
		quit(1)
		return
	var mod_tech_doc: Dictionary = _build_gunpowder_tech_tree(default_tech)

	# Build mod data/policies.json preserving exact 4 ideologies & 6 policy slots & modifier math.
	var default_policies: Dictionary = DataLoader.load_json_dict("res://data/policies.json")
	if default_policies.is_empty():
		push_error("build_gunpowder_mod: Failed reading res://data/policies.json.")
		quit(1)
		return
	var mod_policies_doc: Dictionary = _build_gunpowder_policies(default_policies)

	# Build mod data/events.json with 15 historical Ottoman, Mughal, Safavid, Deccan & Indian Ocean events.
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
		_write_json("%s/tech_tree.json" % data_dir, mod_tech_doc)
		_write_json("%s/policies.json" % data_dir, mod_policies_doc)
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
		{
			"id": "echoes_of_chaldiran",
			"title": "Echoes of Chaldiran",
			"description": "Veterans of the eastern Anatolian plateau debate how to answer rival field batteries — expand chained matchlock-wagon formations or invest in superior bronze metallurgy.",
			"triggers": {"min_turn": 3, "at_war": true, "random_chance": 0.55, "once_per_campaign": true},
			"choices": [
				{
					"label": "Raise a Frontline Bombard Corps",
					"flavor": "Deploy fresh siege cannon along the capital muster.",
					"effects": {"treasury": -85, "spawn_regiment": "artillery", "war_exhaustion": -0.01}
				},
				{
					"label": "Refine Matchlock Volley Doctrine",
					"flavor": "Study battlefield dispatches to accelerate gunnery tech.",
					"effects": {"treasury": -40, "research_progress": 24, "stability": 0.03}
				}
			]
		},
		{
			"id": "siege_gates_of_vienna",
			"title": "Siege at the Gates of Vienna",
			"description": "Autumn rains bog down our heavy siege train before distant bastions. Marshals argue whether to press the storm before winter or withdraw to consolidate our gains.",
			"triggers": {"min_turn": 5, "at_war": true, "min_provinces": 8, "random_chance": 0.50, "once_per_campaign": true},
			"choices": [
				{
					"label": "Press the Final Assault",
					"flavor": "Commit reserves and treasury to break the walls.",
					"effects": {"treasury": -100, "manpower": -2000, "spawn_regiment": "infantry", "war_exhaustion": 0.04}
				},
				{
					"label": "Withdraw & Consolidate Borders",
					"flavor": "Spare the army from winter attrition and calm the realm.",
					"effects": {"war_exhaustion": -0.06, "stability": 0.05, "treasury": 40}
				}
			]
		},
		{
			"id": "rajput_matrimonial_alliance",
			"title": "Rajput Matrimonial Alliance",
			"description": "Highborn regional princes send envoys bearing silk robes and treaty seals, offering either dynastic union or fierce defiance from their hilltop citadels.",
			"triggers": {"min_turn": 4, "random_chance": 0.50, "once_per_campaign": true},
			"choices": [
				{
					"label": "Seal the Dynastic Pact",
					"flavor": "Integrate noble cavalry and raise goodwill abroad.",
					"effects": {"treasury": -55, "manpower": 3800, "stability": 0.06, "relations_delta": 14}
				},
				{
					"label": "Demand Tribute & Subjugation",
					"flavor": "Seize war taxes and field armored retainers.",
					"effects": {"treasury": 115, "spawn_regiment": "armor", "relations_delta": -16}
				}
			]
		},
		{
			"id": "new_world_silver_inflation",
			"title": "Silver Inflation from the New World",
			"description": "Floods of transoceanic silver bullion destabilize market prices, eroding fixed soldier stipends and triggering merchant unrest across our bazaars.",
			"triggers": {"min_turn": 5, "random_chance": 0.50, "once_per_campaign": true},
			"choices": [
				{
					"label": "Enact Monetary Reform",
					"flavor": "Re-mint honest silver coinage and modernize tax records.",
					"effects": {"treasury": -90, "stability": 0.07, "research_progress": 18}
				},
				{
					"label": "Debase Imperial Coinage",
					"flavor": "Stretch short-term revenues at the cost of public trust.",
					"effects": {"treasury": 150, "stability": -0.06, "war_exhaustion": 0.02}
				}
			]
		},
		{
			"id": "deccan_frontier_crisis",
			"title": "Crisis of the Deccan Frontier",
			"description": "Prolonged campaigns in the southern plateau strain noble loyalty and empty regional magazines. Viziers urge either sweeping autonomy grants or ruthless levies.",
			"triggers": {"min_turn": 6, "min_war_exhaustion": 0.06, "random_chance": 0.55, "once_per_campaign": true},
			"choices": [
				{
					"label": "Grant Provincial Autonomy Charters",
					"flavor": "Ease frontier unrest and restore exhausted armies.",
					"effects": {"treasury": -75, "war_exhaustion": -0.08, "stability": 0.06}
				},
				{
					"label": "Enforce Ruthless Frontier Levies",
					"flavor": "Extract manpower and silver to sustain the march.",
					"effects": {"treasury": 95, "manpower": 2500, "war_exhaustion": 0.04, "stability": -0.04}
				}
			]
		},
	]


func _build_gunpowder_tech_tree(default_tech: Dictionary) -> Dictionary:
	var doc: Dictionary = default_tech.duplicate(true)
	var branch_names: Dictionary = {
		"military": "Gunpowder & Siegecraft",
		"industrial": "Imperial Treasury & Statecraft",
		"naval": "Maritime & Indian Ocean",
		"aviation": "Scouting & Imperial Intelligence",
	}
	var tech_overrides: Dictionary = {
		"trench_warfare": {
			"name": "Matchlock Volley Fire",
			"description": "Rotating ranks of arquebusiers behind earthworks raise defensive entrenchment power.",
		},
		"blitzkrieg": {
			"name": "Tulughma Flanking Cavalry",
			"description": "Wheel-around heavy cavalry wings shatter static enemy frontlines before reserves rally.",
		},
		"combined_arms": {
			"name": "Orban Bronze Bombards",
			"description": "Massive cast-bronze siege cannons dismantle high curtain walls and fortified bastions.",
		},
		"elite_logistics": {
			"name": "Kapikulu & Ghulam Logistics",
			"description": "Centralized palace supply corps and salaried regulars cut standing army upkeep.",
		},
		"mechanized_farming": {
			"name": "Mansabdari Land Cadastre",
			"description": "Imperial revenue registers and village surveys steadily boost manpower recruitment.",
		},
		"heavy_industry": {
			"name": "Esfahan Silk & Textile Guilds",
			"description": "State-backed silk looms, dye houses, and artisan bazaars elevate national tax income.",
		},
		"war_bonds": {
			"name": "Wartime Iltizam Levies",
			"description": "Short-term tax-farming charters unlock surge revenue during protracted imperial wars.",
		},
		"efficient_supply": {
			"name": "Grand Trunk Caravanserais",
			"description": "Fortified stone waystations and cisterns add +2 supply limit across every province.",
		},
		"ironclads": {
			"name": "Armed War Galleys",
			"description": "Bow-mounted swivel guns and reinforced oars boost fleet attack and defense power.",
		},
		"landing_craft": {
			"name": "Coastal Landing Barges",
			"description": "Shallow-draft transport skiffs halve unsupported amphibious landing penalties.",
		},
		"naval_blockade": {
			"name": "Hormuz & Red Sea Blockade",
			"description": "Cruising squadrons choke an extra 30% tariff tax from blockaded enemy coastal ports.",
		},
		"blue_water_navy": {
			"name": "Imperial Shipyards",
			"description": "Timber reserves and ropewalk arsenals lower recurring naval fleet upkeep by 20%.",
		},
		"recon_planes": {
			"name": "Akinci & Outrider Scouts",
			"description": "Fast frontier horsemen extend operational outrider scouting and strike range by 1 hop.",
		},
		"dive_bombers": {
			"name": "Field Rocket & Zamburak Support",
			"description": "Camel-mounted swivel guns and iron rockets deliver +10% ground support in battle.",
		},
		"radar_defense": {
			"name": "Star Fortifications",
			"description": "Angled trace italienne bastions blunt enemy support bombardment effectiveness by 35%.",
		},
		"air_doctrine": {
			"name": "Imperial Messenger Network",
			"description": "Chained horse-relay couriers sharpen outrider superiority combat strength by 20%.",
		},
	}
	for b_v: Variant in (doc.get("branches", []) as Array):
		if b_v is Dictionary:
			var bd: Dictionary = b_v as Dictionary
			var bid: String = String(bd.get("id", ""))
			if branch_names.has(bid):
				bd["name"] = String(branch_names[bid])
	for t_v: Variant in (doc.get("technologies", []) as Array):
		if t_v is Dictionary:
			var td: Dictionary = t_v as Dictionary
			var tid: String = String(td.get("id", ""))
			if tech_overrides.has(tid):
				var ov: Dictionary = tech_overrides[tid] as Dictionary
				td["name"] = String(ov["name"])
				td["description"] = String(ov["description"])
	return doc


func _build_gunpowder_policies(default_policies: Dictionary) -> Dictionary:
	var doc: Dictionary = default_policies.duplicate(true)
	var ideo_overrides: Dictionary = {
		"empire": {
			"name": "Gunpowder Empire",
			"description": "Sublime Porte and Padishah administration fuels deep treasuries and vast manpower reserves.",
		},
		"autocracy": {
			"name": "Royal Sultanate",
			"description": "Centralized dynastic command trims army upkeep and steadies mobilization under siege.",
		},
		"republic": {
			"name": "Maritime Serenissima",
			"description": "Merchant councils boost customs revenue, scholarly patronage, and civic stability.",
		},
		"coalition": {
			"name": "Confederate League",
			"description": "Noble and princely covenants elevate commerce, diplomacy, and mutual alliance ties.",
		},
	}
	var pol_overrides: Dictionary = {
		"war_tax_relief": {
			"name": "Millet & Sulh-i-Kul Tolerance",
			"description": "Religious autonomy and universal peace calm occupied provinces and bolster imperial stability.",
		},
		"propaganda_campaign": {
			"name": "Suleiman's Kanun Tax Reform",
			"description": "Codified justice and fair assessments ease war exhaustion and stabilize treasury revenue.",
		},
		"mass_conscription": {
			"name": "Devshirme & Mansab Mobilization",
			"description": "Accelerate imperial manpower recruitment across core provinces at mild domestic strain.",
		},
		"martial_law": {
			"name": "Imperial Garrison Law",
			"description": "Station salaried janissaries and kotwals in occupied cities to halt partisan unrest.",
		},
		"industrial_mobilization": {
			"name": "Tophane & Karkhana State Workshops",
			"description": "Expand royal foundries and artisan workshops to boost tax receipts and research speed.",
		},
		"diplomatic_corps": {
			"name": "Envoy of the Three Courts",
			"description": "Dispatch lettered ambassadors to rival capitals to improve relations and alliance acceptance.",
		},
	}
	var ideos: Dictionary = doc.get("ideologies", {}) as Dictionary
	for i_key: Variant in ideo_overrides.keys():
		var ik: String = String(i_key)
		if ideos.has(ik) and (ideos[ik] is Dictionary):
			var io: Dictionary = ideo_overrides[ik] as Dictionary
			var id_dict: Dictionary = ideos[ik] as Dictionary
			id_dict["name"] = String(io["name"])
			id_dict["description"] = String(io["description"])
	for p_v: Variant in (doc.get("policies", []) as Array):
		if p_v is Dictionary:
			var pd: Dictionary = p_v as Dictionary
			var pid: String = String(pd.get("id", ""))
			if pol_overrides.has(pid):
				var po: Dictionary = pol_overrides[pid] as Dictionary
				pd["name"] = String(po["name"])
				pd["description"] = String(po["description"])
	return doc


func _write_json(path: String, data: Dictionary) -> void:
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_error("build_gunpowder_mod: Failed writing %s" % path)
		quit(1)
		return
	f.store_string(JSON.stringify(data, "\t", true) + "\n")
	f.flush()
	f.close()
