class_name GameHUD
extends VBoxContainer
## Responsive War-Room Top Resource Bar, collapsible Battle Report drawer,
## and active 1-tap Order Targeting banner.

@onready var _flag_badge: FlagBadge = $TopBar/TopRow/FlagBadge
@onready var _nation_name: Label = $TopBar/TopRow/NationBox/NationName
@onready var _date_label: Label = $TopBar/TopRow/NationBox/DateLabel
@onready var _treasury_val: Label = $TopBar/TopRow/TreasuryBox/Value
@onready var _manpower_val: Label = $TopBar/TopRow/ManpowerBox/Value
@onready var _stability_val: Label = $TopBar/TopRow/StabilityBox/Value
@onready var _exhaustion_val: Label = $TopBar/TopRow/ExhaustionBox/Value
@onready var _reset_button: Button = $TopBar/TopRow/ResetButton
@onready var _menu_button: Button = $TopBar/TopRow/MenuButton
@onready var _end_turn_button: Button = $TopBar/TopRow/EndTurnButton

@onready var _sub_row: HBoxContainer = $SubRow
@onready var _tech_button: Button = $SubRow/TechButton
@onready var _policy_button: Button = $SubRow/PolicyButton
@onready var _diplomacy_button: Button = $SubRow/DiplomacyButton
@onready var _ledger_button: Button = $SubRow/LedgerButton
@onready var _chronicle_button: Button = $SubRow/ChronicleButton
@onready var _next_army_button: Button = $SubRow/NextArmyButton
@onready var _report_pill: Button = $SubRow/BattleReportPill
@onready var _targeting_bar: PanelContainer = $SubRow/TargetingBar
@onready var _targeting_label: Label = $SubRow/TargetingBar/TargetRow/TargetLabel
@onready var _cancel_target_button: Button = $SubRow/TargetingBar/TargetRow/CancelTargetButton
@onready var _status_toast: Label = $SubRow/StatusToast

@onready var _report_drawer: PanelContainer = $BattleReportDrawer
@onready var _report_list: VBoxContainer = $BattleReportDrawer/DrawerVBox/ReportScroll/ReportList
@onready var _close_drawer_button: Button = $BattleReportDrawer/DrawerVBox/DrawerHeader/CloseDrawerButton

var _world: WorldState = null
var _toast_timer: float = 0.0
var _default_target_text: String = "Tap highlighted target"


func _ready() -> void:
	_reset_button.pressed.connect(func() -> void: EventBus.reset_camera_requested.emit())
	_menu_button.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		EventBus.open_pause_menu_requested.emit()
	)
	_end_turn_button.pressed.connect(func() -> void: EventBus.end_turn_requested.emit())
	_tech_button.pressed.connect(func() -> void: EventBus.open_tech_modal_requested.emit())
	_policy_button.pressed.connect(func() -> void: EventBus.open_policy_modal_requested.emit())
	_diplomacy_button.pressed.connect(func() -> void: EventBus.open_diplomacy_modal_requested.emit())
	_ledger_button.pressed.connect(func() -> void: EventBus.open_ledger_modal_requested.emit())
	_chronicle_button.pressed.connect(func() -> void: EventBus.open_chronicle_requested.emit())
	_next_army_button.pressed.connect(func() -> void: EventBus.next_idle_army_requested.emit())
	_report_pill.pressed.connect(_toggle_report_drawer)
	_close_drawer_button.pressed.connect(func() -> void: _report_drawer.visible = false)
	_cancel_target_button.pressed.connect(func() -> void: EventBus.order_targeting_cancelled.emit())

	EventBus.orders_changed.connect(refresh)
	EventBus.units_changed.connect(refresh)
	EventBus.world_state_changed.connect(refresh)
	EventBus.turn_resolved.connect(_on_turn_resolved)
	EventBus.order_targeting_started.connect(_on_targeting_started)
	EventBus.order_targeting_cancelled.connect(_on_targeting_cancelled)
	EventBus.order_target_chosen.connect(_on_target_chosen)
	EventBus.attack_preview_updated.connect(_on_attack_preview_updated)
	EventBus.status_message.connect(_show_toast)

	_targeting_bar.visible = false
	_report_drawer.visible = false
	_report_pill.visible = false
	_status_toast.text = ""


func set_world(world: WorldState) -> void:
	_world = world
	refresh()


func refresh() -> void:
	if _world == null:
		return
	var is_obs: bool = (_world.player_nation_id == "")
	if is_obs:
		_flag_badge.set_sea()
		_nation_name.text = "LIVING ATLAS OBSERVER"
		_date_label.text = "%s • %s • T%d" % [_world.get_date_string(), _world.get_season_short(), _world.turn_number]
		_treasury_val.text = "%d Wars" % _count_active_wars()
		_manpower_val.text = "%d Battles" % _world.total_battles_fought
		_stability_val.text = "%dP" % _world.peace_treaties_signed
		_exhaustion_val.text = "AI"
		_end_turn_button.text = "STEP TURN"
		_next_army_button.text = "Auto: ON/OFF"
		_update_report_pill()
		return
	var nat: NationData = _world.get_nation(_world.player_nation_id)
	if nat == null:
		return

	_flag_badge.set_nation(nat)
	_nation_name.text = nat.name.to_upper()
	_date_label.text = "%s • %s • T%d" % [_world.get_date_string(), _world.get_season_short(), _world.turn_number]

	var t_sign: String = "+" if nat.last_net_treasury >= 0 else ""
	_treasury_val.text = "%d (%s%d)" % [nat.treasury, t_sign, nat.last_net_treasury]
	_treasury_val.add_theme_color_override(
		"font_color",
		Color(0.95, 0.44, 0.36, 1.0) if nat.treasury < 0 or nat.last_net_treasury < 0 else Color(0.93, 0.89, 0.78, 1.0)
	)

	var mp_k: float = float(nat.manpower) / 1000.0
	var mp_net_k: float = float(nat.last_net_manpower) / 1000.0
	var mp_sign: String = "+" if nat.last_net_manpower >= 0 else ""
	_manpower_val.text = "%.1fK (%s%.1fK)" % [mp_k, mp_sign, mp_net_k]

	_stability_val.text = "%d%%" % int(round(nat.stability * 100.0))
	_exhaustion_val.text = "%d%%" % int(round(nat.war_exhaustion * 100.0))
	_exhaustion_val.add_theme_color_override(
		"font_color",
		Color(0.95, 0.44, 0.36, 1.0) if nat.war_exhaustion > 0.35 else Color(0.93, 0.89, 0.78, 1.0)
	)

	var order_cnt: int = _world.get_orders_for_nation(_world.player_nation_id).size()
	_end_turn_button.text = "END TURN (%d)" % order_cnt if order_cnt > 0 else "END TURN"

	# Dynamic status badges on Tech, Policies, Diplomacy, and Idle Army buttons.
	_tech_button.text = "Tech •" if nat.active_tech_id == "" else "Tech (%d/16)" % nat.completed_techs.size()
	var active_pol_cnt: int = nat.active_policies.size()
	_policy_button.text = "Policies (%d)" % active_pol_cnt if active_pol_cnt > 0 else "Policies"
	var enemy_cnt: int = DiplomacyEngine.get_enemies(_world, nat.id).size()
	_diplomacy_button.text = "Diplomacy (%d War)" % enemy_cnt if enemy_cnt > 0 else "Diplomacy"
	var idle_cnt: int = _count_idle_player_armies()
	_next_army_button.text = "Idle Army (%d)" % idle_cnt if idle_cnt > 0 else "All Ordered"

	_update_report_pill()


func _count_idle_player_armies() -> int:
	if _world == null or _world.player_nation_id == "":
		return 0
	var cnt: int = 0
	for k: Variant in _world.armies.keys():
		var a: ArmyData = _world.armies[k] as ArmyData
		if a != null and a.nation_id == _world.player_nation_id and _world.get_order_for_unit(a.id) == null:
			cnt += 1
	return cnt


func _count_active_wars() -> int:
	if _world == null:
		return 0
	var w_cnt: int = 0
	for dk: Variant in _world.diplomacy.keys():
		var rec: Dictionary = _world.diplomacy[dk] as Dictionary
		if String(rec.get("status", "")) == DiplomacyEngine.STATUS_AT_WAR:
			w_cnt += 1
	return w_cnt


func _process(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0:
			_status_toast.text = ""


func _show_toast(text: String) -> void:
	_status_toast.text = text
	_toast_timer = 3.0


func _on_turn_resolved(_turn_num: int, battle_reports: Array) -> void:
	refresh()
	_populate_report_drawer(battle_reports)
	if not battle_reports.is_empty():
		_report_pill.visible = true
		_report_pill.text = "%d Battle Report%s" % [battle_reports.size(), "" if battle_reports.size() == 1 else "s"]


func _update_report_pill() -> void:
	if _world == null:
		return
	var cnt: int = _world.battle_reports.size()
	_report_pill.visible = cnt > 0
	if cnt > 0:
		_report_pill.text = "%d Battle Report%s" % [cnt, "" if cnt == 1 else "s"]


func close_report_drawer() -> void:
	if _report_drawer != null:
		_report_drawer.visible = false


func _toggle_report_drawer() -> void:
	if _world == null or _world.battle_reports.is_empty():
		return
	if not _report_drawer.visible:
		_populate_report_drawer(_world.battle_reports)
	_report_drawer.visible = not _report_drawer.visible


func _populate_report_drawer(reports: Array) -> void:
	for child: Node in _report_list.get_children():
		child.queue_free()

	for rep_v: Variant in reports:
		if not (rep_v is Dictionary):
			continue
		var rep: Dictionary = rep_v as Dictionary
		var row: PanelContainer = PanelContainer.new()
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 2)
		row.add_child(vb)

		var p_name: String = String(rep.get("province_name", "Unknown"))
		var domain: String = String(rep.get("domain", "land")).to_upper()
		var atk_id: String = String(rep.get("attacker_id", "?"))
		var def_id: String = String(rep.get("defender_id", "?"))
		var won: bool = bool(rep.get("attacker_won", false))
		var captured: bool = bool(rep.get("captured", false))
		var atk_loss: int = int(rep.get("attacker_losses", 0))
		var def_loss: int = int(rep.get("defender_losses", 0))
		var outcome: String = "CAPTURED" if captured else ("ATTACKER VICTORY" if won else "DEFENDER HELD")

		var header: Label = Label.new()
		header.text = "[%s] %s — %s (%s vs %s)" % [domain, p_name, outcome, atk_id.to_upper(), def_id.to_upper()]
		header.add_theme_font_size_override("font_size", 13)
		header.add_theme_color_override("font_color", Color(0.92, 0.78, 0.48, 1.0) if won else Color(0.93, 0.56, 0.46, 1.0))
		vb.add_child(header)

		var mods: Dictionary = rep.get("modifiers", {}) as Dictionary
		var mod_parts: Array[String] = []
		if mods.has("terrain"):
			mod_parts.append("Terrain: %s (x%.2f)" % [String(mods["terrain"]).capitalize(), float(mods.get("terrain_mult", 1.0))])
		if bool(mods.get("attacker_out_of_supply", false)):
			mod_parts.append("Atk OOS -40%")
		if bool(mods.get("defender_out_of_supply", false)):
			mod_parts.append("Def OOS -40%")
		if bool(mods.get("is_amphibious", false)):
			mod_parts.append("Amphib Support" if bool(mods.get("naval_support", false)) else "Amphib -35%")
		if float(mods.get("attacker_air_bonus", 0.0)) > 0.0:
			mod_parts.append("Atk Air +%d%%" % int(round(float(mods["attacker_air_bonus"]) * 100.0)))
		if int(mods.get("fort_lvl", 0)) > 0:
			mod_parts.append("Fort Lvl %d" % int(mods["fort_lvl"]))

		var detail: Label = Label.new()
		detail.text = "Losses: Atk -%d  |  Def -%d   •   %s" % [atk_loss, def_loss, " • ".join(mod_parts) if not mod_parts.is_empty() else "Standard Engagement"]
		detail.add_theme_font_size_override("font_size", 11)
		detail.add_theme_color_override("font_color", Color(0.75, 0.79, 0.84, 1.0))
		vb.add_child(detail)

		_report_list.add_child(row)


func _on_targeting_started(_unit_id: String, order_type: String, valid_targets: PackedInt32Array, mission: String) -> void:
	_targeting_bar.visible = true
	var label_txt: String = "Select highlighted target (%d valid)" % valid_targets.size()
	if order_type == OrderData.TYPE_AIR_MISSION:
		var air_lbl: String = _world.get_unit_display_name("air_wing").to_upper() if _world != null else "AIR"
		label_txt = "%s %s: Tap target within 3 hops (%d)" % [air_lbl, mission.replace("_", " "), valid_targets.size()]
	elif order_type == OrderData.TYPE_MOVE_FLEET:
		var fleet_lbl: String = _world.get_unit_display_name("fleet").to_upper() if _world != null else "FLEET"
		label_txt = "%s MOVE: Tap adjacent sea zone (%d)" % [fleet_lbl, valid_targets.size()]
	else:
		label_txt = "MOVE / ATTACK: Tap highlighted province (%d)" % valid_targets.size()
	_default_target_text = label_txt
	_targeting_label.text = label_txt
	_targeting_label.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48, 1.0))


func _on_attack_preview_updated(preview: Dictionary) -> void:
	if not _targeting_bar.visible:
		return
	if not bool(preview.get("valid", false)):
		_targeting_label.text = _default_target_text
		_targeting_label.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48, 1.0))
		return
	var p_name: String = String(preview.get("province_name", ""))
	var verdict: String = String(preview.get("verdict", ""))
	var tags: Array = preview.get("tags", []) as Array
	var tag_str: String = ("  •  " + ", ".join(tags.slice(0, 2))) if not tags.is_empty() else ""
	if not bool(preview.get("has_defender", false)):
		_targeting_label.text = "%s: %s%s" % [p_name, verdict, tag_str]
		_targeting_label.add_theme_color_override("font_color", Color(0.46, 0.88, 0.56, 1.0))
		return
	var win_pct: int = int(preview.get("win_pct", 50))
	var atk_k: float = float(int(preview.get("atk_strength", 0))) / 1000.0
	var def_k: float = float(int(preview.get("def_strength", 0))) / 1000.0
	_targeting_label.text = "%s: %.1fK vs %.1fK  (%s %d%%)%s" % [p_name, atk_k, def_k, verdict, win_pct, tag_str]
	var col: Color = Color(0.46, 0.88, 0.56, 1.0) if verdict == "FAVORABLE" else (Color(0.96, 0.82, 0.44, 1.0) if verdict == "EVEN" else Color(0.96, 0.42, 0.36, 1.0))
	_targeting_label.add_theme_color_override("font_color", col)


func _on_targeting_cancelled() -> void:
	_targeting_bar.visible = false


func _on_target_chosen(_unit_id: String, _order_type: String, _target_id: int, _mission: String) -> void:
	_targeting_bar.visible = false
