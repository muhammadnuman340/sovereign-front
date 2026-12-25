extends SceneTree
## Deterministic procedural world, relief, and sea-zone generator.
## Run headlessly:
##   godot --headless --path . --script res://scripts/tools/world_generator.gd

const WORLD_SEED: int = 18710118
const MAP_W: int = 2048
const MAP_H: int = 1024
const COARSE_SCALE: int = 4
const COARSE_W: int = 512   # MAP_W / COARSE_SCALE
const COARSE_H: int = 256   # MAP_H / COARSE_SCALE
const RELIEF_SCALE: int = 2
const RELIEF_W: int = 1024  # MAP_W / RELIEF_SCALE
const RELIEF_H: int = 512   # MAP_H / RELIEF_SCALE

const BORDER_COARSE: int = 5 # 20px border at full 2048x1024 resolution
const LAND_COUNT: int = 100
const SEA_COUNT: int = 24
const TOTAL_COUNT: int = 124
const OUTPUT_DIR: String = "res://scenarios/default"

const LAND_NAMES: Array[String] = [
	"Aldenholm", "Valkenrath", "Solberg", "Kestrel Reach", "Cindervale",
	"Marenport", "Ironhelm", "Thornwick", "Oakhaven", "Brimstone Flats",
	"Westwatch", "Duskford", "Redspire", "Galehead", "Harrowgate",
	"Corvus Bay", "Sablefield", "Frostmere", "Brambleton", "Highcrest",
	"Dawnmoor", "Copperhead", "Eldenmark", "Stonebridge", "Greyhaven",
	"Ashford", "Mirewick", "Saltmarsh", "Silverkeep", "Brightwater",
	"Verden", "Kaldor", "Larkspur", "Virella", "Ravenscar",
	"Sunreach", "Margrave", "Dunwall", "Brackenhurst", "Tidewatch",
	"Northmarch", "Valenwood", "Goldshore", "Blackrock", "Amberfield",
	"Korsak", "Starfall", "Deepwood", "Wyvern Peak", "Crossroads",
	"Vespera", "Orchardia", "Halcyon", "Stormgarde", "Rivenholm",
	"Castellan", "Bayside", "Driftwood", "Mistral", "Fellside",
	"Saffron Plains", "Ochre Ridge", "Granite Pass", "Crowned Heights", "Pinewatch",
	"Thistleford", "Lindenvale", "Sorrow's End", "Bellwether", "Barrowdowns",
	"Carthage Point", "Tarsus Gate", "Aurelia Prime", "Helios Reach", "Myrthos",
	"Caldera", "Sirocco", "Alabaster", "Verdant Basin", "Ivory Coast",
	"Bastian", "Dreadmoor", "Eagle's Roost", "Caledon", "Boreal Keep",
	"Glacier Bay", "Tundra Gate", "Kestrel Isle", "Corsair Haven", "Bellport",
	"Sunspire", "Jade Anchorage", "Pearl Harbor", "Tempest Rock", "Siren Cove",
	"Old Bastion", "Cinder Isle", "Ironhold Keep", "Harborlight", "Monarch's Point"
]

const SEA_NAMES: Array[String] = [
	"Boreal Sea", "Western Reach", "Westland Gulf", "Ironhold Strait",
	"Corsair Narrows", "Crown Sea", "Solaria Sound", "Tempest Basin",
	"Emerald Channel", "Amber Strait", "Aurelian Bay", "Sunspire Passage",
	"Abyssal Deep", "Siren's Gulf", "Eastern Sea", "Southern Drift",
	"Kraken Trench", "Merchant's Lane", "Gale Waters", "Shroud Bay",
	"Sapphire Strait", "Pelagic Reach", "Horizon Gulf", "Azure Sea"
]

const NATION_DEFS: Array[Dictionary] = [
	{
		"id": "valoria",
		"name": "Kingdom of Valoria",
		"adjective": "Valorian",
		"color_hex": "#B4463C",
		"ideology": "Monarchy",
		"flag_pattern": "tricolor_v",
		"flag_colors": ["#B4463C", "#EDE2C8", "#2B3D54"],
		"anchor": Vector2(0.18, 0.34),
		"treasury": 460,
		"manpower": 72000
	},
	{
		"id": "nordmark",
		"name": "Nordmark Republic",
		"adjective": "Nordic",
		"color_hex": "#3B6E8C",
		"ideology": "Republic",
		"flag_pattern": "nordic_cross",
		"flag_colors": ["#2A4D66", "#EDE2C8", "#C5A059"],
		"anchor": Vector2(0.24, 0.62),
		"treasury": 410,
		"manpower": 64000
	},
	{
		"id": "solaria",
		"name": "Solar Empire",
		"adjective": "Solarian",
		"color_hex": "#C89B3C",
		"ideology": "Empire",
		"flag_pattern": "bicolor_star",
		"flag_colors": ["#C89B3C", "#5E2129", "#F5E8C4"],
		"anchor": Vector2(0.50, 0.25),
		"treasury": 540,
		"manpower": 88000
	},
	{
		"id": "iron_pact",
		"name": "Iron Directorate",
		"adjective": "Direc.",
		"color_hex": "#5C6875",
		"ideology": "Stratocracy",
		"flag_pattern": "tricolor_h",
		"flag_colors": ["#232A34", "#9BA7B5", "#8F2D28"],
		"anchor": Vector2(0.42, 0.44),
		"treasury": 495,
		"manpower": 81000
	},
	{
		"id": "verdan",
		"name": "Verdan Commonwealth",
		"adjective": "Verdanese",
		"color_hex": "#4B7F52",
		"ideology": "Commonwealth",
		"flag_pattern": "saltire",
		"flag_colors": ["#3A6641", "#EDE2C8", "#C5A059"],
		"anchor": Vector2(0.60, 0.42),
		"treasury": 430,
		"manpower": 68000
	},
	{
		"id": "kaldor",
		"name": "Tsardom of Kaldor",
		"adjective": "Kaldorian",
		"color_hex": "#7D4E6F",
		"ideology": "Autocracy",
		"flag_pattern": "tricolor_h",
		"flag_colors": ["#7D4E6F", "#EDE2C8", "#2B303A"],
		"anchor": Vector2(0.54, 0.16),
		"treasury": 445,
		"manpower": 76000
	},
	{
		"id": "aurelia",
		"name": "Aurelian League",
		"adjective": "Aurelian",
		"color_hex": "#D07C3E",
		"ideology": "Merchant League",
		"flag_pattern": "canton",
		"flag_colors": ["#283E5A", "#D07C3E", "#EDE2C8"],
		"anchor": Vector2(0.79, 0.56),
		"treasury": 580,
		"manpower": 62000
	},
	{
		"id": "myrthos",
		"name": "Myrthian Sultanate",
		"adjective": "Myrthian",
		"color_hex": "#338A83",
		"ideology": "Sultanate",
		"flag_pattern": "bicolor_star",
		"flag_colors": ["#276B66", "#1F2933", "#E3C57E"],
		"anchor": Vector2(0.74, 0.78),
		"treasury": 405,
		"manpower": 69000
	},
	{
		"id": "obsidian",
		"name": "Obsidian Principality",
		"adjective": "Obsidian",
		"color_hex": "#8B3A4C",
		"ideology": "Principality",
		"flag_pattern": "saltire",
		"flag_colors": ["#8B3A4C", "#1B2028", "#C5A059"],
		"anchor": Vector2(0.86, 0.72),
		"treasury": 385,
		"manpower": 57000
	},
	{
		"id": "corsair",
		"name": "Free Isles Coalition",
		"adjective": "Islander",
		"color_hex": "#5E8FB4",
		"ideology": "Maritime Federation",
		"flag_pattern": "nordic_cross",
		"flag_colors": ["#2C4C6B", "#E3C57E", "#EDE2C8"],
		"anchor": Vector2(0.37, 0.74),
		"treasury": 450,
		"manpower": 52000
	}
]

# Precomputed noise images / raw byte buffers for fast sampling.
var _elev_buf_c: PackedByteArray = PackedByteArray()
var _warp_x_c: PackedByteArray = PackedByteArray()
var _warp_y_c: PackedByteArray = PackedByteArray()
var _elev_buf_r: PackedByteArray = PackedByteArray()
var _warp_x_r: PackedByteArray = PackedByteArray()
var _warp_y_r: PackedByteArray = PackedByteArray()
var _ridge_buf_r: PackedByteArray = PackedByteArray()
var _grain_buf_r: PackedByteArray = PackedByteArray()

var _land_mask_c: PackedByteArray = PackedByteArray()
var _comp_id_c: PackedInt32Array = PackedInt32Array()
var _prov_grid_c: PackedInt32Array = PackedInt32Array()

var _seed_pos: PackedVector2Array = PackedVector2Array() # index 1..TOTAL_COUNT (in full map coords 0..MAP_W)
var _seed_comp: PackedInt32Array = PackedInt32Array()   # component ID for land seeds (1..100)


func _init() -> void:
	var start_ms: int = Time.get_ticks_msec()
	print("WorldGenerator: Starting deterministic generation (seed=%d)..." % WORLD_SEED)
	DirAccess.make_dir_recursive_absolute(OUTPUT_DIR)

	_init_noise_buffers()
	var valid_comps: Array[Dictionary] = _build_coarse_land_mask()
	_place_and_relax_seeds(valid_comps)
	_assign_coarse_voronoi()
	_cleanup_coarse_fragments()

	var id_bytes: PackedByteArray = _build_full_id_map()
	var id_img: Image = Image.create_from_data(MAP_W, MAP_H, false, Image.FORMAT_RGBA8, id_bytes)
	var id_path: String = "%s/provinces_id.png" % OUTPUT_DIR
	var err_id: Error = id_img.save_png(id_path)
	if err_id != OK:
		push_error("WorldGenerator: Failed to save %s (err=%d)" % [id_path, err_id])
		quit(1)
		return
	print("WorldGenerator: Saved %s (%dx%d RGBA8)" % [id_path, MAP_W, MAP_H])

	var relief_img: Image = _build_relief_map()
	var relief_path: String = "%s/relief_map.png" % OUTPUT_DIR
	var err_rel: Error = relief_img.save_png(relief_path)
	if err_rel != OK:
		push_error("WorldGenerator: Failed to save %s (err=%d)" % [relief_path, err_rel])
		quit(1)
		return
	print("WorldGenerator: Saved %s (%dx%d RGB8)" % [relief_path, MAP_W, MAP_H])

	var scan: Dictionary = _scan_id_map(id_bytes)
	var ok_json: bool = _write_json_outputs(scan)
	if not ok_json:
		quit(1)
		return

	var elapsed_ms: int = Time.get_ticks_msec() - start_ms
	print("WorldGenerator: Completed cleanly in %d ms." % elapsed_ms)
	quit(0)


func _init_noise_buffers() -> void:
	var n_elev: FastNoiseLite = FastNoiseLite.new()
	n_elev.seed = WORLD_SEED
	n_elev.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_elev.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_elev.fractal_octaves = 5
	n_elev.frequency = 0.0042

	var n_wx: FastNoiseLite = FastNoiseLite.new()
	n_wx.seed = WORLD_SEED + 101
	n_wx.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_wx.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_wx.fractal_octaves = 3
	n_wx.frequency = 0.0085

	var n_wy: FastNoiseLite = FastNoiseLite.new()
	n_wy.seed = WORLD_SEED + 202
	n_wy.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_wy.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_wy.fractal_octaves = 3
	n_wy.frequency = 0.0085

	var n_ridge: FastNoiseLite = FastNoiseLite.new()
	n_ridge.seed = WORLD_SEED + 303
	n_ridge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	n_ridge.fractal_type = FastNoiseLite.FRACTAL_RIDGED
	n_ridge.fractal_octaves = 4
	n_ridge.frequency = 0.011

	var n_grain: FastNoiseLite = FastNoiseLite.new()
	n_grain.seed = WORLD_SEED + 404
	n_grain.noise_type = FastNoiseLite.TYPE_VALUE
	n_grain.fractal_type = FastNoiseLite.FRACTAL_FBM
	n_grain.fractal_octaves = 2
	n_grain.frequency = 0.065

	# Generate coarse noise images (512x256) scaled to match full-map sampling coords.
	n_elev.frequency = 0.0042 * float(COARSE_SCALE)
	n_wx.frequency = 0.0085 * float(COARSE_SCALE)
	n_wy.frequency = 0.0085 * float(COARSE_SCALE)
	_elev_buf_c = n_elev.get_image(COARSE_W, COARSE_H, false, false, false).get_data()
	_warp_x_c = n_wx.get_image(COARSE_W, COARSE_H, false, false, false).get_data()
	_warp_y_c = n_wy.get_image(COARSE_W, COARSE_H, false, false, false).get_data()

	# Generate relief-resolution noise images (1024x512).
	n_elev.frequency = 0.0042 * float(RELIEF_SCALE)
	n_wx.frequency = 0.0085 * float(RELIEF_SCALE)
	n_wy.frequency = 0.0085 * float(RELIEF_SCALE)
	n_ridge.frequency = 0.011 * float(RELIEF_SCALE)
	n_grain.frequency = 0.065 * float(RELIEF_SCALE)
	_elev_buf_r = n_elev.get_image(RELIEF_W, RELIEF_H, false, false, false).get_data()
	_warp_x_r = n_wx.get_image(RELIEF_W, RELIEF_H, false, false, false).get_data()
	_warp_y_r = n_wy.get_image(RELIEF_W, RELIEF_H, false, false, false).get_data()
	_ridge_buf_r = n_ridge.get_image(RELIEF_W, RELIEF_H, false, false, false).get_data()
	_grain_buf_r = n_grain.get_image(RELIEF_W, RELIEF_H, false, false, false).get_data()


func _sample_buf_bilinear(buf: PackedByteArray, w: int, h: int, u: float, v: float) -> float:
	var x: float = clampf(u * float(w - 1), 0.0, float(w - 1))
	var y: float = clampf(v * float(h - 1), 0.0, float(h - 1))
	var x0: int = int(floor(x))
	var y0: int = int(floor(y))
	var x1: int = mini(x0 + 1, w - 1)
	var y1: int = mini(y0 + 1, h - 1)
	var fx: float = x - float(x0)
	var fy: float = y - float(y0)
	var v00: float = float(buf[y0 * w + x0]) / 255.0
	var v10: float = float(buf[y0 * w + x1]) / 255.0
	var v01: float = float(buf[y1 * w + x0]) / 255.0
	var v11: float = float(buf[y1 * w + x1]) / 255.0
	return lerpf(lerpf(v00, v10, fx), lerpf(v01, v11, fx), fy)


func _blob(u: float, v: float, cx: float, cy: float, rx: float, ry: float, weight: float) -> float:
	var dx: float = (u - cx) / rx
	var dy: float = (v - cy) / ry
	var d2: float = dx * dx + dy * dy
	if d2 >= 2.25:
		return 0.0
	return maxf(0.0, weight * (1.0 - d2 / 2.25))


func _evaluate_elevation(u: float, v: float, n_elev: float, n_wx: float, n_wy: float) -> float:
	# Warp coordinates organically for hand-drawn grand strategy coastlines.
	var wu: float = u + (n_wx - 0.5) * 0.075
	var wv: float = v + (n_wy - 0.5) * 0.095

	var mask: float = 0.0
	# Continent 1: Westland (western continent)
	mask = maxf(mask, _blob(wu, wv, 0.19, 0.34, 0.135, 0.21, 0.96))
	mask = maxf(mask, _blob(wu, wv, 0.23, 0.57, 0.115, 0.19, 0.92))
	mask = maxf(mask, _blob(wu, wv, 0.14, 0.48, 0.085, 0.13, 0.80))

	# Continent 2: Solaria / Centralia (central-northern continent)
	mask = maxf(mask, _blob(wu, wv, 0.49, 0.24, 0.165, 0.16, 0.98))
	mask = maxf(mask, _blob(wu, wv, 0.43, 0.43, 0.11, 0.16, 0.92))
	mask = maxf(mask, _blob(wu, wv, 0.60, 0.39, 0.125, 0.16, 0.95))
	mask = maxf(mask, _blob(wu, wv, 0.52, 0.48, 0.08, 0.10, 0.78))

	# Continent 3: Aurelia (southeastern continent)
	mask = maxf(mask, _blob(wu, wv, 0.79, 0.58, 0.13, 0.17, 0.97))
	mask = maxf(mask, _blob(wu, wv, 0.73, 0.76, 0.10, 0.13, 0.88))
	mask = maxf(mask, _blob(wu, wv, 0.86, 0.73, 0.09, 0.14, 0.86))

	# Strategic Islands creating naval chokepoints:
	# Ironhold Isle (northwest strait)
	mask = maxf(mask, _blob(wu, wv, 0.33, 0.21, 0.048, 0.068, 0.86))
	# Corsair Strait Isles (southern-central sea lanes)
	mask = maxf(mask, _blob(wu, wv, 0.38, 0.74, 0.065, 0.072, 0.88))
	# Sunspire Archipelago (northeast strait)
	mask = maxf(mask, _blob(wu, wv, 0.82, 0.27, 0.056, 0.072, 0.87))

	# Edge falloff to ensure clean navigable oceans around outer border frame.
	var ex: float = minf(u, 1.0 - u)
	var ey: float = minf(v, 1.0 - v)
	var edge: float = clampf(minf(ex * 12.0, ey * 10.0), 0.0, 1.0)

	return (mask + (n_elev - 0.5) * 0.42) * edge


func _build_coarse_land_mask() -> Array[Dictionary]:
	_land_mask_c.resize(COARSE_W * COARSE_H)
	_comp_id_c.resize(COARSE_W * COARSE_H)
	_comp_id_c.fill(0)

	for y: int in range(COARSE_H):
		var v: float = float(y) / float(COARSE_H - 1)
		for x: int in range(COARSE_W):
			var idx: int = y * COARSE_W + x
			if x < BORDER_COARSE or x >= COARSE_W - BORDER_COARSE or y < BORDER_COARSE or y >= COARSE_H - BORDER_COARSE:
				_land_mask_c[idx] = 0
				continue
			var u: float = float(x) / float(COARSE_W - 1)
			var elev: float = _evaluate_elevation(
				u,
				v,
				float(_elev_buf_c[idx]) / 255.0,
				float(_warp_x_c[idx]) / 255.0,
				float(_warp_y_c[idx]) / 255.0
			)
			_land_mask_c[idx] = 1 if elev >= 0.44 else 0

	# Connected component labeling to discard tiny specks (< 90 coarse px ~ 1440 full px).
	var next_comp: int = 1
	var valid_comps: Array[Dictionary] = []
	var queue: PackedInt32Array = PackedInt32Array()

	for sy: int in range(BORDER_COARSE, COARSE_H - BORDER_COARSE):
		for sx: int in range(BORDER_COARSE, COARSE_W - BORDER_COARSE):
			var s_idx: int = sy * COARSE_W + sx
			if _land_mask_c[s_idx] != 1 or _comp_id_c[s_idx] != 0:
				continue
			queue.clear()
			queue.append(s_idx)
			_comp_id_c[s_idx] = next_comp
			var pixels: PackedInt32Array = PackedInt32Array()
			var head: int = 0
			while head < queue.size():
				var curr: int = queue[head]
				head += 1
				pixels.append(curr)
				var cx: int = curr % COARSE_W
				var cy: int = int(curr / COARSE_W)
				if cx > 0 and _land_mask_c[curr - 1] == 1 and _comp_id_c[curr - 1] == 0:
					_comp_id_c[curr - 1] = next_comp
					queue.append(curr - 1)
				if cx + 1 < COARSE_W and _land_mask_c[curr + 1] == 1 and _comp_id_c[curr + 1] == 0:
					_comp_id_c[curr + 1] = next_comp
					queue.append(curr + 1)
				if cy > 0 and _land_mask_c[curr - COARSE_W] == 1 and _comp_id_c[curr - COARSE_W] == 0:
					_comp_id_c[curr - COARSE_W] = next_comp
					queue.append(curr - COARSE_W)
				if cy + 1 < COARSE_H and _land_mask_c[curr + COARSE_W] == 1 and _comp_id_c[curr + COARSE_W] == 0:
					_comp_id_c[curr + COARSE_W] = next_comp
					queue.append(curr + COARSE_W)

			if pixels.size() < 90:
				for p_idx: int in pixels:
					_land_mask_c[p_idx] = 0
					_comp_id_c[p_idx] = 0
			else:
				valid_comps.append({
					"id": next_comp,
					"count": pixels.size(),
					"pixels": pixels
				})
				next_comp += 1

	# Sort largest components first.
	valid_comps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["count"]) > int(b["count"])
	)
	print("WorldGenerator: Built %d valid land components." % valid_comps.size())
	return valid_comps


func _place_and_relax_seeds(valid_comps: Array[Dictionary]) -> void:
	_seed_pos.resize(TOTAL_COUNT + 1)
	_seed_comp.resize(TOTAL_COUNT + 1)
	_seed_comp.fill(0)

	var total_land_px: int = 0
	for comp: Dictionary in valid_comps:
		total_land_px += int(comp["count"])

	# Allocate LAND_COUNT seeds proportionally across components (min 2 for islands).
	var allocations: Array[int] = []
	var assigned: int = 0
	for comp: Dictionary in valid_comps:
		var share: int = maxi(2, int(round(float(int(comp["count"])) / float(total_land_px) * float(LAND_COUNT))))
		allocations.append(share)
		assigned += share

	# Adjust sum strictly to LAND_COUNT.
	while assigned > LAND_COUNT:
		var best_idx: int = 0
		for i: int in range(allocations.size()):
			if allocations[i] > allocations[best_idx]:
				best_idx = i
		allocations[best_idx] -= 1
		assigned -= 1
	while assigned < LAND_COUNT:
		allocations[0] += 1
		assigned += 1

	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = WORLD_SEED + 777

	var next_id: int = 1
	for c_idx: int in range(valid_comps.size()):
		var comp: Dictionary = valid_comps[c_idx]
		var comp_id: int = int(comp["id"])
		var pixels: PackedInt32Array = comp["pixels"] as PackedInt32Array
		var count: int = allocations[c_idx]
		var comp_seeds: Array[Vector2] = []

		# Blue-noise / farthest-point sampling from candidate pool.
		var candidates: Array[Vector2] = []
		var step: int = maxi(1, int(pixels.size() / 900))
		var idx: int = rng.randi_range(0, step - 1)
		while idx < pixels.size():
			var p: int = pixels[idx]
			candidates.append(Vector2(float(p % COARSE_W), float(int(p / COARSE_W))))
			idx += step

		var first_pt: Vector2 = candidates[rng.randi_range(0, candidates.size() - 1)]
		comp_seeds.append(first_pt)
		while comp_seeds.size() < count:
			var best_pt: Vector2 = candidates[0]
			var best_dist2: float = -1.0
			for cand: Vector2 in candidates:
				var min_d2: float = 1e20
				for s: Vector2 in comp_seeds:
					var d2: float = cand.distance_squared_to(s)
					if d2 < min_d2:
						min_d2 = d2
				if min_d2 > best_dist2:
					best_dist2 = min_d2
					best_pt = cand
			comp_seeds.append(best_pt)

		# 2 iterations of Lloyd relaxation inside the component.
		for _iter: int in range(2):
			var sum_x: PackedFloat32Array = PackedFloat32Array()
			var sum_y: PackedFloat32Array = PackedFloat32Array()
			var cnt: PackedInt32Array = PackedInt32Array()
			sum_x.resize(count)
			sum_y.resize(count)
			cnt.resize(count)
			sum_x.fill(0.0)
			sum_y.fill(0.0)
			cnt.fill(0)

			var r_step: int = maxi(1, int(pixels.size() / 2600))
			var pi: int = 0
			while pi < pixels.size():
				var p: int = pixels[pi]
				var px: float = float(p % COARSE_W)
				var py: float = float(int(p / COARSE_W))
				var nearest: int = 0
				var best_d2: float = 1e20
				for si: int in range(count):
					var dx: float = px - comp_seeds[si].x
					var dy: float = py - comp_seeds[si].y
					var d2: float = dx * dx + dy * dy
					if d2 < best_d2:
						best_d2 = d2
						nearest = si
				sum_x[nearest] += px
				sum_y[nearest] += py
				cnt[nearest] += 1
				pi += r_step

			for si: int in range(count):
				if cnt[si] > 0:
					var target: Vector2 = Vector2(sum_x[si] / float(cnt[si]), sum_y[si] / float(cnt[si]))
					comp_seeds[si] = _snap_to_comp_coarse(target, comp_id, pixels)

		for si: int in range(count):
			_seed_pos[next_id] = (comp_seeds[si] + Vector2(0.5, 0.5)) * float(COARSE_SCALE)
			_seed_comp[next_id] = comp_id
			next_id += 1

	# Collect sea candidate pixels for 24 navigable sea zones.
	var sea_candidates: Array[Vector2] = []
	for y: int in range(BORDER_COARSE + 2, COARSE_H - BORDER_COARSE - 2, 4):
		for x: int in range(BORDER_COARSE + 2, COARSE_W - BORDER_COARSE - 2, 4):
			if _land_mask_c[y * COARSE_W + x] == 0:
				sea_candidates.append(Vector2(float(x), float(y)))

	var sea_seeds: Array[Vector2] = []
	sea_seeds.append(sea_candidates[rng.randi_range(0, sea_candidates.size() - 1)])
	while sea_seeds.size() < SEA_COUNT:
		var best_pt: Vector2 = sea_candidates[0]
		var best_d2: float = -1.0
		for cand: Vector2 in sea_candidates:
			var min_d2: float = 1e20
			for s: Vector2 in sea_seeds:
				var d2: float = cand.distance_squared_to(s)
				if d2 < min_d2:
					min_d2 = d2
			if min_d2 > best_d2:
				best_d2 = min_d2
				best_pt = cand
		sea_seeds.append(best_pt)

	# 2 iterations of Lloyd relaxation for sea zones.
	for _iter: int in range(2):
		var sx_arr: PackedFloat32Array = PackedFloat32Array()
		var sy_arr: PackedFloat32Array = PackedFloat32Array()
		var sc_arr: PackedInt32Array = PackedInt32Array()
		sx_arr.resize(SEA_COUNT)
		sy_arr.resize(SEA_COUNT)
		sc_arr.resize(SEA_COUNT)
		sx_arr.fill(0.0)
		sy_arr.fill(0.0)
		sc_arr.fill(0)
		for cand: Vector2 in sea_candidates:
			var nearest: int = 0
			var best_d2: float = 1e20
			for si: int in range(SEA_COUNT):
				var d2: float = cand.distance_squared_to(sea_seeds[si])
				if d2 < best_d2:
					best_d2 = d2
					nearest = si
			sx_arr[nearest] += cand.x
			sy_arr[nearest] += cand.y
			sc_arr[nearest] += 1
		for si: int in range(SEA_COUNT):
			if sc_arr[si] > 0:
				var tgt: Vector2 = Vector2(sx_arr[si] / float(sc_arr[si]), sy_arr[si] / float(sc_arr[si]))
				var tx: int = clampi(int(round(tgt.x)), BORDER_COARSE + 1, COARSE_W - BORDER_COARSE - 2)
				var ty: int = clampi(int(round(tgt.y)), BORDER_COARSE + 1, COARSE_H - BORDER_COARSE - 2)
				if _land_mask_c[ty * COARSE_W + tx] == 0:
					sea_seeds[si] = Vector2(float(tx), float(ty))

	for si: int in range(SEA_COUNT):
		var s_id: int = LAND_COUNT + 1 + si
		_seed_pos[s_id] = (sea_seeds[si] + Vector2(0.5, 0.5)) * float(COARSE_SCALE)
		_seed_comp[s_id] = -1


func _snap_to_comp_coarse(target: Vector2, comp_id: int, pixels: PackedInt32Array) -> Vector2:
	var tx: int = clampi(int(round(target.x)), 0, COARSE_W - 1)
	var ty: int = clampi(int(round(target.y)), 0, COARSE_H - 1)
	if _comp_id_c[ty * COARSE_W + tx] == comp_id:
		return Vector2(float(tx), float(ty))
	var best_pt: Vector2 = Vector2(float(pixels[0] % COARSE_W), float(int(pixels[0] / COARSE_W)))
	var best_d2: float = 1e20
	var step: int = maxi(1, int(pixels.size() / 400))
	var i: int = 0
	while i < pixels.size():
		var p: int = pixels[i]
		var pt: Vector2 = Vector2(float(p % COARSE_W), float(int(p / COARSE_W)))
		var d2: float = pt.distance_squared_to(target)
		if d2 < best_d2:
			best_d2 = d2
			best_pt = pt
		i += step
	return best_pt


func _assign_coarse_voronoi() -> void:
	_prov_grid_c.resize(COARSE_W * COARSE_H)
	_prov_grid_c.fill(0)

	for y: int in range(BORDER_COARSE, COARSE_H - BORDER_COARSE):
		var fy: float = (float(y) + 0.5) * float(COARSE_SCALE)
		for x: int in range(BORDER_COARSE, COARSE_W - BORDER_COARSE):
			var idx: int = y * COARSE_W + x
			var fx: float = (float(x) + 0.5) * float(COARSE_SCALE)
			var wx: float = (float(_warp_x_c[idx]) / 255.0 - 0.5) * 44.0
			var wy: float = (float(_warp_y_c[idx]) / 255.0 - 0.5) * 44.0
			var px: float = fx + wx
			var py: float = fy + wy

			if _land_mask_c[idx] == 1:
				var comp_id: int = _comp_id_c[idx]
				var best_id: int = 1
				var best_d2: float = 1e20
				for s_id: int in range(1, LAND_COUNT + 1):
					if _seed_comp[s_id] != comp_id:
						continue
					var sp: Vector2 = _seed_pos[s_id]
					var dx: float = px - sp.x
					var dy: float = py - sp.y
					var d2: float = dx * dx + dy * dy
					if d2 < best_d2:
						best_d2 = d2
						best_id = s_id
				_prov_grid_c[idx] = best_id
			else:
				var best_sea: int = LAND_COUNT + 1
				var best_sd2: float = 1e20
				for s_id: int in range(LAND_COUNT + 1, TOTAL_COUNT + 1):
					var sp: Vector2 = _seed_pos[s_id]
					var dx: float = px - sp.x
					var dy: float = py - sp.y
					var d2: float = dx * dx + dy * dy
					if d2 < best_sd2:
						best_sd2 = d2
						best_sea = s_id
				_prov_grid_c[idx] = best_sea


func _cleanup_coarse_fragments() -> void:
	# Keep only the largest connected component per province ID so shapes are contiguous.
	var visited: PackedByteArray = PackedByteArray()
	visited.resize(COARSE_W * COARSE_H)
	visited.fill(0)

	var best_size: PackedInt32Array = PackedInt32Array()
	best_size.resize(TOTAL_COUNT + 1)
	best_size.fill(0)

	var comp_lists: Array[Dictionary] = []
	var queue: PackedInt32Array = PackedInt32Array()

	for sy: int in range(BORDER_COARSE, COARSE_H - BORDER_COARSE):
		for sx: int in range(BORDER_COARSE, COARSE_W - BORDER_COARSE):
			var s_idx: int = sy * COARSE_W + sx
			var pid: int = _prov_grid_c[s_idx]
			if pid <= 0 or visited[s_idx] == 1:
				continue
			queue.clear()
			queue.append(s_idx)
			visited[s_idx] = 1
			var pixels: PackedInt32Array = PackedInt32Array()
			var head: int = 0
			while head < queue.size():
				var curr: int = queue[head]
				head += 1
				pixels.append(curr)
				var cx: int = curr % COARSE_W
				var cy: int = int(curr / COARSE_W)
				if cx > 0 and visited[curr - 1] == 0 and _prov_grid_c[curr - 1] == pid:
					visited[curr - 1] = 1
					queue.append(curr - 1)
				if cx + 1 < COARSE_W and visited[curr + 1] == 0 and _prov_grid_c[curr + 1] == pid:
					visited[curr + 1] = 1
					queue.append(curr + 1)
				if cy > 0 and visited[curr - COARSE_W] == 0 and _prov_grid_c[curr - COARSE_W] == pid:
					visited[curr - COARSE_W] = 1
					queue.append(curr - COARSE_W)
				if cy + 1 < COARSE_H and visited[curr + COARSE_W] == 0 and _prov_grid_c[curr + COARSE_W] == pid:
					visited[curr + COARSE_W] = 1
					queue.append(curr + COARSE_W)
			if pixels.size() > best_size[pid]:
				best_size[pid] = pixels.size()
			comp_lists.append({"pid": pid, "pixels": pixels})

	var reassigned: int = 0
	for _pass: int in range(3):
		for entry: Dictionary in comp_lists:
			var pid: int = int(entry["pid"])
			var pixels: PackedInt32Array = entry["pixels"] as PackedInt32Array
			if pixels.size() == best_size[pid]:
				continue
			var is_sea_pid: bool = pid > LAND_COUNT
			var replacement: int = 0
			for p_idx: int in pixels:
				var cx: int = p_idx % COARSE_W
				var cy: int = int(p_idx / COARSE_W)
				var dirs: Array[int] = [p_idx - 1, p_idx + 1, p_idx - COARSE_W, p_idx + COARSE_W]
				for nb: int in dirs:
					if nb < 0 or nb >= COARSE_W * COARSE_H:
						continue
					var n_pid: int = _prov_grid_c[nb]
					if n_pid <= 0 or n_pid == pid:
						continue
					if (n_pid > LAND_COUNT) == is_sea_pid:
						replacement = n_pid
						break
				if replacement > 0:
					break
				if cx == 0 or cy == 0:
					continue
			if replacement > 0:
				for p_idx: int in pixels:
					_prov_grid_c[p_idx] = replacement
				reassigned += 1
	if reassigned > 0:
		print("WorldGenerator: Merged %d disconnected province fragments." % reassigned)


func _build_full_id_map() -> PackedByteArray:
	var id_bytes: PackedByteArray = PackedByteArray()
	id_bytes.resize(MAP_W * MAP_H * 4)

	var candidates: PackedInt32Array = PackedInt32Array()
	for cy: int in range(COARSE_H):
		for cx: int in range(COARSE_W):
			var base_id: int = _prov_grid_c[cy * COARSE_W + cx]
			var uniform: bool = true
			candidates.clear()
			candidates.append(base_id)

			for oy: int in range(-1, 2):
				var ny: int = clampi(cy + oy, 0, COARSE_H - 1)
				for ox: int in range(-1, 2):
					var nx: int = clampi(cx + ox, 0, COARSE_W - 1)
					var nid: int = _prov_grid_c[ny * COARSE_W + nx]
					if nid != base_id:
						uniform = false
						if not candidates.has(nid):
							candidates.append(nid)

			var start_x: int = cx * COARSE_SCALE
			var start_y: int = cy * COARSE_SCALE

			if uniform:
				var r: int = base_id & 0xFF
				var g: int = (base_id >> 8) & 0xFF
				for dy: int in range(COARSE_SCALE):
					var row_off: int = ((start_y + dy) * MAP_W + start_x) * 4
					for dx: int in range(COARSE_SCALE):
						var off: int = row_off + dx * 4
						id_bytes[off] = r
						id_bytes[off + 1] = g
						id_bytes[off + 2] = 0
						id_bytes[off + 3] = 255
			else:
				# Check if border frame touches this block.
				if candidates.has(0):
					for dy: int in range(COARSE_SCALE):
						var fy: int = start_y + dy
						for dx: int in range(COARSE_SCALE):
							var fx: int = start_x + dx
							var pid: int = base_id
							if fx < BORDER_COARSE * COARSE_SCALE or fx >= MAP_W - BORDER_COARSE * COARSE_SCALE or fy < BORDER_COARSE * COARSE_SCALE or fy >= MAP_H - BORDER_COARSE * COARSE_SCALE:
								pid = 0
							var off: int = (fy * MAP_W + fx) * 4
							id_bytes[off] = pid & 0xFF
							id_bytes[off + 1] = (pid >> 8) & 0xFF
							id_bytes[off + 2] = 0
							id_bytes[off + 3] = 255
					continue

				# Exact smooth evaluation for land/sea coastlines & province borders.
				var land_cands: PackedInt32Array = PackedInt32Array()
				var sea_cands: PackedInt32Array = PackedInt32Array()
				for cid: int in candidates:
					if cid > 0 and cid <= LAND_COUNT:
						land_cands.append(cid)
					elif cid > LAND_COUNT:
						sea_cands.append(cid)

				for dy: int in range(COARSE_SCALE):
					var fy: int = start_y + dy
					var v: float = float(fy) / float(MAP_H - 1)
					for dx: int in range(COARSE_SCALE):
						var fx: int = start_x + dx
						var u: float = float(fx) / float(MAP_W - 1)
						var n_elev: float = _sample_buf_bilinear(_elev_buf_r, RELIEF_W, RELIEF_H, u, v)
						var n_wx: float = _sample_buf_bilinear(_warp_x_r, RELIEF_W, RELIEF_H, u, v)
						var n_wy: float = _sample_buf_bilinear(_warp_y_r, RELIEF_W, RELIEF_H, u, v)
						var is_land: bool = (not land_cands.is_empty()) and (sea_cands.is_empty() or _evaluate_elevation(u, v, n_elev, n_wx, n_wy) >= 0.44)
						if sea_cands.is_empty():
							is_land = true

						var wx: float = (n_wx - 0.5) * 44.0
						var wy: float = (n_wy - 0.5) * 44.0
						var px: float = float(fx) + 0.5 + wx
						var py: float = float(fy) + 0.5 + wy

						var pool: PackedInt32Array = land_cands if is_land else sea_cands
						var chosen: int = pool[0]
						if pool.size() > 1:
							var best_d2: float = 1e20
							for cid: int in pool:
								var sp: Vector2 = _seed_pos[cid]
								var ddx: float = px - sp.x
								var ddy: float = py - sp.y
								var d2: float = ddx * ddx + ddy * ddy
								if d2 < best_d2:
									best_d2 = d2
									chosen = cid

						var off: int = (fy * MAP_W + fx) * 4
						id_bytes[off] = chosen & 0xFF
						id_bytes[off + 1] = (chosen >> 8) & 0xFF
						id_bytes[off + 2] = 0
						id_bytes[off + 3] = 255

	return id_bytes


func _build_relief_map() -> Image:
	var land_r: PackedByteArray = PackedByteArray()
	land_r.resize(RELIEF_W * RELIEF_H)
	var height_r: PackedFloat32Array = PackedFloat32Array()
	height_r.resize(RELIEF_W * RELIEF_H)

	# Compute BFS coastal distance transform on relief resolution for smooth bathymetry.
	var sea_dist: PackedInt32Array = PackedInt32Array()
	sea_dist.resize(RELIEF_W * RELIEF_H)
	sea_dist.fill(-1)
	var bfs: PackedInt32Array = PackedInt32Array()

	for y: int in range(RELIEF_H):
		var v: float = float(y) / float(RELIEF_H - 1)
		for x: int in range(RELIEF_W):
			var idx: int = y * RELIEF_W + x
			var u: float = float(x) / float(RELIEF_W - 1)
			var n_elev: float = float(_elev_buf_r[idx]) / 255.0
			var n_wx: float = float(_warp_x_r[idx]) / 255.0
			var n_wy: float = float(_warp_y_r[idx]) / 255.0
			var n_ridge: float = float(_ridge_buf_r[idx]) / 255.0
			var elev: float = _evaluate_elevation(u, v, n_elev, n_wx, n_wy)
			var is_land: bool = elev >= 0.44 and x >= 10 and x < RELIEF_W - 10 and y >= 10 and y < RELIEF_H - 10
			land_r[idx] = 1 if is_land else 0
			if is_land:
				var mtn: float = pow(clampf((n_ridge - 0.35) * 1.65, 0.0, 1.0), 1.65)
				var inland: float = clampf((elev - 0.44) * 2.1, 0.0, 1.0)
				height_r[idx] = inland * 0.55 + mtn * 0.65 * clampf(inland + 0.15, 0.0, 1.0)
				sea_dist[idx] = 0
				bfs.append(idx)
			else:
				height_r[idx] = 0.0

	var head: int = 0
	var max_dist: int = 68
	while head < bfs.size():
		var curr: int = bfs[head]
		head += 1
		var d: int = sea_dist[curr]
		if d >= max_dist:
			continue
		var cx: int = curr % RELIEF_W
		var cy: int = int(curr / RELIEF_W)
		if cx > 0 and sea_dist[curr - 1] == -1:
			sea_dist[curr - 1] = d + 1
			bfs.append(curr - 1)
		if cx + 1 < RELIEF_W and sea_dist[curr + 1] == -1:
			sea_dist[curr + 1] = d + 1
			bfs.append(curr + 1)
		if cy > 0 and sea_dist[curr - RELIEF_W] == -1:
			sea_dist[curr - RELIEF_W] = d + 1
			bfs.append(curr - RELIEF_W)
		if cy + 1 < RELIEF_H and sea_dist[curr + RELIEF_W] == -1:
			sea_dist[curr + RELIEF_W] = d + 1
			bfs.append(curr + RELIEF_W)

	var rgb: PackedByteArray = PackedByteArray()
	rgb.resize(RELIEF_W * RELIEF_H * 3)

	var light_dir: Vector3 = Vector3(-0.62, -0.58, 0.53).normalized()
	for y: int in range(RELIEF_H):
		var ym1: int = maxi(0, y - 1)
		var yp1: int = mini(RELIEF_H - 1, y + 1)
		for x: int in range(RELIEF_W):
			var idx: int = y * RELIEF_W + x
			var xm1: int = maxi(0, x - 1)
			var xp1: int = mini(RELIEF_W - 1, x + 1)
			var grain: float = (float(_grain_buf_r[idx]) / 255.0 - 0.5) * 0.06
			var shade: float = 0.5

			if land_r[idx] == 1:
				var hx: float = (height_r[y * RELIEF_W + xp1] - height_r[y * RELIEF_W + xm1]) * 4.2
				var hy: float = (height_r[yp1 * RELIEF_W + x] - height_r[ym1 * RELIEF_W + x]) * 4.2
				var normal: Vector3 = Vector3(-hx, -hy, 1.0).normalized()
				var ndl: float = clampf(normal.dot(light_dir), 0.15, 1.0)
				var base_val: float = 0.72 + height_r[idx] * 0.18
				shade = clampf(base_val * (0.72 + ndl * 0.42) + grain, 0.48, 0.99)
			else:
				var dist: int = sea_dist[idx]
				var t: float = 1.0 if dist < 0 else clampf(float(dist) / float(max_dist), 0.0, 1.0)
				var ridge: float = (float(_ridge_buf_r[idx]) / 255.0 - 0.5) * 0.08
				shade = clampf(lerpf(0.86, 0.40, pow(t, 0.65)) + ridge + grain * 0.5, 0.30, 0.92)

			var b: int = clampi(int(round(shade * 255.0)), 0, 255)
			var off: int = idx * 3
			rgb[off] = b
			rgb[off + 1] = b
			rgb[off + 2] = b

	var img: Image = Image.create_from_data(RELIEF_W, RELIEF_H, false, Image.FORMAT_RGB8, rgb)
	img.resize(MAP_W, MAP_H, Image.INTERPOLATE_BILINEAR)
	return img


func _scan_id_map(id_bytes: PackedByteArray) -> Dictionary:
	var counts: PackedInt64Array = PackedInt64Array()
	var sum_x: PackedFloat64Array = PackedFloat64Array()
	var sum_y: PackedFloat64Array = PackedFloat64Array()
	counts.resize(TOTAL_COUNT + 1)
	sum_x.resize(TOTAL_COUNT + 1)
	sum_y.resize(TOTAL_COUNT + 1)
	counts.fill(0)
	sum_x.fill(0.0)
	sum_y.fill(0.0)

	var adj: Array[Dictionary] = []
	for _i: int in range(TOTAL_COUNT + 1):
		adj.append({})

	for y: int in range(MAP_H):
		var row_off: int = y * MAP_W * 4
		for x: int in range(MAP_W):
			var off: int = row_off + x * 4
			var id: int = int(id_bytes[off]) + (int(id_bytes[off + 1]) << 8)
			if id > 0 and id <= TOTAL_COUNT:
				counts[id] += 1
				sum_x[id] += float(x)
				sum_y[id] += float(y)

			if x + 1 < MAP_W:
				var r_off: int = off + 4
				var rid: int = int(id_bytes[r_off]) + (int(id_bytes[r_off + 1]) << 8)
				if id > 0 and rid > 0 and id != rid:
					adj[id][rid] = true
					adj[rid][id] = true

			if y + 1 < MAP_H:
				var d_off: int = off + MAP_W * 4
				var did: int = int(id_bytes[d_off]) + (int(id_bytes[d_off + 1]) << 8)
				if id > 0 and did > 0 and id != did:
					adj[id][did] = true
					adj[did][id] = true

	var centers: PackedVector2Array = PackedVector2Array()
	centers.resize(TOTAL_COUNT + 1)
	for id: int in range(1, TOTAL_COUNT + 1):
		if counts[id] > 0:
			var mean_x: float = sum_x[id] / float(counts[id])
			var mean_y: float = sum_y[id] / float(counts[id])
			centers[id] = _ensure_interior_center(id_bytes, id, mean_x, mean_y)
		else:
			centers[id] = _seed_pos[id]

	return {
		"counts": counts,
		"adj": adj,
		"centers": centers
	}


func _ensure_interior_center(id_bytes: PackedByteArray, target_id: int, mx: float, my: float) -> Vector2:
	var ix: int = clampi(int(round(mx)), 0, MAP_W - 1)
	var iy: int = clampi(int(round(my)), 0, MAP_H - 1)
	var off: int = (iy * MAP_W + ix) * 4
	var cid: int = int(id_bytes[off]) + (int(id_bytes[off + 1]) << 8)
	if cid == target_id:
		return Vector2(mx, my)

	# Spiral search for closest interior pixel of target_id.
	var best_pt: Vector2 = _seed_pos[target_id]
	var best_d2: float = 1e20
	for step: int in range(2, 160, 4):
		for dy: int in range(-step, step + 1, step):
			for dx: int in range(-step, step + 1, step):
				var sx: int = clampi(ix + dx, 0, MAP_W - 1)
				var sy: int = clampi(iy + dy, 0, MAP_H - 1)
				var s_off: int = (sy * MAP_W + sx) * 4
				var sid: int = int(id_bytes[s_off]) + (int(id_bytes[s_off + 1]) << 8)
				if sid == target_id:
					var d2: float = float(dx * dx + dy * dy)
					if d2 < best_d2:
						best_d2 = d2
						best_pt = Vector2(float(sx), float(sy))
		if best_d2 < 1e19:
			return best_pt
	return best_pt


func _write_json_outputs(scan: Dictionary) -> bool:
	var counts: PackedInt64Array = scan["counts"] as PackedInt64Array
	var adj: Array = scan["adj"] as Array
	var centers: PackedVector2Array = scan["centers"] as PackedVector2Array

	# Validate every single province ID exists and has neighbors.
	for id: int in range(1, TOTAL_COUNT + 1):
		if counts[id] == 0:
			push_error("WorldGenerator: Province %d has zero pixels!" % id)
			return false
		var n_dict: Dictionary = adj[id] as Dictionary
		if n_dict.is_empty():
			push_error("WorldGenerator: Province %d is isolated!" % id)
			return false

	# Partition all 100 land provinces into 10 contiguous nations using multi-source BFS.
	var capitals: Array[int] = _pick_nation_capitals(centers)
	var owner_idx: PackedInt32Array = PackedInt32Array()
	owner_idx.resize(LAND_COUNT + 1)
	owner_idx.fill(-1)

	var frontier: Array[int] = []
	for ni: int in range(NATION_DEFS.size()):
		var cap_id: int = capitals[ni]
		owner_idx[cap_id] = ni
		frontier.append(cap_id)

	var head: int = 0
	while head < frontier.size():
		var curr: int = frontier[head]
		head += 1
		var curr_nat: int = owner_idx[curr]
		var n_dict: Dictionary = adj[curr] as Dictionary
		for n_key: Variant in n_dict.keys():
			var nid: int = int(n_key)
			if nid <= LAND_COUNT and owner_idx[nid] == -1:
				owner_idx[nid] = curr_nat
				frontier.append(nid)

	# Assign any unreachable island land provinces to their geographically closest nation.
	for pid: int in range(1, LAND_COUNT + 1):
		if owner_idx[pid] == -1:
			var best_nat: int = 0
			var best_d2: float = 1e20
			for ni: int in range(NATION_DEFS.size()):
				var d2: float = centers[pid].distance_squared_to(centers[capitals[ni]])
				if d2 < best_d2:
					best_d2 = d2
					best_nat = ni
			owner_idx[pid] = best_nat

	# Choose extra regional VP provinces (1 per continent/region).
	var vp_set: Dictionary = {}
	for cap_id: int in capitals:
		vp_set[cap_id] = true
	for pid: int in range(1, LAND_COUNT + 1):
		if vp_set.size() >= 22:
			break
		if counts[pid] > 9500 and (not vp_set.has(pid)):
			vp_set[pid] = true

	var terrain_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	terrain_rng.seed = WORLD_SEED + 999

	var provinces_out: Array[Dictionary] = []
	for id: int in range(1, TOTAL_COUNT + 1):
		var is_sea: bool = id > LAND_COUNT
		var n_dict: Dictionary = adj[id] as Dictionary
		var neighbors_sorted: Array[int] = []
		var sea_neighbors: Array[int] = []
		var land_neighbors: int = 0

		for n_key: Variant in n_dict.keys():
			var nid: int = int(n_key)
			neighbors_sorted.append(nid)
			if nid > LAND_COUNT:
				sea_neighbors.append(nid)
			else:
				land_neighbors += 1
		neighbors_sorted.sort()
		sea_neighbors.sort()

		var is_coastal: bool = (not is_sea) and (not sea_neighbors.is_empty())
		var is_vp: bool = (not is_sea) and vp_set.has(id)
		var is_capital: bool = (not is_sea) and capitals.has(id)
		var terrain: String = "ocean"
		var base_tax: int = 0
		var base_manpower: int = 0
		var supply_limit: int = 30

		if is_sea:
			terrain = "strait" if land_neighbors >= 5 else "ocean"
			supply_limit = 40 if terrain == "strait" else 60
		else:
			var c: Vector2 = centers[id]
			var u: float = c.x / float(MAP_W)
			var v: float = c.y / float(MAP_H)
			var ridge: float = _sample_buf_bilinear(_ridge_buf_r, RELIEF_W, RELIEF_H, u, v)
			if is_capital:
				terrain = "urban"
			elif ridge > 0.78:
				terrain = "mountains"
			elif ridge > 0.64:
				terrain = "hills"
			elif v > 0.67 and u > 0.62:
				terrain = "desert"
			elif is_coastal and terrain_rng.randf() < 0.14:
				terrain = "marsh"
			elif terrain_rng.randf() < 0.34:
				terrain = "forest"
			else:
				terrain = "plains"

			match terrain:
				"urban":
					base_tax = 6 + terrain_rng.randi_range(1, 3)
					base_manpower = 5 + terrain_rng.randi_range(1, 3)
					supply_limit = 26
				"plains":
					base_tax = 3 + terrain_rng.randi_range(0, 2)
					base_manpower = 3 + terrain_rng.randi_range(0, 2)
					supply_limit = 18
				"forest":
					base_tax = 2 + terrain_rng.randi_range(0, 2)
					base_manpower = 3 + terrain_rng.randi_range(0, 1)
					supply_limit = 15
				"hills":
					base_tax = 2 + terrain_rng.randi_range(0, 1)
					base_manpower = 2 + terrain_rng.randi_range(0, 2)
					supply_limit = 13
				"mountains":
					base_tax = 1 + terrain_rng.randi_range(0, 1)
					base_manpower = 2 + terrain_rng.randi_range(0, 1)
					supply_limit = 10
				"marsh":
					base_tax = 2
					base_manpower = 2
					supply_limit = 11
				"desert":
					base_tax = 2 + terrain_rng.randi_range(0, 1)
					base_manpower = 2
					supply_limit = 12
			if is_coastal:
				base_tax += 1
				supply_limit += 2
			if is_vp and (not is_capital):
				base_tax += 2
				base_manpower += 1
				supply_limit += 4

		var p_name: String = SEA_NAMES[id - LAND_COUNT - 1] if is_sea else LAND_NAMES[id - 1]
		provinces_out.append({
			"id": id,
			"name": p_name,
			"is_sea": is_sea,
			"is_coastal": is_coastal,
			"adjacent_sea_zones": sea_neighbors,
			"terrain": terrain,
			"base_tax": base_tax,
			"base_manpower": base_manpower,
			"supply_limit": supply_limit,
			"is_vp": is_vp,
			"center_x": snappedf(centers[id].x, 0.5),
			"center_y": snappedf(centers[id].y, 0.5),
			"neighbors": neighbors_sorted
		})

	# Build nations array & demo active wartime occupations on rival borders.
	var nations_out: Array[Dictionary] = []
	for ni: int in range(NATION_DEFS.size()):
		var ndef: Dictionary = NATION_DEFS[ni]
		var starting_provs: Array[int] = []
		for pid: int in range(1, LAND_COUNT + 1):
			if owner_idx[pid] == ni:
				starting_provs.append(pid)
		nations_out.append({
			"id": String(ndef["id"]),
			"name": String(ndef["name"]),
			"adjective": String(ndef["adjective"]),
			"color_hex": String(ndef["color_hex"]),
			"ideology": String(ndef["ideology"]),
			"capital_id": capitals[ni],
			"treasury": int(ndef["treasury"]),
			"manpower": int(ndef["manpower"]),
			"starting_provinces": starting_provs,
			"flag_pattern": String(ndef["flag_pattern"]),
			"flag_colors": ndef["flag_colors"]
		})

	# Select up to 4 non-capital border provinces to show live diagonal occupation stripes.
	var active_occupations: Array[Dictionary] = []
	var used_occ: Dictionary = {}
	for pid: int in range(1, LAND_COUNT + 1):
		if active_occupations.size() >= 4:
			break
		if capitals.has(pid) or used_occ.has(pid):
			continue
		var my_nat: int = owner_idx[pid]
		var n_dict: Dictionary = adj[pid] as Dictionary
		for n_key: Variant in n_dict.keys():
			var nid: int = int(n_key)
			if nid <= LAND_COUNT and owner_idx[nid] != my_nat:
				var rival_id: String = String(NATION_DEFS[owner_idx[nid]]["id"])
				active_occupations.append({
					"province_id": pid,
					"occupier_id": rival_id
				})
				used_occ[pid] = true
				# Spread demo occupations across different borders.
				used_occ[nid] = true
				break

	var provinces_doc: Dictionary = {
		"schema_version": "1.0.0",
		"map_width": MAP_W,
		"map_height": MAP_H,
		"land_count": LAND_COUNT,
		"sea_count": SEA_COUNT,
		"provinces": provinces_out
	}
	var scenario_doc: Dictionary = {
		"schema_version": "1.0.0",
		"scenario_id": "default",
		"name": "Shattered Crowns — 1936",
		"start_turn": 1,
		"nations": nations_out,
		"active_occupations": active_occupations
	}

	var p_path: String = "%s/provinces.json" % OUTPUT_DIR
	var s_path: String = "%s/scenario.json" % OUTPUT_DIR
	if not _save_json(p_path, provinces_doc):
		return false
	if not _save_json(s_path, scenario_doc):
		return false

	print("WorldGenerator: Saved %s (%d provinces) & %s (%d nations, %d active occupations)." % [
		p_path, provinces_out.size(), s_path, nations_out.size(), active_occupations.size()
	])
	return true


func _pick_nation_capitals(centers: PackedVector2Array) -> Array[int]:
	var capitals: Array[int] = []
	var used: Dictionary = {}
	for ni: int in range(NATION_DEFS.size()):
		var anchor_uv: Vector2 = NATION_DEFS[ni]["anchor"] as Vector2
		var target: Vector2 = Vector2(anchor_uv.x * float(MAP_W), anchor_uv.y * float(MAP_H))
		var best_pid: int = 1
		var best_d2: float = 1e20
		for pid: int in range(1, LAND_COUNT + 1):
			if used.has(pid):
				continue
			var d2: float = centers[pid].distance_squared_to(target)
			if d2 < best_d2:
				best_d2 = d2
				best_pid = pid
		capitals.append(best_pid)
		used[best_pid] = true
	return capitals


func _save_json(path: String, doc: Dictionary) -> bool:
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("WorldGenerator: Failed to open %s for writing." % path)
		return false
	file.store_string(JSON.stringify(doc, "\t"))
	file.close()
	return true
