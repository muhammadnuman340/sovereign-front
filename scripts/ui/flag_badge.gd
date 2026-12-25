class_name FlagBadge
extends Control
## Procedural vector nation flag badge framed in brushed brass.

var _pattern: String = "tricolor_v"
var _colors: Array[Color] = [Color(0.28, 0.34, 0.42), Color(0.92, 0.88, 0.78), Color(0.65, 0.25, 0.22)]
var _is_sea: bool = false


func _ready() -> void:
	custom_minimum_size = Vector2(46.0, 30.0)


func set_nation(nation: NationData) -> void:
	_is_sea = false
	if nation == null:
		_pattern = "solid"
		_colors = [Color(0.35, 0.34, 0.30)]
	else:
		_pattern = nation.flag_pattern
		_colors.clear()
		for hex: String in nation.flag_colors:
			_colors.append(Color.html(hex))
		if _colors.is_empty():
			_colors.append(nation.get_color())
	queue_redraw()


func set_sea() -> void:
	_is_sea = true
	queue_redraw()


func _draw() -> void:
	var rect: Rect2 = Rect2(Vector2.ZERO, size)
	var inner: Rect2 = rect.grow(-2.0)

	# Outer brushed brass frame.
	draw_rect(rect, Color(0.77, 0.63, 0.35, 1.0), true)

	if _is_sea:
		draw_rect(inner, Color(0.11, 0.24, 0.34, 1.0), true)
		var mid_y: float = inner.position.y + inner.size.y * 0.5
		var pts_a: PackedVector2Array = PackedVector2Array()
		var pts_b: PackedVector2Array = PackedVector2Array()
		for i: int in range(9):
			var t: float = float(i) / 8.0
			var x: float = inner.position.x + inner.size.x * t
			pts_a.append(Vector2(x, mid_y - 3.5 + sin(t * TAU) * 2.5))
			pts_b.append(Vector2(x, mid_y + 4.0 + sin(t * TAU + 1.1) * 2.5))
		draw_polyline(pts_a, Color(0.55, 0.75, 0.85, 0.9), 1.6, true)
		draw_polyline(pts_b, Color(0.55, 0.75, 0.85, 0.75), 1.6, true)
		return

	var c0: Color = _colors[0]
	var c1: Color = _colors[1] if _colors.size() > 1 else c0.lightened(0.25)
	var c2: Color = _colors[2] if _colors.size() > 2 else c0.darkened(0.25)

	match _pattern:
		"tricolor_v":
			var w: float = inner.size.x / 3.0
			draw_rect(Rect2(inner.position, Vector2(w, inner.size.y)), c0, true)
			draw_rect(Rect2(inner.position + Vector2(w, 0.0), Vector2(w, inner.size.y)), c1, true)
			draw_rect(Rect2(inner.position + Vector2(w * 2.0, 0.0), Vector2(w + 1.0, inner.size.y)), c2, true)
		"tricolor_h":
			var h: float = inner.size.y / 3.0
			draw_rect(Rect2(inner.position, Vector2(inner.size.x, h)), c0, true)
			draw_rect(Rect2(inner.position + Vector2(0.0, h), Vector2(inner.size.x, h)), c1, true)
			draw_rect(Rect2(inner.position + Vector2(0.0, h * 2.0), Vector2(inner.size.x, h + 1.0)), c2, true)
		"nordic_cross":
			draw_rect(inner, c0, true)
			var cx: float = inner.position.x + inner.size.x * 0.34
			var cy: float = inner.position.y + inner.size.y * 0.5
			draw_rect(Rect2(Vector2(cx - 3.5, inner.position.y), Vector2(7.0, inner.size.y)), c1, true)
			draw_rect(Rect2(Vector2(inner.position.x, cy - 3.5), Vector2(inner.size.x, 7.0)), c1, true)
			draw_rect(Rect2(Vector2(cx - 1.5, inner.position.y), Vector2(3.0, inner.size.y)), c2, true)
			draw_rect(Rect2(Vector2(inner.position.x, cy - 1.5), Vector2(inner.size.x, 3.0)), c2, true)
		"saltire":
			draw_rect(inner, c0, true)
			draw_line(inner.position, inner.end, c1, 5.5, true)
			draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), c1, 5.5, true)
			draw_line(inner.position, inner.end, c2, 2.2, true)
			draw_line(Vector2(inner.end.x, inner.position.y), Vector2(inner.position.x, inner.end.y), c2, 2.2, true)
		"canton":
			draw_rect(inner, c1, true)
			draw_rect(Rect2(inner.position, inner.size * Vector2(0.46, 0.54)), c0, true)
			draw_circle(inner.position + inner.size * Vector2(0.23, 0.27), 3.4, c2)
		"bicolor_star":
			draw_rect(Rect2(inner.position, Vector2(inner.size.x, inner.size.y * 0.5)), c0, true)
			draw_rect(Rect2(inner.position + Vector2(0.0, inner.size.y * 0.5), Vector2(inner.size.x, inner.size.y * 0.5)), c1, true)
			var star_c: Vector2 = inner.position + inner.size * 0.5
			draw_circle(star_c, 5.0, c2)
			draw_circle(star_c, 2.2, c0)
		_:
			draw_rect(inner, c0, true)

	# Subtle crisp inner dark bevel line.
	draw_rect(inner, Color(0.06, 0.08, 0.11, 0.45), false, 1.0)
