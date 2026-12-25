class_name SettingsModal
extends Control
## Shared War-Room Settings Modal (Master/Music/SFX, UI Scale, Battery Saver FPS cap, Tutorial reset).

@onready var _master_slider: HSlider = $Panel/VBox/MasterRow/Slider
@onready var _master_val: Label = $Panel/VBox/MasterRow/Val
@onready var _music_slider: HSlider = $Panel/VBox/MusicRow/Slider
@onready var _music_val: Label = $Panel/VBox/MusicRow/Val
@onready var _sfx_slider: HSlider = $Panel/VBox/SfxRow/Slider
@onready var _sfx_val: Label = $Panel/VBox/SfxRow/Val

@onready var _scale_09_btn: Button = $Panel/VBox/ScaleRow/Scale09Btn
@onready var _scale_10_btn: Button = $Panel/VBox/ScaleRow/Scale10Btn
@onready var _scale_115_btn: Button = $Panel/VBox/ScaleRow/Scale115Btn

@onready var _fps_30_btn: Button = $Panel/VBox/FpsRow/Fps30Btn
@onready var _fps_60_btn: Button = $Panel/VBox/FpsRow/Fps60Btn

@onready var _reset_tut_btn: Button = $Panel/VBox/Footer/ResetTutBtn
@onready var _close_btn: Button = $Panel/VBox/Footer/CloseBtn

var _loading_ui: bool = false


func _ready() -> void:
	visible = false
	_master_slider.value_changed.connect(_on_audio_changed)
	_music_slider.value_changed.connect(_on_audio_changed)
	_sfx_slider.value_changed.connect(_on_audio_changed)

	_scale_09_btn.pressed.connect(func() -> void: _set_ui_scale(0.9))
	_scale_10_btn.pressed.connect(func() -> void: _set_ui_scale(1.0))
	_scale_115_btn.pressed.connect(func() -> void: _set_ui_scale(1.15))

	_fps_30_btn.pressed.connect(func() -> void: _set_fps_cap(30))
	_fps_60_btn.pressed.connect(func() -> void: _set_fps_cap(60))

	_reset_tut_btn.pressed.connect(_on_reset_tutorial)
	_close_btn.pressed.connect(close_modal)


func open_modal() -> void:
	_sync_from_session()
	visible = true


func close_modal() -> void:
	EventBus.ui_click_sfx.emit()
	GameSession.save_settings()
	GameSession.apply_settings()
	visible = false


func _sync_from_session() -> void:
	_loading_ui = true
	_master_slider.value = GameSession.master_volume * 100.0
	_music_slider.value = GameSession.music_volume * 100.0
	_sfx_slider.value = GameSession.sfx_volume * 100.0
	_update_labels()
	_highlight_buttons()
	_loading_ui = false


func _on_audio_changed(_val: float) -> void:
	if _loading_ui:
		return
	GameSession.master_volume = clampf(float(_master_slider.value) / 100.0, 0.0, 1.0)
	GameSession.music_volume = clampf(float(_music_slider.value) / 100.0, 0.0, 1.0)
	GameSession.sfx_volume = clampf(float(_sfx_slider.value) / 100.0, 0.0, 1.0)
	_update_labels()
	GameSession.apply_settings()


func _set_ui_scale(val: float) -> void:
	EventBus.ui_click_sfx.emit()
	GameSession.ui_scale = val
	_highlight_buttons()
	GameSession.save_settings()
	GameSession.apply_settings()


func _set_fps_cap(cap: int) -> void:
	EventBus.ui_click_sfx.emit()
	GameSession.fps_cap = cap
	_highlight_buttons()
	GameSession.save_settings()
	GameSession.apply_settings()


func _on_reset_tutorial() -> void:
	EventBus.ui_click_sfx.emit()
	GameSession.onboarding_completed = false
	GameSession.save_settings()
	_reset_tut_btn.text = "Tutorial Reset!"


func _update_labels() -> void:
	_master_val.text = "%d%%" % int(round(_master_slider.value))
	_music_val.text = "%d%%" % int(round(_music_slider.value))
	_sfx_val.text = "%d%%" % int(round(_sfx_slider.value))


func _highlight_buttons() -> void:
	var active_col: Color = Color(0.96, 0.85, 0.56, 1.0)
	var normal_col: Color = Color(0.85, 0.82, 0.74, 1.0)
	_scale_09_btn.add_theme_color_override("font_color", active_col if is_equal_approx(GameSession.ui_scale, 0.9) else normal_col)
	_scale_10_btn.add_theme_color_override("font_color", active_col if is_equal_approx(GameSession.ui_scale, 1.0) else normal_col)
	_scale_115_btn.add_theme_color_override("font_color", active_col if is_equal_approx(GameSession.ui_scale, 1.15) else normal_col)
	_fps_30_btn.add_theme_color_override("font_color", active_col if GameSession.fps_cap <= 30 else normal_col)
	_fps_60_btn.add_theme_color_override("font_color", active_col if GameSession.fps_cap > 30 else normal_col)
