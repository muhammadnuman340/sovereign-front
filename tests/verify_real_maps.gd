extends SceneTree
## Verification suite for the real-world Natural Earth 50m built-in scenarios:
##   - world_1936      ("Global Domination: 1936")
##   - europe_1936     ("Storm Over Europe: 1936")
##   - americas_1861   ("House Divided: 1861")
##   - east_asia_1860  ("Dragon & Chrysanthemum: 1860")
## Plus curated Atlas discovery check across all 6 built-in campaigns.

var _failures: int = 0


func _init() -> void:
	print("=== Real-World Theaters Verification Suite (v2.0 World Atlas) ===")
	_check_engine_mvc_purity()
	_check_discovery_all_six()
	_check_world_1936()
	_check_europe_1936()
	_check_americas_1861()
	_check_east_asia_1860()

	if _failures == 0:
		print("ALL REAL-WORLD THEATER CHECKS PASSED (0 failures).")
		quit(0)
	else:
		print("REAL-WORLD THEATER VERIFICATION FAILED (%d failure(s))." % _failures)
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


func _check_discovery_all_six() -> void:
	var disc: Dictionary = DataLoader.discover_scenarios()
	var scens: Array = disc.get("scenarios", []) as Array
	var warns: Array = disc.get("warnings", []) as Array
	_assert_true(warns.is_empty(), "Unexpected scenario discovery warnings: %s" % [str(warns)])
	var expected_titles: Array[String] = [
		"Shattered Crowns — 1936",
		"Global Domination: 1936",
		"Storm Over Europe: 1936",
		"House Divided: 1861",
		"Dragon & Chrysanthemum: 1860",
		"Gunpowder Empires: 1526",
	]
	var counts: Dictionary = {}
	var titles_in_order: Array[String] = []
	for sc_v: Variant in scens:
		var t: String = String((sc_v as Dictionary).get("title", ""))
		counts[t] = int(counts.get(t, 0)) + 1
		titles_in_order.append(t)
	for req: String in expected_titles:
		_assert_true(int(counts.get(req, 0)) == 1, "Expected exactly 1 '%s', got %d" % [req, int(counts.get(req, 0))])
	_assert_true(scens.size() >= expected_titles.size(), "Expected >= %d scenarios, got %d" % [expected_titles.size(), scens.size()])
	for i: int in range(expected_titles.size()):
		if i < titles_in_order.size():
			_assert_true(titles_in_order[i] == expected_titles[i], "Atlas order mismatch at %d: expected '%s', got '%s'" % [i, expected_titles[i], titles_in_order[i]])
	_assert_true(String((scens[0] as Dictionary).get("id", "")) == "default", "Default campaign must remain first")
	print("[OK] discover_scenarios() lists all 6 campaigns in curated Atlas order (0 warnings, 0 duplicates).")


func _check_common_real_map(slug: String, exp_year: int, exp_month: int, exp_date: String, exp_player: String) -> Dictionary:
	var w: WorldState = DataLoader.load_world_state(slug)
	_assert_true(w != null, "[%s] load_world_state returned null" % slug)
	if w == null:
		return {}

	_assert_true(w.year == exp_year, "[%s] Expected year %d, got %d" % [slug, exp_year, w.year])
	_assert_true(w.month == exp_month, "[%s] Expected month %d, got %d" % [slug, exp_month, w.month])
	_assert_true(w.get_date_string() == exp_date, "[%s] Expected date '%s', got '%s'" % [slug, exp_date, w.get_date_string()])
	_assert_true(w.player_nation_id == exp_player, "[%s] Expected player '%s', got '%s'" % [slug, exp_player, w.player_nation_id])
	_assert_true(w.ordered_nation_ids.size() == 10, "[%s] Expected 10 nations, got %d" % [slug, w.ordered_nation_ids.size()])

	var gval: Dictionary = w.validate_graph()
	_assert_true(bool(gval.get("valid", false)), "[%s] Graph invalid: %s" % [slug, str(gval.get("errors", []))])

	var owned_land: int = 0
	var by_name: Dictionary = {}
	for p_id: int in w.ordered_province_ids:
		var p: ProvinceData = w.get_province(p_id)
		by_name[p.name] = p
		if not p.is_sea and w.nations.has(p.owner_id):
			owned_land += 1
	_assert_true(owned_land == 100, "[%s] Expected 100 owned land provs, got %d" % [slug, owned_land])

	var id_path: String = "res://scenarios/%s/provinces_id.png" % slug
	var rel_path: String = "res://scenarios/%s/relief_map.png" % slug
	_assert_true(FileAccess.file_exists(id_path) and FileAccess.file_exists(rel_path), "[%s] Missing map PNGs" % slug)
	var id_img: Image = Image.new()
	var rel_img: Image = Image.new()
	_assert_true(id_img.load_png_from_buffer(FileAccess.get_file_as_bytes(id_path)) == OK, "[%s] Bad provinces_id.png" % slug)
	_assert_true(rel_img.load_png_from_buffer(FileAccess.get_file_as_bytes(rel_path)) == OK, "[%s] Bad relief_map.png" % slug)
	_assert_true(id_img.get_width() == 2048 and id_img.get_height() == 1024, "[%s] id_img not 2048x1024" % slug)
	_assert_true(rel_img.get_width() == 2048 and rel_img.get_height() == 1024, "[%s] rel_img not 2048x1024" % slug)

	for p_id: int in w.ordered_province_ids:
		var p: ProvinceData = w.get_province(p_id)
		var c: Color = id_img.get_pixel(clampi(int(p.center_x), 0, 2047), clampi(int(p.center_y), 0, 1023))
		var dec: int = int(round(c.r * 255.0)) + int(round(c.g * 255.0)) * 256
		_assert_true(dec == p_id, "[%s] Centroid mismatch #%d %s -> %d" % [slug, p_id, p.name, dec])

	_assert_true(w.event_defs.size() == 10, "[%s] Expected 10 events, got %d" % [slug, w.event_defs.size()])
	return {"world": w, "by_name": by_name}


func _run_15_turn_smoke(slug: String, w: WorldState) -> void:
	w.player_nation_id = ""
	w.ai_enabled = true
	var battles: int = 0
	for _t: int in range(15):
		TurnEngine.execute_turn(w)
		battles += w.battle_reports.size()
		for nat_id: String in w.ordered_nation_ids:
			var nat: NationData = w.get_nation(nat_id)
			_assert_true(not is_nan(float(nat.treasury)) and not is_inf(float(nat.treasury)), "[%s] Bad treasury %s" % [slug, nat_id])
			_assert_true(not is_nan(float(nat.manpower)) and not is_inf(float(nat.manpower)), "[%s] Bad manpower %s" % [slug, nat_id])
			_assert_true(not is_nan(nat.stability) and not is_inf(nat.stability), "[%s] Bad stability %s" % [slug, nat_id])
			_assert_true(not is_nan(nat.war_exhaustion) and not is_inf(nat.war_exhaustion), "[%s] Bad exh %s" % [slug, nat_id])
		for ak: Variant in w.armies.keys():
			var arm: ArmyData = w.armies[ak] as ArmyData
			_assert_true(w.provinces.has(arm.province_id), "[%s] Orphan army %s" % [slug, arm.id])
		for fk: Variant in w.fleets.keys():
			var flt: FleetData = w.fleets[fk] as FleetData
			_assert_true(w.provinces.has(flt.sea_zone_id), "[%s] Orphan fleet %s" % [slug, flt.id])
	print("[OK] [%s] 15-turn AI smoke test valid: end_date=%s, battles=%d, armies=%d, fleets=%d." % [slug, w.get_date_string(), battles, w.armies.size(), w.fleets.size()])


func _check_world_1936() -> void:
	var ctx: Dictionary = _check_common_real_map("world_1936", 1936, 1, "JAN 1936", "usa")
	if ctx.is_empty():
		return
	var w: WorldState = ctx["world"] as WorldState
	var by_name: Dictionary = ctx["by_name"] as Dictionary
	var sfo: ProvinceData = by_name["San Francisco"] as ProvinceData
	var was: ProvinceData = by_name["Washington"] as ProvinceData
	var lon: ProvinceData = by_name["London"] as ProvinceData
	var mos: ProvinceData = by_name["Moscow"] as ProvinceData
	var tok: ProvinceData = by_name["Tokyo"] as ProvinceData
	var cai: ProvinceData = by_name["Cairo"] as ProvinceData
	var cpt: ProvinceData = by_name["Cape Town"] as ProvinceData
	_assert_true(sfo.center_x < was.center_x and was.center_x < lon.center_x and lon.center_x < mos.center_x and mos.center_x < tok.center_x, "World 1936 W->E ordering failed")
	_assert_true(lon.center_y < cai.center_y and cai.center_y < cpt.center_y, "World 1936 N->S ordering failed")
	_assert_true(DiplomacyEngine.is_at_war(w, "japan", "china"), "Expected japan/china AT_WAR")
	_assert_true(DiplomacyEngine.get_status(w, "usa", "britain") == DiplomacyEngine.STATUS_ALLIED, "Expected usa/britain ALLIED")
	_assert_true(DiplomacyEngine.get_status(w, "germany", "britain") == DiplomacyEngine.STATUS_TRUCE, "Expected germany/britain TRUCE")
	print("[OK] [world_1936] 2048x1024 map, 124/124 centroids, global geography, diplomacy & 10 events verified.")
	_run_15_turn_smoke("world_1936", w)


func _check_europe_1936() -> void:
	var ctx: Dictionary = _check_common_real_map("europe_1936", 1936, 1, "JAN 1936", "britain")
	if ctx.is_empty():
		return
	var w: WorldState = ctx["world"] as WorldState
	var by_name: Dictionary = ctx["by_name"] as Dictionary
	var lon: ProvinceData = by_name["London"] as ProvinceData
	var par: ProvinceData = by_name["Paris"] as ProvinceData
	var ber: ProvinceData = by_name["Berlin"] as ProvinceData
	var war: ProvinceData = by_name["Warsaw"] as ProvinceData
	var mos: ProvinceData = by_name["Moscow"] as ProvinceData
	var stk: ProvinceData = by_name["Stockholm"] as ProvinceData
	var rom: ProvinceData = by_name["Rome"] as ProvinceData
	_assert_true(lon.center_x < par.center_x and par.center_x < ber.center_x and ber.center_x < war.center_x and war.center_x < mos.center_x, "Europe W->E ordering failed")
	_assert_true(stk.center_y < rom.center_y, "Stockholm must be north of Rome")
	_assert_true(DiplomacyEngine.is_at_war(w, "italy", "balkans"), "Expected italy/balkans AT_WAR")
	_assert_true(DiplomacyEngine.get_status(w, "britain", "france") == DiplomacyEngine.STATUS_ALLIED, "Expected britain/france ALLIED")
	_assert_true(DiplomacyEngine.get_status(w, "germany", "poland") == DiplomacyEngine.STATUS_TRUCE, "Expected germany/poland TRUCE")
	print("[OK] [europe_1936] 2048x1024 map, 124/124 centroids, geography, diplomacy & 10 events verified.")
	_run_15_turn_smoke("europe_1936", w)


func _check_americas_1861() -> void:
	var ctx: Dictionary = _check_common_real_map("americas_1861", 1861, 4, "APR 1861", "union")
	if ctx.is_empty():
		return
	var w: WorldState = ctx["world"] as WorldState
	var by_name: Dictionary = ctx["by_name"] as Dictionary
	var sfo: ProvinceData = by_name["San Francisco"] as ProvinceData
	var chi: ProvinceData = by_name["Chicago"] as ProvinceData
	var was: ProvinceData = by_name["Washington"] as ProvinceData
	var ott: ProvinceData = by_name["Ottawa"] as ProvinceData
	var ric: ProvinceData = by_name["Richmond"] as ProvinceData
	var hav: ProvinceData = by_name["Havana"] as ProvinceData
	var bog: ProvinceData = by_name["Bogota"] as ProvinceData
	var rio: ProvinceData = by_name["Rio de Janeiro"] as ProvinceData
	_assert_true(sfo.center_x < chi.center_x and chi.center_x < was.center_x, "Americas W->E ordering failed")
	_assert_true(ott.center_y < was.center_y and was.center_y < ric.center_y and ric.center_y < hav.center_y and hav.center_y < bog.center_y and bog.center_y < rio.center_y, "Americas N->S ordering failed")
	_assert_true(DiplomacyEngine.is_at_war(w, "union", "csa"), "Expected union/csa AT_WAR")
	_assert_true(w.get_unit_display_name("infantry") == "Infantry Corps", "Expected 1861 Infantry Corps")
	_assert_true(w.get_unit_display_name("fleet") == "Ironclad Fleet", "Expected 1861 Ironclad Fleet")
	_assert_true(w.get_unit_display_name("air_wing") == "Signal Balloons", "Expected 1861 Signal Balloons")
	_assert_true(TechEngine.get_all_techs(w).size() == 16, "Expected 16 americas_1861 techs")
	var trench_def: Dictionary = TechEngine.get_tech_def(w, "trench_warfare")
	_assert_true(String(trench_def.get("name", "")) == "Entrenched Rifle Pits", "Expected americas_1861 trench_warfare='Entrenched Rifle Pits', got '%s'" % String(trench_def.get("name", "")))
	_assert_true(PolicyEngine.get_all_policies(w).size() == 6, "Expected 6 americas_1861 policies")
	print("[OK] [americas_1861] 2048x1024 map, 124/124 centroids, geography, diplomacy, unit labels, 16 techs, 6 policies & 10 events verified.")
	_run_15_turn_smoke("americas_1861", w)


func _check_east_asia_1860() -> void:
	var ctx: Dictionary = _check_common_real_map("east_asia_1860", 1860, 4, "APR 1860", "japan")
	if ctx.is_empty():
		return
	var w: WorldState = ctx["world"] as WorldState
	var by_name: Dictionary = ctx["by_name"] as Dictionary
	var cal: ProvinceData = by_name["Calcutta"] as ProvinceData
	var bkk: ProvinceData = by_name["Bangkok"] as ProvinceData
	var pek: ProvinceData = by_name["Peking"] as ProvinceData
	var han: ProvinceData = by_name["Hanseong"] as ProvinceData
	var edo: ProvinceData = by_name["Edo"] as ProvinceData
	var can: ProvinceData = by_name["Canton"] as ProvinceData
	var bat: ProvinceData = by_name["Batavia"] as ProvinceData
	_assert_true(cal.center_x < bkk.center_x and bkk.center_x < pek.center_x and pek.center_x < han.center_x and han.center_x < edo.center_x, "East Asia W->E ordering failed")
	_assert_true(pek.center_y < can.center_y and can.center_y < bat.center_y, "East Asia N->S ordering failed")
	_assert_true(DiplomacyEngine.is_at_war(w, "qing", "taiping"), "Expected qing/taiping AT_WAR")
	_assert_true(DiplomacyEngine.is_at_war(w, "raj", "qing"), "Expected raj/qing AT_WAR")
	_assert_true(w.get_unit_display_name("infantry") == "Rifle Banners", "Expected 1860 Rifle Banners")
	_assert_true(w.get_unit_display_name("fleet") == "Steam Frigates", "Expected 1860 Steam Frigates")
	_assert_true(w.get_unit_display_name("air_wing") == "Recon Balloons", "Expected 1860 Recon Balloons")
	_assert_true(TechEngine.get_all_techs(w).size() == 16, "Expected 16 east_asia_1860 techs")
	var trench_def: Dictionary = TechEngine.get_tech_def(w, "trench_warfare")
	_assert_true(String(trench_def.get("name", "")) == "Bamboo & Earthworks", "Expected east_asia_1860 trench_warfare='Bamboo & Earthworks', got '%s'" % String(trench_def.get("name", "")))
	_assert_true(PolicyEngine.get_all_policies(w).size() == 6, "Expected 6 east_asia_1860 policies")
	var prop_name: String = String((w.policy_defs.get("propaganda_campaign", {}) as Dictionary).get("name", ""))
	_assert_true(prop_name == "Imperial Rescript", "Expected east_asia_1860 propaganda_campaign='Imperial Rescript', got '%s'" % prop_name)
	print("[OK] [east_asia_1860] 2048x1024 map, 124/124 centroids, geography, diplomacy, unit labels, 16 techs, 6 policies & 10 events verified.")
	_run_15_turn_smoke("east_asia_1860", w)
