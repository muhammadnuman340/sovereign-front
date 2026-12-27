class_name BattleFXLayer
extends Node2D
## Self-cleaning tactical battle FX layer: procedural vector crossed-swords / naval splash /
## airburst glyphs + expanding shockwave ring + floating casualty labels.
## Uses explicit lifetime tracking in _process so zero orphaned nodes ever leak.

var _active_fx: Array[Dictionary] = []


class _VectorBattleGlyph extends Node2D:
	var domain: String = "land"
	var captured: bool = false
	var progress: float = 0.0

	func _draw() -> void:
		var accent: Color = Color(0.98, 0.84, 0.42, 1.0) if captured else Color(0.96, 0.36, 0.30, 1.0)
		var ring_col: Color = Color(accent.r, accent.g, accent.b, clampf((1.0 - progress) * 0.85, 0.0, 1.0))
		var ring_r: float = 10.0 + progress * 34.0
		draw_arc(Vector2.ZERO, ring_r, 0.0, TAU, 28, ring_col, 2.8, true)

		if domain == "naval":
			var navy_col: Color = Color(0.36, 0.82, 0.98, 1.0)
			draw_arc(Vector2.ZERO, 6.0 + progress * 20.0, 0.0, TAU, 24, Color(navy_col.r, navy_col.g, navy_col.b, ring_col.a * 0.8), 2.0, true)
			draw_line(Vector2(0, -10), Vector2(0, 9), Color(0.05, 0.07, 0.10, 0.9), 4.5, true)
			draw_line(Vector2(0, -10), Vector2(0, 9), navy_col, 2.4, true)
			draw_line(Vector2(-7, -5), Vector2(7, -5), navy_col, 2.2, true)
			draw_arc(Vector2(0, 2), 7.5, 0.2, PI - 0.2, 14, navy_col, 2.4, true)
		elif domain == "air":
			var air_col: Color = Color(0.98, 0.72, 0.24, 1.0)
			for k: int in range(8):
				var ang: float = float(k) * (TAU / 8.0) + progress * 0.4
				var inner: float = 5.0
				var outer: float = 13.0 if k % 2 == 0 else 9.5
				draw_line(Vector2(cos(ang), sin(ang)) * inner, Vector2(cos(ang), sin(ang)) * outer, air_col, 2.2, true)
			draw_circle(Vector2.ZERO, 4.0, Color(1.0, 0.95, 0.80, 1.0))
		else:
			# Crisp crossed swords with dark backing outline.
			var blade_col: Color = Color(0.96, 0.94, 0.88, 1.0)
			var ink: Color = Color(0.06, 0.05, 0.05, 0.95)
			var s: float = 11.0
			draw_line(Vector2(-s, s), Vector2(s, -s), ink, 5.2, true)
			draw_line(Vector2(-s, -s), Vector2(s, s), ink, 5.2, true)
			draw_line(Vector2(-s, s), Vector2(s, -s), blade_col, 2.6, true)
			draw_line(Vector2(-s, -s), Vector2(s, s), blade_col, 2.6, true)
			# Brass crossguards.
			draw_line(Vector2(-8, 3), Vector2(-3, 8), accent, 2.6, true)
			draw_line(Vector2(8, 3), Vector2(3, 8), accent, 2.6, true)
			draw_circle(Vector2.ZERO, 3.0, accent)


func clear_all() -> void:
	for item: Dictionary in _active_fx:
		var node: Node2D = item.get("node", null) as Node2D
		if node != null and is_instance_valid(node):
			node.queue_free()
	_active_fx.clear()


func spawn_battle_fx(world_pos: Vector2, losses_total: int, captured: bool, domain: String) -> void:
	var marker: Node2D = Node2D.new()
	marker.position = world_pos
	marker.z_index = 20

	var glyph: _VectorBattleGlyph = _VectorBattleGlyph.new()
	glyph.domain = domain
	glyph.captured = captured
	marker.add_child(glyph)

	var text_lbl: Label = Label.new()
	var loss_str: String = "-%.1fK" % (float(losses_total) / 1000.0) if losses_total >= 1000 else "-%d" % losses_total
	if captured and losses_total == 0:
		loss_str = "CAPTURED"
	elif captured:
		loss_str = "%s  CAPTURED" % loss_str
	text_lbl.text = loss_str
	text_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	text_lbl.add_theme_font_size_override("font_size", 13)
	text_lbl.add_theme_color_override("font_color", Color(0.98, 0.85, 0.48, 1.0) if captured else Color(0.98, 0.46, 0.42, 1.0))
	text_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.07, 0.95))
	text_lbl.add_theme_constant_override("outline_size", 3)
	text_lbl.size = Vector2(150.0, 22.0)
	text_lbl.position = Vector2(-75.0, -38.0)
	text_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_child(text_lbl)

	add_child(marker)
	_active_fx.append({
		"node": marker,
		"glyph": glyph,
		"label": text_lbl,
		"age": 0.0,
		"duration": 1.85,
		"base_pos": world_pos,
	})


func _process(delta: float) -> void:
	if _active_fx.is_empty():
		return
	var i: int = _active_fx.size() - 1
	while i >= 0:
		var item: Dictionary = _active_fx[i]
		var age: float = float(item["age"]) + delta
		var dur: float = float(item["duration"])
		var node: Node2D = item["node"] as Node2D
		var glyph: _VectorBattleGlyph = item["glyph"] as _VectorBattleGlyph
		var lbl: Label = item["label"] as Label
		if age >= dur:
			if is_instance_valid(node):
				node.queue_free()
			_active_fx.remove_at(i)
		else:
			item["age"] = age
			var t: float = age / dur
			var scale_val: float = 1.0 + 0.25 * sin(minf(t * 2.5, 1.0) * PI)
			node.scale = Vector2(scale_val, scale_val)
			if is_instance_valid(glyph):
				glyph.progress = t
				glyph.queue_redraw()
			lbl.position.y = -38.0 - t * 30.0
			node.modulate.a = clampf(1.0 - maxf(0.0, (t - 0.55) / 0.45), 0.0, 1.0)
		i -= 1
