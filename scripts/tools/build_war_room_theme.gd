extends SceneTree
## Generates res://themes/war_room_theme.tres with the Tactical War-Room palette:
## Dark Slate surfaces + Brushed Brass borders/accents + Parchment typography.

const OUTPUT_PATH: String = "res://themes/war_room_theme.tres"

const COL_SLATE_DEEP: Color = Color(0.082, 0.102, 0.133, 0.96)     # #151A22
const COL_SLATE_MID: Color = Color(0.118, 0.145, 0.192, 0.96)      # #1E2531
const COL_SLATE_ELEVATED: Color = Color(0.153, 0.192, 0.259, 0.98) # #273142
const COL_SLATE_PRESSED: Color = Color(0.067, 0.082, 0.110, 0.98)  # #11151C

const COL_BRASS: Color = Color(0.773, 0.627, 0.349, 1.0)           # #C5A059
const COL_BRASS_BRIGHT: Color = Color(0.890, 0.773, 0.494, 1.0)    # #E3C57E
const COL_BRASS_DARK: Color = Color(0.486, 0.392, 0.212, 1.0)      # #7C6436

const COL_PARCHMENT: Color = Color(0.929, 0.886, 0.784, 1.0)       # #EDE2C8
const COL_STEEL: Color = Color(0.604, 0.651, 0.710, 1.0)           # #9AA6B5
const COL_STEEL_DIM: Color = Color(0.420, 0.467, 0.529, 1.0)


func _init() -> void:
	DirAccess.make_dir_recursive_absolute("res://themes")
	var theme: Theme = Theme.new()
	theme.default_font_size = 15

	# Panel & PanelContainer: dark slate card with brushed brass trim.
	var panel_sb: StyleBoxFlat = _make_box(COL_SLATE_DEEP, COL_BRASS, 2, 6, 12, 10)
	panel_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	panel_sb.shadow_size = 10
	panel_sb.shadow_offset = Vector2(0, 4)
	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	theme.set_stylebox("panel", "Panel", _make_box(COL_SLATE_MID, COL_BRASS_DARK, 1, 4, 8, 6))

	# Buttons: cohesive brass-trimmed tactical controls.
	var btn_normal: StyleBoxFlat = _make_box(COL_SLATE_MID, COL_BRASS_DARK, 1, 5, 14, 10)
	var btn_hover: StyleBoxFlat = _make_box(COL_SLATE_ELEVATED, COL_BRASS_BRIGHT, 2, 5, 14, 10)
	var btn_pressed: StyleBoxFlat = _make_box(COL_SLATE_PRESSED, COL_BRASS, 2, 5, 14, 10)
	var btn_disabled: StyleBoxFlat = _make_box(Color(0.10, 0.12, 0.15, 0.65), Color(0.32, 0.28, 0.20, 0.55), 1, 5, 14, 10)
	var btn_focus: StyleBoxFlat = _make_box(Color(0.0, 0.0, 0.0, 0.0), COL_BRASS_BRIGHT, 2, 5, 14, 10)

	theme.set_stylebox("normal", "Button", btn_normal)
	theme.set_stylebox("hover", "Button", btn_hover)
	theme.set_stylebox("pressed", "Button", btn_pressed)
	theme.set_stylebox("disabled", "Button", btn_disabled)
	theme.set_stylebox("focus", "Button", btn_focus)

	theme.set_color("font_color", "Button", COL_PARCHMENT)
	theme.set_color("font_hover_color", "Button", COL_BRASS_BRIGHT)
	theme.set_color("font_pressed_color", "Button", COL_BRASS_BRIGHT)
	theme.set_color("font_focus_color", "Button", COL_PARCHMENT)
	theme.set_color("font_disabled_color", "Button", COL_STEEL_DIM)
	theme.set_font_size("font_size", "Button", 14)

	# Labels: parchment primary text with subtle dark shadow for legibility.
	theme.set_color("font_color", "Label", COL_PARCHMENT)
	theme.set_color("font_shadow_color", "Label", Color(0.0, 0.0, 0.0, 0.65))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 1)

	# Separators: thin brushed brass rules.
	var hsep: StyleBoxLine = StyleBoxLine.new()
	hsep.color = Color(COL_BRASS.r, COL_BRASS.g, COL_BRASS.b, 0.45)
	hsep.thickness = 1
	theme.set_stylebox("separator", "HSeparator", hsep)

	var vsep: StyleBoxLine = StyleBoxLine.new()
	vsep.color = Color(COL_BRASS.r, COL_BRASS.g, COL_BRASS.b, 0.45)
	vsep.thickness = 1
	vsep.vertical = true
	theme.set_stylebox("separator", "VSeparator", vsep)

	# ScrollContainer & HScrollBar/VScrollBar: subtle slate/brass styling.
	theme.set_stylebox("panel", "ScrollContainer", StyleBoxEmpty.new())
	var scroll_bg: StyleBoxFlat = _make_box(COL_SLATE_PRESSED, COL_BRASS_DARK, 1, 3, 2, 2)
	var scroll_grabber: StyleBoxFlat = _make_box(COL_BRASS_DARK, COL_BRASS, 1, 3, 2, 2)
	var scroll_grabber_hl: StyleBoxFlat = _make_box(COL_BRASS, COL_BRASS_BRIGHT, 1, 3, 2, 2)
	for sb_type: String in ["HScrollBar", "VScrollBar"]:
		theme.set_stylebox("scroll", sb_type, scroll_bg)
		theme.set_stylebox("grabber", sb_type, scroll_grabber)
		theme.set_stylebox("grabber_highlight", sb_type, scroll_grabber_hl)
		theme.set_stylebox("grabber_pressed", sb_type, scroll_grabber_hl)

	# ProgressBar: dark slate trough + brushed brass fill (no default gray bars).
	var pb_bg: StyleBoxFlat = _make_box(COL_SLATE_PRESSED, COL_BRASS_DARK, 1, 4, 2, 2)
	var pb_fill: StyleBoxFlat = _make_box(COL_BRASS, COL_BRASS_BRIGHT, 1, 3, 2, 2)
	theme.set_stylebox("background", "ProgressBar", pb_bg)
	theme.set_stylebox("fill", "ProgressBar", pb_fill)

	# CheckBox: parchment text & brass hover/focus colors.
	theme.set_color("font_color", "CheckBox", COL_PARCHMENT)
	theme.set_color("font_hover_color", "CheckBox", COL_BRASS_BRIGHT)
	theme.set_color("font_pressed_color", "CheckBox", COL_BRASS_BRIGHT)

	# LineEdit: dark slate input field with brass focus outline.
	theme.set_stylebox("normal", "LineEdit", _make_box(COL_SLATE_PRESSED, COL_BRASS_DARK, 1, 5, 10, 8))
	theme.set_stylebox("focus", "LineEdit", _make_box(COL_SLATE_MID, COL_BRASS_BRIGHT, 2, 5, 10, 8))
	theme.set_stylebox("read_only", "LineEdit", _make_box(COL_SLATE_DEEP, COL_STEEL_DIM, 1, 5, 10, 8))
	theme.set_color("font_color", "LineEdit", COL_PARCHMENT)
	theme.set_color("font_placeholder_color", "LineEdit", COL_STEEL_DIM)
	theme.set_color("caret_color", "LineEdit", COL_BRASS_BRIGHT)
	theme.set_font_size("font_size", "LineEdit", 14)

	# OptionButton: inherits brass-trimmed Button style.
	theme.set_stylebox("normal", "OptionButton", btn_normal)
	theme.set_stylebox("hover", "OptionButton", btn_hover)
	theme.set_stylebox("pressed", "OptionButton", btn_pressed)
	theme.set_stylebox("disabled", "OptionButton", btn_disabled)
	theme.set_stylebox("focus", "OptionButton", btn_focus)
	theme.set_color("font_color", "OptionButton", COL_PARCHMENT)
	theme.set_color("font_hover_color", "OptionButton", COL_BRASS_BRIGHT)
	theme.set_font_size("font_size", "OptionButton", 14)

	# PopupMenu: dropdown menu in dark slate & brass.
	theme.set_stylebox("panel", "PopupMenu", _make_box(COL_SLATE_DEEP, COL_BRASS, 2, 5, 6, 6))
	theme.set_stylebox("hover", "PopupMenu", _make_box(COL_SLATE_ELEVATED, COL_BRASS_BRIGHT, 1, 4, 8, 6))
	theme.set_color("font_color", "PopupMenu", COL_PARCHMENT)
	theme.set_color("font_hover_color", "PopupMenu", COL_BRASS_BRIGHT)
	theme.set_font_size("font_size", "PopupMenu", 14)

	# HSlider: dark trough with brushed brass active bar.
	var sl_bg: StyleBoxFlat = _make_box(COL_SLATE_PRESSED, COL_BRASS_DARK, 1, 4, 4, 4)
	sl_bg.content_margin_top = 4.0
	sl_bg.content_margin_bottom = 4.0
	var sl_fill: StyleBoxFlat = _make_box(COL_BRASS, COL_BRASS_BRIGHT, 1, 4, 4, 4)
	sl_fill.content_margin_top = 4.0
	sl_fill.content_margin_bottom = 4.0
	var sl_hl: StyleBoxFlat = _make_box(COL_BRASS_BRIGHT, COL_PARCHMENT, 1, 4, 4, 4)
	sl_hl.content_margin_top = 4.0
	sl_hl.content_margin_bottom = 4.0
	theme.set_stylebox("slider", "HSlider", sl_bg)
	theme.set_stylebox("grabber_area", "HSlider", sl_fill)
	theme.set_stylebox("grabber_area_highlight", "HSlider", sl_hl)

	# TooltipPanel fallback in War-Room palette.
	theme.set_stylebox("panel", "TooltipPanel", _make_box(COL_SLATE_DEEP, COL_BRASS, 1, 4, 8, 6))
	theme.set_color("font_color", "TooltipLabel", COL_PARCHMENT)

	var err: Error = ResourceSaver.save(theme, OUTPUT_PATH)
	if err != OK:
		push_error("BuildWarRoomTheme: Failed saving %s (err=%d)" % [OUTPUT_PATH, err])
		quit(1)
		return
	print("BuildWarRoomTheme: Saved %s" % OUTPUT_PATH)
	quit(0)


func _make_box(
	bg: Color,
	border: Color,
	border_width: int,
	radius: int,
	pad_h: int,
	pad_v: int
) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(border_width)
	sb.set_corner_radius_all(radius)
	sb.content_margin_left = float(pad_h)
	sb.content_margin_right = float(pad_h)
	sb.content_margin_top = float(pad_v)
	sb.content_margin_bottom = float(pad_v)
	return sb
