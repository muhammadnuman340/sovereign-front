class_name OnboardingOverlay
extends Control
## Skippable 4-step first-turn onboarding card persisted via user://settings.cfg.

const STEPS: Array[Dictionary] = [
	{
		"title": "1 / 4  -  TAP A PROVINCE",
		"body": "Tap any province or sea zone on the map to inspect its owner, terrain, supply limit, buildings, and stationed forces.",
	},
	{
		"title": "2 / 4  -  RECRUIT OR BUILD",
		"body": "Use the Recruit and Build tabs in the bottom Command Sheet to raise infantry, armor, artillery, fleets, air wings, and industry.",
	},
	{
		"title": "3 / 4  -  QUEUE MOVE / ATTACK",
		"body": "Open the Orders tab, pick an army or fleet, and tap a highlighted neighbor to queue a move, attack, or air mission.",
	},
	{
		"title": "4 / 4  -  PRESS END TURN",
		"body": "Tap END TURN in the top-right bar to resolve movement, combined-arms battles, research progress, and rival AI turns.",
	},
]

@onready var _step_title: Label = $Card/VBox/StepTitle
@onready var _step_body: Label = $Card/VBox/StepBody
@onready var _skip_btn: Button = $Card/VBox/Buttons/SkipBtn
@onready var _next_btn: Button = $Card/VBox/Buttons/NextBtn

var _index: int = 0


func _ready() -> void:
	visible = false
	_skip_btn.pressed.connect(_finish)
	_next_btn.pressed.connect(_on_next)


func open_tutorial() -> void:
	_index = 0
	_render_step()
	visible = true


func close_tutorial() -> void:
	visible = false


func _on_next() -> void:
	EventBus.ui_click_sfx.emit()
	_index += 1
	if _index >= STEPS.size():
		_finish()
	else:
		_render_step()


func _finish() -> void:
	EventBus.ui_click_sfx.emit()
	GameSession.onboarding_completed = true
	GameSession.save_settings()
	visible = false


func _render_step() -> void:
	var step: Dictionary = STEPS[clampi(_index, 0, STEPS.size() - 1)]
	_step_title.text = String(step["title"])
	_step_body.text = String(step["body"])
	_next_btn.text = "Finish" if _index == STEPS.size() - 1 else "Next"
