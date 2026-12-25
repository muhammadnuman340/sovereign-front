class_name MapModeBar
extends VBoxContainer
## Compact right-edge War-Room bar with 6 instant GPU map modes, Fog toggle, and color legend pill.

const MODE_LABELS: Array[Dictionary] = [
	{"id": PaletteEncoder.MODE_POLITICAL, "label": "Political"},
	{"id": PaletteEncoder.MODE_TERRAIN, "label": "Terrain"},
	{"id": PaletteEncoder.MODE_DIPLOMACY, "label": "Diplomacy"},
	{"id": PaletteEncoder.MODE_SUPPLY, "label": "Supply"},
	{"id": PaletteEncoder.MODE_ECONOMY, "label": "Economy"},
	{"id": PaletteEncoder.MODE_UNREST, "label": "Unrest"},
]

@onready var _mode_buttons_box: VBoxContainer = $BarPanel/VBox/ModesList
@onready var _fog_button: Button = $BarPanel/VBox/FogButton
@onready var _legend_title: Label = $LegendPanel/LegendVBox/LegendTitle
@onready var _legend_rows: VBoxContainer = $LegendPanel/LegendVBox/LegendRows

var _active_mode: String = PaletteEncoder.MODE_POLITICAL
var _fog_enabled: bool = true
var _buttons_by_mode: Dictionary = {}


func _ready() -> void:
	_build_mode_buttons()
	_fog_button.pressed.connect(_on_fog_toggled)
	EventBus.map_mode_changed.connect(_on_external_mode_changed)
	EventBus.fog_of_war_toggled.connect(_on_external_fog_changed)
	_refresh_visuals()


func _build_mode_buttons() -> void:
	for child: Node in _mode_buttons_box.get_children():
		child.queue_free()
	_buttons_by_mode.clear()

	for m_def: Dictionary in MODE_LABELS:
		var mid: String = String(m_def["id"])
		var btn: Button = Button.new()
		btn.custom_minimum_size = Vector2(114.0, 48.0)
		btn.text = String(m_def["label"])
		btn.add_theme_font_size_override("font_size", 12)
		btn.pressed.connect(func() -> void:
			_active_mode = mid
			_refresh_visuals()
			EventBus.map_mode_changed.emit(mid)
		)
		_mode_buttons_box.add_child(btn)
		_buttons_by_mode[mid] = btn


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
		var sb: StyleBoxFlat = StyleBoxFlat.new()
		sb.set_corner_radius_all(5)
		sb.set_border_width_all(2 if active else 1)
		sb.content_margin_left = 8.0
		sb.content_margin_right = 8.0
		sb.content_margin_top = 6.0
		sb.content_margin_bottom = 6.0
		if active:
			sb.bg_color = Color(0.22, 0.19, 0.11, 0.96)
			sb.border_color = Color(0.92, 0.78, 0.48, 1.0)
			btn.add_theme_color_override("font_color", Color(0.96, 0.86, 0.56, 1.0))
		else:
			sb.bg_color = Color(0.118, 0.145, 0.192, 0.92)
			sb.border_color = Color(0.486, 0.392, 0.212, 0.75)
			btn.add_theme_color_override("font_color", Color(0.86, 0.83, 0.75, 0.92))
		btn.add_theme_stylebox_override("normal", sb)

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
