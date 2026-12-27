class_name LedgerModal
extends PanelContainer
## Campaign Ledger & Turn History Graphs modal with sortable World Powers table.

@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _tab_powers_btn: Button = $VBox/TabsRow/PowersTab
@onready var _tab_graphs_btn: Button = $VBox/TabsRow/GraphsTab
@onready var _tab_chronicle_btn: Button = $VBox/TabsRow/ChronicleTab
@onready var _powers_pane: VBoxContainer = $VBox/PowersPane
@onready var _graphs_pane: VBoxContainer = $VBox/GraphsPane
@onready var _chronicle_pane: VBoxContainer = $VBox/ChroniclePane

@onready var _rows_box: VBoxContainer = $VBox/PowersPane/Scroll/RowsList
@onready var _chart: LedgerChart = $VBox/GraphsPane/Chart
@onready var _era_banner: Label = $VBox/ChroniclePane/EraBanner
@onready var _chronicle_list: VBoxContainer = $VBox/ChroniclePane/Scroll/ChronicleList

@onready var _sort_name_btn: Button = $VBox/PowersPane/HeaderRow/SortName
@onready var _sort_prov_btn: Button = $VBox/PowersPane/HeaderRow/SortProvs
@onready var _sort_army_btn: Button = $VBox/PowersPane/HeaderRow/SortArmy
@onready var _sort_treas_btn: Button = $VBox/PowersPane/HeaderRow/SortTreasury
@onready var _sort_tech_btn: Button = $VBox/PowersPane/HeaderRow/SortTechs

@onready var _metric_prov_btn: Button = $VBox/GraphsPane/MetricRow/TerritoryBtn
@onready var _metric_army_btn: Button = $VBox/GraphsPane/MetricRow/ArmyBtn
@onready var _metric_treas_btn: Button = $VBox/GraphsPane/MetricRow/TreasuryBtn

var _world: WorldState = null
var _active_tab: String = "powers"
var _sort_key: String = "provinces"
var _sort_desc: bool = true
var _graph_metric: String = "provinces"


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(func() -> void: visible = false)
	_tab_powers_btn.pressed.connect(func() -> void: _switch_tab("powers"))
	_tab_graphs_btn.pressed.connect(func() -> void: _switch_tab("graphs"))
	_tab_chronicle_btn.pressed.connect(func() -> void: _switch_tab("chronicle"))

	_sort_name_btn.pressed.connect(func() -> void: _set_sort("name"))
	_sort_prov_btn.pressed.connect(func() -> void: _set_sort("provinces"))
	_sort_army_btn.pressed.connect(func() -> void: _set_sort("army"))
	_sort_treas_btn.pressed.connect(func() -> void: _set_sort("treasury"))
	_sort_tech_btn.pressed.connect(func() -> void: _set_sort("techs"))

	_metric_prov_btn.pressed.connect(func() -> void: _set_metric("provinces"))
	_metric_army_btn.pressed.connect(func() -> void: _set_metric("army_strength"))
	_metric_treas_btn.pressed.connect(func() -> void: _set_metric("treasury"))

	EventBus.open_ledger_modal_requested.connect(open_modal)
	EventBus.open_chronicle_requested.connect(_on_open_chronicle)
	EventBus.world_state_changed.connect(_on_world_state_changed)


func _on_open_chronicle() -> void:
	open_modal("chronicle")


func _on_world_state_changed() -> void:
	if visible:
		refresh()


func set_world(world: WorldState) -> void:
	_world = world


func open_modal(initial_tab: String = "powers") -> void:
	_active_tab = initial_tab
	visible = true
	refresh()


func _switch_tab(tab: String) -> void:
	_active_tab = tab
	refresh()


func _set_sort(key: String) -> void:
	if _sort_key == key:
		_sort_desc = not _sort_desc
	else:
		_sort_key = key
		_sort_desc = key != "name"
	refresh()


func _set_metric(metric: String) -> void:
	_graph_metric = metric
	refresh()


func refresh() -> void:
	if _world == null:
		return
	_powers_pane.visible = _active_tab == "powers"
	_graphs_pane.visible = _active_tab == "graphs"
	_chronicle_pane.visible = _active_tab == "chronicle"
	_tab_powers_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _active_tab == "powers" else Color(0.76, 0.79, 0.84))
	_tab_graphs_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _active_tab == "graphs" else Color(0.76, 0.79, 0.84))
	_tab_chronicle_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _active_tab == "chronicle" else Color(0.76, 0.79, 0.84))

	if _active_tab == "powers":
		_rebuild_powers_table()
	elif _active_tab == "graphs":
		_metric_prov_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "provinces" else Color(0.76, 0.79, 0.84))
		_metric_army_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "army_strength" else Color(0.76, 0.79, 0.84))
		_metric_treas_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "treasury" else Color(0.76, 0.79, 0.84))
		_chart.set_data(_world, _graph_metric)
	else:
		_rebuild_chronicle()


func _rebuild_powers_table() -> void:
	for child: Node in _rows_box.get_children():
		child.queue_free()

	var entries: Array[Dictionary] = []
	for nat_id: String in _world.ordered_nation_ids:
		var nat: NationData = _world.get_nation(nat_id)
		if nat == null:
			continue
		entries.append({
			"nation": nat,
			"name": nat.name,
			"provinces": _world.get_controlled_provinces(nat_id).size(),
			"army": _world.get_nation_total_army_strength(nat_id),
			"treasury": nat.treasury,
			"techs": nat.completed_techs.size(),
			"at_war": DiplomacyEngine.is_nation_at_war(_world, nat_id),
		})

	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var res: bool = false
		if _sort_key == "name":
			res = String(a["name"]) < String(b["name"])
		else:
			res = int(a[_sort_key]) < int(b[_sort_key])
		return (not res) if _sort_desc else res
	)

	for entry: Dictionary in entries:
		var nat: NationData = entry["nation"] as NationData
		var card: PanelContainer = PanelContainer.new()
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		card.add_child(row)

		var badge: FlagBadge = FlagBadge.new()
		badge.custom_minimum_size = Vector2(40.0, 26.0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.set_nation(nat)
		row.add_child(badge)

		var name_lbl: Label = Label.new()
		name_lbl.text = nat.name + (" [YOU]" if nat.id == _world.player_nation_id else "")
		name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_lbl.add_theme_font_size_override("font_size", 13)
		row.add_child(name_lbl)

		var p_lbl: Label = _cell(str(int(entry["provinces"])), 100.0)
		row.add_child(p_lbl)
		var a_lbl: Label = _cell("%.1fK" % (float(int(entry["army"])) / 1000.0), 110.0)
		row.add_child(a_lbl)
		var t_lbl: Label = _cell("$%d" % int(entry["treasury"]), 110.0)
		row.add_child(t_lbl)
		var tc_lbl: Label = _cell("%d/16" % int(entry["techs"]), 90.0)
		row.add_child(tc_lbl)
		var s_lbl: Label = _cell("AT WAR" if bool(entry["at_war"]) else "PEACE", 100.0)
		s_lbl.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36) if bool(entry["at_war"]) else Color(0.56, 0.80, 0.62))
		row.add_child(s_lbl)
		_rows_box.add_child(card)


func _cell(text: String, width: float) -> Label:
	var l: Label = Label.new()
	l.custom_minimum_size = Vector2(width, 0.0)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.text = text
	l.add_theme_font_size_override("font_size", 12)
	return l


func _add_section_header(title: String) -> void:
	var h: Label = Label.new()
	h.text = title
	h.add_theme_font_size_override("font_size", 14)
	h.add_theme_color_override("font_color", Color(0.95, 0.82, 0.48, 1.0))
	_chronicle_list.add_child(h)


func _rebuild_chronicle() -> void:
	for child: Node in _chronicle_list.get_children():
		child.queue_free()

	var summary: String = _world.era_summary if _world.era_summary != "" else "An atlas of rising empires, shifting borders, and decisive campaigns."
	_era_banner.text = "%s  •  %s (%s)  •  %d Battles Fought  |  %d Peace Treaties\n%s" % [
		_world.scenario_name.to_upper(),
		_world.get_date_string(),
		_world.get_season_name(),
		_world.total_battles_fought,
		_world.peace_treaties_signed,
		summary,
	]

	# 1. Historical Wars context for this map/era.
	if not _world.historical_wars.is_empty():
		_add_section_header("HISTORICAL CONFLICTS & FLASHPOINTS")
		for hw_v: Variant in _world.historical_wars:
			if not (hw_v is Dictionary):
				continue
			var hw: Dictionary = hw_v as Dictionary
			var card: PanelContainer = PanelContainer.new()
			var vb: VBoxContainer = VBoxContainer.new()
			vb.add_theme_constant_override("separation", 2)
			card.add_child(vb)
			var hl: Label = Label.new()
			hl.text = "%s  (%s)" % [String(hw.get("name", "War")), String(hw.get("dates", ""))]
			hl.add_theme_font_size_override("font_size", 13)
			hl.add_theme_color_override("font_color", Color(0.96, 0.72, 0.46, 1.0))
			vb.add_child(hl)
			var sl: Label = Label.new()
			sl.text = "%s  —  %s" % [String(hw.get("sides", "")), String(hw.get("summary", ""))]
			sl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			sl.add_theme_font_size_override("font_size", 12)
			sl.add_theme_color_override("font_color", Color(0.84, 0.86, 0.90, 1.0))
			vb.add_child(sl)
			_chronicle_list.add_child(card)

	# 2. Live Campaign War & Battle Chronicle (newest first).
	_add_section_header("LIVE WAR CHRONICLE (%d EVENTS)" % _world.war_chronicle.size())
	if _world.war_chronicle.is_empty():
		var empty_l: Label = Label.new()
		empty_l.text = "No campaign battles, war declarations, or treaties recorded yet. Advance turns to write history."
		empty_l.add_theme_font_size_override("font_size", 12)
		empty_l.add_theme_color_override("font_color", Color(0.65, 0.70, 0.76, 1.0))
		_chronicle_list.add_child(empty_l)
	else:
		var start_i: int = _world.war_chronicle.size() - 1
		var end_i: int = maxi(0, _world.war_chronicle.size() - 40)
		for i: int in range(start_i, end_i - 1, -1):
			var rec: Dictionary = _world.war_chronicle[i]
			var r_type: String = String(rec.get("type", "battle"))
			var a_id: String = String(rec.get("attacker_id", ""))
			var d_id: String = String(rec.get("defender_id", ""))
			var a_nat: NationData = _world.get_nation(a_id)
			var d_nat: NationData = _world.get_nation(d_id)
			var a_name: String = a_nat.name if a_nat != null else a_id.to_upper()
			var d_name: String = d_nat.name if d_nat != null else d_id.to_upper()
			var date_s: String = String(rec.get("date", "T%d" % int(rec.get("turn", 1))))

			var line: String = ""
			var col: Color = Color(0.86, 0.88, 0.90, 1.0)
			if r_type == "war":
				line = "[WAR] %s — %s declared war on %s." % [date_s, a_name, d_name]
				col = Color(0.96, 0.44, 0.36, 1.0)
			elif r_type == "peace":
				var anx: int = int(rec.get("annexed_count", 0))
				line = "[TREATY] %s — %s & %s signed peace (%d provs ceded%s)." % [
					date_s, a_name, d_name, anx, ", vassalized" if bool(rec.get("vassalized", false)) else ""
				]
				col = Color(0.56, 0.86, 0.64, 1.0)
			else:
				var p_nm: String = String(rec.get("province_name", ""))
				var v_id: String = String(rec.get("victor_id", ""))
				var v_nat: NationData = _world.get_nation(v_id)
				var v_nm: String = v_nat.name if v_nat != null else v_id.to_upper()
				line = "[BATTLE] %s — %s (%s vs %s) • Victor: %s%s • Losses: %d" % [
					date_s, p_nm, a_name, d_name, v_nm,
					" [CAPTURED]" if bool(rec.get("captured", false)) else "",
					int(rec.get("losses", 0))
				]
				col = Color(0.96, 0.84, 0.48, 1.0) if bool(rec.get("captured", false)) else Color(0.86, 0.88, 0.90, 1.0)

			var ev_lbl: Label = Label.new()
			ev_lbl.text = line
			ev_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			ev_lbl.add_theme_font_size_override("font_size", 12)
			ev_lbl.add_theme_color_override("font_color", col)
			_chronicle_list.add_child(ev_lbl)

	# 3. Empires Almanac (all 10 nations with ruler, bio, and strength).
	_add_section_header("EMPIRES ALMANAC")
	for nat_id: String in _world.ordered_nation_ids:
		var nat: NationData = _world.get_nation(nat_id)
		if nat == null:
			continue
		var card_n: PanelContainer = PanelContainer.new()
		var row_n: HBoxContainer = HBoxContainer.new()
		row_n.add_theme_constant_override("separation", 12)
		card_n.add_child(row_n)

		var badge: FlagBadge = FlagBadge.new()
		badge.custom_minimum_size = Vector2(44.0, 28.0)
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.set_nation(nat)
		row_n.add_child(badge)

		var vb_n: VBoxContainer = VBoxContainer.new()
		vb_n.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb_n.add_theme_constant_override("separation", 2)
		var cap: ProvinceData = _world.get_province(nat.capital_id)
		var title_txt: String = "%s  —  %s  (%d Provs • %.1fK Army)" % [
			nat.name,
			nat.ruler if nat.ruler != "" else nat.ideology.capitalize(),
			_world.get_controlled_provinces(nat_id).size(),
			float(_world.get_nation_total_army_strength(nat_id)) / 1000.0,
		]
		if cap != null:
			title_txt += "  •  Capital: %s" % cap.name
		var tl: Label = Label.new()
		tl.text = title_txt
		tl.add_theme_font_size_override("font_size", 13)
		tl.add_theme_color_override("font_color", Color(0.95, 0.88, 0.72, 1.0))
		vb_n.add_child(tl)
		if nat.bio != "":
			var bl: Label = Label.new()
			bl.text = nat.bio
			bl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			bl.add_theme_font_size_override("font_size", 11)
			bl.add_theme_color_override("font_color", Color(0.75, 0.80, 0.86, 1.0))
			vb_n.add_child(bl)
		row_n.add_child(vb_n)
		_chronicle_list.add_child(card_n)
