class_name LedgerChart
extends Control
## Custom _draw() multi-series line chart plotting Player + Top 3 rival nations
## across WorldState.history_snapshots for Territory, Army Strength, or Treasury.

var _world: WorldState = null
var _metric: String = "provinces" # "provinces", "army_strength", "treasury"


func set_data(world: WorldState, metric: String) -> void:
	_world = world
	_metric = metric
	queue_redraw()


func _draw() -> void:
	var pad_l: float = 64.0
	var pad_r: float = 175.0
	var pad_t: float = 24.0
	var pad_b: float = 36.0
	var plot_w: float = maxf(10.0, size.x - pad_l - pad_r)
	var plot_h: float = maxf(10.0, size.y - pad_t - pad_b)
	var origin: Vector2 = Vector2(pad_l, pad_t)

	# Background trough.
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.075, 0.090, 0.120, 0.94), true)
	draw_rect(Rect2(origin, Vector2(plot_w, plot_h)), Color(0.055, 0.068, 0.092, 0.95), true)

	var font: Font = ThemeDB.fallback_font
	if _world == null or _world.history_snapshots.is_empty():
		draw_string(font, origin + Vector2(20.0, plot_h * 0.5), "No turn history recorded yet.", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(0.7, 0.74, 0.8))
		return

	# Select Player + Top 3 rival nations by latest metric value.
	var last_snap: Dictionary = _world.history_snapshots[_world.history_snapshots.size() - 1]
	var last_nations: Dictionary = last_snap.get("nations", {}) as Dictionary
	var rivals: Array[Dictionary] = []
	for nat_id: String in _world.ordered_nation_ids:
		if nat_id == _world.player_nation_id:
			continue
		var entry: Dictionary = last_nations.get(nat_id, {}) as Dictionary
		rivals.append({"id": nat_id, "val": float(entry.get(_metric, 0.0))})
	rivals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["val"]) > float(b["val"])
	)

	var series_ids: Array[String] = [_world.player_nation_id]
	for i: int in range(mini(3, rivals.size())):
		series_ids.append(String(rivals[i]["id"]))

	# Find min/max Y across selected series and all snapshots.
	var min_val: float = 0.0
	var max_val: float = 10.0
	for snap: Dictionary in _world.history_snapshots:
		var ns: Dictionary = snap.get("nations", {}) as Dictionary
		for sid: String in series_ids:
			var d: Dictionary = ns.get(sid, {}) as Dictionary
			var v: float = float(d.get(_metric, 0.0))
			min_val = minf(min_val, v)
			max_val = maxf(max_val, v)
	if max_val <= min_val:
		max_val = min_val + 10.0
	var span_y: float = max_val - min_val

	# Horizontal gridlines + Y labels.
	for g: int in range(5):
		var frac: float = float(g) / 4.0
		var y: float = origin.y + plot_h * (1.0 - frac)
		draw_line(Vector2(origin.x, y), Vector2(origin.x + plot_w, y), Color(0.28, 0.32, 0.38, 0.45), 1.0)
		var v_lbl: float = min_val + span_y * frac
		var txt: String = "%.1fK" % (v_lbl / 1000.0) if absi(int(v_lbl)) >= 1000 else str(int(round(v_lbl)))
		draw_string(font, Vector2(6.0, y + 4.0), txt, HORIZONTAL_ALIGNMENT_LEFT, 52.0, 11, Color(0.75, 0.78, 0.82))

	# Vertical axis frame + X turn labels.
	draw_rect(Rect2(origin, Vector2(plot_w, plot_h)), Color(0.55, 0.46, 0.28, 0.65), false, 1.2)
	var snap_cnt: int = _world.history_snapshots.size()
	for s_idx: int in range(snap_cnt):
		if snap_cnt > 10 and (s_idx % 2 == 1) and s_idx != snap_cnt - 1:
			continue
		var t_frac: float = 0.5 if snap_cnt == 1 else float(s_idx) / float(snap_cnt - 1)
		var x: float = origin.x + plot_w * t_frac
		var turn_num: int = int(_world.history_snapshots[s_idx].get("turn", s_idx + 1))
		draw_string(font, Vector2(x - 12.0, origin.y + plot_h + 20.0), "T%d" % turn_num, HORIZONTAL_ALIGNMENT_LEFT, 36.0, 11, Color(0.75, 0.78, 0.82))

	# Plot each nation series + legend on right margin.
	for si: int in range(series_ids.size()):
		var nat_id: String = series_ids[si]
		var nat: NationData = _world.get_nation(nat_id)
		var line_col: Color = nat.get_color().lightened(0.18) if nat != null else Color(0.89, 0.77, 0.49)
		var pts: PackedVector2Array = PackedVector2Array()
		for s_idx: int in range(snap_cnt):
			var ns: Dictionary = _world.history_snapshots[s_idx].get("nations", {}) as Dictionary
			var d: Dictionary = ns.get(nat_id, {}) as Dictionary
			var v: float = float(d.get(_metric, 0.0))
			var x_frac: float = 0.5 if snap_cnt == 1 else float(s_idx) / float(snap_cnt - 1)
			var y_frac: float = clampf((v - min_val) / span_y, 0.0, 1.0)
			pts.append(Vector2(origin.x + plot_w * x_frac, origin.y + plot_h * (1.0 - y_frac)))
		if pts.size() >= 2:
			draw_polyline(pts, line_col, 3.0 if si == 0 else 2.2, true)
		for pt: Vector2 in pts:
			draw_circle(pt, 4.0 if si == 0 else 3.0, line_col)

		# Legend entry.
		var ly: float = origin.y + 18.0 + float(si) * 28.0
		var lx: float = origin.x + plot_w + 16.0
		draw_rect(Rect2(Vector2(lx, ly - 8.0), Vector2(14.0, 12.0)), line_col, true)
		var label_name: String = nat.name if nat != null else nat_id
		if si == 0:
			label_name = "[YOU] " + label_name
		draw_string(font, Vector2(lx + 20.0, ly + 2.0), label_name, HORIZONTAL_ALIGNMENT_LEFT, 138.0, 11, Color(0.93, 0.89, 0.78))
