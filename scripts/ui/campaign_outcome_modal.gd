class_name CampaignOutcomeModal
extends PanelContainer
## Displays final Victory or Defeat summary with Continue Observing or Return to Title.

signal continue_requested
signal return_to_title_requested

@onready var _title_lbl: Label = $VBox/Title
@onready var _subtitle_lbl: Label = $VBox/Subtitle
@onready var _stats_lbl: Label = $VBox/StatsPanel/StatsLabel
@onready var _continue_btn: Button = $VBox/Buttons/ContinueBtn
@onready var _title_btn: Button = $VBox/Buttons/ReturnBtn


func _ready() -> void:
	visible = false
	_continue_btn.pressed.connect(_on_continue_pressed)
	_title_btn.pressed.connect(_on_return_pressed)


func open_outcome(world: WorldState, outcome: String) -> void:
	if world == null:
		return
	var is_victory: bool = outcome == "victory"
	var nat: NationData = world.get_nation(world.player_nation_id)
	var nat_name: String = nat.name.to_upper() if nat != null else world.player_nation_id.to_upper()
	var prov_cnt: int = world.get_controlled_provinces(world.player_nation_id).size()

	_title_lbl.text = "VICTORY ACHIEVED" if is_victory else "CAMPAIGN DEFEAT"
	_title_lbl.add_theme_color_override(
		"font_color",
		Color(0.95, 0.82, 0.44, 1.0) if is_victory else Color(0.95, 0.44, 0.36, 1.0)
	)
	_subtitle_lbl.text = (
		"%s has secured total dominion over the theater." % nat_name
		if is_victory
		else "%s has lost all controlled territory." % nat_name
	)
	_stats_lbl.text = "Final Date: %s\nTurns Completed: %d\nProvinces Controlled: %d\nTotal Battles Fought: %d" % [
		world.get_date_string(),
		world.turn_number,
		prov_cnt,
		world.total_battles_fought,
	]
	visible = true


func _on_continue_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	visible = false
	continue_requested.emit()


func _on_return_pressed() -> void:
	EventBus.ui_click_sfx.emit()
	visible = false
	return_to_title_requested.emit()
