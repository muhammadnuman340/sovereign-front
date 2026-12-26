class_name ScenarioEditor
extends Node
## In-Game Scenario & Mod Editor reusing WorldMap + PaletteEncoder.
## Lets players paint province ownership, create/edit nations, toggle initial
## Wars/Alliances, tune starting regiments, validate, and export to user://mods/<slug>/.

const COLOR_SWATCHES: Array[String] = [
	"#B4463C", "#3B6E8C", "#D49A3A", "#4A7A58",
	"#78548C", "#B86E42", "#43878C", "#8C4264"
]
const IDEOLOGIES: Array[String] = ["autocracy", "republic", "empire", "coalition"]

@onready var _world_map: WorldMap = $WorldMap
@onready var _title_edit: LineEdit = $UI/SafeArea/Root/TopBar/Row/TitleEdit
@onready var _slug_edit: LineEdit = $UI/SafeArea/Root/TopBar/Row/SlugEdit
@onready var _mode_btn: Button = $UI/SafeArea/Root/TopBar/Row/ModeBtn
@onready var _export_btn: Button = $UI/SafeArea/Root/TopBar/Row/ExportBtn
@onready var _back_btn: Button = $UI/SafeArea/Root/TopBar/Row/BackBtn

@onready var _tab_paint_btn: Button = $UI/SafeArea/Root/MidRow/Dock/VBox/Tabs/PaintTab
@onready var _tab_nation_btn: Button = $UI/SafeArea/Root/MidRow/Dock/VBox/Tabs/NationTab
@onready var _tab_diplo_btn: Button = $UI/SafeArea/Root/MidRow/Dock/VBox/Tabs/DiploTab
@onready var _dock_body: VBoxContainer = $UI/SafeArea/Root/MidRow/Dock/VBox/Scroll/Body
@onready var _status_lbl: Label = $UI/SafeArea/Root/StatusBar/StatusLabel

var _world: WorldState = null
var _active_tab: String = "paint"
var _brush_nation_id: String = ""
var _paint_enabled: bool = true
var _setting_capital: bool = false
var _starting_armies: Dictionary = {}
var _diplomacy_overrides: Dictionary = {} # pair_key -> "AT_WAR" | "ALLIED"
var _next_custom_nation_idx: int = 1

var _capture_path: String = ""
var _capture_frames_left: int = -1


func _ready() -> void:
	_world_map.editor_mode = true
	_world_map.editor_paint_enabled = true
	_world_map.editor_province_painted.connect(_on_province_painted)
	_world_map.editor_province_tapped.connect(_on_province_tapped)

	_mode_btn.pressed.connect(_toggle_paint_pan_mode)
	_export_btn.pressed.connect(_on_validate_and_export)
	_back_btn.pressed.connect(_return_to_title)

	_tab_paint_btn.pressed.connect(func() -> void: _switch_tab("paint"))
	_tab_nation_btn.pressed.connect(func() -> void: _switch_tab("nation"))
	_tab_diplo_btn.pressed.connect(func() -> void: _switch_tab("diplo"))

	_world = DataLoader.load_world_state("default")
	if _world == null:
		_set_status("Failed loading base map scenario.", false)
		return
	_world.fog_of_war_enabled = false
	FogEngine.compute_visibility(_world, "")
	_next_custom_nation_idx = _world.ordered_nation_ids.size() + 1

	for nat_id: String in _world.ordered_nation_ids:
		_starting_armies[nat_id] = {"capital_regiments": 2, "border_regiments": 2}
	for dk: Variant in _world.diplomacy.keys():
		var rec: Dictionary = _world.diplomacy[dk] as Dictionary
		var st: String = String(rec.get("status", DiplomacyEngine.STATUS_NEUTRAL))
		if st == DiplomacyEngine.STATUS_AT_WAR or st == DiplomacyEngine.STATUS_ALLIED:
			_diplomacy_overrides[String(dk)] = st

	if not _world.ordered_nation_ids.is_empty():
		_brush_nation_id = _world.ordered_nation_ids[0]

	_world_map.load_world(_world)
	_update_mode_button()
	_rebuild_dock()
	_set_status("PAINT mode: drag across land provinces to assign territory. Right/middle drag or wheel to pan/zoom.", true)
	_parse_cli_flags()


func _parse_cli_flags() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--capture-preview="):
			_capture_path = arg.substr("--capture-preview=".length())
			_capture_frames_left = 12


func _process(_delta: float) -> void:
	if _capture_frames_left > 0:
		_capture_frames_left -= 1
		if _capture_frames_left == 0 and _capture_path != "":
			var img: Image = get_viewport().get_texture().get_image()
			if img != null:
				img.save_png(_capture_path)
				print("ScenarioEditor: Saved preview screenshot to %s (%dx%d)" % [_capture_path, img.get_width(), img.get_height()])
			var am: Node = get_node_or_null("/root/AudioManager")
			if am != null and am.has_method("request_quit"):
				am.call("request_quit", 0)
			else:
				get_tree().quit(0)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_return_to_title()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		var ke: InputEventKey = event as InputEventKey
		if ke.pressed and (not ke.echo) and ke.keycode == KEY_ESCAPE:
			if _setting_capital:
				_setting_capital = false
				_paint_enabled = true
				_world_map.editor_paint_enabled = true
				_update_mode_button()
				_rebuild_dock()
			else:
				_return_to_title()
			get_viewport().set_input_as_handled()


func _toggle_paint_pan_mode() -> void:
	EventBus.ui_click_sfx.emit()
	_setting_capital = false
	_paint_enabled = not _paint_enabled
	_world_map.editor_paint_enabled = _paint_enabled
	_update_mode_button()


func _update_mode_button() -> void:
	if _setting_capital:
		_mode_btn.text = "Mode: PICK CAP"
	elif _paint_enabled:
		_mode_btn.text = "Mode: PAINT"
	else:
		_mode_btn.text = "Mode: PAN"


func _on_province_painted(province_id: int) -> void:
	if _world == null or _brush_nation_id == "":
		return
	var prov: ProvinceData = _world.get_province(province_id)
	if prov == null or prov.is_sea:
		return
	prov.owner_id = _brush_nation_id
	prov.controller_id = _brush_nation_id
	_world_map.refresh_palette()
	_world_map.rebuild_labels()
	if _active_tab == "paint":
		_rebuild_dock()
	var nat: NationData = _world.get_nation(_brush_nation_id)
	_set_status("Assigned %s -> %s" % [prov.name, nat.name if nat != null else _brush_nation_id], true)


func _on_province_tapped(province_id: int) -> void:
	if _world == null:
		return
	var prov: ProvinceData = _world.get_province(province_id)
	if prov == null or prov.is_sea:
		return
	if _setting_capital and _brush_nation_id != "":
		var nat: NationData = _world.get_nation(_brush_nation_id)
		if nat != null:
			prov.owner_id = nat.id
			prov.controller_id = nat.id
			nat.capital_id = prov.id
			_setting_capital = false
			_paint_enabled = true
			_world_map.editor_paint_enabled = true
			_world_map.refresh_palette()
			_world_map.rebuild_labels()
			_update_mode_button()
			_rebuild_dock()
			_set_status("Set %s capital to %s (#%d)." % [nat.name, prov.name, prov.id], true)
	else:
		_set_status("%s (#%d) - Owner: %s" % [prov.name, prov.id, prov.owner_id], true)


func _switch_tab(tab_id: String) -> void:
	EventBus.ui_click_sfx.emit()
	_active_tab = tab_id
	_rebuild_dock()


func _rebuild_dock() -> void:
	for child: Node in _dock_body.get_children():
		child.queue_free()
	if _world == null:
		return

	var active_c: Color = Color(0.96, 0.85, 0.56, 1.0)
	var norm_c: Color = Color(0.82, 0.79, 0.72, 1.0)
	_tab_paint_btn.add_theme_color_override("font_color", active_c if _active_tab == "paint" else norm_c)
	_tab_nation_btn.add_theme_color_override("font_color", active_c if _active_tab == "nation" else norm_c)
	_tab_diplo_btn.add_theme_color_override("font_color", active_c if _active_tab == "diplo" else norm_c)

	match _active_tab:
		"paint":
			_build_paint_tab()
		"nation":
			_build_nation_tab()
		"diplo":
			_build_diplo_tab()


func _build_paint_tab() -> void:
	var hint: Label = Label.new()
	hint.text = "Select a nation brush and drag across land provinces."
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.70, 0.76, 0.84, 1.0))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_dock_body.add_child(hint)

	for nat_id: String in _world.ordered_nation_ids:
		var nat: NationData = _world.get_nation(nat_id)
		if nat == null:
			continue
		var p_cnt: int = _world.get_nation_provinces(nat_id).size()
		var is_sel: bool = (nat_id == _brush_nation_id)

		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(0, 48)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.pressed.connect(func() -> void:
			EventBus.ui_click_sfx.emit()
			_brush_nation_id = nat_id
			_rebuild_dock()
		)
		if is_sel:
			var sb: StyleBoxFlat = StyleBoxFlat.new()
			sb.bg_color = Color(0.18, 0.22, 0.30, 0.98)
			sb.border_color = Color(0.96, 0.84, 0.48, 1.0)
			sb.set_border_width_all(2)
			sb.set_corner_radius_all(5)
			btn.add_theme_stylebox_override("normal", sb)

		var row: HBoxContainer = HBoxContainer.new()
		row.anchors_preset = Control.PRESET_FULL_RECT
		row.anchor_right = 1.0
		row.anchor_bottom = 1.0
		row.offset_left = 8.0
		row.offset_right = -8.0
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_theme_constant_override("separation", 8)
		btn.add_child(row)

		var swatch: ColorRect = ColorRect.new()
		swatch.custom_minimum_size = Vector2(20, 20)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = nat.get_color()
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(swatch)

		var name_l: Label = Label.new()
		name_l.text = nat.name
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_l.add_theme_font_size_override("font_size", 13)
		name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(name_l)

		var cnt_l: Label = Label.new()
		cnt_l.text = "%d" % p_cnt
		cnt_l.add_theme_font_size_override("font_size", 12)
		cnt_l.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
		cnt_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(cnt_l)

		_dock_body.add_child(btn)


func _build_nation_tab() -> void:
	var nat: NationData = _world.get_nation(_brush_nation_id)
	if nat == null:
		return

	var add_btn: Button = Button.new()
	add_btn.custom_minimum_size = Vector2(0, 48)
	add_btn.text = "+ Add New Nation"
	add_btn.pressed.connect(_on_add_new_nation)
	_dock_body.add_child(add_btn)

	_add_caption("Editing: %s" % nat.id)

	var name_edit: LineEdit = LineEdit.new()
	name_edit.text = nat.name
	name_edit.placeholder_text = "Nation Name"
	name_edit.custom_minimum_size = Vector2(0, 42)
	name_edit.text_changed.connect(func(txt: String) -> void:
		nat.name = txt
		_world_map.rebuild_labels()
	)
	_dock_body.add_child(name_edit)

	var adj_edit: LineEdit = LineEdit.new()
	adj_edit.text = nat.adjective
	adj_edit.placeholder_text = "Adjective"
	adj_edit.custom_minimum_size = Vector2(0, 42)
	adj_edit.text_changed.connect(func(txt: String) -> void:
		nat.adjective = txt
	)
	_dock_body.add_child(adj_edit)

	_add_caption("Color Swatch")
	var sw_grid: GridContainer = GridContainer.new()
	sw_grid.columns = 4
	sw_grid.add_theme_constant_override("h_separation", 6)
	sw_grid.add_theme_constant_override("v_separation", 6)
	for hex_c: String in COLOR_SWATCHES:
		var cb: Button = Button.new()
		cb.custom_minimum_size = Vector2(68, 48)
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.bg_color = Color.html(hex_c)
		sb.border_color = Color(0.96, 0.85, 0.56, 1.0) if nat.color_hex.to_upper() == hex_c.to_upper() else Color(0.15, 0.18, 0.22, 1.0)
		sb.set_border_width_all(3 if nat.color_hex.to_upper() == hex_c.to_upper() else 1)
		sb.set_corner_radius_all(4)
		cb.add_theme_stylebox_override("normal", sb)
		cb.add_theme_stylebox_override("hover", sb)
		cb.pressed.connect(func() -> void:
			EventBus.ui_click_sfx.emit()
			nat.color_hex = hex_c
			nat.flag_colors = PackedStringArray([hex_c, "#EDE2C8", "#1E2531"])
			_world_map.refresh_palette()
			_rebuild_dock()
		)
		sw_grid.add_child(cb)
	_dock_body.add_child(sw_grid)

	_add_caption("Ideology")
	var id_grid: GridContainer = GridContainer.new()
	id_grid.columns = 2
	id_grid.add_theme_constant_override("h_separation", 6)
	id_grid.add_theme_constant_override("v_separation", 6)
	var cur_ideo: String = PolicyEngine.normalize_ideology(nat.ideology)
	for ideo: String in IDEOLOGIES:
		var ib: Button = Button.new()
		ib.custom_minimum_size = Vector2(0, 48)
		ib.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ib.text = ideo.capitalize()
		if ideo == cur_ideo:
			ib.add_theme_color_override("font_color", Color(0.96, 0.85, 0.56, 1.0))
		ib.pressed.connect(func() -> void:
			EventBus.ui_click_sfx.emit()
			nat.ideology = ideo
			_rebuild_dock()
		)
		id_grid.add_child(ib)
	_dock_body.add_child(id_grid)

	_add_stepper("Treasury: $%d" % nat.treasury, func() -> void:
		nat.treasury = maxi(0, nat.treasury - 100)
		_rebuild_dock()
	, func() -> void:
		nat.treasury += 100
		_rebuild_dock()
	)
	_add_stepper("Manpower: %dK" % int(round(float(nat.manpower) / 1000.0)), func() -> void:
		nat.manpower = maxi(0, nat.manpower - 10000)
		_rebuild_dock()
	, func() -> void:
		nat.manpower += 10000
		_rebuild_dock()
	)

	var cap_btn: Button = Button.new()
	cap_btn.custom_minimum_size = Vector2(0, 48)
	cap_btn.text = "Tap Map to Set Capital (Now #%d)" % nat.capital_id
	cap_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		_setting_capital = true
		_paint_enabled = false
		_world_map.editor_paint_enabled = false
		_update_mode_button()
		_set_status("Tap any land province to set %s's capital." % nat.name, true)
	)
	_dock_body.add_child(cap_btn)

	var del_btn: Button = Button.new()
	del_btn.custom_minimum_size = Vector2(0, 48)
	del_btn.text = "Delete Nation"
	del_btn.disabled = _world.ordered_nation_ids.size() <= 1
	del_btn.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
	del_btn.pressed.connect(_on_delete_nation.bind(nat.id))
	_dock_body.add_child(del_btn)


func _on_delete_nation(nat_id: String) -> void:
	if _world == null or _world.ordered_nation_ids.size() <= 1:
		return
	EventBus.ui_click_sfx.emit()
	var fallback_id: String = ""
	for oid: String in _world.ordered_nation_ids:
		if oid != nat_id:
			fallback_id = oid
			break
	if fallback_id == "":
		return
	var fallback_nat: NationData = _world.get_nation(fallback_id)
	for p_id: int in _world.ordered_province_ids:
		var p: ProvinceData = _world.get_province(p_id)
		if p != null and (not p.is_sea):
			if p.owner_id == nat_id:
				p.owner_id = fallback_id
			if p.controller_id == nat_id:
				p.controller_id = fallback_id
	if fallback_nat != null and fallback_nat.capital_id <= 0:
		var fb_provs: Array[ProvinceData] = _world.get_nation_provinces(fallback_id)
		if not fb_provs.is_empty():
			fallback_nat.capital_id = fb_provs[0].id
	_world.nations.erase(nat_id)
	_world.ordered_nation_ids.erase(nat_id)
	_starting_armies.erase(nat_id)
	var prune_keys: Array[String] = []
	for pk_v: Variant in _diplomacy_overrides.keys():
		var pk: String = String(pk_v)
		var parts: PackedStringArray = pk.split("|")
		if parts.has(nat_id):
			prune_keys.append(pk)
	for pk_rm: String in prune_keys:
		_diplomacy_overrides.erase(pk_rm)
	_brush_nation_id = fallback_id
	_setting_capital = false
	_world_map.refresh_palette()
	_world_map.rebuild_labels()
	_rebuild_dock()
	_set_status("Deleted %s; reassigned provinces to %s." % [nat_id, fallback_nat.name if fallback_nat != null else fallback_id], true)


func _build_diplo_tab() -> void:
	var nat: NationData = _world.get_nation(_brush_nation_id)
	if nat == null:
		return
	if not _starting_armies.has(nat.id):
		_starting_armies[nat.id] = {"capital_regiments": 2, "border_regiments": 2}
	var sa: Dictionary = _starting_armies[nat.id] as Dictionary

	_add_caption("Starting Regiments - %s" % nat.name)
	_add_stepper("Capital Inf: %d" % int(sa.get("capital_regiments", 2)), func() -> void:
		sa["capital_regiments"] = maxi(0, int(sa.get("capital_regiments", 2)) - 1)
		_rebuild_dock()
	, func() -> void:
		sa["capital_regiments"] = mini(12, int(sa.get("capital_regiments", 2)) + 1)
		_rebuild_dock()
	)
	_add_stepper("Border Inf: %d" % int(sa.get("border_regiments", 2)), func() -> void:
		sa["border_regiments"] = maxi(0, int(sa.get("border_regiments", 2)) - 1)
		_rebuild_dock()
	, func() -> void:
		sa["border_regiments"] = mini(12, int(sa.get("border_regiments", 2)) + 1)
		_rebuild_dock()
	)

	_add_caption("Initial Diplomacy")
	for other_id: String in _world.ordered_nation_ids:
		if other_id == nat.id:
			continue
		var other: NationData = _world.get_nation(other_id)
		if other == null:
			continue
		var pk: String = DiplomacyEngine.pair_key(nat.id, other_id)
		var st: String = String(_diplomacy_overrides.get(pk, DiplomacyEngine.STATUS_NEUTRAL))
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)

		var lbl: Label = Label.new()
		lbl.text = other.name
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.add_theme_font_size_override("font_size", 12)
		row.add_child(lbl)

		var b: Button = Button.new()
		b.custom_minimum_size = Vector2(106, 48)
		b.text = st
		if st == DiplomacyEngine.STATUS_AT_WAR:
			b.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
		elif st == DiplomacyEngine.STATUS_ALLIED:
			b.add_theme_color_override("font_color", Color(0.45, 0.85, 0.92, 1.0))
		b.pressed.connect(func() -> void:
			EventBus.ui_click_sfx.emit()
			if st == DiplomacyEngine.STATUS_NEUTRAL:
				_diplomacy_overrides[pk] = DiplomacyEngine.STATUS_AT_WAR
			elif st == DiplomacyEngine.STATUS_AT_WAR:
				_diplomacy_overrides[pk] = DiplomacyEngine.STATUS_ALLIED
			else:
				_diplomacy_overrides.erase(pk)
			_rebuild_dock()
		)
		row.add_child(b)
		_dock_body.add_child(row)


func _on_add_new_nation() -> void:
	EventBus.ui_click_sfx.emit()
	var idx: int = _next_custom_nation_idx
	_next_custom_nation_idx += 1
	var nid: String = "custom_nation_%d" % idx
	while _world.nations.has(nid):
		idx = _next_custom_nation_idx
		_next_custom_nation_idx += 1
		nid = "custom_nation_%d" % idx
	var n: NationData = NationData.new()
	n.id = nid
	n.name = "Free State %d" % idx
	n.adjective = "Free"
	n.color_hex = COLOR_SWATCHES[idx % COLOR_SWATCHES.size()]
	n.flag_colors = PackedStringArray([n.color_hex, "#EDE2C8", "#1E2531"])
	n.ideology = "republic"
	n.treasury = 350
	n.manpower = 45000
	n.capital_id = -1
	_world.nations[nid] = n
	_world.ordered_nation_ids.append(nid)
	_starting_armies[nid] = {"capital_regiments": 2, "border_regiments": 2}
	_brush_nation_id = nid
	_rebuild_dock()
	_set_status("Created %s. Paint at least 1 province & set its capital!" % n.name, true)


func _on_validate_and_export() -> void:
	EventBus.ui_click_sfx.emit()
	if _world == null:
		return
	var diplo_pairs: Array[Dictionary] = []
	for pk: Variant in _diplomacy_overrides.keys():
		var parts: PackedStringArray = String(pk).split("|")
		if parts.size() == 2:
			diplo_pairs.append({
				"a": parts[0],
				"b": parts[1],
				"status": String(_diplomacy_overrides[pk]),
			})
	var res: Dictionary = DataLoader.validate_and_export_scenario_mod(
		_world,
		_slug_edit.text,
		{
			"title": _title_edit.text,
			"author": "Player Editor",
			"description": "Custom scenario created in Sovereign Front Scenario Editor.",
		},
		diplo_pairs,
		_starting_armies
	)
	if bool(res.get("ok", false)):
		EventBus.victory_chime_sfx.emit()
		_set_status("Exported successfully to %s/scenario.json" % String(res.get("path", "")), true)
	else:
		var errs: Array = res.get("errors", []) as Array
		_set_status("Validation failed: %s" % "; ".join(errs), false)


func _add_caption(text: String) -> void:
	var l: Label = Label.new()
	l.text = text.to_upper()
	l.add_theme_font_size_override("font_size", 11)
	l.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
	_dock_body.add_child(l)


func _add_stepper(label_text: String, on_minus: Callable, on_plus: Callable) -> void:
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var m_btn: Button = Button.new()
	m_btn.custom_minimum_size = Vector2(54, 48)
	m_btn.text = "-"
	m_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		on_minus.call()
	)
	row.add_child(m_btn)
	var lbl: Label = Label.new()
	lbl.text = label_text
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(lbl)
	var p_btn: Button = Button.new()
	p_btn.custom_minimum_size = Vector2(54, 48)
	p_btn.text = "+"
	p_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		on_plus.call()
	)
	row.add_child(p_btn)
	_dock_body.add_child(row)


func _set_status(msg: String, ok: bool) -> void:
	_status_lbl.text = msg
	_status_lbl.add_theme_color_override(
		"font_color",
		Color(0.76, 0.90, 0.74, 1.0) if ok else Color(0.95, 0.44, 0.36, 1.0)
	)


func _return_to_title() -> void:
	EventBus.ui_click_sfx.emit()
	get_tree().change_scene_to_file("res://scenes/TitleScreen.tscn")
