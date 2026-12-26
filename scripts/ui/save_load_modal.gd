class_name SaveLoadModal
extends Control
## Slot Manager displaying 5 manual slots + 3 rolling autosaves with SHA-256 verification.

signal slot_loaded(world: WorldState, slot_id: String, loaded_mods: PackedStringArray)
signal slot_saved(slot_id: String)

@onready var _title_lbl: Label = $Panel/VBox/Header/Title
@onready var _close_btn: Button = $Panel/VBox/Header/CloseBtn
@onready var _status_lbl: Label = $Panel/VBox/StatusLabel
@onready var _slot_list: VBoxContainer = $Panel/VBox/Scroll/SlotList

var _world: WorldState = null
var _allow_save: bool = false
var _active_mods: PackedStringArray = PackedStringArray()


func _ready() -> void:
	visible = false
	_close_btn.pressed.connect(close_modal)


func open_modal(world: WorldState, allow_save: bool, active_mods: PackedStringArray = PackedStringArray()) -> void:
	_world = world
	_allow_save = allow_save
	_active_mods = active_mods.duplicate()
	_title_lbl.text = "SAVE / LOAD CAMPAIGN" if allow_save else "LOAD CAMPAIGN"
	_status_lbl.text = ""
	_rebuild_slots()
	visible = true


func close_modal() -> void:
	EventBus.ui_click_sfx.emit()
	visible = false


func _rebuild_slots() -> void:
	for child: Node in _slot_list.get_children():
		child.queue_free()

	var slots: Array[Dictionary] = SaveManager.list_slots()
	for info: Dictionary in slots:
		var slot_id: String = String(info.get("slot_id", ""))
		var is_auto: bool = bool(info.get("is_auto", false))
		var exists: bool = bool(info.get("exists", false))
		var valid: bool = bool(info.get("valid", false))
		var corrupted: bool = bool(info.get("corrupted", false))

		var card: PanelContainer = PanelContainer.new()
		var row: HBoxContainer = HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var swatch: ColorRect = ColorRect.new()
		swatch.custom_minimum_size = Vector2(10, 48)
		if valid:
			swatch.color = Color.html(String(info.get("nation_color", "#C5A059")))
		elif corrupted:
			swatch.color = Color(0.85, 0.25, 0.22, 1.0)
		else:
			swatch.color = Color(0.26, 0.30, 0.36, 0.85)
		row.add_child(swatch)

		var vb: VBoxContainer = VBoxContainer.new()
		vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vb.add_theme_constant_override("separation", 2)
		row.add_child(vb)

		var slot_label_text: String = slot_id.replace("_", " ").to_upper()
		if is_auto:
			slot_label_text = "AUTOSAVE %s" % slot_id.replace("auto_", "")

		var title_l: Label = Label.new()
		title_l.add_theme_font_size_override("font_size", 14)
		if valid:
			title_l.text = "%s  -  %s" % [slot_label_text, String(info.get("nation_name", "Unknown"))]
			title_l.add_theme_color_override("font_color", Color(0.95, 0.88, 0.72, 1.0))
		elif corrupted:
			title_l.text = "%s  -  CORRUPTED SAVE" % slot_label_text
			title_l.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
		else:
			title_l.text = "%s  -  Empty Slot" % slot_label_text
			title_l.add_theme_color_override("font_color", Color(0.55, 0.60, 0.68, 1.0))
		vb.add_child(title_l)

		var sub_l: Label = Label.new()
		sub_l.add_theme_font_size_override("font_size", 11)
		if valid:
			sub_l.text = "%s  |  Turn %d  |  %d Provinces  |  SHA-256 Verified" % [
				String(info.get("date_string", "")),
				int(info.get("turn_number", 1)),
				int(info.get("province_count", 0))
			]
			sub_l.add_theme_color_override("font_color", Color(0.68, 0.74, 0.82, 1.0))
		elif corrupted:
			sub_l.text = String(info.get("error", "Checksum mismatch."))
			sub_l.add_theme_color_override("font_color", Color(0.90, 0.56, 0.50, 1.0))
		else:
			sub_l.text = "Available for saving" if (_allow_save and not is_auto) else "No campaign recorded"
			sub_l.add_theme_color_override("font_color", Color(0.45, 0.50, 0.58, 1.0))
		vb.add_child(sub_l)

		if _allow_save and (not is_auto) and _world != null:
			var save_btn: Button = Button.new()
			save_btn.custom_minimum_size = Vector2(84, 48)
			save_btn.text = "Save"
			save_btn.pressed.connect(_on_save_pressed.bind(slot_id))
			row.add_child(save_btn)

		if valid:
			var load_btn: Button = Button.new()
			load_btn.custom_minimum_size = Vector2(84, 48)
			load_btn.text = "Load"
			load_btn.pressed.connect(_on_load_pressed.bind(slot_id))
			row.add_child(load_btn)

		if exists:
			var del_btn: Button = Button.new()
			del_btn.custom_minimum_size = Vector2(68, 48)
			del_btn.text = "Del"
			del_btn.pressed.connect(_on_delete_pressed.bind(slot_id))
			row.add_child(del_btn)

		_slot_list.add_child(card)


func _on_save_pressed(slot_id: String) -> void:
	if _world == null:
		return
	EventBus.ui_click_sfx.emit()
	var res: Dictionary = SaveManager.save_slot(_world, slot_id, SaveManager.SAVES_DIR, _active_mods)
	if bool(res.get("ok", false)):
		_status_lbl.text = "Saved to %s (SHA-256 verified)." % slot_id.to_upper()
		_status_lbl.add_theme_color_override("font_color", Color(0.55, 0.88, 0.58, 1.0))
		slot_saved.emit(slot_id)
	else:
		_status_lbl.text = "Save failed: %s" % String(res.get("error", "Unknown error"))
		_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
	_rebuild_slots()


func _on_load_pressed(slot_id: String) -> void:
	EventBus.ui_click_sfx.emit()
	var res: Dictionary = SaveManager.load_slot(slot_id)
	if bool(res.get("ok", false)) and res.get("world") is WorldState:
		visible = false
		var loaded_mods: PackedStringArray = res.get("active_mods", PackedStringArray()) as PackedStringArray
		slot_loaded.emit(res["world"] as WorldState, slot_id, loaded_mods)
	else:
		_status_lbl.text = "Load failed: %s" % String(res.get("error", "Corrupted save"))
		_status_lbl.add_theme_color_override("font_color", Color(0.95, 0.44, 0.36, 1.0))
		_rebuild_slots()


func _on_delete_pressed(slot_id: String) -> void:
	EventBus.ui_click_sfx.emit()
	SaveManager.delete_slot(slot_id)
	_status_lbl.text = "Deleted %s." % slot_id.to_upper()
	_status_lbl.add_theme_color_override("font_color", Color(0.89, 0.77, 0.49, 1.0))
	_rebuild_slots()
