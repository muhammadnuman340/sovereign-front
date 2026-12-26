class_name BattleFXLayer
extends Node2D
## Self-cleaning tactical battle FX layer: crossed-swords pulse marker + floating casualty labels.
## Uses explicit lifetime tracking in _process so zero orphaned nodes ever leak.

var _active_fx: Array[Dictionary] = []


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

	var swords: Label = Label.new()
	if domain == "naval":
		swords.text = "SEA"
	elif domain == "air":
		swords.text = "AIR"
	else:
		swords.text = "X"
	swords.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	swords.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	swords.add_theme_font_size_override("font_size", 20 if domain == "land" else 13)
	swords.add_theme_color_override("font_color", Color(0.98, 0.82, 0.42, 1.0) if captured else Color(0.96, 0.40, 0.34, 1.0))
	swords.add_theme_color_override("font_outline_color", Color(0.05, 0.05, 0.07, 0.95))
	swords.add_theme_constant_override("outline_size", 4)
	swords.size = Vector2(40.0, 34.0)
	swords.position = Vector2(-20.0, -17.0)
	swords.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_child(swords)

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
	text_lbl.size = Vector2(140.0, 22.0)
	text_lbl.position = Vector2(-70.0, -36.0)
	text_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.add_child(text_lbl)

	add_child(marker)
	_active_fx.append({
		"node": marker,
		"label": text_lbl,
		"age": 0.0,
		"duration": 1.65,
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
		var lbl: Label = item["label"] as Label
		if age >= dur:
			if is_instance_valid(node):
				node.queue_free()
			_active_fx.remove_at(i)
		else:
			item["age"] = age
			var t: float = age / dur
			var scale_val: float = 1.0 + 0.35 * sin(minf(t * 2.5, 1.0) * PI)
			node.scale = Vector2(scale_val, scale_val)
			lbl.position.y = -36.0 - t * 28.0
			node.modulate.a = clampf(1.0 - maxf(0.0, (t - 0.55) / 0.45), 0.0, 1.0)
		i -= 1
