class_name PolicyModal
extends PanelContainer
## Ideology, Stability, War Exhaustion & timed National Policies modal.

@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _ideo_title: Label = $VBox/IdeoPanel/IdeoRow/IdeoText/IdeoTitle
@onready var _ideo_desc: Label = $VBox/IdeoPanel/IdeoRow/IdeoText/IdeoDesc
@onready var _stab_label: Label = $VBox/IdeoPanel/IdeoRow/Meters/StabLabel
@onready var _stab_bar: ProgressBar = $VBox/IdeoPanel/IdeoRow/Meters/StabBar
@onready var _exh_label: Label = $VBox/IdeoPanel/IdeoRow/Meters/ExhLabel
@onready var _exh_bar: ProgressBar = $VBox/IdeoPanel/IdeoRow/Meters/ExhBar
@onready var _policies_grid: GridContainer = $VBox/Scroll/PoliciesGrid

var _world: WorldState = null


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(_on_close_pressed)
	EventBus.open_policy_modal_requested.connect(open_modal)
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

	var ideo: Dictionary = PolicyEngine.get_ideology_def(_world, nat.ideology)
	_ideo_title.text = "IDEOLOGY: %s" % String(ideo.get("name", nat.ideology.capitalize())).to_upper()
	_ideo_desc.text = String(ideo.get("description", ""))

	var stab_pct: int = int(round(nat.stability * 100.0))
	var exh_pct: int = int(round(nat.war_exhaustion * 100.0))
	_stab_label.text = "STABILITY: %d%%" % stab_pct
	_stab_bar.value = float(stab_pct)
	_exh_label.text = "WAR EXHAUSTION: %d%%" % exh_pct
	_exh_bar.value = float(exh_pct)

	for child: Node in _policies_grid.get_children():
		child.queue_free()

	for p_def: Dictionary in PolicyEngine.get_all_policies(_world):
		_policies_grid.add_child(_build_policy_card(nat, p_def))


func _build_policy_card(nat: NationData, p_def: Dictionary) -> PanelContainer:
	var pid: String = String(p_def.get("id", ""))
	var card: PanelContainer = PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(360.0, 138.0)

	var vb: VBoxContainer = VBoxContainer.new()
	vb.add_theme_constant_override("separation", 5)
	card.add_child(vb)

	var rem: int = int(nat.active_policies.get(pid, 0))
	var cd: int = int(nat.policy_cooldowns.get(pid, 0))

	var title_row: HBoxContainer = HBoxContainer.new()
	var title: Label = Label.new()
	title.text = String(p_def.get("name", pid)).to_upper()
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.92, 0.78, 0.48, 1.0) if rem > 0 else Color(0.93, 0.89, 0.78, 1.0))
	title_row.add_child(title)

	var status_lbl: Label = Label.new()
	status_lbl.add_theme_font_size_override("font_size", 11)
	if rem > 0:
		status_lbl.text = "ACTIVE (%dT)" % rem
		status_lbl.add_theme_color_override("font_color", Color(0.45, 0.86, 0.58, 1.0))
	elif cd > 0:
		status_lbl.text = "COOLDOWN (%dT)" % cd
		status_lbl.add_theme_color_override("font_color", Color(0.94, 0.58, 0.44, 1.0))
	else:
		status_lbl.text = "READY (%dT)" % int(p_def.get("duration_turns", 5))
		status_lbl.add_theme_color_override("font_color", Color(0.60, 0.65, 0.71, 1.0))
	title_row.add_child(status_lbl)
	vb.add_child(title_row)

	var desc: Label = Label.new()
	desc.text = String(p_def.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", Color(0.76, 0.80, 0.85, 1.0))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(desc)

	var cost_t: int = int(p_def.get("cost_treasury", 0))
	var cost_s: int = int(round(float(p_def.get("cost_stability", 0.0)) * 100.0))
	var chk: Dictionary = PolicyEngine.can_activate_policy(_world, nat.id, pid)

	var btn: Button = Button.new()
	btn.custom_minimum_size = Vector2(0.0, 48.0)
	if bool(chk.get("ok", false)):
		btn.text = "Enact  ($%d%s)" % [cost_t, " • -%d%% Stab" % cost_s if cost_s > 0 else ""]
		btn.disabled = false
	else:
		btn.text = String(chk.get("reason", "Unavailable"))
		btn.disabled = true
	btn.pressed.connect(func() -> void: EventBus.policy_activated.emit(pid))
	vb.add_child(btn)
	return card
