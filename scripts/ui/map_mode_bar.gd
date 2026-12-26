class_name MapModeBar
extends VBoxContainer
## Compact right-edge War-Room bar with 6 instant GPU map modes, Fog toggle, and color legend pill.

const MODE_LABELS: Array[Dictionary] = [
	{"id": PaletteEncoder.MODE_POLITICAL, "label": "Pol", "full": "Political"},
	{"id": PaletteEncoder.MODE_TERRAIN, "label": "Terr", "full": "Terrain"},
	{"id": PaletteEncoder.MODE_DIPLOMACY, "label": "Diplo", "full": "Diplomacy"},
	{"id": PaletteEncoder.MODE_SUPPLY, "label": "Supp", "full": "Supply"},
	{"id": PaletteEncoder.MODE_ECONOMY, "label": "Econ", "full": "Economy"},
	{"id": PaletteEncoder.MODE_UNREST, "label": "Unr", "full": "Unrest"},
]

@onready var _mode_buttons_box: GridContainer = $BarPanel/VBox/ModesList
@onready var _fog_button: Button = $BarPanel/VBox/FogButton
@onready var _legend_title: Label = $LegendPanel/LegendVBox/LegendTitle
@onready var _legend_rows: VBoxContainer = $LegendPanel/LegendVBox/LegendRows

var _active_mode: String = PaletteEncoder.MODE_POLITICAL
var _fog_enabled: bool = true
var _buttons_by_mode: Dictionary = {}
var _sb_active: StyleBoxFlat = null
var _sb_inactive: StyleBoxFlat = null


func _ready() -> void:
	_sb_active = StyleBoxFlat.new()
	_sb_active.set_corner_radius_all(5)
	_sb_active.set_border_width_all(2)
	_sb_active.content_margin_left = 6.0
	_sb_active.content_margin_right = 6.0
	_sb_active.content_margin_top = 4.0
	_sb_active.content_margin_bottom = 4.0
	_sb_active.bg_color = Color(0.22, 0.19, 0.11, 0.96)
	_sb_active.border_color = Color(0.92, 0.78, 0.48, 1.0)

	_sb_inactive = StyleBoxFlat.new()
	_sb_inactive.set_corner_radius_all(5)
	_sb_inactive.set_border_width_all(1)
	_sb_inactive.content_margin_left = 6.0
	_sb_inactive.content_margin_right = 6.0
	_sb_inactive.content_margin_top = 4.0
	_sb_inactive.content_margin_bottom = 4.0
	_sb_inactive.bg_color = Color(0.118, 0.145, 0.192, 0.92)
	_sb_inactive.border_color = Color(0.486, 0.392, 0.212, 0.75)

	_build_mode_buttons()
	_fog_button.pressed.connect(_on_fog_toggled)
	EventBus.map_mode_changed.connect(_on_external_mode_changed)
	EventBus.fog_of_war_toggled.connect(_on_external_fog_changed)
	_refresh_visuals()


## Compact layout while the Province Inspector sheet is open: hides title and
## legend and switches to a 3-column grid so the bar stays short.
func set_compact(compact: bool) -> void:
	$BarPanel/VBox/Title.visible = not compact
	$BarPanel/VBox/HSeparator.visible = not compact
	$LegendPanel.visible = not compact
	_mode_buttons_box.columns = 3 if compact else 2
	custom_minimum_size.x = 232.0 if compact else 166.0
	_fog_button.custom_minimum_size.x = 214.0 if compact else 148.0
	offset_left = -238.0 if compact else -172.0
	offset_bottom = offset_top + 10.0
	reset_size()


func _build_mode_buttons() -> void:
	for child: Node in _mode_buttons_box.get_children():
		child.queue_free()
	_buttons_by_mode.clear()

	for m_def: Dictionary in MODE_LABELS:
		var mid: String = String(m_def["id"])
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(72.0, 48.0)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.text = String(m_def["label"])
		btn.tooltip_text = String(m_def["full"])
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(_on_mode_button_pressed.bind(mid))
		_mode_buttons_box.add_child(btn)
		_buttons_by_mode[mid] = btn


func _on_mode_button_pressed(mid: String) -> void:
	_active_mode = mid
	_refresh_visuals()
	EventBus.map_mode_changed.emit(mid)


func _on_fog_toggled() -> void:
	_fog_enabled = not _fog_enabled
	_refresh_visuals()
	EventBus.fog_of_war_toggled.emit(_fog_enabled)


func _on_external_mode_changed(mode: String) -> void:
	if mode != _active_mode:
		_active_mode = mode
		_refresh_visuals()


func _on_external_fog_changed(enabled: bool) -> void:
	if enabled != _fog_enabled:
		_fog_enabled = enabled
		_refresh_visuals()


func _refresh_visuals() -> void:
	for mid_v: Variant in _buttons_by_mode.keys():
		var mid: String = String(mid_v)
		var btn: Button = _buttons_by_mode[mid] as Button
		var active: bool = mid == _active_mode
		if active:
			btn.add_theme_stylebox_override("normal", _sb_active)
			btn.add_theme_color_override("font_color", Color(0.96, 0.86, 0.56, 1.0))
		else:
			btn.add_theme_stylebox_override("normal", _sb_inactive)
			btn.add_theme_color_override("font_color", Color(0.86, 0.83, 0.75, 0.92))

	_fog_button.text = "Fog: ON" if _fog_enabled else "Fog: OFF"
	_fog_button.add_theme_color_override(
		"font_color",
		Color(0.95, 0.82, 0.48, 1.0) if _fog_enabled else Color(0.65, 0.70, 0.76, 1.0)
	)

	_legend_title.text = "%s LEGEND" % _active_mode.to_upper()
	for child: Node in _legend_rows.get_children():
		child.queue_free()
	for entry: Dictionary in PaletteEncoder.get_mode_legend(_active_mode):
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 6)
		var swatch: ColorRect = ColorRect.new()
		swatch.custom_minimum_size = Vector2(12.0, 12.0)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = entry["color"] as Color
		row.add_child(swatch)
		var lbl: Label = Label.new()
		lbl.text = String(entry["label"])
		lbl.add_theme_font_size_override("font_size", 10)
		lbl.add_theme_color_override("font_color", Color(0.88, 0.85, 0.78, 0.95))
		row.add_child(lbl)
		_legend_rows.add_child(row)
