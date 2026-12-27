class_name TitleScreen
extends Node
## Atmospheric War-Room Title Screen & Campaign Setup Flow.
## Displays a live animated map backdrop, Continue/New/Editor/Load/Settings menu,
## interactive Scenario/Mod + Nation picker, AI difficulty, and Fog of War toggle.

@onready var _world_map: WorldMap = $WorldMap
@onready var _continue_btn: Button = $UI/SafeArea/MainRow/MenuCard/VBox/ContinueBtn
@onready var _continue_sub: Label = $UI/SafeArea/MainRow/MenuCard/VBox/ContinueSub
@onready var _new_btn: Button = $UI/SafeArea/MainRow/MenuCard/VBox/NewCampaignBtn
@onready var _editor_btn: Button = $UI/SafeArea/MainRow/MenuCard/VBox/EditorBtn
@onready var _load_btn: Button = $UI/SafeArea/MainRow/MenuCard/VBox/LoadBtn
@onready var _settings_btn: Button = $UI/SafeArea/MainRow/MenuCard/VBox/SettingsBtn
@onready var _warning_lbl: Label = $UI/SafeArea/MainRow/MenuCard/VBox/WarningLabel

@onready var _setup_panel: PanelContainer = $UI/SafeArea/MainRow/SetupPanel
@onready var _scenario_opt: OptionButton = $UI/SafeArea/MainRow/SetupPanel/VBox/ScenarioRow/ScenarioOption
@onready var _scenario_desc: Label = $UI/SafeArea/MainRow/SetupPanel/VBox/ScenarioDesc
@onready var _nation_list: VBoxContainer = $UI/SafeArea/MainRow/SetupPanel/VBox/NationScroll/NationList
@onready var _diff_casual_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/DiffRow/CasualBtn
@onready var _diff_balanced_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/DiffRow/BalancedBtn
@onready var _diff_gm_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/DiffRow/GrandmasterBtn
@onready var _fog_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/OptionsRow/FogBtn
@onready var _observer_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/OptionsRow/ObserverBtn
@onready var _start_btn: Button = $UI/SafeArea/MainRow/SetupPanel/VBox/StartBtn

@onready var _saveload_modal: SaveLoadModal = $ModalsLayer/ModalRoot/SaveLoadModal
@onready var _settings_modal: SettingsModal = $ModalsLayer/ModalRoot/SettingsModal

var _scenarios: Array[Dictionary] = []
var _mod_warnings: Array[String] = []
var _selected_scenario_idx: int = 0
var _preview_world: WorldState = null
var _selected_nation_id: String = "valoria"
var _selected_difficulty: String = "balanced"
var _selected_fog: bool = true
var _latest_save_meta: Dictionary = {}

var _capture_path: String = ""
var _capture_frames_left: int = -1


func _ready() -> void:
	_world_map.attract_mode = true

	_continue_btn.pressed.connect(_on_continue_pressed)
	_new_btn.pressed.connect(_on_new_toggle_pressed)
	_editor_btn.pressed.connect(_on_editor_pressed)
	_load_btn.pressed.connect(_on_load_pressed)
	_settings_btn.pressed.connect(_on_settings_pressed)

	_scenario_opt.item_selected.connect(_on_scenario_selected)
	_diff_casual_btn.pressed.connect(func() -> void: _set_difficulty("casual"))
	_diff_balanced_btn.pressed.connect(func() -> void: _set_difficulty("balanced"))
	_diff_gm_btn.pressed.connect(func() -> void: _set_difficulty("grandmaster"))
	_fog_btn.pressed.connect(_on_toggle_fog)
	_observer_btn.pressed.connect(_on_start_observer)
	_start_btn.pressed.connect(_on_start_campaign)

	_saveload_modal.slot_loaded.connect(_on_slot_loaded)

	_refresh_continue_state()
	_discover_and_populate_scenarios()
	_load_preview_scenario(0)
	_set_difficulty(GameSession.ai_difficulty)
	_update_fog_button()

	_setup_panel.visible = false
	_parse_cli_flags()


func _parse_cli_flags() -> void:
	var preview_scene: String = ""
	var preview_scenario: String = ""
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-scene="):
			preview_scene = arg.substr("--preview-scene=".length())
		elif arg.begins_with("--preview-scenario="):
			preview_scenario = arg.substr("--preview-scenario=".length()).strip_edges()
		elif arg.begins_with("--capture-preview="):
			_capture_path = arg.substr("--capture-preview=".length())
			_capture_frames_left = 12
	if preview_scene == "editor":
		get_tree().change_scene_to_file.call_deferred("res://scenes/ScenarioEditor.tscn")
		return
	if preview_scene == "main":
		get_tree().change_scene_to_file.call_deferred("res://scenes/Main.tscn")
		return
	if preview_scenario != "":
		for i: int in range(_scenarios.size()):
			if String(_scenarios[i].get("id", "")) == preview_scenario:
				_scenario_opt.select(i)
				_load_preview_scenario(i)
				break
	if _capture_path != "":
		_setup_panel.visible = true


func _process(_delta: float) -> void:
	if _capture_frames_left > 0:
		_capture_frames_left -= 1
		if _capture_frames_left == 0 and _capture_path != "":
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_capture_path)
				print("TitleScreen: Saved preview screenshot to %s (%dx%d)" % [_capture_path, img.get_width(), img.get_height()])
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null and am.has_method("request_quit"):
				am.call("request_quit", 0)
			else:
				get_tree().quit(0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_handle_back_action()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and (not ke.echo) and ke.keycode == KEY_ESCAPE:
			_handle_back_action()
			get_viewport().set_input_as_handled()


func _handle_back_action() -> void:
	if _settings_modal.visible:
		_settings_modal.close_modal()
	elif _saveload_modal.visible:
		_saveload_modal.close_modal()
	elif _setup_panel.visible:
		_setup_panel.visible = false


func _refresh_continue_state() -> void:
	_latest_save_meta = SaveManager.get_latest_valid_slot()
	if bool(_latest_save_meta.get("valid", false)):
		_continue_btn.disabled = false
		_continue_sub.text = "%s  |  %s (Turn %d)" % [
			String(_latest_save_meta.get("nation_name", "Campaign")),
			String(_latest_save_meta.get("date_string", "")),
			int(_latest_save_meta.get("turn_number", 1))
		]
	else:
		_continue_btn.disabled = true
		_continue_sub.text = "No saved campaign found"


func _discover_and_populate_scenarios() -> void:
	var disc: Dictionary = DataLoader.discover_scenarios()
	_scenarios = disc.get("scenarios", []) as Array[Dictionary]
	_mod_warnings = disc.get("warnings", []) as Array[String]

	_scenario_opt.clear()
	for i: int in range(_scenarios.size()):
		var sc: Dictionary = _scenarios[i]
		var label: String = String(sc.get("title", "Scenario"))
		if String(sc.get("mod_id", "")) != "":
			label += " [Mod]"
		elif String(sc.get("id", "default")) != "default":
			label += " [Real Map]"
		_scenario_opt.add_item(label, i)

	if not _mod_warnings.is_empty():
		_warning_lbl.text = _mod_warnings[0]
		_warning_lbl.visible = true
	else:
		_warning_lbl.visible = false


func _load_preview_scenario(index: int) -> void:
	if index < 0 or index >= _scenarios.size():
		return
	_selected_scenario_idx = index
	var sc: Dictionary = _scenarios[index]
	var scen_id: String = String(sc.get("id", "default"))
	var mods: PackedStringArray = sc.get("active_mods", PackedStringArray()) as PackedStringArray

	_preview_world = DataLoader.load_world_state(scen_id, mods)
	if _preview_world == null:
		_warning_lbl.text = "Failed loading selected scenario."
		_warning_lbl.visible = true
		return
	_preview_world.fog_of_war_enabled = false
	FogEngine.compute_visibility(_preview_world, "")
	_world_map.load_world(_preview_world, mods)

	if _scenario_desc != null:
		_scenario_desc.text = "%s  •  %s" % [
			_preview_world.get_date_string(),
			String(sc.get("description", ""))
		]

	if not _preview_world.nations.has(_selected_nation_id) and (not _preview_world.ordered_nation_ids.is_empty()):
		_selected_nation_id = _preview_world.ordered_nation_ids[0]
	_rebuild_nation_picker()


func _rebuild_nation_picker() -> void:
	for child: Node in _nation_list.get_children():
		child.queue_free()
	if _preview_world == null:
		return

	for nat_id: String in _preview_world.ordered_nation_ids:
		var nat: NationData = _preview_world.get_nation(nat_id)
		if nat == null:
			continue
		var is_sel: bool = (nat_id == _selected_nation_id)
		var prov_cnt: int = _preview_world.get_nation_provinces(nat_id).size()

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(0, 56)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.text = ""
		btn.pressed.connect(_on_nation_picked.bind(nat_id))

		if is_sel:
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.bg_color = Color(0.18, 0.22, 0.30, 0.98)
			sb.border_color = Color(0.96, 0.84, 0.48, 1.0)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(5)
			btn.add_theme_stylebox_override("normal", sb)
			btn.add_theme_stylebox_override("hover", sb)

		var row: HBoxContainer = HBoxContainer.new()
		row.anchors_preset = Control.PRESET_FULL_RECT
		row.anchor_right = 1.0
		row.anchor_bottom = 1.0
		row.offset_left = 10.0
		row.offset_right = -10.0
		row.offset_top = 4.0
		row.offset_bottom = -4.0
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 10)
		btn.add_child(row)

		var flag: FlagBadge = FlagBadge.new()
		flag.custom_minimum_size = Vector2(44, 28)
		flag.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		flag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flag.set_nation(nat)
		row.add_child(flag)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_theme_constant_override("separation", 0)
		row.add_child(vb)

		var name_l: Label = Label.new()
		name_l.text = nat.name
		name_l.add_theme_font_size_override("font_size", 14)
		name_l.add_theme_color_override("font_color", Color(0.96, 0.85, 0.56, 1.0) if is_sel else Color(0.93, 0.89, 0.78, 1.0))
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(name_l)

		var info_l: Label = Label.new()
		var ruler_tag: String = ("  •  " + nat.ruler) if nat.ruler != "" else ""
		info_l.text = "%s%s  |  %d Prov  |  $%d  |  %dK MP" % [
			PolicyEngine.normalize_ideology(nat.ideology).capitalize(),
			ruler_tag,
			prov_cnt,
			nat.treasury,
			int(round(float(nat.manpower) / 1000.0))
		]
		info_l.add_theme_font_size_override("font_size", 11)
		info_l.add_theme_color_override("font_color", Color(0.68, 0.74, 0.82, 1.0))
		info_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vb.add_child(info_l)

		_nation_list.add_child(btn)


func _on_nation_picked(nat_id: String) -> void:
	EventBus.ui_click_sfx.emit()
	_selected_nation_id = nat_id
	_rebuild_nation_picker()


func _on_scenario_selected(idx: int) -> void:
	EventBus.ui_click_sfx.emit()
	_load_preview_scenario(idx)


func _set_difficulty(diff: String) -> void:
	_selected_difficulty = diff
	var active_c: Color = Color(0.96, 0.85, 0.56, 1.0)
	var norm_c: Color = Color(0.84, 0.80, 0.72, 1.0)
	_diff_casual_btn.add_theme_color_override("font_color", active_c if diff == "casual" else norm_c)
	_diff_balanced_btn.add_theme_color_override("font_color", active_c if diff == "balanced" else norm_c)
	_diff_gm_btn.add_theme_color_override("font_color", active_c if diff == "grandmaster" else norm_c)


func _on_toggle_fog() -> void:
	EventBus.ui_click_sfx.emit()
	_selected_fog = not _selected_fog
	_update_fog_button()


func _update_fog_button() -> void:
	_fog_btn.text = "Fog of War: ON" if _selected_fog else "Fog of War: OFF"
	_fog_btn.add_theme_color_override(
		"font_color",
		Color(0.96, 0.85, 0.56, 1.0) if _selected_fog else Color(0.75, 0.79, 0.84, 1.0)
	)


func _on_continue_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	var slot_id: String = String(_latest_save_meta.get("slot_id", ""))
	if slot_id == "":
		return
	var res: Dictionary = SaveManager.load_slot(slot_id)
	if bool(res.get("ok", false)) and res.get("world") is WorldState:
		var mods: PackedStringArray = res.get("active_mods", PackedStringArray()) as PackedStringArray
		GameSession.configure_loaded_campaign(res["world"] as WorldState, mods)
		get_tree().change_scene_to_file("res://scenes/Main.tscn")
	else:
		_warning_lbl.text = String(res.get("error", "Save could not be loaded."))
		_warning_lbl.visible = true
		_refresh_continue_state()


func _on_new_toggle_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	_setup_panel.visible = not _setup_panel.visible


func _on_editor_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	get_tree().change_scene_to_file("res://scenes/ScenarioEditor.tscn")


func _on_load_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	_saveload_modal.open_modal(null, false)


func _on_settings_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	_settings_modal.open_modal()


func _on_slot_loaded(world: WorldState, _slot_id: String, loaded_mods: PackedStringArray = PackedStringArray()) -> void:
	GameSession.configure_loaded_campaign(world, loaded_mods)
	get_tree().change_scene_to_file("res://scenes/Main.tscn")


func _on_start_campaign() -> void:
	EventBus.ui_click_sfx.emit()
	if _selected_scenario_idx < 0 or _selected_scenario_idx >= _scenarios.size():
		return
	var sc: Dictionary = _scenarios[_selected_scenario_idx]
	GameSession.configure_new_campaign(
		String(sc.get("id", "default")),
		sc.get("active_mods", PackedStringArray()) as PackedStringArray,
		_selected_nation_id,
		_selected_difficulty,
		_selected_fog,
		_mod_warnings,
		false
	)
	get_tree().change_scene_to_file("res://scenes/Main.tscn")


func _on_start_observer() -> void:
	EventBus.ui_click_sfx.emit()
	if _selected_scenario_idx < 0 or _selected_scenario_idx >= _scenarios.size():
		return
	var sc: Dictionary = _scenarios[_selected_scenario_idx]
	GameSession.configure_new_campaign(
		String(sc.get("id", "default")),
		sc.get("active_mods", PackedStringArray()) as PackedStringArray,
		"",
		_selected_difficulty,
		false,
		_mod_warnings,
		true
	)
	get_tree().change_scene_to_file("res://scenes/Main.tscn")
