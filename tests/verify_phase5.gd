extends SceneTree
## Headless Phase 5 verification suite.
## Checks MVC purity (>= 19 engine scripts including SaveManager), atomic save/load
## + SHA-256 + corruption rejection, Scenario Editor mod export -> DataLoader round-trip,
## corrupt mod skipping, AudioManager procedural WAVs, and all Phase 5 scene loads.

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 5 Verification Suite ===")
	_check_engine_mvc_purity()
	_check_save_manager_atomic_and_corruption()
	_check_scenario_export_and_corrupt_mod()
	_check_audio_manager_clips()
	_check_phase5_scenes_load()

	if _failures.is_empty():
		print("ALL PHASE 5 CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("PHASE 5 VERIFICATION FAILED (%d failures)." % _failures.size())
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
	_assert_true(count >= 19, "Expected >= 19 scripts in res://scripts/engine/, found %d" % count)
	print("[OK] MVC purity verified across %d engine scripts (including SaveManager)." % count)


func _check_save_manager_atomic_and_corruption() -> void:
	var test_dir: String = "user://saves_p5_test"
	DirAccess.make_dir_recursive_absolute(test_dir)

	var w: WorldState = DataLoader.load_world_state("default")
	_assert_true(w != null, "Failed loading default world for SaveManager test")
	if w == null:
		return
	TurnEngine.execute_turn(w)
	TurnEngine.execute_turn(w)
	var pre_hash: String = SaveManager.compute_world_sha256(w)

	var save_res: Dictionary = SaveManager.save_slot(w, "slot_1", test_dir)
	_assert_true(bool(save_res.get("ok", false)), "save_slot failed: %s" % String(save_res.get("error", "")))
	_assert_true(String(save_res.get("sha256", "")) == pre_hash, "Saved SHA-256 mismatch")

	var load_res: Dictionary = SaveManager.load_slot("slot_1", test_dir)
	_assert_true(bool(load_res.get("ok", false)), "load_slot failed: %s" % String(load_res.get("error", "")))
	if bool(load_res.get("ok", false)):
		var loaded: WorldState = load_res["world"] as WorldState
		var post_hash: String = SaveManager.compute_world_sha256(loaded)
		_assert_true(post_hash == pre_hash, "Loaded world SHA-256 drifted (%s != %s)" % [post_hash, pre_hash])
		_assert_true(loaded.turn_number == w.turn_number, "Loaded turn_number mismatch")

	# Tamper test: alter 1 character inside saved JSON state -> must reject with checksum error.
	var p1: String = "%s/slot_1.json" % test_dir
	var raw_txt: String = FileAccess.get_file_as_string(p1)
	var tampered: String = raw_txt.replace("\"turn_number\":3", "\"turn_number\":99")
	if tampered == raw_txt:
		tampered = raw_txt.replace("valoria", "zaloria")
	var tf: FileAccess = FileAccess.open(p1, FileAccess.WRITE)
	tf.store_string(tampered)
	tf.close()
	var bad_sha_res: Dictionary = SaveManager.load_slot("slot_1", test_dir)
	_assert_true(not bool(bad_sha_res.get("ok", false)), "Expected tampered save to be rejected")

	# Malformed JSON test: truncated garbage -> must reject gracefully without crashing.
	var tf2: FileAccess = FileAccess.open(p1, FileAccess.WRITE)
	tf2.store_string("{corrupt_json:::[")
	tf2.close()
	var bad_json_res: Dictionary = SaveManager.load_slot("slot_1", test_dir)
	_assert_true(not bool(bad_json_res.get("ok", false)), "Expected malformed JSON save to be rejected")

	# Rolling autosaves test (3 slots).
	for _i: int in range(4):
		var ar: Dictionary = SaveManager.autosave_rolling(w, test_dir)
		_assert_true(bool(ar.get("ok", false)), "autosave_rolling failed")
	var latest: Dictionary = SaveManager.get_latest_valid_slot(test_dir)
	_assert_true(bool(latest.get("valid", false)), "get_latest_valid_slot returned invalid")

	# Clean up temporary save files.
	for fn: String in ["slot_1.json", "slot_1.tmp", "auto_1.json", "auto_2.json", "auto_3.json"]:
		var fp: String = "%s/%s" % [test_dir, fn]
		if FileAccess.file_exists(fp):
			DirAccess.remove_absolute(fp)
	DirAccess.remove_absolute(test_dir)
	print("[OK] SaveManager atomic save/load, SHA-256 verification, corruption rejection, and rolling autosaves verified.")


func _check_scenario_export_and_corrupt_mod() -> void:
	var w: WorldState = DataLoader.load_world_state("default")
	var test_slug: String = "_p5_editor_roundtrip"
	var corrupt_slug: String = "_p5_corrupt_mod"

	var v_nat: NationData = w.get_nation("valoria")
	v_nat.name = "Grand Valoria Test"
	var diplo: Array[Dictionary] = [{"a": "valoria", "b": "nordmark", "status": DiplomacyEngine.STATUS_AT_WAR}]
	var armies_cfg: Dictionary = {"valoria": {"capital_regiments": 4, "border_regiments": 3}}

	var exp_res: Dictionary = DataLoader.validate_and_export_scenario_mod(
		w,
		test_slug,
		{"title": "Phase 5 Roundtrip Mod", "author": "Verifier", "description": "Automated test mod."},
		diplo,
		armies_cfg
	)
	_assert_true(bool(exp_res.get("ok", false)), "Scenario mod export failed: %s" % [str(exp_res.get("errors", []))])
	var actual_slug: String = String(exp_res.get("slug", test_slug))

	# Create a corrupt mod to confirm graceful skip + warning.
	var c_dir: String = "%s/%s" % [DataLoader.MODS_ROOT, corrupt_slug]
	DirAccess.make_dir_recursive_absolute(c_dir)
	var cf: FileAccess = FileAccess.open("%s/scenario.json" % c_dir, FileAccess.WRITE)
	cf.store_string("{not valid json")
	cf.close()

	var disc: Dictionary = DataLoader.discover_scenarios()
	var scens: Array = disc.get("scenarios", []) as Array
	var warns: Array = disc.get("warnings", []) as Array
	var found_mod: bool = false
	for sc_v: Variant in scens:
		if String((sc_v as Dictionary).get("mod_id", "")) == actual_slug:
			found_mod = true
	_assert_true(found_mod, "discover_scenarios() did not find exported mod '%s'" % actual_slug)
	_assert_true(not warns.is_empty(), "Expected warning when skipping corrupt mod '%s'" % corrupt_slug)

	# Load exported mod through DataLoader and confirm custom nation, war, and regiments took effect.
	var mod_world: WorldState = DataLoader.load_world_state("default", PackedStringArray([actual_slug]))
	_assert_true(mod_world != null, "Failed loading exported scenario mod")
	if mod_world != null:
		_assert_true(mod_world.get_nation("valoria").name == "Grand Valoria Test", "Custom nation name did not load")
		_assert_true(DiplomacyEngine.is_at_war(mod_world, "valoria", "nordmark"), "Custom starting war did not load")
		var cap_army: ArmyData = mod_world.get_nation_army_in_province("valoria", mod_world.get_nation("valoria").capital_id)
		_assert_true(cap_army != null and cap_army.infantry == 6000, "Custom capital regiments (4x1500=6000) did not load")

	# Clean up test mods.
	_remove_mod_dir(actual_slug)
	_remove_mod_dir(corrupt_slug)
	print("[OK] Scenario Editor mod export -> DataLoader round-trip & corrupt mod tolerance verified.")


func _remove_mod_dir(slug: String) -> void:
	var dir_path: String = "%s/%s" % [DataLoader.MODS_ROOT, slug]
	for fn: String in ["scenario.json", "mod_meta.json"]:
		var fp: String = "%s/%s" % [dir_path, fn]
		if FileAccess.file_exists(fp):
			DirAccess.remove_absolute(fp)
	if DirAccess.dir_exists_absolute(dir_path):
		DirAccess.remove_absolute(dir_path)


func _check_audio_manager_clips() -> void:
	var am: Node = root.get_node_or_null("AudioManager")
	_assert_true(am != null, "AudioManager autoload not mounted")
	if am == null:
		return
	var expected: Array[String] = [
		"ui_click", "province_select", "order_queued", "turn_advance",
		"battle_clash", "war_declared", "victory_chime", "war_room_drone"
	]
	for clip_name: String in expected:
		var wav: AudioStreamWAV = am.call("get_clip", clip_name) as AudioStreamWAV
		_assert_true(wav != null and wav.data.size() > 100, "Missing or empty AudioStreamWAV clip '%s'" % clip_name)
	print("[OK] AudioManager synthesized all %d procedural AudioStreamWAV clips." % expected.size())


func _check_phase5_scenes_load() -> void:
	for path: String in [
		"res://scenes/TitleScreen.tscn",
		"res://scenes/ScenarioEditor.tscn",
		"res://scenes/Main.tscn",
		"res://scenes/ui/GameHUD.tscn",
		"res://scenes/ui/SaveLoadModal.tscn",
		"res://scenes/ui/PauseMenuModal.tscn",
		"res://scenes/ui/SettingsModal.tscn",
		"res://scenes/ui/OnboardingOverlay.tscn",
	]:
		var res: Resource = ResourceLoader.load(path)
		_assert_true(res is PackedScene, "Failed loading scene %s" % path)
	print("[OK] All Phase 5 scenes and modals load cleanly.")
