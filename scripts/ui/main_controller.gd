class_name MainController
extends Node
## Composition root for Sovereign Front (Phases 1-5).
## Wires GameSession / DataLoader -> WorldState -> WorldMap -> War-Room HUD, Modals,
## Save/Load, Pause Menu, Onboarding, Android Back/Pause handling, and AI Peace Offers.

@onready var _world_map: WorldMap = $WorldMap
@onready var _game_hud: GameHUD = $HUD/SafeArea/RootLayout/GameHUD
@onready var _hint_banner: PanelContainer = $HUD/SafeArea/RootLayout/HintBanner
@onready var _inspector: ProvinceInspector = $HUD/SafeArea/RootLayout/ProvinceInspector

@onready var _onboarding_overlay: OnboardingOverlay = $ModalsLayer/ModalRoot/OnboardingOverlay
@onready var _tech_modal: TechTreeModal = $ModalsLayer/ModalRoot/TechTreeModal
@onready var _policy_modal: PolicyModal = $ModalsLayer/ModalRoot/PolicyModal
@onready var _diplomacy_modal: DiplomacyModal = $ModalsLayer/ModalRoot/DiplomacyModal
@onready var _peace_modal: PeaceConferenceModal = $ModalsLayer/ModalRoot/PeaceConferenceModal
@onready var _ledger_modal: LedgerModal = $ModalsLayer/ModalRoot/LedgerModal
@onready var _event_popup: EventPopup = $ModalsLayer/ModalRoot/EventPopup
@onready var _pause_modal: PauseMenuModal = $ModalsLayer/ModalRoot/PauseMenuModal
@onready var _saveload_modal: SaveLoadModal = $ModalsLayer/ModalRoot/SaveLoadModal
@onready var _settings_modal: SettingsModal = $ModalsLayer/ModalRoot/SettingsModal

@onready var _war_dialog: PanelContainer = $ModalsLayer/ModalRoot/WarConfirmDialog
@onready var _war_msg: Label = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Message
@onready var _cancel_war_btn: Button = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Buttons/CancelWarBtn
@onready var _confirm_war_btn: Button = $ModalsLayer/ModalRoot/WarConfirmDialog/VBox/Buttons/ConfirmWarBtn

@onready var _peace_offer_dialog: PanelContainer = $ModalsLayer/ModalRoot/AIPeaceOfferDialog
@onready var _peace_offer_msg: Label = $ModalsLayer/ModalRoot/AIPeaceOfferDialog/VBox/Message
@onready var _peace_decline_btn: Button = $ModalsLayer/ModalRoot/AIPeaceOfferDialog/VBox/Buttons/DeclineBtn
@onready var _peace_conf_btn: Button = $ModalsLayer/ModalRoot/AIPeaceOfferDialog/VBox/Buttons/ConferenceBtn
@onready var _peace_accept_btn: Button = $ModalsLayer/ModalRoot/AIPeaceOfferDialog/VBox/Buttons/AcceptWhiteBtn

var _world: WorldState = null
var _pending_war_order: Dictionary = {}
var _active_peace_offer: Dictionary = {}
var _active_mods: PackedStringArray = PackedStringArray()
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

	EventBus.open_pause_menu_requested.connect(func() -> void: _pause_modal.open_modal())
	EventBus.open_save_load_modal_requested.connect(func(allow_save: bool) -> void: _saveload_modal.open_modal(_world, allow_save))
	EventBus.open_settings_modal_requested.connect(func() -> void: _settings_modal.open_modal())
	EventBus.return_to_title_requested.connect(_return_to_title)

	_pause_modal.save_requested.connect(func() -> void: _saveload_modal.open_modal(_world, true))
	_pause_modal.load_requested.connect(func() -> void: _saveload_modal.open_modal(_world, true))
	_pause_modal.settings_requested.connect(func() -> void: _settings_modal.open_modal())
	_pause_modal.return_to_title_requested.connect(_return_to_title)

	_saveload_modal.slot_loaded.connect(_on_save_slot_loaded)
	_saveload_modal.slot_saved.connect(func(slot_id: String) -> void:
		EventBus.status_message.emit("Saved campaign to %s" % slot_id.to_upper())
	)

	_cancel_war_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		_war_dialog.visible = false
		_pending_war_order.clear()
	)
	_confirm_war_btn.pressed.connect(_on_confirm_war_pressed)

	_peace_decline_btn.pressed.connect(_on_peace_offer_declined)
	_peace_conf_btn.pressed.connect(_on_peace_offer_conference)
	_peace_accept_btn.pressed.connect(_on_peace_offer_white_peace)

	if not _initialize_world_from_session():
		return

	_parse_preview_flag()
	if _capture_path == "" and (not GameSession.onboarding_completed) and _world.turn_number == 1:
		_onboarding_overlay.open_tutorial()


func _initialize_world_from_session() -> bool:
	_active_mods = GameSession.active_mods.duplicate()
	var loaded_world: WorldState = GameSession.consume_loaded_world()
	if loaded_world != null and GameSession.launch_mode == "load":
		_world = loaded_world
	else:
		_world = DataLoader.load_world_state(GameSession.scenario_id, _active_mods)
		if _world == null:
			push_error("MainController: Failed to load scenario '%s'." % GameSession.scenario_id)
			return false
		if GameSession.launch_mode == "new":
			if _world.nations.has(GameSession.player_nation_id):
				_world.player_nation_id = GameSession.player_nation_id
			_world.ai_difficulty = GameSession.ai_difficulty
			_world.fog_of_war_enabled = GameSession.fog_of_war_enabled
			FogEngine.compute_visibility(_world, _world.player_nation_id)
			TurnEngine.compute_economy_preview(_world)

	_bind_world_to_views()
	if not GameSession.pending_warnings.is_empty():
		EventBus.status_message.emit(GameSession.pending_warnings[0])
		GameSession.pending_warnings.clear()
	return true


func _bind_world_to_views() -> void:
	if _world == null:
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

	var loaded_ok: bool = _world_map.load_world(_world, _active_mods)
	if not loaded_ok:
		push_error("MainController: Failed loading map textures for scenario '%s'." % _world.scenario_id)
		return

	EventBus.scenario_loaded.emit(_world.scenario_id)
	EventBus.world_state_changed.emit()


func _on_save_slot_loaded(loaded_world: WorldState, slot_id: String) -> void:
	if loaded_world == null:
		return
	_world = loaded_world
	_active_mods = PackedStringArray()
	_bind_world_to_views()
	EventBus.campaign_loaded_from_slot.emit(slot_id)
	EventBus.status_message.emit("Loaded %s (Turn %d)" % [slot_id.to_upper(), _world.turn_number])


func _return_to_title() -> void:
	if _world != null:
		SaveManager.autosave_rolling(_world)
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		if _world != null:
			SaveManager.autosave_rolling(_world)
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if _world != null:
			SaveManager.autosave_rolling(_world)
		_handle_back_action()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and (not ke.echo) and ke.keycode == KEY_ESCAPE:
			_handle_back_action()
			get_viewport().set_input_as_handled()


func _handle_back_action() -> void:
	# Priority order: close topmost modal -> cancel targeting -> deselect province -> open Pause Menu.
	if _settings_modal.visible:
		_settings_modal.close_modal()
	elif _saveload_modal.visible:
		_saveload_modal.close_modal()
	elif _pause_modal.visible:
		_pause_modal.close_modal()
	elif _war_dialog.visible:
		_war_dialog.visible = false
		_pending_war_order.clear()
	elif _peace_offer_dialog.visible:
		_on_peace_offer_declined()
	elif _event_popup.visible:
		return
	elif _peace_modal.visible:
		_peace_modal.visible = false
	elif _ledger_modal.visible:
		_ledger_modal.visible = false
	elif _diplomacy_modal.visible:
		_diplomacy_modal.visible = false
	elif _policy_modal.visible:
		_policy_modal.visible = false
	elif _tech_modal.visible:
		_tech_modal.visible = false
	elif _onboarding_overlay.visible:
		_onboarding_overlay.close_tutorial()
	elif _world_map._targeting_active:
		EventBus.order_targeting_cancelled.emit()
	elif _inspector.visible:
		EventBus.province_selected.emit(-1)
	else:
		_pause_modal.open_modal()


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
	if _world.turn_number % 3 == 0:
		SaveManager.autosave_rolling(_world)

	EventBus.turn_resolved.emit(_world.turn_number, reports)
	EventBus.map_palette_dirty.emit()
	EventBus.orders_changed.emit()
	EventBus.units_changed.emit()
	EventBus.world_state_changed.emit()
	EventBus.status_message.emit("Turn %d (%s) - %d battle(s)" % [_world.turn_number, _world.get_date_string(), reports.size()])

	if not _world.pending_events.is_empty():
		_event_popup.show_event(_world.pending_events[0])
	else:
		_check_pending_peace_offers()


func _check_pending_peace_offers() -> void:
	if _world == null or _world.pending_peace_offers.is_empty():
		return
	if _peace_offer_dialog.visible or _peace_modal.visible:
		return
	var offer: Dictionary = _world.pending_peace_offers[0]
	var enemy_id: String = String(offer.get("nation_id", ""))
	if not DiplomacyEngine.is_at_war(_world, _world.player_nation_id, enemy_id):
		_world.pending_peace_offers.remove_at(0)
		return
	_active_peace_offer = offer
	var e_nat: NationData = _world.get_nation(enemy_id)
	var e_name: String = e_nat.name if e_nat != null else enemy_id.to_upper()
	var p_ws: int = DiplomacyEngine.calculate_war_score(_world, _world.player_nation_id, enemy_id)
	_peace_offer_msg.text = "%s proposes ending hostilities.\nCurrent War Score in your favor: %+d%%\n\nAccept a White Peace, open the Peace Conference, or decline to keep fighting." % [e_name, p_ws]
	_peace_offer_dialog.visible = true
	EventBus.peace_offer_received.emit(offer)


func _on_peace_offer_declined() -> void:
	EventBus.ui_click_sfx.emit()
	_peace_offer_dialog.visible = false
	if _world != null and (not _world.pending_peace_offers.is_empty()):
		_world.pending_peace_offers.remove_at(0)
	_active_peace_offer.clear()


func _on_peace_offer_conference() -> void:
	EventBus.ui_click_sfx.emit()
	_peace_offer_dialog.visible = false
	var enemy_id: String = String(_active_peace_offer.get("nation_id", ""))
	if _world != null and (not _world.pending_peace_offers.is_empty()):
		_world.pending_peace_offers.remove_at(0)
	_active_peace_offer.clear()
	if enemy_id != "":
		EventBus.open_peace_conference_requested.emit(enemy_id)


func _on_peace_offer_white_peace() -> void:
	EventBus.ui_click_sfx.emit()
	_peace_offer_dialog.visible = false
	var enemy_id: String = String(_active_peace_offer.get("nation_id", ""))
	if _world != null and (not _world.pending_peace_offers.is_empty()):
		_world.pending_peace_offers.remove_at(0)
	_active_peace_offer.clear()
	if _world != null and enemy_id != "":
		var res: Dictionary = DiplomacyEngine.execute_peace_treaty(_world, _world.player_nation_id, enemy_id, PackedInt32Array(), false, false)
		if bool(res.get("ok", false)):
			EventBus.victory_chime_sfx.emit()
			EventBus.map_palette_dirty.emit()
			EventBus.units_changed.emit()
			EventBus.world_state_changed.emit()
			EventBus.status_message.emit("White Peace signed with %s." % enemy_id.to_upper())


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
		EventBus.war_declared_sfx.emit()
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
		EventBus.status_message.emit("Order queued -> #%d" % target_province_id)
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
		EventBus.ui_click_sfx.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Research started: %s" % tech_id.replace("_", " ").capitalize())
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot research")))


func _on_policy_activated(policy_id: String) -> void:
	if _world == null:
		return
	var res: Dictionary = PolicyEngine.activate_policy(_world, _world.player_nation_id, policy_id)
	if bool(res.get("ok", false)):
		EventBus.ui_click_sfx.emit()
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
		EventBus.ui_click_sfx.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Event resolved: %s" % String(res.get("choice_label", "")))
		if not _world.pending_events.is_empty():
			_event_popup.show_event(_world.pending_events[0])
		else:
			_check_pending_peace_offers()
