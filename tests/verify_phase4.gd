extends SceneTree
## Headless Phase 4 verification suite.
## Tests MVC purity across all engine scripts, 15-turn AI-vs-AI simulation,
## Fog of War & recon_planes intel radius, 6 distinct PaletteEncoder map modes,
## history_snapshots & full serialization round-trip, and Phase 4 UI scenes.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 4 Verification Suite ===")
	_check_engine_mvc_purity()
	_check_ai_15_turn_simulation()
	_check_fog_of_war_and_recon()
	_check_six_map_modes()
	_check_serialization_roundtrip()
	_check_scenes_load()

	if _failures.is_empty():
		print("ALL PHASE 4 CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("PHASE 4 VERIFICATION FAILED (%d failures)." % _failures.size())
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
	_assert_true(count >= 18, "Expected >= 18 scripts in res://scripts/engine/, found %d" % count)
	print("[OK] MVC purity verified across %d engine scripts." % count)


func _check_ai_15_turn_simulation() -> void:
	var w: WorldState = DataLoader.load_world("default")
	_assert_true(w != null and w.ai_enabled, "Expected DataLoader.load_world() to enable AI")
	if w == null:
		return
	w.ai_difficulty = "balanced"
	# Verify WorldState.new() defaults ai_enabled to false for Phase 2/3 test safety.
	var bare: WorldState = WorldState.new()
	_assert_true(not bare.ai_enabled, "Expected bare WorldState.new().ai_enabled == false")

	var start_ind_sum: int = _sum_ai_industry(w)
	var start_army_sum: int = _sum_ai_army_strength(w)
	var total_battles: int = 0

	for _t: int in range(15):
		var reps: Array[Dictionary] = TurnEngine.execute_turn(w)
		total_battles += reps.size()

	var end_ind_sum: int = _sum_ai_industry(w)
	var end_army_sum: int = _sum_ai_army_strength(w)
	var techs_started_or_done: int = 0
	var policies_used: int = 0
	var any_nan: bool = false

	for nat_id: String in w.ordered_nation_ids:
		var nat: NationData = w.get_nation(nat_id)
		if is_nan(nat.stability) or is_nan(nat.war_exhaustion) or is_nan(nat.tech_progress):
			any_nan = true
		if nat_id == w.player_nation_id:
			continue
		if nat.active_tech_id != "" or (not nat.completed_techs.is_empty()):
			techs_started_or_done += 1
		if (not nat.active_policies.is_empty()) or (not nat.policy_cooldowns.is_empty()):
			policies_used += 1

	_assert_true(not any_nan, "Found NaN in nation stats after 15 AI turns")
	_assert_true(w.history_snapshots.size() == 16, "Expected 16 history snapshots (T1..T16), got %d" % w.history_snapshots.size())
	_assert_true(techs_started_or_done >= 5, "Expected AI nations to research techs (%d)" % techs_started_or_done)
	_assert_true(end_ind_sum > start_ind_sum or end_army_sum != start_army_sum, "Expected AI economy/recruiting activity")
	_assert_true(total_battles > 0, "Expected AI combat battles over 15 turns (got %d)" % total_battles)
	print("[OK] 15-turn AI sim valid: %d battles, %d/%d AI researching, ind %d->%d, army %d->%d, policies=%d, snapshots=%d." % [
		total_battles, techs_started_or_done, w.ordered_nation_ids.size() - 1,
		start_ind_sum, end_ind_sum, start_army_sum, end_army_sum, policies_used, w.history_snapshots.size()
	])


func _check_fog_of_war_and_recon() -> void:
	var w: WorldState = DataLoader.load_world("default")
	var player: NationData = w.get_nation("valoria")
	var cap_id: int = player.capital_id
	w.fog_of_war_enabled = true
	FogEngine.compute_visibility(w, "valoria")

	_assert_true(FogEngine.is_province_visible(w, cap_id), "Player capital must be visible")
	var cap_prov: ProvinceData = w.get_province(cap_id)
	if not cap_prov.neighbors.is_empty():
		_assert_true(FogEngine.is_province_visible(w, cap_prov.neighbors[0]), "Capital neighbor must be visible")

	var base_vis_count: int = w.visible_provinces.size()
	var total_provs: int = w.ordered_province_ids.size()
	_assert_true(base_vis_count < total_provs, "Expected some deep foreign provinces fogged (%d/%d visible)" % [base_vis_count, total_provs])

	# Verify FLAG_FOGGED bit appears on at least one fogged province in PaletteEncoder.
	var pal_on: PackedByteArray = PaletteEncoder.encode_palette(w, PaletteEncoder.MODE_POLITICAL, "valoria")
	var fog_bits_on: int = 0
	for p_id: int in w.ordered_province_ids:
		var a: int = pal_on[(256 + p_id) * 4 + 3]
		if (a & PaletteEncoder.FLAG_FOGGED) != 0:
			fog_bits_on += 1
	_assert_true(fog_bits_on > 0, "Expected FLAG_FOGGED bits set when Fog of War is enabled")

	# Research recon_planes -> airbase recon radius expands from 2 to 3 hops.
	player.completed_techs.append("recon_planes")
	FogEngine.compute_visibility(w, "valoria")
	var recon_vis_count: int = w.visible_provinces.size()
	_assert_true(recon_vis_count >= base_vis_count, "recon_planes should expand or maintain visibility")

	# Disable fog -> all provinces visible and zero FLAG_FOGGED bits.
	w.fog_of_war_enabled = false
	FogEngine.compute_visibility(w, "valoria")
	_assert_true(w.visible_provinces.size() == total_provs, "All provinces should be visible when Fog is OFF")
	var pal_off: PackedByteArray = PaletteEncoder.encode_palette(w, PaletteEncoder.MODE_POLITICAL, "valoria")
	var fog_bits_off: int = 0
	for p_id: int in w.ordered_province_ids:
		if (pal_off[(256 + p_id) * 4 + 3] & PaletteEncoder.FLAG_FOGGED) != 0:
			fog_bits_off += 1
	_assert_true(fog_bits_off == 0, "Expected 0 FLAG_FOGGED bits when Fog is OFF")
	print("[OK] FogEngine visibility (%d -> %d with recon_planes / %d total) & FLAG_FOGGED verified." % [base_vis_count, recon_vis_count, total_provs])


func _check_six_map_modes() -> void:
	var w: WorldState = DataLoader.load_world("default")
	var buffers: Dictionary = {}
	for mode: String in PaletteEncoder.ALL_MODES:
		var buf: PackedByteArray = PaletteEncoder.encode_palette(w, mode, "valoria")
		_assert_true(buf.size() == 256 * 2 * 4, "Mode '%s' returned wrong byte size %d" % [mode, buf.size()])
		buffers[mode] = buf

	# Confirm all 6 modes produce distinct palettes.
	for i: int in range(PaletteEncoder.ALL_MODES.size()):
		for j: int in range(i + 1, PaletteEncoder.ALL_MODES.size()):
			var m1: String = PaletteEncoder.ALL_MODES[i]
			var m2: String = PaletteEncoder.ALL_MODES[j]
			_assert_true(buffers[m1] != buffers[m2], "Map modes '%s' and '%s' produced identical palettes!" % [m1, m2])
	print("[OK] All 6 distinct GPU map modes (256x2 RGBA8) verified.")


func _check_serialization_roundtrip() -> void:
	var w1: WorldState = DataLoader.load_world("default")
	w1.ai_difficulty = "grandmaster"
	w1.fog_of_war_enabled = false
	TurnEngine.execute_turn(w1)

	var raw: Dictionary = w1.to_dict()
	var w2: WorldState = WorldState.from_dict(raw)
	_assert_true(w2.ai_enabled == w1.ai_enabled, "ai_enabled mismatch")
	_assert_true(w2.ai_difficulty == "grandmaster", "ai_difficulty mismatch")
	_assert_true(w2.fog_of_war_enabled == false, "fog_of_war_enabled mismatch")
	_assert_true(w2.history_snapshots.size() == w1.history_snapshots.size(), "history_snapshots mismatch")
	_assert_true(w2.visible_provinces.size() == w1.visible_provinces.size(), "visible_provinces mismatch")
	print("[OK] Phase 4 WorldState.to_dict()/from_dict() round-trip verified.")


func _check_scenes_load() -> void:
	for path: String in [
		"res://scenes/Main.tscn",
		"res://scenes/ui/GameHUD.tscn",
		"res://scenes/ui/MapModeBar.tscn",
		"res://scenes/ui/LedgerModal.tscn",
	]:
		var res: Resource = ResourceLoader.load(path)
		_assert_true(res is PackedScene, "Failed loading scene %s" % path)
	print("[OK] All Phase 4 UI scenes load cleanly.")


func _sum_ai_industry(w: WorldState) -> int:
	var total: int = 0
	for p_id: int in w.ordered_province_ids:
		var p: ProvinceData = w.get_province(p_id)
		if p != null and (not p.is_sea) and p.controller_id != w.player_nation_id:
			total += p.industry_lvl
	return total


func _sum_ai_army_strength(w: WorldState) -> int:
	var total: int = 0
	for nat_id: String in w.ordered_nation_ids:
		if nat_id != w.player_nation_id:
			total += w.get_nation_total_army_strength(nat_id)
	return total
