extends SceneTree
## Verification suite for Sovereign Front v2.5 Living Atlas Edition:
## - Pure RefCounted MVC purity across all 19 engine scripts
## - CombatResolver.preview_attack() non-mutating odds estimator + seasonal weather modifiers
## - TurnEngine.split_army() & disband_army() mechanics & economy updates
## - WorldState.war_chronicle, province_history, era_summary, historical_wars & NationData.ruler/bio
## - Lossless deterministic Save/Load JSON round-trip with v2.5 fields
## - All 5 real-world maps have era_summary, 3 historical_wars, 10 rulers/bios, and 15 events
## - Observer mode 10-turn AI chronicle generation + v2.5 UI scenes load cleanly

var _failures: int = 0
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true
	print("=== Sovereign Front v2.5 Living Atlas Verification Suite ===")
	_check_engine_mvc_purity()
	_check_seasons_and_preview()
	_check_split_and_disband()
	_check_chronicle_and_roundtrip()
	_check_all_real_map_lore()
	_check_scenes_load()

	if _failures == 0:
		print("ALL v2.5 LIVING ATLAS CHECKS PASSED (0 failures).")
		quit(0)
	else:
		print("v2.5 VERIFICATION FAILED (%d failure(s))." % _failures)
		quit(1)
	return true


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
				_assert_true(not src.contains(tok), "MVC violation in %s: '%s'" % [fn, tok])
		fn = dir.get_next()
	dir.list_dir_end()
	_assert_true(checked == 19, "Expected 19 pure engine scripts, found %d" % checked)
	print("[OK] MVC purity verified across %d engine scripts." % checked)


func _check_seasons_and_preview() -> void:
	_assert_true(CombatResolver.get_season_attack_multiplier(1, "mountains") < 0.90, "Winter mountains should penalize attack")
	_assert_true(CombatResolver.get_season_attack_multiplier(7, "plains") > 1.00, "Summer plains should boost attack")
	_assert_true(is_equal_approx(CombatResolver.get_season_attack_multiplier(4, "hills"), 1.0), "Spring should be neutral")

	var w: WorldState = DataLoader.load_world_state("americas_1861")
	_assert_true(w != null, "Failed loading americas_1861")
	if w == null:
		return
	_assert_true(w.get_season_name() == "Spring", "APR 1861 must be Spring")
	var atk: ArmyData = null
	for k: Variant in w.armies.keys():
		var a: ArmyData = w.armies[k] as ArmyData
		if a != null and a.nation_id == "union":
			atk = a
			break
	_assert_true(atk != null, "Expected a Union army")
	if atk != null:
		var pre_str: int = atk.get_total_strength()
		var targets: PackedInt32Array = w.get_valid_move_targets_for_army(atk.id)
		_assert_true(targets.size() > 0, "Expected valid move targets for Union army")
		if targets.size() > 0:
			var tp: ProvinceData = w.get_province(targets[0])
			var pv: Dictionary = CombatResolver.preview_attack(w, atk, tp, false)
			_assert_true(bool(pv.get("valid", false)), "preview_attack should return valid=true")
			_assert_true(atk.get_total_strength() == pre_str, "preview_attack must NOT mutate army strength")
	print("[OK] Seasonal weather modifiers & non-mutating preview_attack() verified.")


func _check_split_and_disband() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	var nat: NationData = w.get_nation("valoria")
	var army: ArmyData = w.get_nation_army_in_province("valoria", nat.capital_id)
	_assert_true(army != null, "Expected Valoria capital army")
	if army == null:
		return
	var orig_str: int = army.get_total_strength()
	var sp_res: Dictionary = TurnEngine.split_army(w, army.id)
	_assert_true(bool(sp_res.get("ok", false)), "Expected split_army to succeed")
	var new_id: String = String(sp_res.get("new_army_id", ""))
	_assert_true(w.armies.has(new_id), "Expected detached army in world.armies")
	var det: ArmyData = w.armies[new_id] as ArmyData
	_assert_true(army.get_total_strength() + det.get_total_strength() == orig_str, "Split must conserve exact troop strength")

	var mp_before: int = nat.manpower
	var t_before: int = nat.treasury
	var dis_res: Dictionary = TurnEngine.disband_army(w, new_id)
	_assert_true(bool(dis_res.get("ok", false)), "Expected disband_army to succeed")
	_assert_true(not w.armies.has(new_id), "Disbanded army must be removed")
	_assert_true(nat.manpower > mp_before and nat.treasury > t_before, "Disband must refund manpower and treasury")
	print("[OK] TurnEngine.split_army() & disband_army() verified.")


func _check_chronicle_and_roundtrip() -> void:
	var w: WorldState = DataLoader.load_world_state("world_1936")
	w.player_nation_id = "" # Observer mode
	w.ai_enabled = true
	for _t: int in range(10):
		TurnEngine.execute_turn(w)
	_assert_true(not w.war_chronicle.is_empty(), "Expected live war_chronicle entries after 10 Observer turns")
	_assert_true(not w.province_history.is_empty(), "Expected province_history captures after 10 Observer turns")
	var w_json_in: String = JSON.stringify(w.war_chronicle, "", true)
	var ph_json_in: String = JSON.stringify(w.province_history, "", true)
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(w.to_dict(), "", true)) as Dictionary
	var w2: WorldState = WorldState.from_dict(parsed)
	var w_json_out: String = JSON.stringify(w2.war_chronicle, "", true)
	var ph_json_out: String = JSON.stringify(w2.province_history, "", true)
	_assert_true(w_json_in.sha256_text() == w_json_out.sha256_text(), "war_chronicle SHA-256 mismatch after JSON round-trip!")
	_assert_true(ph_json_in.sha256_text() == ph_json_out.sha256_text(), "province_history SHA-256 mismatch after JSON round-trip!")
	_assert_true(w.era_summary == w2.era_summary and w.historical_wars.size() == w2.historical_wars.size(), "Atlas lore mismatch after round-trip!")
	_assert_true(w.turn_number == w2.turn_number and w.year == w2.year and w.month == w2.month, "Date mismatch after round-trip!")
	print("[OK] Observer chronicle (%d events, %d prov histories) & exact SHA-256 round-trip verified." % [w.war_chronicle.size(), w.province_history.size()])


func _check_all_real_map_lore() -> void:
	var slugs: Array[String] = ["world_1936", "europe_1936", "americas_1861", "east_asia_1860", "gunpowder_empires_1526"]
	for slug: String in slugs:
		var w: WorldState = DataLoader.load_world_state(slug)
		_assert_true(w != null, "[%s] failed load" % slug)
		if w == null:
			continue
		_assert_true(w.era_summary.length() >= 30, "[%s] missing era_summary" % slug)
		_assert_true(w.historical_wars.size() >= 3, "[%s] expected >=3 historical_wars, got %d" % [slug, w.historical_wars.size()])
		_assert_true(w.event_defs.size() == 15, "[%s] expected 15 events, got %d" % [slug, w.event_defs.size()])
		var rulers_ok: int = 0
		for nid: String in w.ordered_nation_ids:
			var nat: NationData = w.get_nation(nid)
			if nat != null and nat.ruler != "" and nat.bio != "":
				rulers_ok += 1
		_assert_true(rulers_ok == 10, "[%s] expected 10 rulers+bios, got %d" % [slug, rulers_ok])
	print("[OK] All 5 real-world Atlas scenarios verified (era_summary, 3 historical_wars, 10 rulers/bios, 15 events each).")


func _check_scenes_load() -> void:
	var scenes: Array[String] = [
		"res://scenes/TitleScreen.tscn",
		"res://scenes/Main.tscn",
		"res://scenes/ui/GameHUD.tscn",
		"res://scenes/ui/LedgerModal.tscn",
		"res://scenes/ui/ProvinceInspector.tscn",
	]
	for sp: String in scenes:
		var ps: PackedScene = load(sp) as PackedScene
		_assert_true(ps != null, "Failed loading scene: %s" % sp)
	print("[OK] All v2.5 updated scenes loaded cleanly.")
