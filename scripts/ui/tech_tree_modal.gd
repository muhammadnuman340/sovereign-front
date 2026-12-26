class_name TechTreeModal
extends PanelContainer
## Pannable/scrollable 4-branch x 4-tier Research Tech Tree modal with live turn countdowns.

@onready var _rp_label: Label = $VBox/Header/RPLabel
@onready var _active_label: Label = $VBox/ActiveBanner/ActiveRow/ActiveLabel
@onready var _active_bar: ProgressBar = $VBox/ActiveBanner/ActiveRow/ActiveBar
@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _graph_area: Control = $VBox/Scroll/GraphArea
@onready var _connector_layer: TechGraphCanvas = $VBox/Scroll/GraphArea/Connectors
@onready var _nodes_layer: Control = $VBox/Scroll/GraphArea/Nodes

var _world: WorldState = null
var _node_positions: Dictionary = {}

const NODE_W: float = 216.0
const NODE_H: float = 124.0
const COL_GAP: float = 46.0
const ROW_GAP: float = 18.0
const LEFT_LABEL_W: float = 156.0
const TOP_PAD: float = 16.0


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(_on_close_pressed)
	EventBus.open_tech_modal_requested.connect(open_modal)
	EventBus.world_state_changed.connect(_on_world_state_changed)


func _on_close_pressed() -> void:
	visible = false


func _on_world_state_changed() -> void:
	if visible:
		refresh()


func set_world(world: WorldState) -> void:
	_world = world


func open_modal() -> void:
	visible = true
	refresh()


func refresh() -> void:
	if _world == null:
		return
	var nat: NationData = _world.get_nation(_world.player_nation_id)
	if nat == null:
		return

	var rp: float = TechEngine.compute_research_points(_world, nat.id)
	_rp_label.text = "OUTPUT: %.1f RP / TURN  •  COMPLETED: %d / 16" % [rp, nat.completed_techs.size()]

	if nat.active_tech_id != "":
		var adef: Dictionary = TechEngine.get_tech_def(_world, nat.active_tech_id)
		var cost: float = float(adef.get("cost_rp", 30.0))
		var turns: int = TechEngine.get_turns_remaining(_world, nat, nat.active_tech_id)
		_active_label.text = "Researching: %s  (%.0f / %.0f RP  •  %d turn%s left)" % [
			String(adef.get("name", nat.active_tech_id)),
			nat.tech_progress,
			cost,
			turns,
			"" if turns == 1 else "s"
		]
		_active_bar.max_value = maxf(1.0, cost)
		_active_bar.value = clampf(nat.tech_progress, 0.0, cost)
	else:
		_active_label.text = "No active research — tap any available technology below"
		_active_bar.max_value = 100.0
		_active_bar.value = 0.0

	_rebuild_graph(nat)


func _rebuild_graph(nat: NationData) -> void:
	for child: Node in _nodes_layer.get_children():
		child.queue_free()
	_node_positions.clear()

	var branches: Array[Dictionary] = TechEngine.get_branches(_world)
	var techs: Array[Dictionary] = TechEngine.get_all_techs(_world)

	var branch_rows: Dictionary = {}
	for i: int in range(branches.size()):
		var b_dict: Dictionary = branches[i]
		var bid: String = String(b_dict.get("id", ""))
		branch_rows[bid] = i
		var ry: float = TOP_PAD + float(i) * (NODE_H + ROW_GAP)
		var blbl: Label = Label.new()
		blbl.text = String(b_dict.get("name", bid)).to_upper()
		blbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		blbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		blbl.add_theme_font_size_override("font_size", 11)
		blbl.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
		blbl.custom_minimum_size = Vector2(LEFT_LABEL_W - 24.0, 64.0)
		_nodes_layer.add_child(blbl)
		blbl.position = Vector2(12.0, ry + (NODE_H - 72.0) * 0.5)
		blbl.size = Vector2(LEFT_LABEL_W - 24.0, 72.0)

	var total_w: float = LEFT_LABEL_W + 4.0 * NODE_W + 3.0 * COL_GAP + 28.0
	var total_h: float = TOP_PAD * 2.0 + float(maxi(4, branches.size())) * (NODE_H + ROW_GAP)
	_graph_area.custom_minimum_size = Vector2(total_w, total_h)
	_connector_layer.custom_minimum_size = Vector2(total_w, total_h)

	var state_by_id: Dictionary = {}
	for t_dict: Dictionary in techs:
		var tid: String = String(t_dict.get("id", ""))
		var bid: String = String(t_dict.get("branch", ""))
		var tier: int = clampi(int(t_dict.get("tier", 1)), 1, 4)
		var row_idx: int = int(branch_rows.get(bid, 0))
		var x: float = LEFT_LABEL_W + float(tier - 1) * (NODE_W + COL_GAP)
		var y: float = TOP_PAD + float(row_idx) * (NODE_H + ROW_GAP)
		_node_positions[tid] = Vector2(x, y)

		var state: String = TechEngine.get_tech_state(_world, nat, tid)
		state_by_id[tid] = state

		var card: PanelContainer = _make_tech_card(nat, t_dict, state)
		card.position = Vector2(x, y)
		card.size = Vector2(NODE_W, NODE_H)
		_nodes_layer.add_child(card)

	var conns: Array[Dictionary] = []
	for t_dict: Dictionary in techs:
		var tid: String = String(t_dict.get("id", ""))
		var dst_pos: Vector2 = _node_positions[tid] as Vector2
		var dst_state: String = String(state_by_id.get(tid, "locked"))
		var raw_prereqs: Variant = t_dict.get("prereqs", [])
		if raw_prereqs is Array:
			for pr_v: Variant in (raw_prereqs as Array):
				var pid: String = String(pr_v)
				if not _node_positions.has(pid):
					continue
				var src_pos: Vector2 = _node_positions[pid] as Vector2
				var col: Color = Color(0.42, 0.45, 0.50, 0.70)
				if dst_state == "completed":
					col = Color(0.42, 0.80, 0.54, 0.95)
				elif dst_state == "researching" or dst_state == "available":
					col = Color(0.89, 0.77, 0.49, 0.90)
				conns.append({
					"from": src_pos + Vector2(NODE_W, NODE_H * 0.5),
					"to": dst_pos + Vector2(0.0, NODE_H * 0.5),
					"color": col,
					"width": 2.8 if dst_state != "locked" else 2.0,
				})
	_connector_layer.set_connections(conns)


func _make_tech_card(nat: NationData, t_dict: Dictionary, state: String) -> PanelContainer:
	var tid: String = String(t_dict.get("id", ""))
	var t_name: String = String(t_dict.get("name", tid))
	var cost: int = int(t_dict.get("cost_rp", 30))
	var turns: int = TechEngine.get_turns_remaining(_world, nat, tid)

	var card: PanelContainer = PanelContainer.new()
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(2)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 6.0
	sb.content_margin_bottom = 6.0
	match state:
		"completed":
			sb.bg_color = Color(0.11, 0.22, 0.16, 0.96)
			sb.border_color = Color(0.38, 0.78, 0.50, 1.0)
		"researching":
			sb.bg_color = Color(0.24, 0.20, 0.10, 0.98)
			sb.border_color = Color(0.95, 0.80, 0.42, 1.0)
		"available":
			sb.bg_color = Color(0.13, 0.16, 0.22, 0.96)
			sb.border_color = Color(0.77, 0.63, 0.35, 1.0)
		_:
			sb.bg_color = Color(0.09, 0.10, 0.13, 0.90)
			sb.border_color = Color(0.30, 0.33, 0.38, 0.75)
	card.add_theme_stylebox_override("panel", sb)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 3)
	card.add_child(vb)

	var title: Label = Label.new()
	title.text = "T%d  %s" % [int(t_dict.get("tier", 1)), t_name]
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_size_override("font_size", 11)
	title.add_theme_color_override("font_color", Color(0.94, 0.90, 0.80, 1.0) if state != "locked" else Color(0.55, 0.58, 0.63, 1.0))
	vb.add_child(title)

	var desc: Label = Label.new()
	desc.text = String(t_dict.get("description", ""))
	desc.add_theme_font_size_override("font_size", 9)
	desc.add_theme_color_override("font_color", Color(0.74, 0.78, 0.82, 1.0) if state != "locked" else Color(0.45, 0.48, 0.52, 1.0))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(desc)

	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(0.0, 48.0)
	btn.add_theme_font_size_override("font_size", 11)
	match state:
		"completed":
			btn.text = "COMPLETED"
			btn.disabled = true
		"researching":
			btn.text = "ACTIVE (%dT left)" % turns
			btn.disabled = true
		"available":
			btn.text = "Research (%d RP • %dT)" % [cost, turns]
			btn.pressed.connect(func() -> void: EventBus.tech_selected.emit(tid))
		_:
			btn.text = "LOCKED (%d RP)" % cost
			btn.disabled = true
	vb.add_child(btn)
	return card
