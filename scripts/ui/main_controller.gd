class_name MainController
extends Node
## Composition root for Sovereign Front (Phase 3).
## Wires DataLoader -> WorldState -> WorldMap -> War-Room HUD & Modals via EventBus.

@onready var _world_map: WorldMap = $WorldMap
@onready var _game_hud: GameHUD = $HUD/SafeArea/RootLayout/GameHUD
@onready var _hint_banner: PanelContainer = $HUD/SafeArea/RootLayout/HintBanner
@onready var _inspector: ProvinceInspector = $HUD/SafeArea/RootLayout/ProvinceInspector

@onready var _tech_modal: TechTreeModal = $ModalsLayer/ModalRoot/TechTreeModal
@onready var _policy_modal: PolicyModal = $ModalsLayer/ModalRoot/PolicyModal
@onready var _diplomacy_modal: DiplomacyModal = $ModalsLayer/ModalRoot/DiplomacyModal
@onready var _peace_modal: PeaceConferenceModal = $ModalsLayer/ModalRoot/PeaceConferenceModal
@onready var _ledger_modal: LedgerModal = $ModalsLayer/ModalRoot/LedgerModal
@onready var _event_popup: EventPopup = $ModalsLayer/ModalRoot/EventPopup

@onready var _war_dialog: PanelContainer = $ModalsLayer/ModalRoot/WarConfirmDialog
@onready var _war_msg: Label = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Message
@onready var _cancel_war_btn: Button = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Buttons/CancelWarBtn
@onready var _confirm_war_btn: Button = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Buttons/ConfirmWarBtn

var _world: WorldState = null
var _pending_war_order: Dictionary = {}
var _capture_path: String = ""
var _preview_mode: String = "mapmodes"
var _capture_frames_left: int = -1


func _ready() -> void:
	EventBus.province_selected.connect(_on_province_selected)
	EventBus.end_turn_requested.connect(_on_end_turn_requested)
	EventBus.recruit_requested.connect(_on_recruit_requested)
	EventBus.build_requested.connect(_on_build_requested)
	EventBus.order_target_chosen.connect(_on_order_target_chosen)
	EventBus.order_cancel_requested.connect(_on_order_cancel_requested)

	EventBus.tech_selected.connect(_on_tech_selected)
	EventBus.policy_activated.connect(_on_policy_activated)
	EventBus.diplomacy_action_requested.connect(_on_diplomacy_action_requested)
	EventBus.peace_treaty_signed.connect(_on_peace_treaty_signed)
	EventBus.event_choice_selected.connect(_on_event_choice_selected)

	_cancel_war_btn.pressed.connect(func() -> void:
		_war_dialog.visible = false
		_pending_war_order.clear()
	)
	_confirm_war_btn.pressed.connect(_on_confirm_war_pressed)

	_world = DataLoader.load_world_state("default")
	if _world == null:
		push_error("MainController: Failed to load default scenario.")
		return

	var validation: Dictionary = _world.validate_graph()
	if not bool(validation.get("valid", false)):
		push_warning("MainController: Graph validation issues: %s" % [str(validation.get("errors", []))])

	_game_hud.set_world(_world)
	_inspector.set_world(_world)
	_tech_modal.set_world(_world)
	_policy_modal.set_world(_world)
	_diplomacy_modal.set_world(_world)
	_peace_modal.set_world(_world)
	_ledger_modal.set_world(_world)

	var loaded_ok: bool = _world_map.load_world(_world)
	if not loaded_ok:
		push_error("MainController: Failed loading map textures from res://scenarios/default/")
		return

	EventBus.scenario_loaded.emit(_world.scenario_id)
	_parse_preview_flag()


func _parse_preview_flag() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-mode="):
			_preview_mode = arg.substr("--preview-mode=".length())
		elif arg.begins_with("--capture-preview="):
			_capture_path = arg.substr("--capture-preview=".length())
			_capture_frames_left = 12
	if _capture_path != "":
		_setup_preview_state()


func _setup_preview_state() -> void:
	if _world == null:
		return
	if _preview_mode == "ledger":
		for _i: int in range(6):
			TurnEngine.execute_turn(_world)
		EventBus.map_palette_dirty.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		_ledger_modal.open_modal("graphs")
	elif _preview_mode == "mapmodes":
		_world.fog_of_war_enabled = true
		FogEngine.compute_visibility(_world, _world.player_nation_id)
		EventBus.fog_of_war_toggled.emit(true)
		EventBus.map_mode_changed.emit(PaletteEncoder.MODE_DIPLOMACY)
	else:
		var nat: NationData = _world.get_nation(_world.player_nation_id)
		if nat != null:
			TechEngine.start_research(_world, nat.id, "trench_warfare")
			nat.tech_progress = 15.0
			EventBus.world_state_changed.emit()
		_tech_modal.open_modal()


func _process(_delta: float) -> void:
	if _capture_frames_left > 0:
		_capture_frames_left -= 1
		if _capture_frames_left == 0 and _capture_path != "":
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_capture_path)
				print("MainController: Saved preview screenshot to %s (%dx%d)" % [_capture_path, img.get_width(), img.get_height()])
			get_tree().quit(0)


func _on_province_selected(province_id: int) -> void:
	_hint_banner.visible = province_id <= 0


func _on_end_turn_requested() -> void:
	if _world == null:
		return
	var reports: Array[Dictionary] = TurnEngine.execute_turn(_world)
	EventBus.turn_resolved.emit(_world.turn_number, reports)
	EventBus.map_palette_dirty.emit()
	EventBus.orders_changed.emit()
	EventBus.units_changed.emit()
	EventBus.world_state_changed.emit()
	EventBus.status_message.emit("Turn %d (%s) — %d battle(s)" % [_world.turn_number, _world.get_date_string(), reports.size()])

	# Auto-open any newly triggered player event popup.
	if not _world.pending_events.is_empty():
		_event_popup.show_event(_world.pending_events[0])


func _on_recruit_requested(province_id: int, unit_type: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TurnEngine.recruit_unit(_world, _world.player_nation_id, province_id, unit_type)
	if bool(res.get("ok", false)):
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Recruited %s" % unit_type.capitalize())
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot recruit")))


func _on_build_requested(province_id: int, building_type: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TurnEngine.construct_building(_world, _world.player_nation_id, province_id, building_type)
	if bool(res.get("ok", false)):
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Upgraded %s to Lvl %d" % [building_type.capitalize(), int(res.get("new_level", 1))])
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot construct")))


func _on_order_target_chosen(unit_id: String, order_type: String, target_province_id: int, mission: String) -> void:
	if _world == null:
		return
	var target_prov: ProvinceData = _world.get_province(target_province_id)
	if order_type == OrderData.TYPE_MOVE_ARMY or order_type == OrderData.TYPE_AMPHIBIOUS_ASSAULT:
		var access: Dictionary = DiplomacyEngine.can_enter_province(_world, _world.player_nation_id, target_prov)
		if not bool(access.get("allowed", false)) and bool(access.get("needs_war", false)):
			var enemy_id: String = String(access.get("target_nation", ""))
			var enemy_nat: NationData = _world.get_nation(enemy_id)
			_pending_war_order = {
				"unit_id": unit_id,
				"order_type": order_type,
				"target_province_id": target_province_id,
				"target_nation_id": enemy_id,
			}
			_war_msg.text = "Province %s is controlled by %s.\nDeclare war to authorize this assault?" % [
				target_prov.name if target_prov != null else "#%d" % target_province_id,
				enemy_nat.name if enemy_nat != null else enemy_id.to_upper()
			]
			_war_dialog.visible = true
			return

	_queue_player_order(unit_id, order_type, target_province_id, mission)


func _on_confirm_war_pressed() -> void:
	_war_dialog.visible = false
	if _pending_war_order.is_empty() or _world == null:
		return
	var enemy_id: String = String(_pending_war_order.get("target_nation_id", ""))
	var war_res: Dictionary = DiplomacyEngine.declare_war(_world, _world.player_nation_id, enemy_id)
	if bool(war_res.get("ok", false)):
		_queue_player_order(
			String(_pending_war_order.get("unit_id", "")),
			String(_pending_war_order.get("order_type", OrderData.TYPE_MOVE_ARMY)),
			int(_pending_war_order.get("target_province_id", -1)),
			""
		)
		EventBus.world_state_changed.emit()
	else:
		EventBus.status_message.emit(String(war_res.get("reason", "Cannot declare war")))
	_pending_war_order.clear()


func _queue_player_order(unit_id: String, order_type: String, target_province_id: int, mission: String) -> void:
	var ord: OrderData = OrderData.new()
	ord.nation_id = _world.player_nation_id
	ord.unit_id = unit_id
	ord.order_type = order_type
	ord.to_province_id = target_province_id
	ord.mission = mission
	if _world.queue_order(ord):
		EventBus.orders_changed.emit()
		EventBus.status_message.emit("Order queued → #%d" % target_province_id)
	else:
		EventBus.status_message.emit("Invalid order target")


func _on_order_cancel_requested(unit_id: String) -> void:
	if _world == null:
		return
	if _world.cancel_order_for_unit(unit_id):
		EventBus.orders_changed.emit()
		EventBus.status_message.emit("Order cancelled")


func _on_tech_selected(tech_id: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TechEngine.start_research(_world, _world.player_nation_id, tech_id)
	if bool(res.get("ok", false)):
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Research started: %s" % tech_id.replace("_", " ").capitalize())
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot research")))


func _on_policy_activated(policy_id: String) -> void:
	if _world == null:
		return
	var res: Dictionary = PolicyEngine.activate_policy(_world, _world.player_nation_id, policy_id)
	if bool(res.get("ok", false)):
		TurnEngine.compute_economy_preview(_world)
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Enacted: %s" % policy_id.replace("_", " ").capitalize())
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot enact policy")))


func _on_diplomacy_action_requested(target_nation_id: String, action: String) -> void:
	if _world == null:
		return
	var res: Dictionary = {"ok": false, "reason": "Unknown action"}
	match action:
		"improve":
			res = DiplomacyEngine.improve_relations(_world, _world.player_nation_id, target_nation_id)
		"ally":
			res = DiplomacyEngine.propose_pact(_world, _world.player_nation_id, target_nation_id, DiplomacyEngine.STATUS_ALLIED)
		"war":
			res = DiplomacyEngine.declare_war(_world, _world.player_nation_id, target_nation_id)
	TurnEngine.compute_economy_preview(_world)
	EventBus.world_state_changed.emit()
	EventBus.status_message.emit(String(res.get("reason", "")))


func _on_peace_treaty_signed(
	loser_id: String,
	annexed_provinces: PackedInt32Array,
	demand_reparations: bool,
	demand_vassalize: bool
) -> void:
	if _world == null:
		return
	var res: Dictionary = DiplomacyEngine.execute_peace_treaty(
		_world, _world.player_nation_id, loser_id, annexed_provinces, demand_reparations, demand_vassalize
	)
	if bool(res.get("ok", false)):
		EventBus.map_palette_dirty.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Peace signed! Annexed %d province(s)." % int(res.get("annexed_count", 0)))
	else:
		EventBus.status_message.emit(String(res.get("reason", "Peace treaty failed")))


func _on_event_choice_selected(event_id: String, choice_index: int) -> void:
	if _world == null:
		return
	var res: Dictionary = EventEngine.apply_choice(_world, _world.player_nation_id, event_id, choice_index)
	if bool(res.get("ok", false)):
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Event resolved: %s" % String(res.get("choice_label", "")))
		if not _world.pending_events.is_empty():
			_event_popup.show_event(_world.pending_events[0])
