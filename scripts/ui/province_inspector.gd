class_name ProvinceInspector
extends PanelContainer
## 4-Tab Tactical War-Room Province Command Sheet:
## Overview | Recruit | Build | Orders (all touch targets >= 48x48px).

@onready var _flag_badge: FlagBadge = $VBox/HeaderRow/FlagBadge
@onready var _title_label: Label = $VBox/HeaderRow/TitleBox/ProvinceTitle
@onready var _subtitle_label: Label = $VBox/HeaderRow/TitleBox/ProvinceSubtitle
@onready var _badge_label: Label = $VBox/HeaderRow/StatusBadge
@onready var _focus_button: Button = $VBox/HeaderRow/FocusButton
@onready var _close_button: Button = $VBox/HeaderRow/CloseButton

@onready var _tab_overview_btn: Button = $VBox/TabsRow/OverviewTab
@onready var _tab_recruit_btn: Button = $VBox/TabsRow/RecruitTab
@onready var _tab_build_btn: Button = $VBox/TabsRow/BuildTab
@onready var _tab_orders_btn: Button = $VBox/TabsRow/OrdersTab

@onready var _overview_pane: VBoxContainer = $VBox/OverviewPane
@onready var _recruit_scroll: ScrollContainer = $VBox/RecruitScroll
@onready var _recruit_pane: HBoxContainer = $VBox/RecruitScroll/RecruitPane
@onready var _build_scroll: ScrollContainer = $VBox/BuildScroll
@onready var _build_pane: HBoxContainer = $VBox/BuildScroll/BuildPane
@onready var _orders_pane: VBoxContainer = $VBox/OrdersPane

@onready var _owner_value: Label = $VBox/OverviewPane/StatsGrid/OwnerBox/Value
@onready var _occupier_value: Label = $VBox/OverviewPane/StatsGrid/OccupierBox/Value
@onready var _terrain_value: Label = $VBox/OverviewPane/StatsGrid/TerrainBox/Value
@onready var _coastal_value: Label = $VBox/OverviewPane/StatsGrid/CoastalBox/Value
@onready var _supply_value: Label = $VBox/OverviewPane/StatsGrid/SupplyBox/Value
@onready var _buildings_value: Label = $VBox/OverviewPane/StatsGrid/BuildingsBox/Value
@onready var _garrison_label: Label = $VBox/OverviewPane/GarrisonLabel
@onready var _neighbors_row: HBoxContainer = $VBox/OverviewPane/NeighborsScroll/NeighborsRow

var _world: WorldState = null
var _current_province_id: int = -1
var _active_tab: String = "overview"


func _ready() -> void:
	visible = false
	_focus_button.pressed.connect(func() -> void:
		if _current_province_id > 0:
			EventBus.focus_province_requested.emit(_current_province_id)
	)
	_close_button.pressed.connect(func() -> void: EventBus.province_selected.emit(-1))

	_tab_overview_btn.pressed.connect(func() -> void: _switch_tab("overview"))
	_tab_recruit_btn.pressed.connect(func() -> void: _switch_tab("recruit"))
	_tab_build_btn.pressed.connect(func() -> void: _switch_tab("build"))
	_tab_orders_btn.pressed.connect(func() -> void: _switch_tab("orders"))

	EventBus.province_selected.connect(_on_province_selected)
	EventBus.map_palette_dirty.connect(_refresh_current)
	EventBus.units_changed.connect(_refresh_current)
	EventBus.orders_changed.connect(_refresh_current)
	EventBus.world_state_changed.connect(_refresh_current)


func set_world(world: WorldState) -> void:
	_world = world
	_refresh_current()


func select_tab(tab_name: String) -> void:
	_switch_tab(tab_name)


func _switch_tab(tab_name: String) -> void:
	_active_tab = tab_name
	_refresh_current()


func _on_province_selected(province_id: int) -> void:
	_current_province_id = province_id
	if province_id <= 0 or _world == null:
		visible = false
		return
	_refresh_current()


func _refresh_current() -> void:
	if _current_province_id <= 0 or _world == null:
		visible = false
		return
	var prov: ProvinceData = _world.get_province(_current_province_id)
	if prov == null:
		visible = false
		return

	visible = true
	_title_label.text = prov.name.to_upper()

	# Update tab visibility & brass highlight.
	_overview_pane.visible = _active_tab == "overview"
	_recruit_scroll.visible = _active_tab == "recruit"
	_build_scroll.visible = _active_tab == "build"
	_orders_pane.visible = _active_tab == "orders"

	_style_tab_button(_tab_overview_btn, _active_tab == "overview")
	_style_tab_button(_tab_recruit_btn, _active_tab == "recruit")
	_style_tab_button(_tab_build_btn, _active_tab == "build")
	_style_tab_button(_tab_orders_btn, _active_tab == "orders")

	if prov.is_sea:
		_flag_badge.set_sea()
		_subtitle_label.text = "ID #%d  |  NAVIGABLE SEA ZONE" % prov.id
		_badge_label.text = "STRAIT" if prov.terrain == "strait" else "MARITIME"
		_badge_label.add_theme_color_override("font_color", Color(0.56, 0.78, 0.90, 1.0))
		_owner_value.text = "International Waters"
		_occupier_value.text = "Open Passage"
		_occupier_value.add_theme_color_override("font_color", Color(0.60, 0.65, 0.71, 1.0))
		_terrain_value.text = prov.terrain.capitalize()
		_coastal_value.text = "Sea Zone"
		_supply_value.text = "%d Naval" % prov.supply_limit
		_buildings_value.text = "-"
		var fleets_here: Array[FleetData] = _world.get_fleets_in_sea_zone(prov.id)
		_garrison_label.text = "Fleets Present: %d" % fleets_here.size()
		_tab_recruit_btn.disabled = true
		_tab_build_btn.disabled = true
	else:
		_tab_recruit_btn.disabled = false
		_tab_build_btn.disabled = false
		var owner: NationData = _world.get_nation(prov.owner_id)
		var controller: NationData = _world.get_nation(prov.controller_id)
		_flag_badge.set_nation(owner)

		var is_capital: bool = owner != null and owner.capital_id == prov.id
		var tags: Array[String] = ["ID #%d" % prov.id]
		if is_capital:
			tags.append("CAPITAL")
		elif prov.is_vp:
			tags.append("VICTORY POINT")
		if owner != null:
			tags.append(owner.ideology.to_upper())
		_subtitle_label.text = "  |  ".join(tags)

		if not prov.in_supply:
			_badge_label.text = "OUT OF SUPPLY"
			_badge_label.add_theme_color_override("font_color", Color(0.96, 0.30, 0.28, 1.0))
		elif prov.is_occupied():
			_badge_label.text = "OCCUPIED"
			_badge_label.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
		elif is_capital:
			_badge_label.text = "CAPITAL"
			_badge_label.add_theme_color_override("font_color", Color(0.92, 0.79, 0.48, 1.0))
		elif prov.is_vp:
			_badge_label.text = "VP"
			_badge_label.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
		else:
			_badge_label.text = "IN SUPPLY"
			_badge_label.add_theme_color_override("font_color", Color(0.56, 0.78, 0.62, 1.0))

		_owner_value.text = owner.name if owner != null else "Neutral"
		if prov.is_occupied() and controller != null:
			_occupier_value.text = "%s (Occupied)" % controller.name
			_occupier_value.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
		else:
			_occupier_value.text = controller.name if controller != null else "-"
			_occupier_value.add_theme_color_override("font_color", Color(0.93, 0.89, 0.78, 1.0))

		_terrain_value.text = prov.terrain.capitalize()
		_coastal_value.text = "Coastal (%d)" % prov.adjacent_sea_zones.size() if prov.is_coastal else "Inland"
		_supply_value.text = "%d (%s)" % [SupplyEngine.get_effective_supply_limit(_world, prov), "OK" if prov.in_supply else "CUT"]
		var fog_hidden: bool = (prov.controller_id != _world.player_nation_id) and (not FogEngine.is_province_visible(_world, prov.id))
		if fog_hidden:
			_buildings_value.text = "Unknown Intel"
			_garrison_label.text = "Garrison: Unknown Intel (Fog of War)"
		else:
			_buildings_value.text = "IND%d F%d INF%d P%d A%d" % [
				prov.industry_lvl, prov.fort_lvl, prov.infra_lvl, prov.port_lvl, prov.airbase_lvl
			]
			var garrison_parts: Array[String] = []
			var use_custom: bool = _world.has_custom_unit_labels()
			for army: ArmyData in _world.get_armies_in_province(prov.id):
				var a_nat: NationData = _world.get_nation(army.nation_id)
				var oos_tag: String = " [OOS]" if army.out_of_supply else ""
				var summary: String = army.get_unit_count_summary()
				if use_custom:
					var u_parts: Array[String] = []
					if army.infantry > 0:
						u_parts.append("%s %d" % [_world.get_unit_display_name("infantry"), army.infantry])
					if army.armor > 0:
						u_parts.append("%s %d" % [_world.get_unit_display_name("armor"), army.armor])
					if army.artillery > 0:
						u_parts.append("%s %d" % [_world.get_unit_display_name("artillery"), army.artillery])
					summary = "  |  ".join(u_parts) if not u_parts.is_empty() else "Empty"
				garrison_parts.append("%s: %s (Ent+%d)%s" % [
					a_nat.adjective if a_nat != null else army.nation_id,
					summary,
					army.entrenchment,
					oos_tag
				])
			for wing: AirWingData in _world.get_air_wings_in_province(prov.id):
				var air_tag: String = _world.get_unit_display_name("air_wing") if use_custom else "AIR"
				garrison_parts.append("%s: %d (%s)" % [air_tag, wing.aircraft, wing.mission])
			_garrison_label.text = "Garrison: %s" % ("   •   ".join(garrison_parts) if not garrison_parts.is_empty() else "None")
			var ph: Array = _world.get_province_history(prov.id)
			if not ph.is_empty():
				var last_h: Dictionary = ph[ph.size() - 1] as Dictionary
				var from_n: NationData = _world.get_nation(String(last_h.get("from", "")))
				var to_n: NationData = _world.get_nation(String(last_h.get("to", "")))
				var f_lbl: String = from_n.adjective if from_n != null else String(last_h.get("from", "?"))
				var t_lbl: String = to_n.adjective if to_n != null else String(last_h.get("to", "?"))
				_garrison_label.text += "   |   History: %s (%s -> %s)" % [String(last_h.get("date", "")), f_lbl, t_lbl]

	_rebuild_neighbor_chips(prov)
	if _active_tab == "recruit":
		_rebuild_recruit_pane(prov)
	elif _active_tab == "build":
		_rebuild_build_pane(prov)
	elif _active_tab == "orders":
		_rebuild_orders_pane(prov)


func _style_tab_button(btn: Button, active: bool) -> void:
	btn.add_theme_color_override(
		"font_color",
		Color(0.96, 0.84, 0.48, 1.0) if active else Color(0.75, 0.78, 0.82, 1.0)
	)


func _rebuild_neighbor_chips(prov: ProvinceData) -> void:
	for child: Node in _neighbors_row.get_children():
		child.queue_free()
	for n_id: int in prov.neighbors:
		var nb: ProvinceData = _world.get_province(n_id)
		if nb == null:
			continue
		var chip: Button = Button.new()
		chip.custom_minimum_size = Vector2(108.0, 48.0)
		var prefix: String = "~ " if nb.is_sea else ""
		chip.text = "%s%s" % [prefix, nb.name]
		var target_id: int = n_id
		chip.pressed.connect(func() -> void:
			EventBus.province_selected.emit(target_id)
			EventBus.focus_province_requested.emit(target_id)
		)
		_neighbors_row.add_child(chip)


func _rebuild_recruit_pane(prov: ProvinceData) -> void:
	for child: Node in _recruit_pane.get_children():
		child.queue_free()
	var player: NationData = _world.get_nation(_world.player_nation_id)
	var controls: bool = (not prov.is_sea) and prov.controller_id == _world.player_nation_id
	var order: Array[String] = ["infantry", "armor", "artillery", "fleet", "air_wing"]

	for u_type: String in order:
		if not _world.unit_defs.has(u_type):
			continue
		var def: Dictionary = _world.unit_defs[u_type] as Dictionary
		var cost_t: int = int(def.get("cost_treasury", 50))
		var cost_m: int = int(def.get("cost_manpower", 1000))
		var u_name: String = _world.get_unit_display_name(u_type)

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(168.0, 68.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		var req: String = ""
		var req_ok: bool = controls
		if u_type == "fleet" and (not prov.is_coastal or prov.port_lvl < 1):
			req = "\n(Port Lvl 1+)"
			req_ok = false
		elif u_type == "air_wing" and prov.airbase_lvl < 1:
			req = "\n(Airbase Lvl 1+)"
			req_ok = false
		var can_afford: bool = player != null and player.treasury >= cost_t and player.manpower >= cost_m
		btn.disabled = (not req_ok) or (not can_afford)
		btn.text = "%s\n$%d  |  %d MP%s" % [u_name, cost_t, cost_m, req]
		var target_prov_id: int = prov.id
		var unit_key: String = u_type
		btn.pressed.connect(func() -> void: EventBus.recruit_requested.emit(target_prov_id, unit_key))
		_recruit_pane.add_child(btn)


func _rebuild_build_pane(prov: ProvinceData) -> void:
	for child: Node in _build_pane.get_children():
		child.queue_free()
	var player: NationData = _world.get_nation(_world.player_nation_id)
	var controls: bool = (not prov.is_sea) and prov.controller_id == _world.player_nation_id
	var order: Array[String] = ["industry", "fort", "infra", "port", "airbase"]

	for b_type: String in order:
		var curr_lvl: int = prov.get_building_level(b_type)
		var cost: int = _world.get_building_cost(b_type, curr_lvl)
		var b_name: String = b_type.capitalize()
		if _world.building_defs.has(b_type):
			var bd: Dictionary = _world.building_defs[b_type] as Dictionary
			b_name = String(bd.get("name", b_name))

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(156.0, 68.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.add_theme_font_size_override("font_size", 12)
		var disabled_reason: String = ""
		var is_disabled: bool = not controls
		if b_type == "port" and (not prov.is_coastal):
			disabled_reason = "\n(Coastal Only)"
			is_disabled = true
		elif curr_lvl >= 5:
			disabled_reason = "\n(MAX)"
			is_disabled = true
		elif player == null or player.treasury < cost:
			is_disabled = true

		btn.disabled = is_disabled
		btn.text = "%s (L%d/5)\n$%d%s" % [b_name, curr_lvl, cost, disabled_reason]
		var target_prov_id: int = prov.id
		var build_key: String = b_type
		btn.pressed.connect(func() -> void: EventBus.build_requested.emit(target_prov_id, build_key))
		_build_pane.add_child(btn)


func _rebuild_orders_pane(prov: ProvinceData) -> void:
	for child: Node in _orders_pane.get_children():
		child.queue_free()

	var pid: String = _world.player_nation_id
	var any_unit: bool = false

	# Player army in this province.
	var army: ArmyData = _world.get_nation_army_in_province(pid, prov.id)
	if army != null:
		any_unit = true
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		var lbl: Label = Label.new()
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ord: OrderData = _world.get_order_for_unit(army.id)
		var ord_str: String = "  -> Ordered to #%d" % ord.to_province_id if ord != null else "  (Idle)"
		lbl.text = "Army %s [%s]%s" % [army.format_strength(), army.get_unit_count_summary(), ord_str]
		row.add_child(lbl)

		var move_btn: Button = Button.new()
		move_btn.custom_minimum_size = Vector2(138.0, 48.0)
		move_btn.text = "Move / Attack"
		var a_id: String = army.id
		move_btn.pressed.connect(func() -> void:
			var targets: PackedInt32Array = _world.get_valid_move_targets_for_army(a_id)
			EventBus.order_targeting_started.emit(a_id, OrderData.TYPE_MOVE_ARMY, targets, "")
		)
		row.add_child(move_btn)

		if army.get_total_strength() >= 1200:
			var sp_btn: Button = Button.new()
			sp_btn.custom_minimum_size = Vector2(92.0, 48.0)
			sp_btn.text = "Split"
			sp_btn.pressed.connect(func() -> void: EventBus.army_split_requested.emit(a_id))
			row.add_child(sp_btn)

		var dis_btn: Button = Button.new()
		dis_btn.custom_minimum_size = Vector2(92.0, 48.0)
		dis_btn.text = "Disband"
		dis_btn.add_theme_color_override("font_color", Color(0.95, 0.56, 0.48, 1.0))
		dis_btn.pressed.connect(func() -> void: EventBus.army_disband_requested.emit(a_id))
		row.add_child(dis_btn)

		if ord != null:
			var c_btn: Button = Button.new()
			c_btn.custom_minimum_size = Vector2(96.0, 48.0)
			c_btn.text = "Cancel"
			c_btn.pressed.connect(func() -> void: EventBus.order_cancel_requested.emit(a_id))
			row.add_child(c_btn)
		_orders_pane.add_child(row)

	# Player fleet in this sea zone.
	if prov.is_sea:
		var fleet: FleetData = _world.get_nation_fleet_in_sea_zone(pid, prov.id)
		if fleet != null:
			any_unit = true
			var row_f: HBoxContainer = HBoxContainer.new()
			row_f.add_theme_constant_override("separation", 10)
			var lbl_f: Label = Label.new()
			lbl_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var ord_f: OrderData = _world.get_order_for_unit(fleet.id)
			lbl_f.text = "%s %s%s" % [_world.get_unit_display_name("fleet"), fleet.format_strength(), "  -> Sea #%d" % ord_f.to_province_id if ord_f != null else "  (Anchored)"]
			row_f.add_child(lbl_f)

			var move_f: Button = Button.new()
			move_f.custom_minimum_size = Vector2(148.0, 48.0)
			move_f.text = "Sail / Blockade"
			var f_id: String = fleet.id
			move_f.pressed.connect(func() -> void:
				var targets_f: PackedInt32Array = _world.get_valid_move_targets_for_fleet(f_id)
				EventBus.order_targeting_started.emit(f_id, OrderData.TYPE_MOVE_FLEET, targets_f, "")
			)
			row_f.add_child(move_f)
			if ord_f != null:
				var cf_btn: Button = Button.new()
				cf_btn.custom_minimum_size = Vector2(108.0, 48.0)
				cf_btn.text = "Cancel"
				cf_btn.pressed.connect(func() -> void: EventBus.order_cancel_requested.emit(f_id))
				row_f.add_child(cf_btn)
			_orders_pane.add_child(row_f)

	# Player air wing in this province.
	var wing: AirWingData = _world.get_nation_air_wing_in_province(pid, prov.id)
	if wing != null:
		any_unit = true
		var row_a: HBoxContainer = HBoxContainer.new()
		row_a.add_theme_constant_override("separation", 8)
		var lbl_a: Label = Label.new()
		lbl_a.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var ord_a: OrderData = _world.get_order_for_unit(wing.id)
		lbl_a.text = "%s %s (%s)" % [_world.get_unit_display_name("air_wing"), wing.format_strength(), wing.mission if ord_a == null else "-> #%d %s" % [ord_a.to_province_id, ord_a.mission]]
		row_a.add_child(lbl_a)

		var w_id: String = wing.id
		var base_id: int = wing.base_province_id
		var gs_btn: Button = Button.new()
		gs_btn.custom_minimum_size = Vector2(142.0, 48.0)
		gs_btn.text = "Ground Support"
		gs_btn.pressed.connect(func() -> void:
			var targets_a: PackedInt32Array = _world.get_provinces_within_hops(base_id, _world.get_nation_air_range(pid), false)
			EventBus.order_targeting_started.emit(w_id, OrderData.TYPE_AIR_MISSION, targets_a, AirWingData.MISSION_GROUND_SUPPORT)
		)
		row_a.add_child(gs_btn)

		var as_btn: Button = Button.new()
		as_btn.custom_minimum_size = Vector2(132.0, 48.0)
		as_btn.text = "Air Superiority"
		as_btn.pressed.connect(func() -> void:
			var targets_s: PackedInt32Array = _world.get_provinces_within_hops(base_id, _world.get_nation_air_range(pid), false)
			EventBus.order_targeting_started.emit(w_id, OrderData.TYPE_AIR_MISSION, targets_s, AirWingData.MISSION_AIR_SUPERIORITY)
		)
		row_a.add_child(as_btn)

		if ord_a != null:
			var ca_btn: Button = Button.new()
			ca_btn.custom_minimum_size = Vector2(88.0, 48.0)
			ca_btn.text = "Cancel"
			ca_btn.pressed.connect(func() -> void: EventBus.order_cancel_requested.emit(w_id))
			row_a.add_child(ca_btn)
		_orders_pane.add_child(row_a)

	if not any_unit:
		var empty: Label = Label.new()
		empty.text = "No friendly units stationed here. Recruit units in the Recruit tab or select another province."
		empty.add_theme_color_override("font_color", Color(0.60, 0.65, 0.71, 1.0))
		_orders_pane.add_child(empty)
