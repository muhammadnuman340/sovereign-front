class_name PeaceConferenceModal
extends PanelContainer
## Interactive Peace Conference modal letting the victor spend War Score on
## province annexations, 12-turn War Reparations, or forced Vassalization.

@onready var _title: Label = $VBox/Header/Title
@onready var _close_btn: Button = $VBox/Header/CloseButton
@onready var _budget_label: Label = $VBox/BudgetPanel/BudgetRow/BudgetLabel
@onready var _budget_bar: ProgressBar = $VBox/BudgetPanel/BudgetRow/BudgetBar
@onready var _prov_list: VBoxContainer = $VBox/Scroll/ProvincesList
@onready var _rep_check: CheckBox = $VBox/DemandsRow/ReparationsCheck
@onready var _vas_check: CheckBox = $VBox/DemandsRow/VassalizeCheck
@onready var _sign_btn: Button = $VBox/ActionsRow/SignButton
@onready var _white_btn: Button = $VBox/ActionsRow/WhitePeaceButton

var _world: WorldState = null
var _enemy_id: String = ""
var _selected_annex: Dictionary = {}


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(func() -> void: visible = false)
	_rep_check.toggled.connect(func(_v: bool) -> void: _update_budget())
	_vas_check.toggled.connect(func(_v: bool) -> void: _update_budget())
	_sign_btn.pressed.connect(_on_sign_pressed)
	_white_btn.pressed.connect(_on_white_peace_pressed)
	EventBus.open_peace_conference_requested.connect(open_for_enemy)


func set_world(world: WorldState) -> void:
	_world = world


func open_for_enemy(enemy_id: String) -> void:
	_enemy_id = enemy_id
	_selected_annex.clear()
	_rep_check.button_pressed = false
	_vas_check.button_pressed = false
	visible = true
	refresh()


func refresh() -> void:
	for child: Node in _prov_list.get_children():
		child.queue_free()
	if _world == null or _enemy_id == "":
		return

	var enemy: NationData = _world.get_nation(_enemy_id)
	_title.text = "PEACE CONFERENCE — %s" % (enemy.name.to_upper() if enemy != null else _enemy_id.to_upper())

	for prov: ProvinceData in _world.get_nation_provinces(_enemy_id):
		var cost: int = DiplomacyEngine.get_province_war_score_cost(_world, prov.id)
		var cb: CheckBox = CheckBox.new()
		cb.custom_minimum_size = Vector2(0.0, 48.0)
		var tags: String = ""
		if enemy != null and enemy.capital_id == prov.id:
			tags = " [CAPITAL]"
		elif prov.is_vp:
			tags = " [VP]"
		if prov.controller_id == _world.player_nation_id:
			tags += " • OCCUPIED"
		cb.text = "%s%s  —  Cost: %d WS" % [prov.name, tags, cost]
		cb.button_pressed = _selected_annex.has(prov.id)
		var pid: int = prov.id
		cb.toggled.connect(func(pressed: bool) -> void:
			if pressed:
				_selected_annex[pid] = true
			else:
				_selected_annex.erase(pid)
			_update_budget()
		)
		_prov_list.add_child(cb)

	_update_budget()


func _update_budget() -> void:
	if _world == null or _enemy_id == "":
		return
	var ws: int = maxi(0, DiplomacyEngine.calculate_war_score(_world, _world.player_nation_id, _enemy_id))
	var spent: int = 0
	for pid_v: Variant in _selected_annex.keys():
		spent += DiplomacyEngine.get_province_war_score_cost(_world, int(pid_v))
	if _rep_check.button_pressed:
		spent += DiplomacyEngine.REPARATIONS_WS_COST
	if _vas_check.button_pressed:
		spent += DiplomacyEngine.VASSALIZE_WS_COST

	_budget_label.text = "WAR SCORE BUDGET: %d / %d WS" % [spent, ws]
	_budget_bar.max_value = maxf(1.0, float(ws))
	_budget_bar.value = float(mini(spent, ws))
	var over: bool = spent > ws and (not _selected_annex.is_empty() or _rep_check.button_pressed or _vas_check.button_pressed)
	_sign_btn.disabled = over
	_budget_label.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0) if over else Color(0.92, 0.80, 0.50, 1.0))


func _on_sign_pressed() -> void:
	var annexed: PackedInt32Array = PackedInt32Array()
	for pid_v: Variant in _selected_annex.keys():
		annexed.append(int(pid_v))
	EventBus.peace_treaty_signed.emit(_enemy_id, annexed, _rep_check.button_pressed, _vas_check.button_pressed)
	visible = false


func _on_white_peace_pressed() -> void:
	EventBus.peace_treaty_signed.emit(_enemy_id, PackedInt32Array(), false, false)
	visible = false
