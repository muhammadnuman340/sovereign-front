class_name LedgerModal
extends PanelContainer
## Campaign Ledger & Turn History Graphs modal with sortable World Powers table.

@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _tab_powers_btn: Button = $VBox/TabsRow/PowersTab
@onready var _tab_graphs_btn: Button = $VBox/TabsRow/GraphsTab
@onready var _powers_pane: VBoxContainer = $VBox/PowersPane
@onready var _graphs_pane: VBoxContainer = $VBox/GraphsPane

@onready var _rows_box: VBoxContainer = $VBox/PowersPane/Scroll/RowsList
@onready var _chart: LedgerChart = $VBox/GraphsPane/Chart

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

	_sort_name_btn.pressed.connect(func() -> void: _set_sort("name"))
	_sort_prov_btn.pressed.connect(func() -> void: _set_sort("provinces"))
	_sort_army_btn.pressed.connect(func() -> void: _set_sort("army"))
	_sort_treas_btn.pressed.connect(func() -> void: _set_sort("treasury"))
	_sort_tech_btn.pressed.connect(func() -> void: _set_sort("techs"))

	_metric_prov_btn.pressed.connect(func() -> void: _set_metric("provinces"))
	_metric_army_btn.pressed.connect(func() -> void: _set_metric("army_strength"))
	_metric_treas_btn.pressed.connect(func() -> void: _set_metric("treasury"))

	EventBus.open_ledger_modal_requested.connect(open_modal)
	EventBus.world_state_changed.connect(_on_world_state_changed)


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
	_tab_powers_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _active_tab == "powers" else Color(0.76, 0.79, 0.84))
	_tab_graphs_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _active_tab == "graphs" else Color(0.76, 0.79, 0.84))

	if _active_tab == "powers":
		_rebuild_powers_table()
	else:
		_metric_prov_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "provinces" else Color(0.76, 0.79, 0.84))
		_metric_army_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "army_strength" else Color(0.76, 0.79, 0.84))
		_metric_treas_btn.add_theme_color_override("font_color", Color(0.96, 0.84, 0.48) if _graph_metric == "treasury" else Color(0.76, 0.79, 0.84))
		_chart.set_data(_world, _graph_metric)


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
