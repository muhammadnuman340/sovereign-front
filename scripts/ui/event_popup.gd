class_name EventPopup
extends PanelContainer
## Branching Event & Dilemma popup showing crisp green/red effect preview pills per choice.

@onready var _title: Label = $VBox/Title
@onready var _desc: Label = $VBox/Description
@onready var _choices_box: VBoxContainer = $VBox/ChoicesBox

var _current_event_id: String = ""


func _ready() -> void:
	visible = false


func show_event(ev_doc: Dictionary, unit_defs: Dictionary = {}) -> void:
	if ev_doc.is_empty():
		visible = false
		return
	_current_event_id = String(ev_doc.get("id", ""))
	_title.text = String(ev_doc.get("title", "DISPATCH")).to_upper()
	_desc.text = String(ev_doc.get("description", ""))

	for child: Node in _choices_box.get_children():
		child.queue_free()

	var raw_choices: Variant = ev_doc.get("choices", [])
	if raw_choices is Array:
		var arr: Array = raw_choices as Array
		for idx: int in range(arr.size()):
			var c: Dictionary = arr[idx] as Dictionary
			var btn: Button = Button.new()
			btn.custom_minimum_size = Vector2(0.0, 56.0)
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			var effects: Dictionary = c.get("effects", {}) as Dictionary
			var pills: Array[Dictionary] = EventEngine.format_effect_pills(effects, unit_defs)
			var pill_texts: Array[String] = []
			for pill: Dictionary in pills:
				var sign_dot: String = "+ " if bool(pill["positive"]) else "- "
				pill_texts.append(sign_dot + String(pill["text"]))
			btn.text = "%s\n%s" % [
				String(c.get("label", "Option %d" % (idx + 1))),
				"   •   ".join(pill_texts) if not pill_texts.is_empty() else String(c.get("flavor", ""))
			]
			var chosen_idx: int = idx
			var ev_id: String = _current_event_id
			btn.pressed.connect(func() -> void:
				visible = false
				EventBus.event_choice_selected.emit(ev_id, chosen_idx)
			)
			_choices_box.add_child(btn)

	visible = true
