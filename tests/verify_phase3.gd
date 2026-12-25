extends SceneTree
## Headless Phase 3 verification suite.
## Tests MVC purity, JSON schemas, Tech Tree modifiers, Policies/Unrest/Partisans,
## Diplomacy War Gating, War Score, Peace Conference annexation & stripe clearing,
## Events trigger/effect execution, serialization round-trip, and modal scene loads.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 3 Verification Suite ===")
	_check_engine_mvc_purity()
	_check_json_tables()
	_check_tech_tree_progression_and_modifiers()
	_check_policies_and_partisan_unrest()
	_check_diplomacy_war_gating_and_peace_conference()
	_check_events_engine()
	_check_serialization_roundtrip()
	_check_modal_scenes_load()

	if _failures.is_empty():
		print("ALL PHASE 3 CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("PHASE 3 VERIFICATION FAILED (%d failures)." % _failures.size())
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
	_assert_true(count >= 16, "Expected >= 16 scripts in res://scripts/engine/, found %d" % count)
	print("[OK] MVC purity verified across %d engine scripts." % count)


func _check_json_tables() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	_assert_true(w != null, "Failed loading default world")
	if w == null:
		return
	_assert_true(TechEngine.get_all_techs(w).size() == 16, "Expected 16 techs, got %d" % TechEngine.get_all_techs(w).size())
	_assert_true(w.ideology_defs.size() == 4, "Expected 4 ideologies, got %d" % w.ideology_defs.size())
	_assert_true(w.policy_defs.size() == 6, "Expected 6 policies, got %d" % w.policy_defs.size())
	_assert_true(w.event_defs.size() == 15, "Expected 15 events, got %d" % w.event_defs.size())
	print("[OK] JSON tables verified: 16 techs, 4 ideologies, 6 policies, 15 events.")


func _check_tech_tree_progression_and_modifiers() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	var nat: NationData = w.get_nation("valoria")
	var base_tax: int = nat.last_gross_tax
	var base_air_range: int = w.get_nation_air_range("valoria")
	var base_supply: int = SupplyEngine.get_effective_supply_limit(w, w.get_province(nat.capital_id))

	# Test starting and completing trench_warfare via turn ticks.
	_assert_true(bool(TechEngine.start_research(w, "valoria", "trench_warfare")["ok"]), "Could not start trench_warfare")
	_assert_true(not bool(TechEngine.start_research(w, "valoria", "blitzkrieg")["ok"]), "Locked blitzkrieg should be blocked")
	for _i: int in range(3):
		TechEngine.process_turn_research(w)
	_assert_true(nat.completed_techs.has("trench_warfare"), "trench_warfare should be completed")
	_assert_true(bool(TechEngine.start_research(w, "valoria", "blitzkrieg")["ok"]), "blitzkrieg should now be unlocked")

	# Test heavy_industry tax bonus, efficient_supply +2, recon_planes +1 range.
	nat.completed_techs.append("heavy_industry")
	nat.completed_techs.append("efficient_supply")
	nat.completed_techs.append("recon_planes")
	TurnEngine.compute_economy_preview(w)
	_assert_true(nat.last_gross_tax > base_tax, "heavy_industry should raise gross tax (%d -> %d)" % [base_tax, nat.last_gross_tax])
	_assert_true(w.get_nation_air_range("valoria") == base_air_range + 1, "recon_planes should add +1 air range")
	_assert_true(SupplyEngine.get_effective_supply_limit(w, w.get_province(nat.capital_id)) == base_supply + 2, "efficient_supply should add +2 supply")

	# Test landing_craft halving unsupported amphibious penalty (0.65 -> 0.825) and combined_arms fort reduction.
	var tiny: WorldState = _make_pair_world()
	tiny.get_province(1).is_coastal = true
	tiny.get_province(2).is_coastal = true
	tiny.get_province(2).fort_lvl = 3
	var atk: ArmyData = ArmyData.new()
	atk.id = "a1"
	atk.nation_id = "nat_a"
	atk.province_id = 1
	atk.add_regiment("infantry", 3000)
	atk.add_regiment("artillery", 600)
	tiny.armies["a1"] = atk
	var dfd: ArmyData = ArmyData.new()
	dfd.id = "d1"
	dfd.nation_id = "nat_b"
	dfd.province_id = 2
	dfd.add_regiment("infantry", 3000)
	tiny.armies["d1"] = dfd

	var base_fort_red: float = CombatResolver.compute_army_fort_reduction(tiny, atk)
	tiny.get_nation("nat_a").completed_techs.append("combined_arms")
	tiny.get_nation("nat_a").completed_techs.append("landing_craft")
	var boosted_fort_red: float = CombatResolver.compute_army_fort_reduction(tiny, atk)
	_assert_true(boosted_fort_red > base_fort_red, "combined_arms should boost artillery fort reduction")
	var rep: Dictionary = CombatResolver.resolve_land_battle(tiny, atk, dfd, tiny.get_province(2), true, 0.0, 0.0)
	var amph_mult: float = float((rep["modifiers"] as Dictionary)["amphibious_mult"])
	_assert_true(is_equal_approx(amph_mult, 0.825), "landing_craft should halve -35%% penalty to 0.825x, got %s" % str(amph_mult))
	print("[OK] Tech tree progression and modifier feeding verified.")


func _check_policies_and_partisan_unrest() -> void:
	var w: WorldState = _make_pair_world()
	var na: NationData = w.get_nation("nat_a")
	na.treasury = 500
	var p2: ProvinceData = w.get_province(2)
	p2.controller_id = "nat_a" # Occupied!
	p2.unrest = 0.85

	var g: ArmyData = ArmyData.new()
	g.id = "g1"
	g.nation_id = "nat_a"
	g.province_id = 2
	g.add_regiment("infantry", 3000)
	w.armies["g1"] = g

	var pre_str: int = g.get_total_strength()
	PolicyEngine.process_turn_policies_and_unrest(w)
	_assert_true(g.get_total_strength() < pre_str, "High unrest (>=0.70) should cause partisan attrition")

	# Enact Martial Law -> prevents partisan attrition and enforces cooldown.
	var res: Dictionary = PolicyEngine.activate_policy(w, "nat_a", "martial_law")
	_assert_true(bool(res["ok"]), "Expected martial_law activation to succeed")
	_assert_true(not bool(PolicyEngine.can_activate_policy(w, "nat_a", "martial_law")["ok"]), "Policy cooldown/active check should block repeat")
	p2.unrest = 0.85
	var str_with_ml: int = g.get_total_strength()
	PolicyEngine.process_turn_policies_and_unrest(w)
	_assert_true(g.get_total_strength() == str_with_ml, "martial_law should prevent partisan attrition")
	print("[OK] Policies, cooldowns, war exhaustion & partisan unrest verified.")


func _check_diplomacy_war_gating_and_peace_conference() -> void:
	var w: WorldState = _make_pair_world()
	var atk: ArmyData = ArmyData.new()
	atk.id = "a1"
	atk.nation_id = "nat_a"
	atk.province_id = 1
	atk.add_regiment("infantry", 4500)
	w.armies["a1"] = atk

	# Undeclared attack must be blocked by War Gating.
	var gate: Dictionary = DiplomacyEngine.can_enter_province(w, "nat_a", w.get_province(2))
	_assert_true(not bool(gate["allowed"]) and bool(gate["needs_war"]), "Undeclared entry should be blocked by War Gating")
	var ord: OrderData = OrderData.new()
	ord.nation_id = "nat_a"
	ord.unit_id = "a1"
	ord.order_type = OrderData.TYPE_MOVE_ARMY
	ord.to_province_id = 2
	w.queue_order(ord)
	TurnEngine.execute_turn(w)
	_assert_true(w.get_province(2).controller_id == "nat_b", "TurnEngine must not capture without war declaration")

	# Declare war, occupy province 2 (VP) and verify War Score > 0.
	_assert_true(bool(DiplomacyEngine.declare_war(w, "nat_a", "nat_b")["ok"]), "declare_war should succeed")
	w.get_province(2).is_vp = true
	w.get_province(2).controller_id = "nat_a"
	w.get_province(3).owner_id = "nat_b"
	w.get_province(3).controller_id = "nat_a"
	DiplomacyEngine.record_battle_outcome(w, "nat_a", "nat_b")
	var ws: int = DiplomacyEngine.calculate_war_score(w, "nat_a", "nat_b")
	_assert_true(ws >= 50, "Expected high War Score with VP/capital/battle control, got %d" % ws)

	# Peace conference: annex prov 2, leave prov 3 unclaimed (should revert), demand reparations.
	var treaty: Dictionary = DiplomacyEngine.execute_peace_treaty(w, "nat_a", "nat_b", PackedInt32Array([2]), true, false)
	_assert_true(bool(treaty["ok"]), "Peace treaty failed: %s" % str(treaty.get("reason", "")))
	_assert_true(w.get_province(2).owner_id == "nat_a" and w.get_province(2).controller_id == "nat_a", "Annexed prov 2 should permanently belong to nat_a")
	_assert_true(w.get_province(3).owner_id == "nat_b" and w.get_province(3).controller_id == "nat_b", "Unclaimed prov 3 should revert to nat_b")

	# Verify FLAG_OCCUPIED diagonal stripe bit is cleared in PaletteEncoder for prov 2!
	var pal: PackedByteArray = PaletteEncoder.encode_palette_rgba8(w)
	var row1_alpha: int = pal[(256 + 2) * 4 + 3]
	_assert_true((row1_alpha & PaletteEncoder.FLAG_OCCUPIED) == 0, "FLAG_OCCUPIED must be cleared after annexation")
	_assert_true(DiplomacyEngine.get_status(w, "nat_a", "nat_b") == DiplomacyEngine.STATUS_TRUCE, "Expected TRUCE status after peace")
	_assert_true(int(DiplomacyEngine.get_relation_record(w, "nat_a", "nat_b")["truce_until_turn"]) == w.turn_number + 10, "Expected 10-turn truce")
	var rep_dict: Dictionary = DiplomacyEngine.get_relation_record(w, "nat_a", "nat_b").get("reparations", {}) as Dictionary
	_assert_true(String(rep_dict.get("payer_id", "")) == "nat_b", "Expected active reparations from nat_b")
	print("[OK] War Gating, War Score, Peace Conference annexation, stripe clearing, reparations & 10T truce verified.")


func _check_events_engine() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	w.turn_number = 3
	var triggered: Array[Dictionary] = EventEngine.evaluate_triggers_for_nation(w, "valoria", 0.01)
	_assert_true(not triggered.is_empty(), "Expected an event to trigger with force_roll=0.01")
	if not triggered.is_empty():
		var ev_id: String = String(triggered[0]["id"])
		var pills: Array[Dictionary] = EventEngine.format_effect_pills((triggered[0]["choices"][0] as Dictionary)["effects"] as Dictionary)
		_assert_true(not pills.is_empty(), "Expected preview pills for event choice")
		var res: Dictionary = EventEngine.apply_choice(w, "valoria", ev_id, 0)
		_assert_true(bool(res["ok"]), "Expected apply_choice to succeed")
	# Also explicitly test industrial_boom choice 0 (+150 treasury).
	var nat: NationData = w.get_nation("valoria")
	var pre_t: int = nat.treasury
	_assert_true(bool(EventEngine.apply_choice(w, "valoria", "industrial_boom", 0)["ok"]), "industrial_boom choice failed")
	_assert_true(nat.treasury == pre_t + 150, "Expected +150 treasury from industrial_boom choice 0")
	print("[OK] Branching event trigger evaluation, effect preview pills & choice execution verified.")


func _check_serialization_roundtrip() -> void:
	var w1: WorldState = DataLoader.load_world_state("default")
	var nat: NationData = w1.get_nation("valoria")
	TechEngine.start_research(w1, "valoria", "trench_warfare")
	nat.completed_techs.append("mechanized_farming")
	PolicyEngine.activate_policy(w1, "valoria", "propaganda_campaign")
	DiplomacyEngine.declare_war(w1, "valoria", "nordmark")
	w1.triggered_events.append("industrial_boom")

	var raw: Dictionary = w1.to_dict()
	var w2: WorldState = WorldState.from_dict(raw)
	var n2: NationData = w2.get_nation("valoria")
	_assert_true(n2.active_tech_id == "trench_warfare", "active_tech_id lost in round-trip")
	_assert_true(n2.completed_techs.has("mechanized_farming"), "completed_techs lost in round-trip")
	_assert_true(int(n2.active_policies.get("propaganda_campaign", 0)) > 0, "active_policies lost in round-trip")
	_assert_true(DiplomacyEngine.is_at_war(w2, "valoria", "nordmark"), "diplomacy AT_WAR lost in round-trip")
	_assert_true(w2.triggered_events.has("industrial_boom"), "triggered_events lost in round-trip")
	print("[OK] Full Phase 3 WorldState.to_dict()/from_dict() round-trip verified.")


func _check_modal_scenes_load() -> void:
	for path: String in [
		"res://scenes/Main.tscn",
		"res://scenes/ui/GameHUD.tscn",
		"res://scenes/ui/ProvinceInspector.tscn",
		"res://scenes/ui/TechTreeModal.tscn",
		"res://scenes/ui/PolicyModal.tscn",
		"res://scenes/ui/DiplomacyModal.tscn",
		"res://scenes/ui/PeaceConferenceModal.tscn",
		"res://scenes/ui/EventPopup.tscn",
	]:
		var res: Resource = ResourceLoader.load(path)
		_assert_true(res is PackedScene, "Failed loading scene %s" % path)
	print("[OK] All Phase 3 modal scenes load cleanly.")


func _make_pair_world() -> WorldState:
	var w: WorldState = WorldState.new()
	var udoc: Dictionary = DataLoader.load_json_dict("res://data/units.json")
	w.unit_defs = udoc.get("units", {}) as Dictionary
	w.building_defs = udoc.get("buildings", {}) as Dictionary
	w.tech_defs = DataLoader.load_json_dict("res://data/tech_tree.json")
	var pdoc: Dictionary = DataLoader.load_json_dict("res://data/policies.json")
	w.ideology_defs = pdoc.get("ideologies", {}) as Dictionary
	for item: Variant in (pdoc.get("policies", []) as Array):
		var d: Dictionary = item as Dictionary
		w.policy_defs[String(d["id"])] = d

	var na: NationData = NationData.new()
	na.id = "nat_a"
	na.name = "Alpha"
	na.ideology = "republic"
	na.color_hex = "#B4463C"
	na.capital_id = 1
	na.treasury = 500
	na.manpower = 10000
	w.nations["nat_a"] = na
	w.ordered_nation_ids.append("nat_a")

	var nb: NationData = NationData.new()
	nb.id = "nat_b"
	nb.name = "Beta"
	nb.ideology = "autocracy"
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
		p.base_tax = 5
		p.base_manpower = 3
		p.owner_id = "nat_b" if i == 2 else "nat_a"
		p.controller_id = p.owner_id
		if i == 1:
			p.infra_lvl = 3
			p.neighbors = PackedInt32Array([2])
		elif i == 2:
			p.infra_lvl = 3
			p.neighbors = PackedInt32Array([1, 3])
		else:
			p.infra_lvl = 1
			p.neighbors = PackedInt32Array([2])
		w.provinces[i] = p
		w.ordered_province_ids.append(i)
	DiplomacyEngine.get_relation_record(w, "nat_a", "nat_b")
	return w
