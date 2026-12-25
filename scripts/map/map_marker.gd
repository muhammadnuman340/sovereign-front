class_name MapMarker
extends Node2D
## Lightweight programmatic vector marker for nation capitals, VP cities, and LOD nameplates.

var province_id: int = -1
var province_name: String = ""
var is_capital: bool = false
var is_vp: bool = false
var _label: Label = null


func setup(p_id: int, p_name: String, capital: bool, vp: bool) -> void:
	province_id = p_id
	province_name = p_name
	is_capital = capital
	is_vp = vp

	if _label == null:
		_label = Label.new()
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
		_label.add_theme_font_size_override("font_size", 12 if is_capital else 10)
		_label.add_theme_color_override("font_color", Color(0.95, 0.90, 0.77, 1.0) if is_capital else Color(0.88, 0.84, 0.74, 0.95))
		_label.add_theme_color_override("font_outline_color", Color(0.06, 0.08, 0.11, 0.95))
		_label.add_theme_constant_override("outline_size", 3)
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label)

	_label.text = province_name.to_upper() if is_capital else province_name
	_label.custom_minimum_size = Vector2(140.0, 20.0)
	_label.position = Vector2(-70.0, 10.0 if is_capital else 8.0)
	queue_redraw()


func _draw() -> void:
	if is_capital:
		# Outer dark ink shadow ring + brushed brass 5-point star + crimson center.
		draw_circle(Vector2.ZERO, 9.5, Color(0.07, 0.08, 0.10, 0.90))
		var star: PackedVector2Array = _make_star(7.8, 3.4, 5)
		draw_colored_polygon(star, Color(0.91, 0.77, 0.45, 1.0))
		draw_polyline(star + PackedVector2Array([star[0]]), Color(0.18, 0.13, 0.07, 0.95), 1.0, true)
		draw_circle(Vector2.ZERO, 2.2, Color(0.75, 0.20, 0.18, 1.0))
	elif is_vp:
		# Gold-rimmed victory point diamond.
		var pts: PackedVector2Array = PackedVector2Array([
			Vector2(0.0, -5.8),
			Vector2(5.8, 0.0),
			Vector2(0.0, 5.8),
			Vector2(-5.8, 0.0)
		])
		draw_colored_polygon(pts, Color(0.08, 0.10, 0.13, 0.88))
		var inner: PackedVector2Array = PackedVector2Array([
			Vector2(0.0, -4.0),
			Vector2(4.0, 0.0),
			Vector2(0.0, 4.0),
			Vector2(-4.0, 0.0)
		])
		draw_colored_polygon(inner, Color(0.89, 0.75, 0.44, 1.0))
		draw_polyline(inner + PackedVector2Array([inner[0]]), Color(0.16, 0.12, 0.07, 0.9), 1.0, true)
	else:
		# Subtle town dot.
		draw_circle(Vector2.ZERO, 3.2, Color(0.08, 0.10, 0.13, 0.82))
		draw_circle(Vector2.ZERO, 1.8, Color(0.89, 0.83, 0.68, 0.95))


func _make_star(outer_r: float, inner_r: float, points: int) -> PackedVector2Array:
	var verts: PackedVector2Array = PackedVector2Array()
	var total: int = points * 2
	for i: int in range(total):
		var angle: float = -PI * 0.5 + (float(i) * TAU / float(total))
		var r: float = outer_r if (i % 2 == 0) else inner_r
		verts.append(Vector2(cos(angle) * r, sin(angle) * r))
	return verts
