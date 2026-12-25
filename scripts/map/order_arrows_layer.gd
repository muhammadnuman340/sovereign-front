class_name OrderArrowsLayer
extends Node2D
## Draws curved quadratic Bezier order arrows for queued moves, attacks,
## naval/amphibious assaults, and air missions, plus pulsing target rings.

const COL_MOVE: Color = Color(0.29, 0.87, 0.50, 0.92)       # Green
const COL_ATTACK: Color = Color(0.94, 0.27, 0.27, 0.94)     # Red
const COL_NAVAL: Color = Color(0.22, 0.74, 0.97, 0.92)      # Cyan
const COL_AIR: Color = Color(0.96, 0.62, 0.04, 0.92)        # Amber
const COL_TARGET_RING: Color = Color(0.95, 0.82, 0.46, 0.9) # Brass

var _world: WorldState = null
var _target_ids: PackedInt32Array = PackedInt32Array()
var _pulse_time: float = 0.0


func set_world(world: WorldState) -> void:
	_world = world
	queue_redraw()


func set_valid_targets(targets: PackedInt32Array) -> void:
	_target_ids = targets
	queue_redraw()


func _process(delta: float) -> void:
	if _target_ids.size() > 0 or (_world != null and not _world.pending_orders.is_empty()):
		_pulse_time += delta
		queue_redraw()


func _draw() -> void:
	if _world == null:
		return

	# Draw pulsing brass rings over valid targets during 1-tap targeting.
	if _target_ids.size() > 0:
		var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 5.0)
		var r: float = 16.0 + pulse * 6.0
		var ring_col: Color = Color(COL_TARGET_RING.r, COL_TARGET_RING.g, COL_TARGET_RING.b, 0.55 + pulse * 0.40)
		for tid: int in _target_ids:
			var tp: ProvinceData = _world.get_province(tid)
			if tp == null:
				continue
			draw_arc(tp.get_center(), r, 0.0, TAU, 28, Color(0.06, 0.08, 0.11, 0.6), 5.0, true)
			draw_arc(tp.get_center(), r, 0.0, TAU, 28, ring_col, 2.8, true)

	# Draw curved Bezier arrows for queued orders.
	for ord: OrderData in _world.pending_orders:
		var src: ProvinceData = _world.get_province(ord.from_province_id)
		var dst: ProvinceData = _world.get_province(ord.to_province_id)
		if src == null or dst == null:
			continue

		var p0: Vector2 = src.get_center()
		var p2: Vector2 = dst.get_center()
		var diff: Vector2 = p2 - p0
		var dist: float = diff.length()
		if dist < 4.0:
			continue

		var color: Color = COL_MOVE
		if ord.order_type == OrderData.TYPE_AIR_MISSION:
			color = COL_AIR
		elif ord.order_type == OrderData.TYPE_MOVE_FLEET or ord.order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT:
			color = COL_NAVAL
		elif dst.controller_id != ord.nation_id:
			color = COL_ATTACK

		var perp: Vector2 = Vector2(-diff.y, diff.x).normalized()
		var bend: float = clampf(dist * 0.18, 14.0, 46.0)
		var p1: Vector2 = (p0 + p2) * 0.5 + perp * bend

		var pts: PackedVector2Array = PackedVector2Array()
		var segs: int = 18
		for i: int in range(segs + 1):
			var t: float = float(i) / float(segs)
			var omt: float = 1.0 - t
			pts.append(omt * omt * p0 + 2.0 * omt * t * p1 + t * t * p2)

		# Dark outline for high contrast over any terrain color.
		draw_polyline(pts, Color(0.05, 0.06, 0.08, 0.78), 6.2, true)
		draw_polyline(pts, color, 3.6, true)

		# Arrowhead at p2 aligned with tangent.
		var dir: Vector2 = (p2 - pts[segs - 1]).normalized()
		var side: Vector2 = Vector2(-dir.y, dir.x)
		var head_len: float = 13.0
		var head_w: float = 7.5
		var tri: PackedVector2Array = PackedVector2Array([
			p2,
			p2 - dir * head_len + side * head_w,
			p2 - dir * head_len - side * head_w,
		])
		draw_colored_polygon(tri, color)
		draw_polyline(tri + PackedVector2Array([tri[0]]), Color(0.05, 0.06, 0.08, 0.85), 1.4, true)
