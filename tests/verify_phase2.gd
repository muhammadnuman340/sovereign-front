extends SceneTree
## Headless Phase 2 verification suite.
## Tests MVC purity, units.json, economy math, encirclement BFS, combined-arms combat,
## occupation stripes palette bit, amphibious penalty, air support, and serialization round-trip.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 2 Verification Suite ===")
	_check_engine_mvc_purity()
	_check_units_json()
	_check_economy_tick_math()
	_check_encirclement_bfs_and_penalty()
	_check_combat_occupation_and_palette()
	_check_amphibious_penalty_and_support()
	_check_air_ground_support()
	_check_serialization_roundtrip()
	_check_resources_load()

	if _failures.is_empty():
		print("ALL PHASE 2 CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("PHASE 2 VERIFICATION FAILED (%d failures)." % _failures.size())
		quit(1)
	return true


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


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
	_assert_true(count >= 12, "Expected >= 12 scripts in res://scripts/engine/, found %d" % count)
	print("[OK] MVC purity verified across %d engine scripts." % count)


func _check_units_json() -> void:
	_assert_true(FileAccess.file_exists("res://data/units.json"), "Missing res://data/units.json")
	var doc: Dictionary = DataLoader.load_json_dict("res://data/units.json")
	var units: Dictionary = doc.get("units", {}) as Dictionary
	for u_key: String in ["infantry", "armor", "artillery", "fleet", "air_wing"]:
		_assert_true(units.has(u_key), "units.json missing unit '%s'" % u_key)
	print("[OK] units.json schema and 5 unit definitions verified.")


func _check_economy_tick_math() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	_assert_true(w != null, "Failed loading default world")
	if w == null:
		return
	var nat: NationData = w.get_nation("valoria")
	var start_t: int = nat.treasury
	var start_m: int = nat.manpower
	TurnEngine.compute_economy_preview(w)
	var expected_net_t: int = nat.last_gross_tax - nat.last_upkeep
	_assert_true(nat.last_net_treasury == expected_net_t, "Net treasury mismatch")
	_assert_true(nat.last_gross_tax > 0, "Expected positive gross tax")
	_assert_true(nat.last_upkeep > 0, "Expected positive unit upkeep")

	TurnEngine.execute_turn(w)
	_assert_true(w.turn_number == 2, "Expected turn_number == 2, got %d" % w.turn_number)
	_assert_true(w.month == 2 and w.year == 1936, "Expected FEB 1936, got %s" % w.get_date_string())
	_assert_true(nat.treasury == start_t + expected_net_t, "Treasury tick mismatch")
	_assert_true(nat.manpower >= start_m, "Expected manpower regen or neutral")

	# Verify bankruptcy attrition when treasury < 0.
	nat.treasury = -100
	nat.last_net_treasury = 0
	var test_army: ArmyData = w.get_nation_army_in_province("valoria", nat.capital_id)
	var pre_str: int = test_army.get_total_strength()
	# Zero out tax temporarily via clearing province ownership/control on valoria? Easier: set big treasury debt.
	nat.treasury = -99999
	TurnEngine.execute_turn(w)
	_assert_true(test_army.get_total_strength() < pre_str, "Expected bankruptcy attrition when treasury < 0")
	print("[OK] Economy tick math & bankruptcy attrition verified.")


func _check_encirclement_bfs_and_penalty() -> void:
	var w: WorldState = _build_tiny_world()
	# Line: 1(A capital, infra=3) - 2(B) - 3(A isolated pocket!)
	var a_pocket: ArmyData = ArmyData.new()
	a_pocket.id = "arm_pocket"
	a_pocket.nation_id = "nat_a"
	a_pocket.province_id = 3
	a_pocket.add_regiment("infantry", 3000)
	w.armies[a_pocket.id] = a_pocket

	SupplyEngine.recompute_all_supply(w)
	_assert_true(not w.get_province(3).in_supply, "Expected isolated province 3 to be out of supply")
	_assert_true(a_pocket.out_of_supply, "Expected army in province 3 to be flagged out_of_supply")

	# Verify -40% combat penalty on unsupplied attacker vs identical supplied defender.
	var def_b: ArmyData = ArmyData.new()
	def_b.id = "arm_b"
	def_b.nation_id = "nat_b"
	def_b.province_id = 2
	def_b.add_regiment("infantry", 3000)
	w.armies[def_b.id] = def_b

	var rep: Dictionary = CombatResolver.resolve_land_battle(w, a_pocket, def_b, w.get_province(2), false, 0.0, 0.0)
	var mods: Dictionary = rep["modifiers"] as Dictionary
	_assert_true(is_equal_approx(float(mods["attacker_supply_mult"]), 0.60), "Expected 0.60x OOS multiplier, got %s" % str(mods["attacker_supply_mult"]))

	# Verify 10% attrition on turn tick for out-of-supply army.
	var str_before: int = a_pocket.get_total_strength()
	TurnEngine.execute_turn(w)
	if w.armies.has(a_pocket.id):
		var expected_after: int = str_before - maxi(1, int(round(float(str_before) * 0.10)))
		_assert_true(a_pocket.get_total_strength() == expected_after, "Expected 10%% OOS attrition (%d), got %d" % [expected_after, a_pocket.get_total_strength()])
	print("[OK] Encirclement BFS, -40% combat penalty & 10% attrition verified.")


func _check_combat_occupation_and_palette() -> void:
	var w: WorldState = _build_tiny_world()
	# Strong combined-arms attacker in prov 1 attacking weak defender in prov 2 (owned by nat_b).
	var atk: ArmyData = ArmyData.new()
	atk.id = "arm_atk"
	atk.nation_id = "nat_a"
	atk.province_id = 1
	atk.add_regiment("infantry", 4500)
	atk.add_regiment("armor", 1500)
	atk.add_regiment("artillery", 1200)
	w.armies[atk.id] = atk

	var dfd: ArmyData = ArmyData.new()
	dfd.id = "arm_dfd"
	dfd.nation_id = "nat_b"
	dfd.province_id = 2
	dfd.add_regiment("infantry", 1500)
	w.armies[dfd.id] = dfd

	w.get_province(2).fort_lvl = 2
	var rep: Dictionary = CombatResolver.resolve_land_battle(w, atk, dfd, w.get_province(2), false, 0.0, 0.0)
	_assert_true(bool(rep["attacker_won"]), "Expected strong combined-arms attacker to win")
	_assert_true(bool(rep["captured"]), "Expected province 2 to be captured")
	_assert_true(w.get_province(2).owner_id == "nat_b", "Expected owner_id to remain nat_b")
	_assert_true(w.get_province(2).controller_id == "nat_a", "Expected controller_id to flip to nat_a")

	# Confirm PaletteEncoder sets FLAG_OCCUPIED (bit 0) on Row 1 alpha for province 2.
	var pal: PackedByteArray = PaletteEncoder.encode_palette_rgba8(w)
	var row1_alpha: int = pal[(256 + 2) * 4 + 3]
	_assert_true((row1_alpha & PaletteEncoder.FLAG_OCCUPIED) != 0, "Expected FLAG_OCCUPIED bit set on province 2 palette alpha")
	print("[OK] Combined-arms combat, controller_id vs owner_id & occupation stripe bit verified.")


func _check_amphibious_penalty_and_support() -> void:
	var w: WorldState = _build_tiny_world()
	w.get_province(1).is_coastal = true
	w.get_province(2).is_coastal = true
	w.get_province(2).adjacent_sea_zones = PackedInt32Array([10])
	var sea: ProvinceData = ProvinceData.new()
	sea.id = 10
	sea.name = "Strait"
	sea.is_sea = true
	sea.neighbors = PackedInt32Array([1, 2])
	w.provinces[10] = sea
	w.ordered_province_ids.append(10)

	# Without fleet support -> -35% (0.65x).
	var atk1: ArmyData = ArmyData.new()
	atk1.id = "a1"
	atk1.nation_id = "nat_a"
	atk1.province_id = 1
	atk1.add_regiment("infantry", 3000)
	var def1: ArmyData = ArmyData.new()
	def1.id = "d1"
	def1.nation_id = "nat_b"
	def1.province_id = 2
	def1.add_regiment("infantry", 3000)
	w.armies["a1"] = atk1
	w.armies["d1"] = def1
	var r_no_sup: Dictionary = CombatResolver.resolve_land_battle(w, atk1, def1, w.get_province(2), true, 0.0, 0.0)
	_assert_true(is_equal_approx(float((r_no_sup["modifiers"] as Dictionary)["amphibious_mult"]), 0.65), "Expected 0.65x unsupported amphibious penalty")

	# With friendly fleet support -> 1.0x (penalty negated).
	var flt: FleetData = FleetData.new()
	flt.id = "f1"
	flt.nation_id = "nat_a"
	flt.sea_zone_id = 10
	flt.add_ships(5)
	w.fleets["f1"] = flt

	var atk2: ArmyData = ArmyData.new()
	atk2.id = "a2"
	atk2.nation_id = "nat_a"
	atk2.province_id = 1
	atk2.add_regiment("infantry", 3000)
	var def2: ArmyData = ArmyData.new()
	def2.id = "d2"
	def2.nation_id = "nat_b"
	def2.province_id = 2
	def2.add_regiment("infantry", 3000)
	w.armies["a2"] = atk2
	w.armies["d2"] = def2
	var r_sup: Dictionary = CombatResolver.resolve_land_battle(w, atk2, def2, w.get_province(2), true, 0.0, 0.0)
	_assert_true(is_equal_approx(float((r_sup["modifiers"] as Dictionary)["amphibious_mult"]), 1.0), "Expected 1.0x supported amphibious multiplier")
	print("[OK] Amphibious landing -35% penalty and naval support negation verified.")


func _check_air_ground_support() -> void:
	var w: WorldState = _build_tiny_world()
	var atk: ArmyData = ArmyData.new()
	atk.id = "a1"
	atk.nation_id = "nat_a"
	atk.province_id = 1
	atk.add_regiment("infantry", 3000)
	w.armies["a1"] = atk
	var dfd: ArmyData = ArmyData.new()
	dfd.id = "d1"
	dfd.nation_id = "nat_b"
	dfd.province_id = 2
	dfd.add_regiment("infantry", 3000)
	w.armies["d1"] = dfd

	var wing: AirWingData = AirWingData.new()
	wing.id = "w1"
	wing.nation_id = "nat_a"
	wing.base_province_id = 1
	wing.add_aircraft(25)
	w.air_wings["w1"] = wing

	var ord_air: OrderData = OrderData.new()
	ord_air.nation_id = "nat_a"
	ord_air.unit_id = "w1"
	ord_air.order_type = OrderData.TYPE_AIR_MISSION
	ord_air.to_province_id = 2
	ord_air.mission = AirWingData.MISSION_GROUND_SUPPORT
	_assert_true(w.queue_order(ord_air), "Expected air wing order within 3 hops to queue")

	var ord_atk: OrderData = OrderData.new()
	ord_atk.nation_id = "nat_a"
	ord_atk.unit_id = "a1"
	ord_atk.order_type = OrderData.TYPE_MOVE_ARMY
	ord_atk.to_province_id = 2
	_assert_true(w.queue_order(ord_atk), "Expected land attack order to queue")

	var reports: Array[Dictionary] = TurnEngine.execute_turn(w)
	_assert_true(not reports.is_empty(), "Expected battle report from TurnEngine")
	if not reports.is_empty():
		var mods: Dictionary = reports[0]["modifiers"] as Dictionary
		_assert_true(float(mods.get("attacker_air_bonus", 0.0)) > 0.0, "Expected positive attacker_air_bonus in battle report")
	print("[OK] Air wing 3-hop ground support verified.")


func _check_serialization_roundtrip() -> void:
	var w1: WorldState = DataLoader.load_world_state("default")
	var nat: NationData = w1.get_nation("valoria")
	var arm: ArmyData = w1.get_nation_army_in_province("valoria", nat.capital_id)
	var targets: PackedInt32Array = w1.get_valid_move_targets_for_army(arm.id)
	if not targets.is_empty():
		var ord: OrderData = OrderData.new()
		ord.nation_id = "valoria"
		ord.unit_id = arm.id
		ord.order_type = OrderData.TYPE_MOVE_ARMY
		ord.to_province_id = targets[0]
		w1.queue_order(ord)

	var raw: Dictionary = w1.to_dict()
	var w2: WorldState = WorldState.from_dict(raw)
	_assert_true(w2.turn_number == w1.turn_number, "turn_number mismatch")
	_assert_true(w2.year == w1.year and w2.month == w1.month, "date mismatch")
	_assert_true(w2.armies.size() == w1.armies.size(), "armies count mismatch")
	_assert_true(w2.fleets.size() == w1.fleets.size(), "fleets count mismatch")
	_assert_true(w2.air_wings.size() == w1.air_wings.size(), "air_wings count mismatch")
	_assert_true(w2.pending_orders.size() == w1.pending_orders.size(), "pending_orders count mismatch")
	print("[OK] WorldState.to_dict()/from_dict() round-trip verified.")


func _check_resources_load() -> void:
	for path: String in [
		"res://scenes/Main.tscn",
		"res://scenes/WorldMap.tscn",
		"res://scenes/ui/GameHUD.tscn",
		"res://scenes/ui/ProvinceInspector.tscn",
	]:
		var res: Resource = ResourceLoader.load(path)
		_assert_true(res is PackedScene, "Failed loading scene %s" % path)
	print("[OK] All Phase 2 scenes load cleanly.")


func _build_tiny_world() -> WorldState:
	var w: WorldState = WorldState.new()
	var doc: Dictionary = DataLoader.load_json_dict("res://data/units.json")
	w.unit_defs = doc.get("units", {}) as Dictionary
	w.building_defs = doc.get("buildings", {}) as Dictionary

	var na: NationData = NationData.new()
	na.id = "nat_a"
	na.name = "Alpha"
	na.color_hex = "#B4463C"
	na.capital_id = 1
	na.treasury = 500
	na.manpower = 10000
	w.nations["nat_a"] = na
	w.ordered_nation_ids.append("nat_a")

	var nb: NationData = NationData.new()
	nb.id = "nat_b"
	nb.name = "Beta"
	nb.color_hex = "#3B6E8C"
	nb.capital_id = 2
	nb.treasury = 500
	nb.manpower = 10000
	w.nations["nat_b"] = nb
	w.ordered_nation_ids.append("nat_b")

	for i: int in [1, 2, 3]:
		var p: ProvinceData = ProvinceData.new()
		p.id = i
		p.name = "Prov %d" % i
		p.terrain = "plains"
		p.base_tax = 4
		p.base_manpower = 3
		p.owner_id = "nat_b" if i == 2 else "nat_a"
		p.controller_id = p.owner_id
		if i == 1:
			p.infra_lvl = 3
			p.airbase_lvl = 1
			p.neighbors = PackedInt32Array([2])
		elif i == 2:
			p.infra_lvl = 1
			p.neighbors = PackedInt32Array([1, 3])
		else:
			p.infra_lvl = 1
			p.neighbors = PackedInt32Array([2])
		w.provinces[i] = p
		w.ordered_province_ids.append(i)
	DiplomacyEngine.declare_war(w, "nat_a", "nat_b")
	return w
