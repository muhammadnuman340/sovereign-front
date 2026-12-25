class_name TechGraphCanvas
extends Control
## Draws crisp brushed-brass prerequisite connector lines between tech tree node cards.

var _lines: Array[Dictionary] = []


func set_connections(connections: Array[Dictionary]) -> void:
	_lines = connections
	queue_redraw()


func _draw() -> void:
	for conn: Dictionary in _lines:
		var a: Vector2 = conn["from"] as Vector2
		var b: Vector2 = conn["to"] as Vector2
		var color: Color = conn["color"] as Color
		var width: float = float(conn.get("width", 2.5))
		draw_line(a, b, Color(0.05, 0.06, 0.08, 0.85), width + 2.6, true)
		draw_line(a, b, color, width, true)
