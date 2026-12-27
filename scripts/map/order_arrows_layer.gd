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
	var has_orders: bool = _world != null and (not _world.pending_orders.is_empty())
	if _target_ids.size() > 0 or has_orders:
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

	# Draw curved Bezier arrows with animated marching directional chevrons.
	var phase: float = fmod(_pulse_time * 0.65, 1.0)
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
		draw_polyline(pts, Color(0.05, 0.06, 0.08, 0.80), 6.2, true)
		draw_polyline(pts, Color(color.r, color.g, color.b, 0.72), 3.4, true)

		# Animated bright directional chevrons marching from p0 -> p2.
		var chev_count: int = clampi(int(dist / 38.0), 2, 5)
		var chev_col: Color = Color(1.0, 0.96, 0.84, 0.92)
		for ci: int in range(chev_count):
			var ct: float = fmod(float(ci) / float(chev_count) + phase, 1.0)
			if ct < 0.08 or ct > 0.88:
				continue
			var comt: float = 1.0 - ct
			var cp: Vector2 = comt * comt * p0 + 2.0 * comt * ct * p1 + ct * ct * p2
			var tang: Vector2 = (2.0 * comt * (p1 - p0) + 2.0 * ct * (p2 - p1)).normalized()
			var cside: Vector2 = Vector2(-tang.y, tang.x)
			var c_pts: PackedVector2Array = PackedVector2Array([
				cp - tang * 5.0 + cside * 4.5,
				cp + tang * 2.5,
				cp - tang * 5.0 - cside * 4.5,
			])
			draw_polyline(c_pts, chev_col, 2.0, true)

		# Arrowhead at p2 aligned with tangent.
		var dir: Vector2 = (p2 - pts[segs - 1]).normalized()
		var side: Vector2 = Vector2(-dir.y, dir.x)
		var head_len: float = 14.0
		var head_w: float = 8.0
		var tri: PackedVector2Array = PackedVector2Array([
			p2,
			p2 - dir * head_len + side * head_w,
			p2 - dir * head_len - side * head_w,
		])
		draw_colored_polygon(tri, color)
		draw_polyline(tri + PackedVector2Array([tri[0]]), Color(0.05, 0.06, 0.08, 0.85), 1.4, true)
