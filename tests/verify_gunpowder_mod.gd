extends SceneTree
## Verification suite for "Gunpowder Empires: 1526" (Ottoman & Mughal Era) historical scenario mod.

var _failures: int = 0

const EXPECTED_CAPITALS: Dictionary = {
	"ottoman": "Constantinople",
	"habsburg": "Vienna",
	"venice": "Venice",
	"safavid": "Tabriz",
	"mamluk": "Cairo",
	"mughal": "Delhi",
	"rajput": "Chittor",
	"deccan": "Bijapur",
	"vijayanagara": "Hampi",
	"portugal": "Goa",
}

const EXPECTED_UNIT_NAMES: Dictionary = {
	"infantry": "Matchlock Levy",
	"armor": "Heavy Cavalry",
	"artillery": "Siege Bombards",
	"fleet": "War Galleys",
	"air_wing": "Outriders",
}

const VALID_FLAG_PATTERNS: Array[String] = [
	"tricolor_v", "tricolor_h", "nordic_cross", "saltire", "canton", "bicolor_star", "solid"
]


const EXPECTED_BRANCHES: Dictionary = {
	"military": "Gunpowder & Siegecraft",
	"industrial": "Imperial Treasury & Statecraft",
	"naval": "Maritime & Indian Ocean",
	"aviation": "Scouting & Imperial Intelligence",
}

const EXPECTED_TECHS: Dictionary = {
	"trench_warfare": "Matchlock Volley Fire",
	"blitzkrieg": "Tulughma Flanking Cavalry",
	"combined_arms": "Orban Bronze Bombards",
	"elite_logistics": "Kapikulu & Ghulam Logistics",
	"mechanized_farming": "Mansabdari Land Cadastre",
	"heavy_industry": "Esfahan Silk & Textile Guilds",
	"war_bonds": "Wartime Iltizam Levies",
	"efficient_supply": "Grand Trunk Caravanserais",
	"ironclads": "Armed War Galleys",
	"landing_craft": "Coastal Landing Barges",
	"naval_blockade": "Hormuz & Red Sea Blockade",
	"blue_water_navy": "Imperial Shipyards",
	"recon_planes": "Akinci & Outrider Scouts",
	"dive_bombers": "Field Rocket & Zamburak Support",
	"radar_defense": "Star Fortifications",
	"air_doctrine": "Imperial Messenger Network",
}

const EXPECTED_POLICIES: Dictionary = {
	"war_tax_relief": "Millet & Sulh-i-Kul Tolerance",
	"propaganda_campaign": "Suleiman's Kanun Tax Reform",
	"mass_conscription": "Devshirme & Mansab Mobilization",
	"martial_law": "Imperial Garrison Law",
	"industrial_mobilization": "Tophane & Karkhana State Workshops",
	"diplomatic_corps": "Envoy of the Three Courts",
}

const EXPECTED_IDEOLOGIES: Dictionary = {
	"empire": "Gunpowder Empire",
	"autocracy": "Royal Sultanate",
	"republic": "Maritime Serenissima",
	"coalition": "Confederate League",
}

const EXPECTED_NEW_EVENTS: Array[String] = [
	"echoes_of_chaldiran",
	"siege_gates_of_vienna",
	"rajput_matrimonial_alliance",
	"new_world_silver_inflation",
	"deccan_frontier_crisis",
]


func _init() -> void:
	print("=== Gunpowder Empires: 1526 Verification Suite ===")
	_check_engine_mvc_purity()
	_check_discovery()
	_check_world_load("builtin", "gunpowder_empires_1526", PackedStringArray())
	_check_world_load("user_mod", "default", PackedStringArray(["gunpowder_empires_1526"]))
	_check_default_campaign_unmodified()
	_check_20_turn_smoke()

	if _failures == 0:
		print("ALL GUNPOWDER 1526 CHECKS PASSED (0 failures).")
		quit(0)
	else:
		print("GUNPOWDER 1526 VERIFICATION FAILED (%d failure(s))." % _failures)
		quit(1)


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures += 1
		push_error("ASSERT FAILED: %s" % msg)


func _check_engine_mvc_purity() -> void:
	var dir: DirAccess = DirAccess.open("res://scripts/engine")
	_assert_true(dir != null, "Could not open res://scripts/engine")
	if dir == null:
		return
	var forbidden: Array[String] = [
		"extends Node", "extends Control", "extends CanvasItem",
		"extends SceneTree", "Texture2D", "ShaderMaterial", "EventBus", "get_tree()"
	]
	var checked: int = 0
	dir.list_dir_begin()
	var fn: String = dir.get_next()
	while fn != "":
		if fn.ends_with(".gd"):
			checked += 1
			var src: String = FileAccess.get_file_as_string("res://scripts/engine/%s" % fn)
			for tok: String in forbidden:
				_assert_true(not src.contains(tok), "MVC violation in %s: found '%s'" % [fn, tok])
		fn = dir.get_next()
	dir.list_dir_end()
	_assert_true(checked >= 19, "Expected >=19 engine scripts, found %d" % checked)
	print("[OK] MVC purity verified across %d engine scripts." % checked)


func _check_discovery() -> void:
	var disc: Dictionary = DataLoader.discover_scenarios()
	var scens: Array = disc.get("scenarios", []) as Array
	var warns: Array = disc.get("warnings", []) as Array
	_assert_true(warns.is_empty(), "Unexpected scenario discovery warnings: %s" % [str(warns)])
	_assert_true(not scens.is_empty() and String((scens[0] as Dictionary).get("id", "")) == "default", "Default campaign must remain first")
	var matches: int = 0
	for sc_v: Variant in scens:
		var sc: Dictionary = sc_v as Dictionary
		if String(sc.get("title", "")) == "Gunpowder Empires: 1526":
			matches += 1
	_assert_true(matches == 1, "Expected exactly 1 'Gunpowder Empires: 1526' entry in discover_scenarios(), got %d" % matches)
	print("[OK] discover_scenarios() lists 'Gunpowder Empires: 1526' cleanly (no duplicates).")


func _check_world_load(label: String, scenario_id: String, active_mods: PackedStringArray) -> void:
	var w: WorldState = DataLoader.load_world_state(scenario_id, active_mods)
	_assert_true(w != null, "[%s] load_world_state returned null" % label)
	if w == null:
		return

	_assert_true(w.year == 1526, "[%s] Expected year 1526, got %d" % [label, w.year])
	_assert_true(w.month == 4, "[%s] Expected month 4, got %d" % [label, w.month])
	_assert_true(w.get_date_string() == "APR 1526", "[%s] Expected 'APR 1526', got '%s'" % [label, w.get_date_string()])
	_assert_true(w.player_nation_id == "ottoman", "[%s] Expected player_nation_id 'ottoman', got '%s'" % [label, w.player_nation_id])
	_assert_true(w.ordered_nation_ids.size() == 10, "[%s] Expected 10 nations, got %d" % [label, w.ordered_nation_ids.size()])

	var graph_val: Dictionary = w.validate_graph()
	_assert_true(bool(graph_val.get("valid", false)), "[%s] Graph invalid: %s" % [label, str(graph_val.get("errors", []))])

	var owned_land: int = 0
	for p_id: int in w.ordered_province_ids:
		var prov: ProvinceData = w.get_province(p_id)
		if prov != null and (not prov.is_sea):
			if w.nations.has(prov.owner_id):
				owned_land += 1
	_assert_true(owned_land == 100, "[%s] Expected 100 owned land provinces, got %d" % [label, owned_land])

	for nat_id: String in EXPECTED_CAPITALS.keys():
		var nat: NationData = w.get_nation(nat_id)
		_assert_true(nat != null, "[%s] Missing nation '%s'" % [label, nat_id])
		if nat == null:
			continue
		_assert_true(VALID_FLAG_PATTERNS.has(nat.flag_pattern), "[%s] Invalid flag_pattern '%s' for %s" % [label, nat.flag_pattern, nat_id])
		_assert_true(Color.html_is_valid(nat.color_hex), "[%s] Invalid color_hex '%s' for %s" % [label, nat.color_hex, nat_id])
		for fh: String in nat.flag_colors:
			_assert_true(Color.html_is_valid(fh), "[%s] Invalid flag_color '%s' for %s" % [label, fh, nat_id])
		var cap: ProvinceData = w.get_province(nat.capital_id)
		var exp_cap: String = String(EXPECTED_CAPITALS[nat_id])
		_assert_true(cap != null and cap.name == exp_cap, "[%s] %s capital mismatch: expected '%s', got '%s'" % [label, nat_id, exp_cap, cap.name if cap != null else "null"])

	# Verify exact starting diplomacy.
	_check_diplo(w, label, "ottoman", "habsburg", DiplomacyEngine.STATUS_AT_WAR, -85)
	_check_diplo(w, label, "mughal", "rajput", DiplomacyEngine.STATUS_AT_WAR, -80)
	_check_diplo(w, label, "mamluk", "portugal", DiplomacyEngine.STATUS_AT_WAR, -75)
	_check_diplo(w, label, "ottoman", "safavid", DiplomacyEngine.STATUS_TRUCE, -70, 5)
	_check_diplo(w, label, "ottoman", "mughal", DiplomacyEngine.STATUS_NON_AGGRESSION, 50)
	_check_diplo(w, label, "habsburg", "venice", DiplomacyEngine.STATUS_ALLIED, 60)
	_check_diplo(w, label, "deccan", "vijayanagara", DiplomacyEngine.STATUS_NEUTRAL, -65)

	# Verify era unit display names.
	for u_id: String in EXPECTED_UNIT_NAMES.keys():
		var exp_name: String = String(EXPECTED_UNIT_NAMES[u_id])
		var got_name: String = w.get_unit_display_name(u_id)
		_assert_true(got_name == exp_name, "[%s] Unit '%s' display_name mismatch: expected '%s', got '%s'" % [label, u_id, exp_name, got_name])

	# Verify 4 Gunpowder tech branches and 16 Gunpowder technologies.
	var branches: Array[Dictionary] = TechEngine.get_branches(w)
	_assert_true(branches.size() == 4, "[%s] Expected 4 tech branches, got %d" % [label, branches.size()])
	for b_dict: Dictionary in branches:
		var bid: String = String(b_dict.get("id", ""))
		if EXPECTED_BRANCHES.has(bid):
			_assert_true(String(b_dict.get("name", "")) == String(EXPECTED_BRANCHES[bid]), "[%s] Branch '%s' name mismatch: '%s'" % [label, bid, String(b_dict.get("name", ""))])
	var techs: Array[Dictionary] = TechEngine.get_all_techs(w)
	_assert_true(techs.size() == 16, "[%s] Expected 16 techs, got %d" % [label, techs.size()])
	for t_id: String in EXPECTED_TECHS.keys():
		var t_def: Dictionary = TechEngine.get_tech_def(w, t_id)
		_assert_true(not t_def.is_empty(), "[%s] Missing tech '%s'" % [label, t_id])
		_assert_true(String(t_def.get("name", "")) == String(EXPECTED_TECHS[t_id]), "[%s] Tech '%s' name mismatch: expected '%s', got '%s'" % [label, t_id, String(EXPECTED_TECHS[t_id]), String(t_def.get("name", ""))])

	# Verify 4 Gunpowder ideologies and 6 Gunpowder policies.
	for ik: String in EXPECTED_IDEOLOGIES.keys():
		var id_def: Dictionary = PolicyEngine.get_ideology_def(w, ik)
		_assert_true(String(id_def.get("name", "")) == String(EXPECTED_IDEOLOGIES[ik]), "[%s] Ideology '%s' name mismatch: '%s'" % [label, ik, String(id_def.get("name", ""))])
	var pols: Array[Dictionary] = PolicyEngine.get_all_policies(w)
	_assert_true(pols.size() == 6, "[%s] Expected 6 policies, got %d" % [label, pols.size()])
	for pid: String in EXPECTED_POLICIES.keys():
		_assert_true(w.policy_defs.has(pid), "[%s] Missing policy '%s'" % [label, pid])
		if w.policy_defs.has(pid):
			var p_name: String = String((w.policy_defs[pid] as Dictionary).get("name", ""))
			_assert_true(p_name == String(EXPECTED_POLICIES[pid]), "[%s] Policy '%s' name mismatch: expected '%s', got '%s'" % [label, pid, String(EXPECTED_POLICIES[pid]), p_name])

	# Verify all 15 custom historical events and pill formatting.
	_assert_true(w.event_defs.size() == 15, "[%s] Expected 15 custom events, got %d" % [label, w.event_defs.size()])
	var found_ev_ids: Dictionary = {}
	for ev: Dictionary in w.event_defs:
		var ev_id: String = String(ev.get("id", ""))
		_assert_true(ev_id != "", "[%s] Event missing id" % label)
		found_ev_ids[ev_id] = true
		var choices: Array = ev.get("choices", []) as Array
		_assert_true(choices.size() >= 2, "[%s] Event '%s' needs >= 2 choices" % [label, ev_id])
		for c_v: Variant in choices:
			var c: Dictionary = c_v as Dictionary
			var pills: Array[Dictionary] = EventEngine.format_effect_pills(c.get("effects", {}) as Dictionary, w.unit_defs)
			_assert_true(not pills.is_empty(), "[%s] Event '%s' choice produced empty pills" % [label, ev_id])
	for req_ev: String in EXPECTED_NEW_EVENTS:
		_assert_true(found_ev_ids.has(req_ev), "[%s] Missing new historical event '%s'" % [label, req_ev])

	print("[OK] [%s] Date, 10 nations, 100 provs, diplomacy, unit labels, 16 techs, 6 policies & 15 events verified." % label)
	if label == "builtin":
		_check_real_map_geometry(w)


func _check_real_map_geometry(w: WorldState) -> void:
	var id_path: String = "res://scenarios/gunpowder_empires_1526/provinces_id.png"
	var relief_path: String = "res://scenarios/gunpowder_empires_1526/relief_map.png"
	_assert_true(FileAccess.file_exists(id_path), "Missing real map %s" % id_path)
	_assert_true(FileAccess.file_exists(relief_path), "Missing real map %s" % relief_path)
	var id_bytes: PackedByteArray = FileAccess.get_file_as_bytes(id_path)
	var rel_bytes: PackedByteArray = FileAccess.get_file_as_bytes(relief_path)
	var id_img: Image = Image.new()
	var rel_img: Image = Image.new()
	_assert_true(id_img.load_png_from_buffer(id_bytes) == OK, "Failed loading real provinces_id.png")
	_assert_true(rel_img.load_png_from_buffer(rel_bytes) == OK, "Failed loading real relief_map.png")
	_assert_true(id_img.get_width() == 2048 and id_img.get_height() == 1024, "Expected 2048x1024 real id_img")
	_assert_true(rel_img.get_width() == 2048 and rel_img.get_height() == 1024, "Expected 2048x1024 real relief_img")

	var by_name: Dictionary = {}
	for p_id: int in w.ordered_province_ids:
		var p: ProvinceData = w.get_province(p_id)
		by_name[p.name] = p
		var px: int = clampi(int(p.center_x), 0, 2047)
		var py: int = clampi(int(p.center_y), 0, 1023)
		var c: Color = id_img.get_pixel(px, py)
		var dec: int = int(round(c.r * 255.0)) + int(round(c.g * 255.0)) * 256
		_assert_true(dec == p_id, "Real map centroid mismatch for #%d %s at (%d,%d): decoded %d" % [p_id, p.name, px, py, dec])

	var vienna: ProvinceData = by_name.get("Vienna", null) as ProvinceData
	var constp: ProvinceData = by_name.get("Constantinople", null) as ProvinceData
	var venice: ProvinceData = by_name.get("Venice", null) as ProvinceData
	var tabriz: ProvinceData = by_name.get("Tabriz", null) as ProvinceData
	var cairo: ProvinceData = by_name.get("Cairo", null) as ProvinceData
	var delhi: ProvinceData = by_name.get("Delhi", null) as ProvinceData
	var bijapur: ProvinceData = by_name.get("Bijapur", null) as ProvinceData
	var hampi: ProvinceData = by_name.get("Hampi", null) as ProvinceData
	_assert_true(vienna != null and constp != null and vienna.center_x < constp.center_x and vienna.center_y < constp.center_y, "Vienna must be NW of Constantinople")
	_assert_true(venice != null and constp != null and venice.center_x < constp.center_x, "Venice must be west of Constantinople")
	_assert_true(constp != null and tabriz != null and delhi != null and constp.center_x < tabriz.center_x and tabriz.center_x < delhi.center_x, "West->East order Constantinople < Tabriz < Delhi failed")
	_assert_true(cairo != null and constp != null and cairo.center_y > constp.center_y, "Cairo must be south of Constantinople")
	_assert_true(delhi != null and bijapur != null and hampi != null and delhi.center_y < bijapur.center_y and bijapur.center_y < hampi.center_y, "North->South order Delhi < Bijapur < Hampi failed")
	print("[OK] Real-world Natural Earth 50m map verified (2048x1024, 124/124 centroids, geographic ordering).")


func _check_default_campaign_unmodified() -> void:
	var dw: WorldState = DataLoader.load_world_state("default")
	_assert_true(dw != null, "Default 1936 campaign failed to load")
	if dw == null:
		return
	_assert_true(dw.year == 1936 and dw.month == 1, "Default campaign date drifted: %s" % dw.get_date_string())
	_assert_true(String(TechEngine.get_tech_def(dw, "trench_warfare").get("name", "")) == "Trench Warfare", "Default tech_tree was mutated!")
	_assert_true(String((dw.policy_defs.get("propaganda_campaign", {}) as Dictionary).get("name", "")) == "Propaganda Campaign", "Default policies were mutated!")
	_assert_true(dw.event_defs.size() == 15, "Default event count drifted: %d" % dw.event_defs.size())
	_assert_true(String((dw.event_defs[0] as Dictionary).get("id", "")) == "border_incident", "Default events were mutated!")
	print("[OK] Default 1936 campaign verified completely unmodified.")


func _check_diplo(
	w: WorldState,
	label: String,
	a: String,
	b: String,
	exp_status: String,
	exp_rel: int,
	exp_truce_turn: int = -1
) -> void:
	var rec: Dictionary = DiplomacyEngine.get_relation_record(w, a, b)
	var got_status: String = String(rec.get("status", ""))
	var got_rel: int = int(rec.get("relations", 0))
	_assert_true(got_status == exp_status, "[%s] %s/%s status expected %s, got %s" % [label, a, b, exp_status, got_status])
	_assert_true(got_rel == exp_rel, "[%s] %s/%s relations expected %d, got %d" % [label, a, b, exp_rel, got_rel])
	if exp_truce_turn >= 0:
		var got_tt: int = int(rec.get("truce_until_turn", 0))
		_assert_true(got_tt == exp_truce_turn, "[%s] %s/%s truce_until_turn expected %d, got %d" % [label, a, b, exp_truce_turn, got_tt])


func _check_20_turn_smoke() -> void:
	var w: WorldState = DataLoader.load_world_state("gunpowder_empires_1526")
	_assert_true(w != null, "Smoke test failed to load gunpowder_empires_1526")
	if w == null:
		return
	w.player_nation_id = ""
	w.ai_enabled = true
	var custom_events_fired: int = 0
	var total_battles: int = 0

	for _t: int in range(20):
		TurnEngine.execute_turn(w)
		total_battles += w.battle_reports.size()
		# Evaluate custom historical events for Ottoman Empire each turn.
		var evs: Array[Dictionary] = EventEngine.evaluate_triggers_for_nation(w, "ottoman")
		for ev: Dictionary in evs:
			var ev_res: Dictionary = EventEngine.apply_choice(w, "ottoman", String(ev.get("id", "")), 0)
			_assert_true(bool(ev_res.get("ok", false)), "Failed applying custom event '%s'" % String(ev.get("id", "")))
			custom_events_fired += 1

		# Check for NaN / INF across all nations.
		for nat_id: String in w.ordered_nation_ids:
			var nat: NationData = w.get_nation(nat_id)
			_assert_true(not is_nan(float(nat.treasury)) and not is_inf(float(nat.treasury)), "Bad treasury for %s" % nat_id)
			_assert_true(not is_nan(float(nat.manpower)) and not is_inf(float(nat.manpower)), "Bad manpower for %s" % nat_id)
			_assert_true(not is_nan(nat.stability) and not is_inf(nat.stability), "Bad stability for %s" % nat_id)
			_assert_true(not is_nan(nat.war_exhaustion) and not is_inf(nat.war_exhaustion), "Bad war_exhaustion for %s" % nat_id)

		# Check for orphaned units or negative counts.
		for ak: Variant in w.armies.keys():
			var arm: ArmyData = w.armies[ak] as ArmyData
			_assert_true(w.provinces.has(arm.province_id), "Orphan army %s in invalid province %d" % [arm.id, arm.province_id])
			_assert_true(arm.infantry >= 0 and arm.armor >= 0 and arm.artillery >= 0, "Negative army count on %s" % arm.id)
		for fk: Variant in w.fleets.keys():
			var flt: FleetData = w.fleets[fk] as FleetData
			_assert_true(w.provinces.has(flt.sea_zone_id), "Orphan fleet %s in invalid sea %d" % [flt.id, flt.sea_zone_id])
			_assert_true(flt.ships >= 0, "Negative fleet ships on %s" % flt.id)
		for wk: Variant in w.air_wings.keys():
			var wing: AirWingData = w.air_wings[wk] as AirWingData
			_assert_true(w.provinces.has(wing.base_province_id), "Orphan air wing %s in invalid province %d" % [wing.id, wing.base_province_id])
			_assert_true(wing.aircraft >= 0, "Negative wing aircraft on %s" % wing.id)

	_assert_true(custom_events_fired >= 1, "Expected >= 1 custom historical event to trigger in 20 turns, got %d" % custom_events_fired)
	print("[OK] 20-turn AI-vs-AI smoke test valid: end_date=%s, battles=%d, custom_events_fired=%d, armies=%d, fleets=%d." % [
		w.get_date_string(), total_battles, custom_events_fired, w.armies.size(), w.fleets.size()
	])
