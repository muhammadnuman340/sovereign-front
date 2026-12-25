class_name SafeAreaMargin
extends MarginContainer
## Applies Android camera-cutout safe-area insets on top of a baseline War-Room margin.

@export var base_margin_px: int = 12


func _ready() -> void:
	_apply_safe_area()
	get_viewport().size_changed.connect(_apply_safe_area)


func _apply_safe_area() -> void:
	var left: int = base_margin_px
	var top: int = base_margin_px
	var right: int = base_margin_px
	var bottom: int = base_margin_px

	if OS.has_feature("mobile"):
		var win_size: Vector2i = DisplayServer.window_get_size()
		var safe: Rect2i = DisplayServer.get_display_safe_area()
		if win_size.x > 0 and win_size.y > 0 and safe.size.x > 0 and safe.size.y > 0:
			var vp_size: Vector2 = get_viewport_rect().size
			var sx: float = vp_size.x / float(win_size.x)
			var sy: float = vp_size.y / float(win_size.y)
			left = maxi(base_margin_px, int(round(float(safe.position.x) * sx)))
			top = maxi(base_margin_px, int(round(float(safe.position.y) * sy)))
			right = maxi(base_margin_px, int(round(float(win_size.x - (safe.position.x + safe.size.x)) * sx)))
			bottom = maxi(base_margin_px, int(round(float(win_size.y - (safe.position.y + safe.size.y)) * sy)))

	add_theme_constant_override("margin_left", left)
	add_theme_constant_override("margin_top", top)
	add_theme_constant_override("margin_right", right)
	add_theme_constant_override("margin_bottom", bottom)
