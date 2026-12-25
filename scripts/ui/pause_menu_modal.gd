class_name PauseMenuModal
extends Control
## In-game War-Room Pause Menu (Resume, Save, Load, Settings, Return to Title).

signal resume_requested()
signal save_requested()
signal load_requested()
signal settings_requested()
signal return_to_title_requested()

@onready var _resume_btn: Button = $Panel/VBox/ResumeBtn
@onready var _save_btn: Button = $Panel/VBox/SaveBtn
@onready var _load_btn: Button = $Panel/VBox/LoadBtn
@onready var _settings_btn: Button = $Panel/VBox/SettingsBtn
@onready var _title_btn: Button = $Panel/VBox/TitleBtn


func _ready() -> void:
	visible = false
	_resume_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		visible = false
		resume_requested.emit()
	)
	_save_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		visible = false
		save_requested.emit()
	)
	_load_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		visible = false
		load_requested.emit()
	)
	_settings_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		visible = false
		settings_requested.emit()
	)
	_title_btn.pressed.connect(func() -> void:
		EventBus.ui_click_sfx.emit()
		visible = false
		return_to_title_requested.emit()
	)


func open_modal() -> void:
	visible = true


func close_modal() -> void:
	visible = false
