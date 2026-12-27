class_name MainController
extends Node
## Composition root for Sovereign Front (Phases 1-5).
## Wires GameSession / DataLoader -> WorldState -> WorldMap -> War-Room HUD, Modals,
## Save/Load, Pause Menu, Onboarding, Android Back/Pause handling, and AI Peace Offers.

@onready var _world_map: WorldMap = $WorldMap
@onready var _game_hud: GameHUD = $HUD/SafeArea/RootLayout/GameHUD
@onready var _hint_banner: PanelContainer = $HUD/SafeArea/RootLayout/HintBanner
@onready var _inspector: ProvinceInspector = $HUD/SafeArea/RootLayout/ProvinceInspector
@onready var _map_mode_bar: MapModeBar = $HUD/SafeArea/MapModeOverlay/MapModeBar

@onready var _onboarding_overlay: OnboardingOverlay = $ModalsLayer/ModalRoot/OnboardingOverlay
@onready var _modal_dimmer: ColorRect = $ModalsLayer/ModalRoot/ModalDimmer
@onready var _tech_modal: TechTreeModal = $ModalsLayer/ModalRoot/TechTreeModal
@onready var _policy_modal: PolicyModal = $ModalsLayer/ModalRoot/PolicyModal
@onready var _diplomacy_modal: DiplomacyModal = $ModalsLayer/ModalRoot/DiplomacyModal
@onready var _peace_modal: PeaceConferenceModal = $ModalsLayer/ModalRoot/PeaceConferenceModal
@onready var _ledger_modal: LedgerModal = $ModalsLayer/ModalRoot/LedgerModal
@onready var _event_popup: EventPopup = $ModalsLayer/ModalRoot/EventPopup
@onready var _pause_modal: PauseMenuModal = $ModalsLayer/ModalRoot/PauseMenuModal
@onready var _saveload_modal: SaveLoadModal = $ModalsLayer/ModalRoot/SaveLoadModal
@onready var _settings_modal: SettingsModal = $ModalsLayer/ModalRoot/SettingsModal
@onready var _outcome_modal: CampaignOutcomeModal = $ModalsLayer/ModalRoot/CampaignOutcomeModal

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
var _outcome_shown: bool = false
var _capture_path: String = ""
var _preview_mode: String = "mapmodes"
var _preview_inspector_tab: String = ""
var _preview_fog_off: bool = false
var _capture_frames_left: int = -1
var _observer_auto: bool = false
var _observer_timer: float = 0.0
var _idle_cycle_idx: int = 0


func _ready() -> void:
	EventBus.province_selected.connect(_on_province_selected)
	EventBus.end_turn_requested.connect(_on_end_turn_requested)
	EventBus.recruit_requested.connect(_on_recruit_requested)
	EventBus.build_requested.connect(_on_build_requested)
	EventBus.order_target_chosen.connect(_on_order_target_chosen)
	EventBus.order_cancel_requested.connect(_on_order_cancel_requested)
	EventBus.army_split_requested.connect(_on_army_split_requested)
	EventBus.army_disband_requested.connect(_on_army_disband_requested)
	EventBus.next_idle_army_requested.connect(_on_next_idle_army_requested)

	EventBus.tech_selected.connect(_on_tech_selected)
	EventBus.policy_activated.connect(_on_policy_activated)
	EventBus.diplomacy_action_requested.connect(_on_diplomacy_action_requested)
	EventBus.peace_treaty_signed.connect(_on_peace_treaty_signed)
	EventBus.event_choice_selected.connect(_on_event_choice_selected)

	EventBus.open_pause_menu_requested.connect(_on_open_pause_menu)
	EventBus.open_save_load_modal_requested.connect(_on_open_save_load_modal)
	EventBus.open_settings_modal_requested.connect(_on_open_settings_modal)
	EventBus.return_to_title_requested.connect(_return_to_title)

	_pause_modal.save_requested.connect(_on_pause_open_save_load)
	_pause_modal.load_requested.connect(_on_pause_open_save_load)
	_pause_modal.settings_requested.connect(_on_open_settings_modal)
	_pause_modal.return_to_title_requested.connect(_return_to_title)

	_saveload_modal.slot_loaded.connect(_on_save_slot_loaded)
	_saveload_modal.slot_saved.connect(_on_save_slot_saved)

	_outcome_modal.continue_requested.connect(_on_outcome_continue)
	_outcome_modal.return_to_title_requested.connect(_return_to_title)

	_inspector.visibility_changed.connect(_on_inspector_visibility_changed)
	_on_inspector_visibility_changed()

	_cancel_war_btn.pressed.connect(_on_cancel_war_pressed)
	_confirm_war_btn.pressed.connect(_on_confirm_war_pressed)

	_peace_decline_btn.pressed.connect(_on_peace_offer_declined)
	_peace_conf_btn.pressed.connect(_on_peace_offer_conference)
	_peace_accept_btn.pressed.connect(_on_peace_offer_white_peace)

	var tracked_modals: Array[Control] = [
		_tech_modal, _policy_modal, _diplomacy_modal, _peace_modal,
		_ledger_modal, _event_popup, _war_dialog, _peace_offer_dialog,
		_outcome_modal, _pause_modal, _saveload_modal, _settings_modal
	]
	for m: Control in tracked_modals:
		m.visibility_changed.connect(_sync_modal_dimmer)
	_sync_modal_dimmer()

	_parse_cli_flags_early()
	if not _initialize_world_from_session():
		return

	_parse_preview_flag()
	if _capture_path == "" and (not GameSession.onboarding_completed) and _world.turn_number == 1:
		_onboarding_overlay.open_tutorial()


func _sync_modal_dimmer() -> void:
	if _modal_dimmer == null:
		return
	var any_open: bool = (
		_tech_modal.visible
		or _policy_modal.visible
		or _diplomacy_modal.visible
		or _peace_modal.visible
		or _ledger_modal.visible
		or _event_popup.visible
		or _war_dialog.visible
		or _peace_offer_dialog.visible
		or _outcome_modal.visible
		or _pause_modal.visible
		or _saveload_modal.visible
		or _settings_modal.visible
	)
	_modal_dimmer.visible = any_open


func _on_open_pause_menu() -> void:
	_pause_modal.open_modal()


func _on_open_save_load_modal(allow_save: bool) -> void:
	_saveload_modal.open_modal(_world, allow_save, _active_mods)


func _on_pause_open_save_load() -> void:
	_saveload_modal.open_modal(_world, true, _active_mods)


func _on_open_settings_modal() -> void:
	_settings_modal.open_modal()


func _on_save_slot_saved(slot_id: String) -> void:
	EventBus.status_message.emit("Saved campaign to %s" % slot_id.to_upper())


func _on_cancel_war_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	_war_dialog.visible = false
	_pending_war_order.clear()


func _on_outcome_continue() -> void:
	_outcome_shown = true


func _initialize_world_from_session() -> bool:
	_active_mods = GameSession.active_mods.duplicate()
	var launch_mode: String = GameSession.launch_mode
	var loaded_world: WorldState = GameSession.consume_loaded_world()
	if loaded_world != null and launch_mode == "load":
		_world = loaded_world
	else:
		_world = DataLoader.load_world_state(GameSession.scenario_id, _active_mods)
		if _world == null:
			push_error("MainController: Failed to load scenario '%s'." % GameSession.scenario_id)
			return false
		if launch_mode == "new":
			if GameSession.observer_mode:
				_world.player_nation_id = ""
				_world.fog_of_war_enabled = false
				_world.ai_enabled = true
				_observer_auto = true
			else:
				if _world.nations.has(GameSession.player_nation_id):
					_world.player_nation_id = GameSession.player_nation_id
				_world.fog_of_war_enabled = GameSession.fog_of_war_enabled
				_observer_auto = false
			_world.ai_difficulty = GameSession.ai_difficulty
			FogEngine.compute_visibility(_world, _world.player_nation_id if _world.fog_of_war_enabled else "")
			TurnEngine.compute_economy_preview(_world)

	_outcome_shown = _world.campaign_outcome != ""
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


func _reset_transient_ui_state() -> void:
	_pending_war_order.clear()
	_active_peace_offer.clear()
	_outcome_shown = false
	_tech_modal.visible = false
	_policy_modal.visible = false
	_diplomacy_modal.visible = false
	_peace_modal.visible = false
	_ledger_modal.visible = false
	_event_popup.visible = false
	_pause_modal.visible = false
	_saveload_modal.visible = false
	_settings_modal.visible = false
	_outcome_modal.visible = false
	_war_dialog.visible = false
	_peace_offer_dialog.visible = false
	_game_hud.close_report_drawer()
	_world_map.reset_interaction_state()
	_sync_modal_dimmer()
	EventBus.province_selected.emit(-1)
	EventBus.map_mode_changed.emit(PaletteEncoder.MODE_POLITICAL)


func _on_save_slot_loaded(loaded_world: WorldState, slot_id: String, loaded_mods: PackedStringArray = PackedStringArray()) -> void:
	if loaded_world == null:
		return
	_world = loaded_world
	_active_mods = loaded_mods.duplicate()
	_reset_transient_ui_state()
	_outcome_shown = _world.campaign_outcome != ""
	_bind_world_to_views()
	EventBus.campaign_loaded_from_slot.emit(slot_id)
	EventBus.status_message.emit("Loaded %s (Turn %d)" % [slot_id.to_upper(), _world.turn_number])


func _return_to_title() -> void:
	if _world != null:
		SaveManager.autosave_rolling(_world, SaveManager.SAVES_DIR, _active_mods)
	GameSession.reset_to_default()
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		if _world != null:
			SaveManager.autosave_rolling(_world, SaveManager.SAVES_DIR, _active_mods)
	elif what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back_action()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var ke: InputEventKey = event as InputEventKey
	if (not ke.pressed) or ke.echo:
		return
	if ke.keycode == KEY_ESCAPE:
		_handle_back_action()
		get_viewport().set_input_as_handled()
		return
	if _modal_dimmer.visible:
		return
	match ke.keycode:
		KEY_SPACE:
			_on_end_turn_requested()
		KEY_TAB:
			_on_next_idle_army_requested()
		KEY_1:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_POLITICAL)
		KEY_2:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_TERRAIN)
		KEY_3:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_DIPLOMACY)
		KEY_4:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_SUPPLY)
		KEY_5:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_ECONOMY)
		KEY_6:
			EventBus.map_mode_changed.emit(PaletteEncoder.MODE_UNREST)
		KEY_F:
			if _world != null:
				EventBus.fog_of_war_toggled.emit(not _world.fog_of_war_enabled)
		KEY_T:
			EventBus.open_tech_modal_requested.emit()
		KEY_P:
			EventBus.open_policy_modal_requested.emit()
		KEY_L:
			EventBus.open_ledger_modal_requested.emit()
		KEY_C:
			EventBus.open_chronicle_requested.emit()
		_:
			return
	get_viewport().set_input_as_handled()


func _handle_back_action() -> void:
	# Priority order: close topmost modal -> cancel targeting -> deselect province -> open Pause Menu.
	if _settings_modal.visible:
		_settings_modal.close_modal()
	elif _saveload_modal.visible:
		_saveload_modal.close_modal()
	elif _pause_modal.visible:
		_pause_modal.close_modal()
	elif _outcome_modal.visible:
		_outcome_modal.visible = false
		_outcome_shown = true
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


func _parse_cli_flags_early() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--scenario=") and GameSession.launch_mode == "default":
			var sc_id: String = arg.substr("--scenario=".length()).strip_edges()
			if sc_id != "":
				GameSession.scenario_id = sc_id
		elif arg.begins_with("--inspector-tab="):
			_preview_inspector_tab = arg.substr("--inspector-tab=".length()).strip_edges().to_lower()
		elif arg == "--fog-off":
			_preview_fog_off = true


func _parse_preview_flag() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-mode="):
			_preview_mode = arg.substr("--preview-mode=".length())
		elif arg.begins_with("--ui-scale="):
			var sc: float = clampf(float(arg.substr("--ui-scale=".length())), 0.8, 1.35)
			get_tree().root.content_scale_factor = sc
		elif arg.begins_with("--capture-preview="):
			_capture_path = arg.substr("--capture-preview=".length())
			_capture_frames_left = 14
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
	elif _preview_mode == "chronicle":
		for _i: int in range(8):
			TurnEngine.execute_turn(_world)
		EventBus.map_palette_dirty.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		_ledger_modal.open_modal("chronicle")
	elif _preview_mode == "hud_inspector":
		var use_fog: bool = not _preview_fog_off
		_world.fog_of_war_enabled = use_fog
		FogEngine.compute_visibility(_world, _world.player_nation_id if use_fog else "")
		var p_nat: NationData = _world.get_nation(_world.player_nation_id)
		var cap_id: int = p_nat.capital_id if p_nat != null else 1
		EventBus.fog_of_war_toggled.emit(use_fog)
		EventBus.map_mode_changed.emit(PaletteEncoder.MODE_POLITICAL)
		EventBus.province_selected.emit(cap_id)
		if _preview_inspector_tab != "":
			_inspector.select_tab(_preview_inspector_tab)
	elif _preview_mode == "mapmodes":
		var use_fog_m: bool = not _preview_fog_off
		_world.fog_of_war_enabled = use_fog_m
		FogEngine.compute_visibility(_world, _world.player_nation_id if use_fog_m else "")
		EventBus.fog_of_war_toggled.emit(use_fog_m)
		EventBus.map_mode_changed.emit(PaletteEncoder.MODE_DIPLOMACY)
	else:
		var nat: NationData = _world.get_nation(_world.player_nation_id)
		if nat != null:
			TechEngine.start_research(_world, nat.id, "trench_warfare")
			nat.tech_progress = 15.0
			EventBus.world_state_changed.emit()
		_tech_modal.open_modal()


func _process(delta: float) -> void:
	if _capture_frames_left > 0:
		_capture_frames_left -= 1
		if _capture_frames_left == 0 and _capture_path != "":
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_capture_path)
				print("MainController: Saved preview screenshot to %s (%dx%d)" % [_capture_path, img.get_width(), img.get_height()])
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null and am.has_method("request_quit"):
				am.call("request_quit", 0)
			else:
				get_tree().quit(0)
	elif _observer_auto and _world != null and _world.player_nation_id == "":
		if not (_pause_modal.visible or _ledger_modal.visible or _settings_modal.visible or _saveload_modal.visible):
			_observer_timer += delta
			if _observer_timer >= 1.15:
				_observer_timer = 0.0
				_on_end_turn_requested()


func _on_province_selected(province_id: int) -> void:
	_hint_banner.visible = province_id <= 0


func _on_end_turn_requested() -> void:
	if _world == null:
		return
	if _event_popup.visible or _war_dialog.visible or _peace_offer_dialog.visible or _outcome_modal.visible:
		EventBus.status_message.emit("Resolve the open dispatch before ending turn.")
		return
	var reports: Array[Dictionary] = TurnEngine.execute_turn(_world)
	if _world.turn_number % 3 == 0:
		SaveManager.autosave_rolling(_world, SaveManager.SAVES_DIR, _active_mods)

	EventBus.turn_resolved.emit(_world.turn_number, reports)
	EventBus.map_palette_dirty.emit()
	EventBus.orders_changed.emit()
	EventBus.units_changed.emit()
	EventBus.world_state_changed.emit()
	EventBus.status_message.emit("Turn %d (%s) - %d battle(s)" % [_world.turn_number, _world.get_date_string(), reports.size()])

	if _world.campaign_outcome != "" and (not _outcome_shown):
		_outcome_shown = true
		_outcome_modal.open_outcome(_world, _world.campaign_outcome)
	elif not _world.pending_events.is_empty():
		_event_popup.show_event(_world.pending_events[0], _world.unit_defs)
	else:
		_check_pending_peace_offers()


func _check_pending_peace_offers() -> void:
	if _world == null or _world.pending_peace_offers.is_empty():
		return
	if _peace_offer_dialog.visible or _peace_modal.visible:
		return
	while not _world.pending_peace_offers.is_empty():
		var offer: Dictionary = _world.pending_peace_offers[0]
		var enemy_id: String = String(offer.get("nation_id", ""))
		if not DiplomacyEngine.is_at_war(_world, _world.player_nation_id, enemy_id):
			_world.pending_peace_offers.remove_at(0)
			continue
		_active_peace_offer = offer
		var e_nat: NationData = _world.get_nation(enemy_id)
		var e_name: String = e_nat.name if e_nat != null else enemy_id.to_upper()
		var p_ws: int = DiplomacyEngine.calculate_war_score(_world, _world.player_nation_id, enemy_id)
		_peace_offer_msg.text = "%s proposes ending hostilities.\nCurrent War Score in your favor: %+d%%\n\nAccept a White Peace, open the Peace Conference, or decline to keep fighting." % [e_name, p_ws]
		_peace_offer_dialog.visible = true
		EventBus.peace_offer_received.emit(offer)
		return


func _on_peace_offer_declined() -> void:
	EventBus.ui_click_sfx.emit()
	_peace_offer_dialog.visible = false
	if _world != null and (not _world.pending_peace_offers.is_empty()):
		_world.pending_peace_offers.remove_at(0)
	_active_peace_offer.clear()
	_check_pending_peace_offers()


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
	_check_pending_peace_offers()


func _on_recruit_requested(province_id: int, unit_type: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TurnEngine.recruit_unit(_world, _world.player_nation_id, province_id, unit_type)
	if bool(res.get("ok", false)):
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Recruited %s" % _world.get_unit_display_name(unit_type))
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
			_event_popup.show_event(_world.pending_events[0], _world.unit_defs)
		else:
			_check_pending_peace_offers()


func _on_inspector_visibility_changed() -> void:
	if _map_mode_bar != null:
		_map_mode_bar.set_compact(_inspector.visible)


func _on_army_split_requested(army_id: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TurnEngine.split_army(_world, army_id)
	if bool(res.get("ok", false)):
		EventBus.ui_click_sfx.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Army split into two formations.")
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot split army.")))


func _on_army_disband_requested(army_id: String) -> void:
	if _world == null:
		return
	var res: Dictionary = TurnEngine.disband_army(_world, army_id)
	if bool(res.get("ok", false)):
		EventBus.ui_click_sfx.emit()
		EventBus.orders_changed.emit()
		EventBus.units_changed.emit()
		EventBus.world_state_changed.emit()
		EventBus.status_message.emit("Army disbanded (+%d MP, +$%d)." % [int(res.get("refund_manpower", 0)), int(res.get("refund_treasury", 0))])
	else:
		EventBus.status_message.emit(String(res.get("reason", "Cannot disband army.")))


func _on_next_idle_army_requested() -> void:
	if _world == null:
		return
	if _world.player_nation_id == "":
		_observer_auto = not _observer_auto
		EventBus.status_message.emit("Observer Auto-Play: %s" % ("ON" if _observer_auto else "PAUSED"))
		return
	var idle_provs: Array[int] = []
	for k: Variant in _world.armies.keys():
		var a: ArmyData = _world.armies[k] as ArmyData
		if a != null and a.nation_id == _world.player_nation_id and _world.get_order_for_unit(a.id) == null:
			if not idle_provs.has(a.province_id):
				idle_provs.append(a.province_id)
	idle_provs.sort()
	if idle_provs.is_empty():
		EventBus.status_message.emit("All armies have orders queued.")
		return
	var p_id: int = idle_provs[_idle_cycle_idx % idle_provs.size()]
	_idle_cycle_idx += 1
	EventBus.ui_click_sfx.emit()
	EventBus.province_selected.emit(p_id)
	EventBus.focus_province_requested.emit(p_id)
	_inspector.select_tab("orders")
