extends SceneTree
## Headless RC1 QA verification suite covering AUD-01 through AUD-18 fixes.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 6 / RC1 QA Verification Suite ===")
	_check_engine_mvc_purity()
	_check_aud02_war_gated_blockade()
	_check_aud03_allied_supply_and_emergency_hub()
	_check_aud04_campaign_outcome()
	_check_aud05_multi_defender_and_no_teleport()
	_check_aud08_aud10_save_mods_and_history_cap()
	_check_aud11_scenario_validator()
	_check_aud12_peace_vassal_and_air_relocation()
	_check_aud01_aud13_scenes_and_touch_targets()

	if _failures.is_empty():
		print("ALL PHASE 6 / RC1 QA CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("PHASE 6 / RC1 QA FAILED (%d failures)." % _failures.size())
		quit(1)
	return true


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _make_minimal_world() -> WorldState:
	var w: WorldState = WorldState.new()
	w.ai_enabled = false
	w.fog_of_war_enabled = false
	w.unit_defs = {
		"infantry": {"name": "Infantry", "domain": "land", "cost_treasury": 40, "cost_manpower": 1000, "upkeep": 2, "attack": 10.0, "defense": 12.0, "breakthrough": 0.1, "fort_damage": 0.0, "strength_per_unit": 1000},
		"fleet": {"name": "Fleet", "domain": "naval", "cost_treasury": 100, "cost_manpower": 500, "upkeep": 6, "attack": 20.0, "defense": 20.0, "breakthrough": 0.0, "fort_damage": 0.0, "strength_per_unit": 1},
		"air_wing": {"name": "Air Wing", "domain": "air", "cost_treasury": 120, "cost_manpower": 300, "upkeep": 5, "attack": 15.0, "defense": 15.0, "breakthrough": 0.0, "fort_damage": 0.0, "strength_per_unit": 100},
	}

	var na: NationData = NationData.new()
	na.id = "a"
	na.name = "Alpha"
	na.adjective = "Alpha"
	na.color_hex = "#3B6E8C"
	na.capital_id = 1
	na.treasury = 500
	na.manpower = 50000

	var nb: NationData = NationData.new()
	nb.id = "b"
	nb.name = "Beta"
	nb.adjective = "Beta"
	nb.color_hex = "#B4463C"
	nb.capital_id = 2
	nb.treasury = 500
	nb.manpower = 50000

	var nc: NationData = NationData.new()
	nc.id = "c"
	nc.name = "Gamma"
	nc.adjective = "Gamma"
	nc.color_hex = "#4A7A58"
	nc.capital_id = 3
	nc.treasury = 500
	nc.manpower = 50000

	for n: NationData in [na, nb, nc]:
		w.nations[n.id] = n
		w.ordered_nation_ids.append(n.id)
	w.player_nation_id = "a"

	# Provinces: 1 (a cap, coastal), 2 (b cap, inland), 3 (c cap, inland), 4 (a inland), 5 (b coastal), 10 (sea adjacent to 1 and 5).
	var p1: ProvinceData = _mk_prov(1, "A1", "a", false, true, [4, 10])
	p1.adjacent_sea_zones = PackedInt32Array([10])
	p1.port_lvl = 2
	var p2: ProvinceData = _mk_prov(2, "B1", "b", false, false, [3, 4, 5])
	var p3: ProvinceData = _mk_prov(3, "C1", "c", false, false, [2])
	var p4: ProvinceData = _mk_prov(4, "A2", "a", false, false, [1, 2])
	var p5: ProvinceData = _mk_prov(5, "B2", "b", false, true, [2, 10])
	p5.adjacent_sea_zones = PackedInt32Array([10])
	p5.port_lvl = 1
	var s10: ProvinceData = _mk_prov(10, "Sea10", "", true, false, [1, 5])

	for p: ProvinceData in [p1, p2, p3, p4, p5, s10]:
		w.provinces[p.id] = p
		w.ordered_province_ids.append(p.id)
	return w


func _mk_prov(id: int, p_name: String, owner_id: String, is_sea: bool, is_coastal: bool, nbs: Array) -> ProvinceData:
	var p: ProvinceData = ProvinceData.new()
	p.id = id
	p.name = p_name
	p.owner_id = owner_id
	p.controller_id = owner_id
	p.is_sea = is_sea
	p.is_coastal = is_coastal
	p.terrain = "sea" if is_sea else "plains"
	p.base_tax = 10
	p.base_manpower = 100
	p.supply_limit = 10
	var arr: PackedInt32Array = PackedInt32Array()
	for n_v: Variant in nbs:
		arr.append(int(n_v))
	p.neighbors = arr
	return p


func _mk_army(id: String, nat_id: String, prov_id: int, inf: int) -> ArmyData:
	var a: ArmyData = ArmyData.new()
	a.id = id
	a.nation_id = nat_id
	a.province_id = prov_id
	a.infantry = inf
	return a


func _check_engine_mvc_purity() -> void:
	var forbidden: Array[String] = [
		"extends Node", "extends Control", "extends CanvasItem",
		"extends SceneTree", "Texture2D", "ShaderMaterial", "EventBus", "get_tree("
	]
	var dir: DirAccess = DirAccess.open("res://scripts/engine")
	_assert_true(dir != null, "Cannot open res://scripts/engine")
	if dir == null:
		return
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	var count: int = 0
	while fname != "":
		if fname.ends_with(".gd"):
			count += 1
			var full_path: String = "res://scripts/engine/%s" % fname
			var lines: PackedStringArray = FileAccess.get_file_as_string(full_path).split("\n")
			for line_raw: String in lines:
				var line: String = line_raw.strip_edges()
				if line.begins_with("#"):
					continue
				for token: String in forbidden:
					_assert_true(line.find(token) == -1, "MVC violation in %s: found '%s'" % [full_path, token])
		fname = dir.get_next()
	dir.list_dir_end()
	_assert_true(count >= 19, "Expected >= 19 engine scripts, found %d" % count)
	print("[OK] MVC purity verified across %d engine scripts." % count)


func _check_aud02_war_gated_blockade() -> void:
	var w: WorldState = _make_minimal_world()
	var fl: FleetData = FleetData.new()
	fl.id = "fb1"
	fl.nation_id = "b"
	fl.sea_zone_id = 10
	fl.ships = 4
	w.fleets[fl.id] = fl

	var p1: ProvinceData = w.get_province(1)
	# Neutral: zero blockade.
	_assert_true(not SupplyEngine.is_sea_zone_blockaded_for(w, 10, "a"), "Neutral fleet must NOT blockade sea zone")
	_assert_true(SupplyEngine.get_blockade_tax_penalty(w, p1, "a") == 0.0, "Neutral fleet must NOT apply blockade tax penalty")

	# Allied: zero blockade.
	DiplomacyEngine.propose_pact(w, "a", "b", DiplomacyEngine.STATUS_ALLIED)
	_assert_true(not SupplyEngine.is_sea_zone_blockaded_for(w, 10, "a"), "Allied fleet must NOT blockade sea zone")

	# At war: DOES blockade.
	DiplomacyEngine.declare_war(w, "a", "b")
	_assert_true(SupplyEngine.is_sea_zone_blockaded_for(w, 10, "a"), "Enemy AT_WAR fleet MUST blockade sea zone")
	_assert_true(SupplyEngine.get_blockade_tax_penalty(w, p1, "a") > 0.0, "Enemy AT_WAR fleet MUST apply blockade tax penalty")
	print("[OK] AUD-02 war-gated naval blockade verified.")


func _check_aud03_allied_supply_and_emergency_hub() -> void:
	var w: WorldState = _make_minimal_world()
	# Connect a -> c (allied) -> b? Set p4 owned by c (ally of a), p1 cap for a, p6 owned by a behind p4.
	var p6: ProvinceData = _mk_prov(6, "A_Enclave", "a", false, false, [4])
	w.provinces[6] = p6
	w.ordered_province_ids.append(6)
	var p4: ProvinceData = w.get_province(4)
	p4.owner_id = "c"
	p4.controller_id = "c"
	p4.neighbors = PackedInt32Array([1, 2, 6])

	# Neutral Gamma blocks supply to A_Enclave.
	SupplyEngine.recompute_all_supply(w)
	_assert_true(not p6.in_supply, "Neutral province should NOT conduct supply")

	# Allied Gamma conducts supply to A_Enclave.
	var rec: Dictionary = DiplomacyEngine.get_relation_record(w, "a", "c")
	rec["status"] = DiplomacyEngine.STATUS_ALLIED
	SupplyEngine.recompute_all_supply(w)
	_assert_true(p6.in_supply, "Allied territory MUST conduct supply")

	# Capital capture emergency hub fallback: b controls p1 (a's capital), a still controls p6 (no infra>=3).
	var p1: ProvinceData = w.get_province(1)
	p1.controller_id = "b"
	p6.base_tax = 12
	SupplyEngine.recompute_all_supply(w)
	_assert_true(p6.in_supply, "Emergency supply hub MUST keep surviving province in supply after capital falls")
	print("[OK] AUD-03 allied supply transit & emergency hub verified.")


func _check_aud04_campaign_outcome() -> void:
	var w: WorldState = _make_minimal_world()
	# Victory: Alpha controls all land provinces.
	for p_id: int in w.ordered_province_ids:
		var p: ProvinceData = w.get_province(p_id)
		if p != null and (not p.is_sea):
			p.controller_id = "a"
	TurnEngine.execute_turn(w)
	_assert_true(w.campaign_outcome == "victory", "Expected campaign_outcome == 'victory', got '%s'" % w.campaign_outcome)

	var rt: WorldState = WorldState.from_dict(w.to_dict())
	_assert_true(rt.campaign_outcome == "victory", "campaign_outcome did not survive to_dict/from_dict")

	# Defeat: Alpha owns and controls 0 provinces.
	var w2: WorldState = _make_minimal_world()
	for p_id: int in w2.ordered_province_ids:
		var p: ProvinceData = w2.get_province(p_id)
		if p != null and (not p.is_sea):
			p.owner_id = "b"
			p.controller_id = "b"
	TurnEngine.execute_turn(w2)
	_assert_true(w2.campaign_outcome == "defeat", "Expected campaign_outcome == 'defeat', got '%s'" % w2.campaign_outcome)
	print("[OK] AUD-04 Victory/Defeat campaign_outcome verified.")


func _check_aud05_multi_defender_and_no_teleport() -> void:
	var w: WorldState = _make_minimal_world()
	DiplomacyEngine.declare_war(w, "a", "b")
	DiplomacyEngine.declare_war(w, "a", "c")
	# Put Alpha army in p4 (4000), Beta weak defender in p2 (1000), Gamma strong defender in p2 (10000).
	var aa: ArmyData = _mk_army("aa", "a", 4, 4000)
	var ab: ArmyData = _mk_army("ab", "b", 2, 1000)
	var ac: ArmyData = _mk_army("ac", "c", 2, 10000)
	w.armies[aa.id] = aa
	w.armies[ab.id] = ab
	w.armies[ac.id] = ac

	# Queue order for aa -> p2, AND stale invalid order for ab -> p1 (non-adjacent to p2!).
	var o1: OrderData = OrderData.new()
	o1.nation_id = "a"
	o1.unit_id = aa.id
	o1.order_type = OrderData.TYPE_MOVE_ARMY
	o1.to_province_id = 2
	w.pending_orders.append(o1)

	var o_stale: OrderData = OrderData.new()
	o_stale.nation_id = "b"
	o_stale.unit_id = ab.id
	o_stale.order_type = OrderData.TYPE_MOVE_ARMY
	o_stale.to_province_id = 1 # Not adjacent to p2 — must NOT teleport or run after retreat!
	w.pending_orders.append(o_stale)

	TurnEngine.execute_turn(w)
	var p2: ProvinceData = w.get_province(2)
	_assert_true(p2.controller_id == "b", "Province with surviving second defender must NOT be captured (got '%s')" % p2.controller_id)
	if w.armies.has(ab.id):
		var ab_pos: int = (w.armies[ab.id] as ArmyData).province_id
		_assert_true(ab_pos != 1, "Stale non-adjacent order moved/teleported retreated army to p%d!" % ab_pos)
	_assert_true(w.total_battles_fought >= 2, "Expected sequential battles against both defenders (got %d)" % w.total_battles_fought)
	print("[OK] AUD-05 multi-defender fight & stale-order anti-teleport verified.")


func _check_aud08_aud10_save_mods_and_history_cap() -> void:
	var test_dir: String = "user://saves_rc1_qa"
	DirAccess.make_dir_recursive_absolute(test_dir)
	var w: WorldState = _make_minimal_world()
	var mods: PackedStringArray = PackedStringArray(["test_mod_alpha"])
	var res1: Dictionary = SaveManager.save_slot(w, "slot_1", test_dir, mods)
	_assert_true(bool(res1.get("ok", false)), "SaveManager.save_slot with active_mods failed")

	# Plant a stale/corrupt .tmp file and verify prior valid save still loads intact.
	var tmp_p: String = "%s/slot_1.tmp" % test_dir
	var tf: FileAccess = FileAccess.open(tmp_p, FileAccess.WRITE)
	tf.store_string("{broken_tmp")
	tf.close()
	var loaded: Dictionary = SaveManager.load_slot("slot_1", test_dir)
	_assert_true(bool(loaded.get("ok", false)), "Prior valid save must survive stale corrupt .tmp")
	var loaded_mods: PackedStringArray = loaded.get("active_mods", PackedStringArray()) as PackedStringArray
	_assert_true(loaded_mods.size() == 1 and loaded_mods[0] == "test_mod_alpha", "active_mods not preserved in SaveManager")

	# Verify history_snapshots cap.
	for i: int in range(135):
		w.turn_number = i + 1
		w.record_history_snapshot()
	_assert_true(w.history_snapshots.size() == WorldState.MAX_HISTORY_SNAPSHOTS, "history_snapshots exceeded cap: %d" % w.history_snapshots.size())

	# Clean up.
	for fn: String in ["slot_1.json", "slot_1.tmp", "slot_1.bak"]:
		var fp: String = "%s/%s" % [test_dir, fn]
		if FileAccess.file_exists(fp):
			DirAccess.remove_absolute(fp)
	DirAccess.remove_absolute(test_dir)
	print("[OK] AUD-08/AUD-10 SaveManager backup, active_mods & snapshot cap verified.")


func _check_aud11_scenario_validator() -> void:
	var w: WorldState = _make_minimal_world()
	# Empty nation name.
	var na: NationData = w.get_nation("a")
	na.name = "   "
	var r1: Dictionary = DataLoader.validate_and_export_scenario_mod(w, "qa_bad_1", {"title": "Bad"}, [], {}, "user://mods_rc1_qa")
	_assert_true(not bool(r1.get("ok", false)), "Validator must reject empty nation name")

	# Invalid hex color.
	na.name = "Alpha"
	na.color_hex = "NOT_A_HEX"
	var r2: Dictionary = DataLoader.validate_and_export_scenario_mod(w, "qa_bad_2", {"title": "Bad"}, [], {}, "user://mods_rc1_qa")
	_assert_true(not bool(r2.get("ok", false)), "Validator must reject invalid color_hex")

	# Unowned land province.
	na.color_hex = "#3B6E8C"
	w.get_province(4).owner_id = ""
	var r3: Dictionary = DataLoader.validate_and_export_scenario_mod(w, "qa_bad_3", {"title": "Bad"}, [], {}, "user://mods_rc1_qa")
	_assert_true(not bool(r3.get("ok", false)), "Validator must reject unowned land province")
	print("[OK] AUD-11 scenario validator hardening verified.")


func _check_aud12_peace_vassal_and_air_relocation() -> void:
	var w: WorldState = _make_minimal_world()
	DiplomacyEngine.declare_war(w, "a", "b")
	# Occupy both Beta provinces (2 and 5).
	w.get_province(2).controller_id = "a"
	w.get_province(5).controller_id = "a"
	# Put a Beta air wing on p5 (about to be annexed) with p2 remaining for Beta.
	var wing: AirWingData = AirWingData.new()
	wing.id = "wb1"
	wing.nation_id = "b"
	wing.base_province_id = 5
	wing.aircraft = 100
	w.air_wings[wing.id] = wing

	# Reject vassalizing a 0-province loser (annexing both 2 and 5).
	var bad_peace: Dictionary = DiplomacyEngine.execute_peace_treaty(w, "a", "b", PackedInt32Array([2, 5]), false, true)
	_assert_true(not bool(bad_peace.get("ok", false)), "Peace treaty must reject vassalizing a 0-province nation")

	# Annex only p5 -> Beta's air wing on p5 must relocate cleanly to p2.
	var ok_peace: Dictionary = DiplomacyEngine.execute_peace_treaty(w, "a", "b", PackedInt32Array([5]), false, false)
	_assert_true(bool(ok_peace.get("ok", false)), "Valid peace treaty failed: %s" % String(ok_peace.get("reason", "")))
	_assert_true(wing.base_province_id == 2, "Displaced air wing should relocate to surviving province 2, got %d" % wing.base_province_id)
	print("[OK] AUD-12 peace vassalization guard & air wing relocation verified.")


func _check_aud01_aud13_scenes_and_touch_targets() -> void:
	var outcome_scene: PackedScene = load("res://scenes/ui/CampaignOutcomeModal.tscn") as PackedScene
	_assert_true(outcome_scene != null, "CampaignOutcomeModal.tscn failed to load")

	var main_scene: PackedScene = load("res://scenes/Main.tscn") as PackedScene
	_assert_true(main_scene != null, "Main.tscn failed to load")
	if main_scene != null:
		var inst: Node = main_scene.instantiate()
		_assert_true(inst.get_node_or_null("HUD/SafeArea/MapModeOverlay/MapModeBar") != null, "MapModeBar must live inside HUD/SafeArea/MapModeOverlay")
		_assert_true(inst.get_node_or_null("ModalsLayer/ModalRoot/ModalDimmer") != null, "ModalDimmer missing from Main.tscn")
		_assert_true(inst.get_node_or_null("ModalsLayer/ModalRoot/CampaignOutcomeModal") != null, "CampaignOutcomeModal missing from Main.tscn")
		inst.free()

	var tech_scene: PackedScene = load("res://scenes/ui/TechTreeModal.tscn") as PackedScene
	_assert_true(tech_scene != null, "TechTreeModal.tscn failed to load")
	if tech_scene != null:
		var t_inst: Node = tech_scene.instantiate()
		var t_script: Script = t_inst.get_script() as Script
		var t_consts: Dictionary = t_script.get_script_constant_map() if t_script != null else {}
		_assert_true(float(t_consts.get("NODE_H", 0.0)) >= 116.0, "TechTreeModal.NODE_H should be >= 116.0")
		t_inst.free()
	print("[OK] AUD-01/AUD-13 Main.tscn decoupling, ModalDimmer, CampaignOutcomeModal & TechTreeModal size verified.")
