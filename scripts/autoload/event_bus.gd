extends Node
## Global typed signal bus decoupling map rendering, UI chrome, and controllers.
## Pure simulation classes in res://scripts/engine/ NEVER reference EventBus.

signal scenario_loaded(scenario_id: String)
signal province_selected(province_id: int)
signal province_hovered(province_id: int)
signal province_double_tapped(province_id: int)
signal map_palette_dirty()
signal camera_zoom_changed(zoom_level: float)
signal focus_province_requested(province_id: int)
signal reset_camera_requested()
signal toggle_occupation_requested(province_id: int)

## Phase 2 War Engine & HUD signals
signal end_turn_requested()
signal turn_resolved(turn_number: int, battle_reports: Array)
signal recruit_requested(province_id: int, unit_type: String)
signal build_requested(province_id: int, building_type: String)
signal order_targeting_started(unit_id: String, order_type: String, valid_targets: PackedInt32Array, mission: String)
signal order_targeting_cancelled()
signal order_target_chosen(unit_id: String, order_type: String, target_province_id: int, mission: String)
signal order_cancel_requested(unit_id: String)
signal orders_changed()
signal units_changed()
signal world_state_changed()
signal status_message(text: String)

## Phase 3 Tech Tree, Policies, Diplomacy, Peace Conferences & Events
signal open_tech_modal_requested()
signal open_policy_modal_requested()
signal open_diplomacy_modal_requested()
signal open_peace_conference_requested(enemy_id: String)
signal tech_selected(tech_id: String)
signal policy_activated(policy_id: String)
signal diplomacy_action_requested(target_nation_id: String, action: String)
signal peace_treaty_signed(loser_id: String, annexed_provinces: PackedInt32Array, demand_reparations: bool, demand_vassalize: bool)
signal war_declaration_prompt_requested(unit_id: String, order_type: String, target_province_id: int, target_nation_id: String)
signal event_choice_selected(event_id: String, choice_index: int)

## Phase 4 AI, Fog of War, Map Modes & Campaign Ledger
signal map_mode_changed(mode: String)
signal fog_of_war_toggled(enabled: bool)
signal open_ledger_modal_requested()

## Phase 5 Title/Session, Audio, Save/Load, Pause & Onboarding
signal open_pause_menu_requested()
signal open_save_load_modal_requested(allow_save: bool)
signal open_settings_modal_requested()
signal return_to_title_requested()
signal campaign_loaded_from_slot(slot_id: String)
signal peace_offer_received(offer: Dictionary)
signal ui_click_sfx()
signal war_declared_sfx()
signal victory_chime_sfx()

## v2.5 Living Atlas Chronicle, Tactical Odds Preview & Army Ergonomics
signal army_split_requested(army_id: String)
signal army_disband_requested(army_id: String)
signal next_idle_army_requested()
signal open_chronicle_requested()
signal attack_preview_updated(preview: Dictionary)
