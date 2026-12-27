class_name WorldMap
extends Node2D
## Pro mobile map camera, gesture controller, GPU palette sync, O(1) picking,
## dynamic LOD labels, unit counters, order arrows, 1-tap targeting, and battle FX.

signal editor_province_painted(province_id: int)
signal editor_province_tapped(province_id: int)

const TAP_DRAG_THRESHOLD_PX: float = 12.0
const DOUBLE_TAP_WINDOW_MS: int = 350
const DOUBLE_TAP_DIST_PX: float = 36.0
const MIN_ZOOM_FLOOR: float = 0.45
const MAX_ZOOM: float = 4.2
const ZOOM_STEP_WHEEL: float = 1.15
const INERTIA_DECAY: float = 7.5
const FOCUS_LERP_SPEED: float = 8.5

@export var attract_mode: bool = false
@export var editor_mode: bool = false
var editor_paint_enabled: bool = false
var _editor_last_painted_id: int = -1
var _mouse_pan_button_down: bool = false

@onready var _map_sprite: Sprite2D = $MapSprite
@onready var _camera: Camera2D = $MapCamera
@onready var _order_arrows: OrderArrowsLayer = $OrderArrowsLayer
@onready var _nation_labels_layer: Node2D = $LabelsLayer/NationLabels
@onready var _province_markers_layer: Node2D = $LabelsLayer/ProvinceMarkers
@onready var _units_layer: Node2D = $UnitsLayer
@onready var _battle_fx: BattleFXLayer = $BattleFXLayer

var _world: WorldState = null
var _id_image: Image = null
var _palette_image: Image = null
var _palette_texture: ImageTexture = null
var _shader_mat: ShaderMaterial = null

var _map_size: Vector2 = Vector2(2048.0, 1024.0)
var _min_zoom: float = 0.625
var _elapsed_time: float = 0.0
var _selected_province_id: int = -1
var _hovered_province_id: int = -1
var _map_mode: String = PaletteEncoder.MODE_POLITICAL

# Order targeting state.
var _targeting_active: bool = false
var _targeting_unit_id: String = ""
var _targeting_order_type: String = ""
var _targeting_mission: String = ""
var _targeting_valid_ids: PackedInt32Array = PackedInt32Array()
var _highlighted_ids: Dictionary = {}

# Inertia, smooth focus & micro camera shake state.
var _pan_velocity: Vector2 = Vector2.ZERO
var _focus_active: bool = false
var _focus_target_pos: Vector2 = Vector2.ZERO
var _focus_target_zoom: float = 1.0
var _last_reported_zoom: float = -1.0
var _shake_time: float = 0.0
var _shake_strength: float = 0.0

# Pointer & multi-touch gesture state.
var _mouse_down: bool = false
var _mouse_start_pos: Vector2 = Vector2.ZERO
var _mouse_last_pos: Vector2 = Vector2.ZERO
var _mouse_dragged: bool = false

var _active_touches: Dictionary = {}
var _single_touch_index: int = -1
var _single_touch_start_pos: Vector2 = Vector2.ZERO
var _single_touch_last_pos: Vector2 = Vector2.ZERO
var _single_touch_dragged: bool = false
var _pinch_active: bool = false
var _pinch_prev_dist: float = 0.0
var _pinch_prev_mid: Vector2 = Vector2.ZERO

# Double-tap tracking.
var _last_tap_ms: int = -10000
var _last_tap_pos: Vector2 = Vector2.ZERO
var _last_tap_prov: int = -1

# Pooled LOD nodes.
var _nation_label_items: Array[Dictionary] = []
var _province_marker_items: Array[Dictionary] = []
var _unit_counter_nodes: Array[UnitCounter] = []


func _ready() -> void:
	_shader_mat = _map_sprite.material as ShaderMaterial
	if (not attract_mode) and (not editor_mode):
		EventBus.province_selected.connect(_on_province_selected)
		EventBus.map_palette_dirty.connect(refresh_palette)
		EventBus.focus_province_requested.connect(focus_province)
		EventBus.reset_camera_requested.connect(reset_camera)
		EventBus.order_targeting_started.connect(_on_order_targeting_started)
		EventBus.order_targeting_cancelled.connect(_on_order_targeting_cancelled)
		EventBus.orders_changed.connect(_on_orders_changed)
		EventBus.units_changed.connect(rebuild_unit_counters)
		EventBus.turn_resolved.connect(_on_turn_resolved)
		EventBus.map_mode_changed.connect(_on_map_mode_changed)
		EventBus.fog_of_war_toggled.connect(_on_fog_of_war_toggled)
	get_viewport().size_changed.connect(_on_viewport_resized)


func _on_map_mode_changed(mode: String) -> void:
	_map_mode = mode
	refresh_palette()


func _on_fog_of_war_toggled(enabled: bool) -> void:
	if _world == null:
		return
	_world.fog_of_war_enabled = enabled
	FogEngine.compute_visibility(_world, _world.player_nation_id)
	refresh_palette()
	rebuild_unit_counters()


func load_world(world: WorldState, active_mods: PackedStringArray = PackedStringArray()) -> bool:
	_world = world
	if _world == null:
		return false

	var id_path: String = DataLoader.resolve_asset_path("provinces_id.png", _world.scenario_id, active_mods)
	var relief_path: String = DataLoader.resolve_asset_path("relief_map.png", _world.scenario_id, active_mods)

	_id_image = _load_png_raw(id_path)
	var relief_image: Image = _load_png_raw(relief_path)
	if _id_image == null or relief_image == null:
		push_error("WorldMap: Failed to load raw PNG textures (%s, %s)." % [id_path, relief_path])
		return false

	_map_size = Vector2(float(_id_image.get_width()), float(_id_image.get_height()))
	var id_tex: ImageTexture = ImageTexture.create_from_image(_id_image)
	relief_image.generate_mipmaps()
	var relief_tex: ImageTexture = ImageTexture.create_from_image(relief_image)

	FogEngine.compute_visibility(_world, _world.player_nation_id)
	var pal_bytes: PackedByteArray = PaletteEncoder.encode_palette(_world, _map_mode, _world.player_nation_id, _highlighted_ids)
	_palette_image = Image.create_from_data(
		PaletteEncoder.PALETTE_WIDTH,
		PaletteEncoder.PALETTE_HEIGHT,
		false,
		Image.FORMAT_RGBA8,
		pal_bytes
	)
	_palette_texture = ImageTexture.create_from_image(_palette_image)

	_map_sprite.centered = false
	_map_sprite.position = Vector2.ZERO
	_map_sprite.texture = id_tex

	if _shader_mat != null:
		_shader_mat.set_shader_parameter("provinces_id_tex", id_tex)
		_shader_mat.set_shader_parameter("relief_tex", relief_tex)
		_shader_mat.set_shader_parameter("owner_palette_tex", _palette_texture)
		_shader_mat.set_shader_parameter("selected_province_id", _selected_province_id)
		_shader_mat.set_shader_parameter("hovered_province_id", _hovered_province_id)
		_shader_mat.set_shader_parameter("time", 0.0)
		_shader_mat.set_shader_parameter("zoom_level", _camera.zoom.x)

	_order_arrows.set_world(_world)
	_build_lod_labels()
	rebuild_unit_counters()
	_recompute_min_zoom()
	reset_camera()
	_update_lod_visuals(_camera.zoom.x)
	return true


func refresh_palette() -> void:
	if _world == null or _palette_image == null or _palette_texture == null:
		return
	var pal_bytes: PackedByteArray = PaletteEncoder.encode_palette(_world, _map_mode, _world.player_nation_id, _highlighted_ids)
	_palette_image.set_data(
		PaletteEncoder.PALETTE_WIDTH,
		PaletteEncoder.PALETTE_HEIGHT,
		false,
		Image.FORMAT_RGBA8,
		pal_bytes
	)
	_palette_texture.update(_palette_image)


func rebuild_labels() -> void:
	if _world == null:
		return
	_build_lod_labels()
	_update_lod_visuals(_camera.zoom.x)


func _get_pooled_counter(idx: int) -> UnitCounter:
	while _unit_counter_nodes.size() <= idx:
		var c: UnitCounter = UnitCounter.new()
		_units_layer.add_child(c)
		_unit_counter_nodes.append(c)
	var counter: UnitCounter = _unit_counter_nodes[idx]
	counter.visible = true
	return counter


func rebuild_unit_counters() -> void:
	if _world == null or attract_mode or editor_mode:
		for c_hide: UnitCounter in _unit_counter_nodes:
			if is_instance_valid(c_hide):
				c_hide.visible = false
		return

	var inv_scale: float = clampf(1.0 / maxf(_camera.zoom.x * 0.85, 0.68), 0.38, 1.12)
	var pool_idx: int = 0

	# Land armies (respect Fog of War).
	for key: Variant in _world.armies.keys():
		var army: ArmyData = _world.armies[key] as ArmyData
		if army == null or army.get_total_strength() <= 0:
			continue
		var prov: ProvinceData = _world.get_province(army.province_id)
		var nat: NationData = _world.get_nation(army.nation_id)
		if prov == null or nat == null:
			continue
		var is_mine: bool = army.nation_id == _world.player_nation_id
		var visible_here: bool = is_mine or FogEngine.is_province_visible(_world, army.province_id)
		var near_here: bool = (not visible_here) and FogEngine.is_province_near_visible(_world, army.province_id)
		if (not visible_here) and (not near_here):
			continue
		var counter: UnitCounter = _get_pooled_counter(pool_idx)
		pool_idx += 1
		counter.position = prov.get_center() + Vector2(0.0, -8.0)
		counter.scale = Vector2(inv_scale, inv_scale)
		if visible_here:
			counter.setup(
				"land",
				nat.get_color(),
				army.format_strength(),
				army.entrenchment,
				army.out_of_supply,
				is_mine,
				_world.get_order_for_unit(army.id) != null
			)
		else:
			counter.setup_unknown(nat.get_color())

	# Naval fleets (respect Fog of War).
	for key: Variant in _world.fleets.keys():
		var fleet: FleetData = _world.fleets[key] as FleetData
		if fleet == null or fleet.ships <= 0:
			continue
		var sea: ProvinceData = _world.get_province(fleet.sea_zone_id)
		var nat: NationData = _world.get_nation(fleet.nation_id)
		if sea == null or nat == null:
			continue
		var is_mine_f: bool = fleet.nation_id == _world.player_nation_id
		if (not is_mine_f) and (not FogEngine.is_province_visible(_world, fleet.sea_zone_id)):
			continue
		var counter: UnitCounter = _get_pooled_counter(pool_idx)
		pool_idx += 1
		counter.position = sea.get_center()
		counter.scale = Vector2(inv_scale, inv_scale)
		counter.setup(
			"naval",
			nat.get_color(),
			"%d %s" % [fleet.ships, _world.get_unit_short_label("fleet", "SHP")],
			0,
			fleet.out_of_supply,
			is_mine_f,
			_world.get_order_for_unit(fleet.id) != null
		)

	# Air wings (respect Fog of War).
	for key: Variant in _world.air_wings.keys():
		var wing: AirWingData = _world.air_wings[key] as AirWingData
		if wing == null or wing.aircraft <= 0:
			continue
		var prov: ProvinceData = _world.get_province(wing.base_province_id)
		var nat: NationData = _world.get_nation(wing.nation_id)
		if prov == null or nat == null:
			continue
		var is_mine_a: bool = wing.nation_id == _world.player_nation_id
		if (not is_mine_a) and (not FogEngine.is_province_visible(_world, wing.base_province_id)):
			continue
		var counter: UnitCounter = _get_pooled_counter(pool_idx)
		pool_idx += 1
		counter.position = prov.get_center() + Vector2(0.0, 18.0)
		counter.scale = Vector2(inv_scale * 0.90, inv_scale * 0.90)
		counter.setup(
			"air",
			nat.get_color(),
			"%d %s" % [wing.aircraft, _world.get_unit_short_label("air_wing", "AIR")],
			0,
			false,
			wing.nation_id == _world.player_nation_id,
			_world.get_order_for_unit(wing.id) != null
		)

	for i: int in range(pool_idx, _unit_counter_nodes.size()):
		if is_instance_valid(_unit_counter_nodes[i]):
			_unit_counter_nodes[i].visible = false


func trigger_capture_shake(duration: float = 0.28, strength: float = 6.0) -> void:
	_shake_time = maxf(_shake_time, duration)
	_shake_strength = maxf(_shake_strength, strength)


func get_province_id_at_world_pos(world_pos: Vector2) -> int:
	if _id_image == null:
		return 0
	var px: int = int(floor(world_pos.x))
	var py: int = int(floor(world_pos.y))
	if px < 0 or py < 0 or px >= _id_image.get_width() or py >= _id_image.get_height():
		return 0
	var c: Color = _id_image.get_pixel(px, py)
	var r: int = int(round(c.r * 255.0))
	var g: int = int(round(c.g * 255.0))
	return r + (g * 256)


func focus_province(province_id: int) -> void:
	if _world == null:
		return
	var prov: ProvinceData = _world.get_province(province_id)
	if prov == null:
		return
	_pan_velocity = Vector2.ZERO
	_focus_active = true
	_focus_target_pos = prov.get_center()
	_focus_target_zoom = clampf(maxf(_camera.zoom.x, 1.85 if not prov.is_sea else 1.35), _min_zoom, MAX_ZOOM)


func reset_camera() -> void:
	_recompute_min_zoom()
	_pan_velocity = Vector2.ZERO
	_focus_active = false
	_camera.zoom = Vector2(_min_zoom, _min_zoom)
	_camera.position = _map_size * 0.5
	_camera.offset = Vector2.ZERO
	_clamp_camera()
	_notify_zoom_if_changed()


func _process(delta: float) -> void:
	_elapsed_time += delta

	if attract_mode:
		var target_z: float = clampf(maxf(_min_zoom * 1.18, 0.85), _min_zoom, 1.35)
		_camera.zoom = Vector2(target_z, target_z)
		var vp_size: Vector2 = get_viewport_rect().size
		var half_view: Vector2 = (vp_size * 0.5) / target_z
		var max_ox: float = maxf(0.0, (_map_size.x * 0.5) - half_view.x - 20.0)
		var max_oy: float = maxf(0.0, (_map_size.y * 0.5) - half_view.y - 20.0)
		_camera.position = Vector2(
			_map_size.x * 0.5 + sin(_elapsed_time * 0.14) * max_ox,
			_map_size.y * 0.5 + sin(_elapsed_time * 0.09 + 0.8) * max_oy
		)
		_clamp_camera()
		_notify_zoom_if_changed()
		if _shader_mat != null:
			_shader_mat.set_shader_parameter("time", _elapsed_time)
			_shader_mat.set_shader_parameter("zoom_level", _camera.zoom.x)
		return

	if _focus_active:
		var t: float = 1.0 - exp(-FOCUS_LERP_SPEED * delta)
		var next_z: float = lerpf(_camera.zoom.x, _focus_target_zoom, t)
		_camera.zoom = Vector2(next_z, next_z)
		_camera.position = _camera.position.lerp(_focus_target_pos, t)
		_clamp_camera()
		if _camera.position.distance_to(_focus_target_pos) < 0.75 and absf(next_z - _focus_target_zoom) < 0.01:
			_camera.position = _focus_target_pos
			_camera.zoom = Vector2(_focus_target_zoom, _focus_target_zoom)
			_clamp_camera()
			_focus_active = false
	elif (not _mouse_down) and (not _mouse_pan_button_down) and (not _pinch_active) and _active_touches.is_empty():
		var kb_dir: Vector2 = Vector2.ZERO
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			kb_dir.x -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			kb_dir.x += 1.0
		if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP):
			kb_dir.y -= 1.0
		if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN):
			kb_dir.y += 1.0
		if kb_dir != Vector2.ZERO:
			var kb_speed: float = 540.0 / maxf(_camera.zoom.x, 0.55)
			_camera.position += kb_dir.normalized() * kb_speed * delta
			_pan_velocity = Vector2.ZERO
			_clamp_camera()
		elif _pan_velocity.length_squared() > 4.0:
			_camera.position += _pan_velocity * delta
			_pan_velocity *= exp(-INERTIA_DECAY * delta)
			_clamp_camera()
		else:
			_pan_velocity = Vector2.ZERO

	# Micro camera shake decay.
	if _shake_time > 0.0:
		_shake_time = maxf(0.0, _shake_time - delta)
		var amt: float = _shake_strength * (_shake_time / 0.28)
		_camera.offset = Vector2(
			sin(_elapsed_time * 68.0) * amt,
			cos(_elapsed_time * 54.0) * amt
		)
		if _shake_time == 0.0:
			_camera.offset = Vector2.ZERO
			_shake_strength = 0.0

	_notify_zoom_if_changed()

	if _shader_mat != null:
		_shader_mat.set_shader_parameter("time", _elapsed_time)
		_shader_mat.set_shader_parameter("zoom_level", _camera.zoom.x)


func _unhandled_input(event: InputEvent) -> void:
	if attract_mode:
		return
	if event is InputEventScreenTouch:
		_handle_screen_touch(event as InputEventScreenTouch)
	elif event is InputEventScreenDrag:
		_handle_screen_drag(event as InputEventScreenDrag)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)


func _handle_screen_touch(ev: InputEventScreenTouch) -> void:
	if ev.pressed:
		_active_touches[ev.index] = ev.position
		_focus_active = false
		_pan_velocity = Vector2.ZERO

		if _active_touches.size() == 1:
			_single_touch_index = ev.index
			_single_touch_start_pos = ev.position
			_single_touch_last_pos = ev.position
			_single_touch_dragged = false
			_pinch_active = false
			if editor_mode and editor_paint_enabled:
				_editor_last_painted_id = -1
				_try_editor_paint_at(ev.position)
		elif _active_touches.size() >= 2:
			_single_touch_dragged = true
			_begin_pinch()
	else:
		var was_single_tap: bool = (not _pinch_active) and ev.index == _single_touch_index and (not _single_touch_dragged)
		_active_touches.erase(ev.index)
		if _active_touches.size() < 2:
			_pinch_active = false
		if _active_touches.size() == 1:
			for rem_idx: Variant in _active_touches.keys():
				_single_touch_index = int(rem_idx)
				_single_touch_last_pos = _active_touches[rem_idx] as Vector2
				_single_touch_dragged = true
				break
		if editor_mode and editor_paint_enabled:
			_editor_last_painted_id = -1
			return
		if was_single_tap:
			_process_tap(ev.position)


func _handle_screen_drag(ev: InputEventScreenDrag) -> void:
	if not _active_touches.has(ev.index):
		return
	_active_touches[ev.index] = ev.position
	_focus_active = false

	if _active_touches.size() >= 2:
		if not _pinch_active:
			_begin_pinch()
		_update_pinch()
		return

	if ev.index == _single_touch_index:
		if editor_mode and editor_paint_enabled:
			_try_editor_paint_at(ev.position)
			_single_touch_last_pos = ev.position
			return
		var dist: float = ev.position.distance_to(_single_touch_start_pos)
		if dist >= TAP_DRAG_THRESHOLD_PX:
			_single_touch_dragged = true
		if _single_touch_dragged:
			var delta_screen: Vector2 = ev.position - _single_touch_last_pos
			var delta_world: Vector2 = -delta_screen / _camera.zoom.x
			_camera.position += delta_world
			var inst_vel: Vector2 = delta_world / maxf(get_process_delta_time(), 0.016)
			_pan_velocity = _pan_velocity.lerp(inst_vel.limit_length(2200.0), 0.45)
			_clamp_camera()
		_single_touch_last_pos = ev.position


func _begin_pinch() -> void:
	var keys: Array = _active_touches.keys()
	if keys.size() < 2:
		return
	var p1: Vector2 = _active_touches[keys[0]] as Vector2
	var p2: Vector2 = _active_touches[keys[1]] as Vector2
	_pinch_prev_dist = maxf(p1.distance_to(p2), 1.0)
	_pinch_prev_mid = (p1 + p2) * 0.5
	_pinch_active = true
	_pan_velocity = Vector2.ZERO


func _update_pinch() -> void:
	var keys: Array = _active_touches.keys()
	if keys.size() < 2:
		return
	var p1: Vector2 = _active_touches[keys[0]] as Vector2
	var p2: Vector2 = _active_touches[keys[1]] as Vector2
	var curr_dist: float = maxf(p1.distance_to(p2), 1.0)
	var curr_mid: Vector2 = (p1 + p2) * 0.5

	var world_anchor: Vector2 = _screen_to_world(_pinch_prev_mid)
	var scale_factor: float = curr_dist / _pinch_prev_dist
	var new_zoom: float = clampf(_camera.zoom.x * scale_factor, _min_zoom, MAX_ZOOM)
	_camera.zoom = Vector2(new_zoom, new_zoom)

	var vp_half: Vector2 = get_viewport_rect().size * 0.5
	_camera.position = world_anchor - (curr_mid - vp_half) / new_zoom
	_clamp_camera()

	_pinch_prev_dist = curr_dist
	_pinch_prev_mid = curr_mid


func _handle_mouse_button(ev: InputEventMouseButton) -> void:
	if ev.button_index == MOUSE_BUTTON_WHEEL_UP and ev.pressed:
		_zoom_at_screen_pos(_camera.zoom.x * ZOOM_STEP_WHEEL, ev.position)
	elif ev.button_index == MOUSE_BUTTON_WHEEL_DOWN and ev.pressed:
		_zoom_at_screen_pos(_camera.zoom.x / ZOOM_STEP_WHEEL, ev.position)
	elif ev.button_index == MOUSE_BUTTON_MIDDLE or (ev.button_index == MOUSE_BUTTON_RIGHT and editor_mode):
		_mouse_pan_button_down = ev.pressed
		_mouse_last_pos = ev.position
		_focus_active = false
		_pan_velocity = Vector2.ZERO
	elif ev.button_index == MOUSE_BUTTON_LEFT:
		if ev.pressed:
			_mouse_down = true
			_mouse_dragged = false
			_mouse_start_pos = ev.position
			_mouse_last_pos = ev.position
			_focus_active = false
			_pan_velocity = Vector2.ZERO
			if editor_mode and editor_paint_enabled:
				_editor_last_painted_id = -1
				_try_editor_paint_at(ev.position)
		else:
			if _mouse_down and (not _mouse_dragged) and (not (editor_mode and editor_paint_enabled)):
				_process_tap(ev.position)
			_mouse_down = false
			_editor_last_painted_id = -1
	elif ev.button_index == MOUSE_BUTTON_RIGHT and ev.pressed and _targeting_active:
		EventBus.order_targeting_cancelled.emit()


func _handle_mouse_motion(ev: InputEventMouseMotion) -> void:
	if _mouse_pan_button_down:
		var delta_pan: Vector2 = ev.position - _mouse_last_pos
		_camera.position += -delta_pan / _camera.zoom.x
		_clamp_camera()
		_mouse_last_pos = ev.position
		return
	if _mouse_down:
		if editor_mode and editor_paint_enabled:
			_try_editor_paint_at(ev.position)
			_mouse_last_pos = ev.position
			return
		if ev.position.distance_to(_mouse_start_pos) >= TAP_DRAG_THRESHOLD_PX:
			_mouse_dragged = true
		if _mouse_dragged:
			var delta_screen: Vector2 = ev.position - _mouse_last_pos
			var delta_world: Vector2 = -delta_screen / _camera.zoom.x
			_camera.position += delta_world
			var inst_vel: Vector2 = delta_world / maxf(get_process_delta_time(), 0.016)
			_pan_velocity = _pan_velocity.lerp(inst_vel.limit_length(2200.0), 0.45)
			_clamp_camera()
		_mouse_last_pos = ev.position
	else:
		var w_pos: Vector2 = _screen_to_world(ev.position)
		var h_id: int = get_province_id_at_world_pos(w_pos)
		if h_id != _hovered_province_id:
			_hovered_province_id = h_id
			if _shader_mat != null:
				_shader_mat.set_shader_parameter("hovered_province_id", _hovered_province_id)
			if not editor_mode:
				EventBus.province_hovered.emit(_hovered_province_id)
				if _targeting_active and _world != null and (_targeting_order_type == OrderData.TYPE_MOVE_ARMY or _targeting_order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT):
					if _hovered_province_id > 0 and _targeting_valid_ids.has(_hovered_province_id) and _world.armies.has(_targeting_unit_id):
						var arm: ArmyData = _world.armies[_targeting_unit_id] as ArmyData
						var tp: ProvinceData = _world.get_province(_hovered_province_id)
						var is_amph: bool = _targeting_order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT
						var prev: Dictionary = CombatResolver.preview_attack(_world, arm, tp, is_amph)
						prev["province_name"] = tp.name if tp != null else ""
						EventBus.attack_preview_updated.emit(prev)
					else:
						EventBus.attack_preview_updated.emit({"valid": false})


func _try_editor_paint_at(screen_pos: Vector2) -> void:
	var w_pos: Vector2 = _screen_to_world(screen_pos)
	var p_id: int = get_province_id_at_world_pos(w_pos)
	if p_id > 0 and p_id != _editor_last_painted_id:
		_editor_last_painted_id = p_id
		editor_province_painted.emit(p_id)


func _zoom_at_screen_pos(target_zoom: float, screen_pos: Vector2) -> void:
	_focus_active = false
	var world_anchor: Vector2 = _screen_to_world(screen_pos)
	var new_zoom: float = clampf(target_zoom, _min_zoom, MAX_ZOOM)
	_camera.zoom = Vector2(new_zoom, new_zoom)
	var vp_half: Vector2 = get_viewport_rect().size * 0.5
	_camera.position = world_anchor - (screen_pos - vp_half) / new_zoom
	_clamp_camera()


func _process_tap(screen_pos: Vector2) -> void:
	var world_pos: Vector2 = _screen_to_world(screen_pos)
	var p_id: int = get_province_id_at_world_pos(world_pos)

	if editor_mode:
		if p_id > 0:
			editor_province_tapped.emit(p_id)
		return

	if _targeting_active:
		if p_id > 0 and _targeting_valid_ids.has(p_id):
			var uid: String = _targeting_unit_id
			var otype: String = _targeting_order_type
			var miss: String = _targeting_mission
			_clear_targeting()
			EventBus.order_target_chosen.emit(uid, otype, p_id, miss)
		else:
			EventBus.order_targeting_cancelled.emit()
		return

	var now_ms: int = Time.get_ticks_msec()
	var is_double: bool = (
		p_id > 0
		and p_id == _last_tap_prov
		and (now_ms - _last_tap_ms) <= DOUBLE_TAP_WINDOW_MS
		and screen_pos.distance_to(_last_tap_pos) <= DOUBLE_TAP_DIST_PX
	)

	_last_tap_ms = now_ms
	_last_tap_pos = screen_pos
	_last_tap_prov = p_id

	if p_id <= 0:
		EventBus.province_selected.emit(-1)
		return

	EventBus.province_selected.emit(p_id)
	if is_double:
		EventBus.province_double_tapped.emit(p_id)
		focus_province(p_id)


func _on_province_selected(province_id: int) -> void:
	_selected_province_id = province_id
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("selected_province_id", _selected_province_id)


func _on_order_targeting_started(unit_id: String, order_type: String, valid_targets: PackedInt32Array, mission: String) -> void:
	_targeting_active = true
	_targeting_unit_id = unit_id
	_targeting_order_type = order_type
	_targeting_mission = mission
	_targeting_valid_ids = valid_targets
	_highlighted_ids.clear()
	for tid: int in valid_targets:
		_highlighted_ids[tid] = true
	_order_arrows.set_valid_targets(valid_targets)
	refresh_palette()


func _on_order_targeting_cancelled() -> void:
	_clear_targeting()


func _clear_targeting() -> void:
	_targeting_active = false
	_targeting_unit_id = ""
	_targeting_order_type = ""
	_targeting_mission = ""
	_targeting_valid_ids = PackedInt32Array()
	_highlighted_ids.clear()
	_order_arrows.set_valid_targets(PackedInt32Array())
	refresh_palette()


func reset_interaction_state() -> void:
	_selected_province_id = -1
	_hovered_province_id = -1
	_pan_velocity = Vector2.ZERO
	_focus_active = false
	_map_mode = PaletteEncoder.MODE_POLITICAL
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("selected_province_id", -1)
		_shader_mat.set_shader_parameter("hovered_province_id", -1)
	if _battle_fx != null:
		_battle_fx.clear_all()
	_clear_targeting()


func _on_orders_changed() -> void:
	_order_arrows.queue_redraw()
	rebuild_unit_counters()


func _on_turn_resolved(_turn_number: int, battle_reports: Array) -> void:
	var any_captured: bool = false
	for rep_v: Variant in battle_reports:
		if not (rep_v is Dictionary):
			continue
		var rep: Dictionary = rep_v as Dictionary
		var p_id: int = int(rep.get("province_id", -1))
		var prov: ProvinceData = _world.get_province(p_id) if _world != null else null
		if prov == null:
			continue
		var total_loss: int = int(rep.get("attacker_losses", 0)) + int(rep.get("defender_losses", 0))
		var captured: bool = bool(rep.get("captured", false))
		var domain: String = String(rep.get("domain", "land"))
		if captured:
			any_captured = true
		_battle_fx.spawn_battle_fx(prov.get_center(), total_loss, captured, domain)

	if any_captured:
		trigger_capture_shake(0.32, 6.5)

	refresh_palette()
	rebuild_unit_counters()
	_order_arrows.queue_redraw()


func _screen_to_world(screen_pos: Vector2) -> Vector2:
	var vp_half: Vector2 = get_viewport_rect().size * 0.5
	return _camera.position + (screen_pos - vp_half) / _camera.zoom.x


func _recompute_min_zoom() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		_min_zoom = 0.625
		return
	var fit_x: float = vp_size.x / _map_size.x
	var fit_y: float = vp_size.y / _map_size.y
	_min_zoom = maxf(MIN_ZOOM_FLOOR, maxf(fit_x, fit_y))


func _clamp_camera() -> void:
	var vp_size: Vector2 = get_viewport_rect().size
	var half_view: Vector2 = (vp_size * 0.5) / _camera.zoom.x
	var min_x: float = half_view.x
	var max_x: float = _map_size.x - half_view.x
	var min_y: float = half_view.y
	var max_y: float = _map_size.y - half_view.y

	if min_x > max_x:
		_camera.position.x = _map_size.x * 0.5
	else:
		_camera.position.x = clampf(_camera.position.x, min_x, max_x)

	if min_y > max_y:
		_camera.position.y = _map_size.y * 0.5
	else:
		_camera.position.y = clampf(_camera.position.y, min_y, max_y)


func _on_viewport_resized() -> void:
	_recompute_min_zoom()
	if _camera.zoom.x < _min_zoom:
		_camera.zoom = Vector2(_min_zoom, _min_zoom)
	_clamp_camera()


func _notify_zoom_if_changed() -> void:
	var z: float = _camera.zoom.x
	if absf(z - _last_reported_zoom) > 0.005:
		_last_reported_zoom = z
		_update_lod_visuals(z)
		EventBus.camera_zoom_changed.emit(z)


func _build_lod_labels() -> void:
	for child: Node in _nation_labels_layer.get_children():
		child.queue_free()
	for child: Node in _province_markers_layer.get_children():
		child.queue_free()
	_nation_label_items.clear()
	_province_marker_items.clear()

	var capital_set: Dictionary = {}
	for nat_id: String in _world.ordered_nation_ids:
		var nat: NationData = _world.get_nation(nat_id)
		if nat == null:
			continue
		capital_set[nat.capital_id] = true

		var center: Vector2 = _world.get_nation_visual_center(nat_id)
		var span: float = _world.get_nation_visual_span(nat_id)
		var lbl: Label = Label.new()
		lbl.text = nat.name.to_upper()
		lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var font_px: int = clampi(int(round(span * 0.088)), 16, 36)
		lbl.add_theme_font_size_override("font_size", font_px)
		lbl.add_theme_color_override("font_color", Color(0.96, 0.92, 0.82, 0.92))
		lbl.add_theme_color_override("font_outline_color", Color(0.06, 0.07, 0.09, 0.88))
		lbl.add_theme_constant_override("outline_size", 5)
		lbl.custom_minimum_size = Vector2(360.0, 56.0)
		lbl.size = Vector2(360.0, 56.0)
		lbl.position = center - Vector2(180.0, 28.0)
		_nation_labels_layer.add_child(lbl)
		_nation_label_items.append({"node": lbl, "base_alpha": 0.90})

	for p_id: int in _world.ordered_province_ids:
		var prov: ProvinceData = _world.get_province(p_id)
		if prov == null or prov.is_sea:
			continue
		var is_cap: bool = capital_set.has(p_id)
		var marker: MapMarker = MapMarker.new()
		marker.position = prov.get_center()
		marker.setup(p_id, prov.name, is_cap, prov.is_vp)
		_province_markers_layer.add_child(marker)
		_province_marker_items.append({
			"node": marker,
			"is_capital": is_cap,
			"is_vp": prov.is_vp
		})


func _update_lod_visuals(zoom_val: float) -> void:
	var nation_alpha: float = clampf(1.0 - (zoom_val - 1.35) / 0.70, 0.0, 1.0)
	for item: Dictionary in _nation_label_items:
		var lbl: Label = item["node"] as Label
		lbl.visible = nation_alpha > 0.02
		lbl.modulate.a = nation_alpha * float(item["base_alpha"])

	var cap_alpha: float = clampf((zoom_val - 0.82) / 0.45, 0.0, 1.0)
	var vp_alpha: float = clampf((zoom_val - 1.15) / 0.45, 0.0, 1.0)
	var town_alpha: float = clampf((zoom_val - 1.75) / 0.55, 0.0, 1.0)
	var inv_scale: float = clampf(1.0 / maxf(zoom_val * 0.82, 0.65), 0.34, 1.15)

	for item: Dictionary in _province_marker_items:
		var marker: MapMarker = item["node"] as MapMarker
		var is_cap: bool = bool(item["is_capital"])
		var is_vp: bool = bool(item["is_vp"])
		var alpha: float = cap_alpha if is_cap else (vp_alpha if is_vp else town_alpha)
		marker.visible = alpha > 0.02
		if marker.visible:
			marker.modulate.a = alpha
			marker.scale = Vector2(inv_scale, inv_scale)

	var unit_scale: float = clampf(1.0 / maxf(zoom_val * 0.85, 0.68), 0.38, 1.12)
	for counter: UnitCounter in _unit_counter_nodes:
		if is_instance_valid(counter):
			counter.scale = Vector2(unit_scale, unit_scale)


func _load_png_raw(path: String) -> Image:
	if FileAccess.file_exists(path):
		var bytes: PackedByteArray = FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			var img: Image = Image.new()
			var err: Error = img.load_png_from_buffer(bytes)
			if err == OK:
				return img
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		if res is Texture2D:
			var tex_img: Image = (res as Texture2D).get_image()
			if tex_img != null:
				if tex_img.is_compressed():
					tex_img.decompress()
				return tex_img
	push_error("WorldMap: Missing or unreadable texture file %s" % path)
	return null
