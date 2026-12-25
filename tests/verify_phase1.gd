extends SceneTree
## Headless Phase 1 verification suite.
## Run: godot --headless --path . --script res://tests/verify_phase1.gd

var _failures: Array[String] = []
var _started: bool = false


func _process(_delta: float) -> bool:
	if _started:
		return true
	_started = true

	print("=== Phase 1 Verification Suite ===")
	_check_files_exist()
	_check_engine_mvc_purity()
	_check_map_textures()
	_check_world_state_and_graph()
	_check_palette_encoder()
	_check_mod_override_resolution()
	_check_resources_load()

	if _failures.is_empty():
		print("ALL CHECKS PASSED (0 failures).")
		quit(0)
	else:
		for f: String in _failures:
			push_error("FAIL: %s" % f)
		print("VERIFICATION FAILED (%d failures)." % _failures.size())
		quit(1)
	return true


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		_failures.append(msg)


func _check_files_exist() -> void:
	var required: Array[String] = [
		"res://ARCHITECTURE.md",
		"res://project.godot",
		"res://themes/war_room_theme.tres",
		"res://shaders/cartographic_map.gdshader",
		"res://scenarios/default/provinces_id.png",
		"res://scenarios/default/relief_map.png",
		"res://scenarios/default/provinces.json",
		"res://scenarios/default/scenario.json",
		"res://scenes/Main.tscn",
		"res://scenes/WorldMap.tscn",
		"res://scenes/ui/ProvinceInspector.tscn",
	]
	for path: String in required:
		_assert_true(FileAccess.file_exists(path), "Missing required file: %s" % path)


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
	var file_count: int = 0
	while fname != "":
		if fname.ends_with(".gd"):
			file_count += 1
			var full_path: String = "res://scripts/engine/%s" % fname
			var lines: PackedStringArray = FileAccess.get_file_as_string(full_path).split("\n")
			for line_raw: String in lines:
				var line: String = line_raw.strip_edges()
				if line.begins_with("#"):
					continue
				for token: String in forbidden:
					_assert_true(line.find(token) == -1, "MVC violation in %s: found '%s' in '%s'" % [full_path, token, line])
		fname = dir.get_next()
	dir.list_dir_end()
	_assert_true(file_count >= 5, "Expected >= 5 scripts in res://scripts/engine/, found %d" % file_count)
	print("[OK] MVC purity verified across %d engine scripts." % file_count)


func _check_map_textures() -> void:
	var id_bytes: PackedByteArray = FileAccess.get_file_as_bytes("res://scenarios/default/provinces_id.png")
	var id_img: Image = Image.new()
	var id_err: Error = id_img.load_png_from_buffer(id_bytes)
	_assert_true(id_err == OK, "Failed to decode provinces_id.png")
	_assert_true(id_img.get_width() == 2048 and id_img.get_height() == 1024,
		"Expected provinces_id.png 2048x1024, got %dx%d" % [id_img.get_width(), id_img.get_height()])

	var rel_bytes: PackedByteArray = FileAccess.get_file_as_bytes("res://scenarios/default/relief_map.png")
	var rel_img: Image = Image.new()
	var rel_err: Error = rel_img.load_png_from_buffer(rel_bytes)
	_assert_true(rel_err == OK, "Failed to decode relief_map.png")
	_assert_true(rel_img.get_width() == 2048 and rel_img.get_height() == 1024,
		"Expected relief_map.png 2048x1024, got %dx%d" % [rel_img.get_width(), rel_img.get_height()])

	# Confirm border pixel (0, 0) encodes ID 0.
	var c0: Color = id_img.get_pixel(0, 0)
	var id0: int = int(round(c0.r * 255.0)) + (int(round(c0.g * 255.0)) * 256)
	_assert_true(id0 == 0, "Expected border pixel (0,0) ID == 0, got %d" % id0)

	# Confirm all 124 centroids fall strictly on their own province ID pixel.
	var world: WorldState = DataLoader.load_world_state("default")
	if world != null:
		var outside_count: int = 0
		for p_id: int in world.ordered_province_ids:
			var prov: ProvinceData = world.get_province(p_id)
			var cx: int = clampi(int(round(prov.center_x)), 0, 2047)
			var cy: int = clampi(int(round(prov.center_y)), 0, 1023)
			var cc: Color = id_img.get_pixel(cx, cy)
			var pixel_id: int = int(round(cc.r * 255.0)) + (int(round(cc.g * 255.0)) * 256)
			if pixel_id != p_id:
				outside_count += 1
		_assert_true(outside_count == 0, "%d province centroids fell outside their own ID pixel" % outside_count)
	print("[OK] Map PNG textures and interior centroids verified.")


func _check_world_state_and_graph() -> void:
	var world: WorldState = DataLoader.load_world_state("default")
	_assert_true(world != null, "DataLoader.load_world_state('default') returned null")
	if world == null:
		return

	_assert_true(world.get_land_count() == 100, "Expected 100 land provinces, got %d" % world.get_land_count())
	_assert_true(world.get_sea_count() == 24, "Expected 24 sea zones, got %d" % world.get_sea_count())
	_assert_true(world.ordered_nation_ids.size() == 10, "Expected 10 nations, got %d" % world.ordered_nation_ids.size())

	var report: Dictionary = world.validate_graph()
	_assert_true(bool(report.get("valid", false)), "Graph validation failed: %s" % [str(report.get("errors", []))])

	var coastal_count: int = 0
	var vp_count: int = 0
	var occ_count: int = 0
	for p_id: int in world.ordered_province_ids:
		var prov: ProvinceData = world.get_province(p_id)
		if prov.is_coastal:
			coastal_count += 1
		if prov.is_vp:
			vp_count += 1
		if prov.is_occupied():
			occ_count += 1
	_assert_true(coastal_count > 10, "Expected substantial coastal provinces, got %d" % coastal_count)
	_assert_true(vp_count >= 10, "Expected >= 10 VP provinces, got %d" % vp_count)
	_assert_true(occ_count >= 1, "Expected >= 1 demo active occupation, got %d" % occ_count)
	print("[OK] World graph valid: 100 land, 24 sea, 10 nations, %d coastal, %d VP, %d occupied." % [coastal_count, vp_count, occ_count])


func _check_palette_encoder() -> void:
	var world: WorldState = DataLoader.load_world_state("default")
	if world == null:
		return
	var bytes: PackedByteArray = PaletteEncoder.encode_palette_rgba8(world)
	_assert_true(bytes.size() == 256 * 2 * 4, "Expected 2048 palette bytes, got %d" % bytes.size())
	# Border ID 0 alpha = 0, Land ID 1 alpha = 255, Sea ID 101 alpha = 128.
	_assert_true(bytes[3] == 0, "Expected border ID 0 Row0 alpha == 0, got %d" % bytes[3])
	_assert_true(bytes[1 * 4 + 3] == 255, "Expected land ID 1 Row0 alpha == 255, got %d" % bytes[1 * 4 + 3])
	_assert_true(bytes[101 * 4 + 3] == 128, "Expected sea ID 101 Row0 alpha == 128, got %d" % bytes[101 * 4 + 3])
	print("[OK] PaletteEncoder 256x2 RGBA8 encoding verified.")


func _check_mod_override_resolution() -> void:
	var mod_dir: String = "user://mods/test_override_mod/scenarios/default"
	var mod_file: String = "%s/scenario.json" % mod_dir
	DirAccess.make_dir_recursive_absolute(mod_dir)
	var f: FileAccess = FileAccess.open(mod_file, FileAccess.WRITE)
	if f != null:
		f.store_string("{}")
		f.close()
	var resolved: String = DataLoader.resolve_asset_path("scenario.json", "default", PackedStringArray(["test_override_mod"]))
	_assert_true(resolved == mod_file, "Expected mod override %s, got %s" % [mod_file, resolved])
	var fallback: String = DataLoader.resolve_asset_path("provinces.json", "default", PackedStringArray(["test_override_mod"]))
	_assert_true(fallback == "res://scenarios/default/provinces.json", "Expected fallback path, got %s" % fallback)

	# Clean up temporary mod override directory.
	DirAccess.remove_absolute(mod_file)
	DirAccess.remove_absolute(mod_dir)
	DirAccess.remove_absolute("user://mods/test_override_mod/scenarios")
	DirAccess.remove_absolute("user://mods/test_override_mod")
	print("[OK] user://mods/ override & fallback resolution verified.")


func _check_resources_load() -> void:
	var theme_res: Resource = ResourceLoader.load("res://themes/war_room_theme.tres")
	_assert_true(theme_res is Theme, "Failed loading res://themes/war_room_theme.tres")

	var shader_res: Resource = ResourceLoader.load("res://shaders/cartographic_map.gdshader")
	_assert_true(shader_res is Shader, "Failed loading res://shaders/cartographic_map.gdshader")

	var main_scene: Resource = ResourceLoader.load("res://scenes/Main.tscn")
	_assert_true(main_scene is PackedScene, "Failed loading res://scenes/Main.tscn")

	var map_scene: Resource = ResourceLoader.load("res://scenes/WorldMap.tscn")
	_assert_true(map_scene is PackedScene, "Failed loading res://scenes/WorldMap.tscn")

	var insp_scene: Resource = ResourceLoader.load("res://scenes/ui/ProvinceInspector.tscn")
	_assert_true(insp_scene is PackedScene, "Failed loading res://scenes/ui/ProvinceInspector.tscn")
	print("[OK] Theme, shader, and all scenes load cleanly.")
