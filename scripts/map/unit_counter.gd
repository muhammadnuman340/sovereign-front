class_name UnitCounter
extends Node2D
## Crisp mobile-readable tactical counter pill for armies, fleets, and air wings.

const COUNTER_W: float = 54.0
const COUNTER_H: float = 24.0

var domain: String = "land" # "land", "naval", "air"
var nation_color: Color = Color(0.65, 0.28, 0.25)
var strength_text: String = "0"
var entrenchment: int = 0
var out_of_supply: bool = false
var is_player_unit: bool = false
var has_order: bool = false
var is_unknown_intel: bool = false

var _label: Label = null


func setup_unknown(p_color: Color) -> void:
	is_unknown_intel = true
	domain = "unknown"
	nation_color = p_color
	strength_text = "?"
	entrenchment = 0
	out_of_supply = false
	is_player_unit = false
	has_order = false

	if _label == null:
		_label = Label.new()
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.add_theme_font_size_override("font_size", 11)
		_label.add_theme_color_override("font_color", Color(0.86, 0.88, 0.92, 0.92))
		_label.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.08, 0.95))
		_label.add_theme_constant_override("outline_size", 2)
		add_child(_label)
	_label.text = "? INTEL"
	_label.size = Vector2(COUNTER_W - 2.0, COUNTER_H - 6.0)
	_label.position = Vector2(-COUNTER_W * 0.5 + 1.0, -COUNTER_H * 0.5 + 5.0)
	queue_redraw()


func setup(
	p_domain: String,
	p_color: Color,
	p_text: String,
	p_entrench: int,
	p_oos: bool,
	p_is_player: bool,
	p_has_order: bool
) -> void:
	is_unknown_intel = false
	domain = p_domain
	nation_color = p_color
	strength_text = p_text
	entrenchment = p_entrench
	out_of_supply = p_oos
	is_player_unit = p_is_player
	has_order = p_has_order

	if _label == null:
		_label = Label.new()
		_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.add_theme_font_size_override("font_size", 10)
		_label.add_theme_color_override("font_color", Color(0.95, 0.91, 0.82, 1.0))
		_label.add_theme_color_override("font_outline_color", Color(0.05, 0.06, 0.08, 0.95))
		_label.add_theme_constant_override("outline_size", 2)
		add_child(_label)

	_label.text = strength_text
	_label.size = Vector2(COUNTER_W - 14.0, COUNTER_H - 6.0)
	_label.position = Vector2(-COUNTER_W * 0.5 + 12.0, -COUNTER_H * 0.5 + 5.0)
	queue_redraw()


func _draw() -> void:
	var half: Vector2 = Vector2(COUNTER_W * 0.5, COUNTER_H * 0.5)
	var bg_rect: Rect2 = Rect2(-half, Vector2(COUNTER_W, COUNTER_H))

	# Drop shadow.
	draw_rect(Rect2(bg_rect.position + Vector2(1.5, 2.0), bg_rect.size), Color(0.0, 0.0, 0.0, 0.45), true)
	# Dark slate body.
	draw_rect(bg_rect, Color(0.086, 0.110, 0.145, 0.94), true)
	# Top nation stripe bar.
	draw_rect(Rect2(-half, Vector2(COUNTER_W, 5.5)), nation_color, true)
	# Outer trim (bright brass for player or queued order, subdued steel otherwise).
	var trim: Color = Color(0.89, 0.77, 0.49, 1.0) if (is_player_unit or has_order) else Color(0.45, 0.49, 0.55, 0.85)
	draw_rect(bg_rect, trim, false, 1.6 if has_order else 1.2)

	# Vector domain emblem (Web-font safe, zero tofu boxes).
	if not is_unknown_intel:
		var ec: Vector2 = Vector2(-half.x + 7.0, 2.5)
		var ecol: Color = Color(0.92, 0.84, 0.62, 0.95)
		if domain == "naval":
			draw_line(ec + Vector2(-3.2, 1.5), ec + Vector2(3.2, 1.5), Color(0.45, 0.82, 0.96, 0.95), 1.6)
			draw_line(ec + Vector2(0.0, -3.5), ec + Vector2(0.0, 2.5), Color(0.45, 0.82, 0.96, 0.95), 1.6)
		elif domain == "air":
			var wing: PackedVector2Array = PackedVector2Array([
				ec + Vector2(0.0, -3.8),
				ec + Vector2(4.0, 2.6),
				ec + Vector2(0.0, 0.8),
				ec + Vector2(-4.0, 2.6),
			])
			draw_colored_polygon(wing, Color(0.96, 0.72, 0.28, 0.95))
		else:
			var tri: PackedVector2Array = PackedVector2Array([
				ec + Vector2(0.0, -3.6),
				ec + Vector2(3.8, 2.8),
				ec + Vector2(-3.8, 2.8),
			])
			draw_colored_polygon(tri, ecol)

	# Entrenchment shield badge (top-left corner).
	if entrenchment > 0 and domain == "land":
		var sx: float = -half.x - 4.0
		var sy: float = -half.y - 3.0
		var shield: PackedVector2Array = PackedVector2Array([
			Vector2(sx, sy),
			Vector2(sx + 11.0, sy),
			Vector2(sx + 11.0, sy + 7.5),
			Vector2(sx + 5.5, sy + 12.5),
			Vector2(sx, sy + 7.5),
		])
		draw_colored_polygon(shield, Color(0.84, 0.69, 0.36, 1.0))
		draw_polyline(shield + PackedVector2Array([shield[0]]), Color(0.10, 0.08, 0.05, 0.95), 1.0, true)

	# Out-of-supply crimson warning dot (top-right corner).
	if out_of_supply:
		var dot_pos: Vector2 = Vector2(half.x + 1.0, -half.y + 1.0)
		draw_circle(dot_pos, 5.8, Color(0.08, 0.04, 0.04, 0.95))
		draw_circle(dot_pos, 4.2, Color(0.95, 0.25, 0.22, 1.0))
