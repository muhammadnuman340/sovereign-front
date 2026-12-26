class_name DiplomacyModal
extends PanelContainer
## Deep Diplomacy ledger listing all foreign nations, relations, War Score, and actions.

@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _list: VBoxContainer = $VBox/Scroll/NationsList

var _world: WorldState = null


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(_on_close_pressed)
	EventBus.open_diplomacy_modal_requested.connect(open_modal)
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
	for child: Node in _list.get_children():
		child.queue_free()
	if _world == null:
		return

	var player_id: String = _world.player_nation_id
	for nat_id: String in _world.ordered_nation_ids:
		if nat_id == player_id:
			continue
		var nat: NationData = _world.get_nation(nat_id)
		if nat == null:
			continue
		_list.add_child(_build_nation_row(player_id, nat))


func _build_nation_row(player_id: String, nat: NationData) -> PanelContainer:
	var card: PanelContainer = PanelContainer.new()
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	card.add_child(row)

	var badge: FlagBadge = FlagBadge.new()
	badge.custom_minimum_size = Vector2(48.0, 32.0)
	badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge.set_nation(nat)
	row.add_child(badge)

	var rec: Dictionary = DiplomacyEngine.get_relation_record(_world, player_id, nat.id)
	var status: String = String(rec.get("status", DiplomacyEngine.STATUS_NEUTRAL))
	var rel: int = int(rec.get("relations", 0))

	var info: VBoxContainer = VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	var name_lbl: Label = Label.new()
	name_lbl.text = "%s  (%s)" % [nat.name.to_upper(), nat.ideology.capitalize()]
	name_lbl.add_theme_font_size_override("font_size", 13)
	info.add_child(name_lbl)

	var sub_lbl: Label = Label.new()
	if status == DiplomacyEngine.STATUS_AT_WAR:
		var ws: int = DiplomacyEngine.calculate_war_score(_world, player_id, nat.id)
		sub_lbl.text = "AT WAR  •  War Score: %s%d%%  •  Relations: %d" % ["+" if ws >= 0 else "", ws, rel]
		sub_lbl.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
	elif status == DiplomacyEngine.STATUS_TRUCE:
		sub_lbl.text = "TRUCE until Turn %d  •  Relations: %d" % [int(rec.get("truce_until_turn", 0)), rel]
		sub_lbl.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
	else:
		sub_lbl.text = "%s  •  Relations: %s%d  •  %d provs" % [status, "+" if rel >= 0 else "", rel, _world.get_nation_provinces(nat.id).size()]
		sub_lbl.add_theme_color_override("font_color", Color(0.66, 0.72, 0.78, 1.0))
	sub_lbl.add_theme_font_size_override("font_size", 11)
	info.add_child(sub_lbl)
	row.add_child(info)

	var tid: String = nat.id
	if status == DiplomacyEngine.STATUS_AT_WAR:
		var peace_btn: Button = Button.new()
		peace_btn.custom_minimum_size = Vector2(168.0, 48.0)
		peace_btn.text = "Peace Conference"
		peace_btn.pressed.connect(func() -> void:
			visible = false
			EventBus.open_peace_conference_requested.emit(tid)
		)
		row.add_child(peace_btn)
	else:
		var imp_btn: Button = Button.new()
		imp_btn.custom_minimum_size = Vector2(118.0, 48.0)
		imp_btn.text = "Improve ($25)"
		imp_btn.pressed.connect(func() -> void: EventBus.diplomacy_action_requested.emit(tid, "improve"))
		row.add_child(imp_btn)

		var ally_btn: Button = Button.new()
		ally_btn.custom_minimum_size = Vector2(96.0, 48.0)
		ally_btn.text = "Ally" if status != DiplomacyEngine.STATUS_ALLIED else "Allied"
		ally_btn.disabled = status == DiplomacyEngine.STATUS_ALLIED or status == DiplomacyEngine.STATUS_VASSAL
		ally_btn.pressed.connect(func() -> void: EventBus.diplomacy_action_requested.emit(tid, "ally"))
		row.add_child(ally_btn)

		var war_btn: Button = Button.new()
		war_btn.custom_minimum_size = Vector2(112.0, 48.0)
		war_btn.text = "Declare War"
		war_btn.disabled = status == DiplomacyEngine.STATUS_TRUCE and int(rec.get("truce_until_turn", 0)) > _world.turn_number
		war_btn.pressed.connect(func() -> void: EventBus.diplomacy_action_requested.emit(tid, "war"))
		row.add_child(war_btn)

	return card
