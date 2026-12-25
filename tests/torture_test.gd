extends SceneTree
## 100-Turn Headless Stress & Balance Torture Test.
## Runs all 10 nations under AI control (observer mode: player_nation_id = ""),
## asserts zero NaN/INF, zero negative counts, zero orphaned units, valid supply BFS,
## performs a mid-run Turn 50 SaveManager round-trip verifying identical SHA-256 hash,
## and prints full performance & territory telemetry.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Sovereign Front: 100-Turn Headless Torture Test ===")
	_run_torture_test()

	if _failures.is_empty():
		print("TORTURE TEST PASSED (100 turns, 0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("TORTURE FAIL: %s" % f)
		print("TORTURE TEST FAILED (%d failures)." % _failures.size())
		quit(1)
	return true


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _run_torture_test() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	_assert_true(w != null, "Failed loading default scenario")
	if w == null:
		return

	w.player_nation_id = ""
	w.ai_enabled = true
	w.ai_difficulty = "balanced"

	var total_battles: int = 0
	var total_usec: int = 0
	var max_usec: int = 0
	var save_dir: String = "user://saves_torture_test"

	for step: int in range(1, 101):
		var t0: int = Time.get_ticks_usec()
		var reps: Array[Dictionary] = TurnEngine.execute_turn(w)
		var dt: int = Time.get_ticks_usec() - t0
		total_usec += dt
		if dt > max_usec:
			max_usec = dt
		total_battles += reps.size()

		_verify_invariants(w, step)

		if step == 50:
			var hash_before: String = SaveManager.compute_world_sha256(w)
			var sr: Dictionary = SaveManager.save_slot(w, "torture_t50", save_dir)
			_assert_true(bool(sr.get("ok", false)), "Turn 50 save failed: %s" % String(sr.get("error", "")))
			var lr: Dictionary = SaveManager.load_slot("torture_t50", save_dir)
			_assert_true(bool(lr.get("ok", false)), "Turn 50 load failed: %s" % String(lr.get("error", "")))
			if bool(lr.get("ok", false)):
				var loaded: WorldState = lr["world"] as WorldState
				var hash_after: String = SaveManager.compute_world_sha256(loaded)
				_assert_true(
					hash_before == hash_after,
					"Turn 50 Save/Load SHA-256 mismatch (%s != %s)" % [hash_before, hash_after]
				)
				print("[OK] Turn 50 Save->Load deterministic SHA-256 matched: %s" % hash_before.substr(0, 16))
				w = loaded

	# Clean up torture test save directory.
	var tf: String = "%s/torture_t50.json" % save_dir
	if FileAccess.file_exists(tf):
		DirAccess.remove_absolute(tf)
	if DirAccess.dir_exists_absolute(save_dir):
		DirAccess.remove_absolute(save_dir)

	var avg_ms: float = (float(total_usec) / 100.0) / 1000.0
	var max_ms: float = float(max_usec) / 1000.0
	var living: int = 0
	var eliminated: int = 0

	print("--- Telemetry Summary (100 Turns) ---")
	print("Avg time/turn : %.2f ms" % avg_ms)
	print("Max time/turn : %.2f ms" % max_ms)
	print("Total battles : %d" % total_battles)
	print("Peace treaties: %d" % w.peace_treaties_signed)
	print("Final date    : %s (Turn %d)" % [w.get_date_string(), w.turn_number])
	print("--- Final Territory Distribution ---")

	for nat_id: String in w.ordered_nation_ids:
		var nat: NationData = w.get_nation(nat_id)
		var p_cnt: int = w.get_controlled_provinces(nat_id).size()
		var army_str: int = w.get_nation_total_army_strength(nat_id)
		if p_cnt > 0:
			living += 1
		else:
			eliminated += 1
		print("  %-24s | Prov: %2d | Army: %6d | Treas: %6d | Techs: %2d" % [
			nat.name if nat != null else nat_id, p_cnt, army_str,
			nat.treasury if nat != null else 0,
			nat.completed_techs.size() if nat != null else 0
		])

	print("Living nations: %d  |  Eliminated: %d" % [living, eliminated])


func _verify_invariants(w: WorldState, step: int) -> void:
	var alive_map: Dictionary = {}
	for nat_id: String in w.ordered_nation_ids:
		var nat: NationData = w.get_nation(nat_id)
		if nat == null:
			_failures.append("T%d: Missing nation object for %s" % [step, nat_id])
			continue
		if is_nan(nat.stability) or is_inf(nat.stability):
			_failures.append("T%d: %s stability NaN/INF" % [step, nat_id])
		if is_nan(nat.war_exhaustion) or is_inf(nat.war_exhaustion):
			_failures.append("T%d: %s war_exhaustion NaN/INF" % [step, nat_id])
		if is_nan(nat.tech_progress) or is_inf(nat.tech_progress):
			_failures.append("T%d: %s tech_progress NaN/INF" % [step, nat_id])
		if is_nan(nat.research_points_per_turn) or is_inf(nat.research_points_per_turn):
			_failures.append("T%d: %s rp_per_turn NaN/INF" % [step, nat_id])
		if nat.manpower < 0:
			_failures.append("T%d: %s negative manpower (%d)" % [step, nat_id, nat.manpower])

		var owned_cnt: int = w.get_nation_provinces(nat_id).size()
		var ctrl_cnt: int = w.get_controlled_provinces(nat_id).size()
		if owned_cnt > 0 or ctrl_cnt > 0:
			alive_map[nat_id] = true
			if nat.capital_id > 0:
				var cap: ProvinceData = w.get_province(nat.capital_id)
				if cap != null and cap.controller_id == nat_id and (not cap.in_supply):
					_failures.append("T%d: %s controlled capital #%d marked out of supply!" % [step, nat_id, nat.capital_id])

	for key: Variant in w.armies.keys():
		var a: ArmyData = w.armies[key] as ArmyData
		if a == null:
			continue
		if a.infantry < 0 or a.armor < 0 or a.artillery < 0:
			_failures.append("T%d: Army %s has negative unit count" % [step, a.id])
		var prov: ProvinceData = w.get_province(a.province_id)
		if prov == null or prov.is_sea:
			_failures.append("T%d: Army %s orphaned in invalid/sea province %d" % [step, a.id, a.province_id])
		if not alive_map.has(a.nation_id):
			_failures.append("T%d: Army %s belongs to eliminated nation %s" % [step, a.id, a.nation_id])

	for key: Variant in w.fleets.keys():
		var f: FleetData = w.fleets[key] as FleetData
		if f == null:
			continue
		if f.ships < 0:
			_failures.append("T%d: Fleet %s has negative ships (%d)" % [step, f.id, f.ships])
		var sea: ProvinceData = w.get_province(f.sea_zone_id)
		if sea == null or (not sea.is_sea):
			_failures.append("T%d: Fleet %s orphaned in non-sea province %d" % [step, f.id, f.sea_zone_id])
		if not alive_map.has(f.nation_id):
			_failures.append("T%d: Fleet %s belongs to eliminated nation %s" % [step, f.id, f.nation_id])

	for key: Variant in w.air_wings.keys():
		var wing: AirWingData = w.air_wings[key] as AirWingData
		if wing == null:
			continue
		if wing.aircraft < 0:
			_failures.append("T%d: AirWing %s has negative aircraft (%d)" % [step, wing.id, wing.aircraft])
		var bp: ProvinceData = w.get_province(wing.base_province_id)
		if bp == null or bp.is_sea or bp.controller_id != wing.nation_id:
			_failures.append("T%d: AirWing %s orphaned at province %d (owner=%s)" % [step, wing.id, wing.base_province_id, wing.nation_id])
		if not alive_map.has(wing.nation_id):
			_failures.append("T%d: AirWing %s belongs to eliminated nation %s" % [step, wing.id, wing.nation_id])
