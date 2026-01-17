extends Node2D

# Simple example showing how to use the custom_ui.gd base system
# For a complete implementation, see game_ui_controller.gd

# This script extends the CustomUI system and demonstrates basic usage
# The full GameUIController handles the complete game UI with building mode

enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

var panels: Dictionary = {}
var screen_size: Vector2

func _ready():
	screen_size = get_viewport().get_visible_rect().size
	print("Custom UI Example loaded. See game_ui_controller.gd for full implementation.")

# Register a panel for sliding animations
func register_panel(panel_name: String, panel_node: Node2D, shown_pos: Vector2, direction: SlideDirection):
	var hidden_pos = _calculate_hidden_pos(panel_node, direction, shown_pos)
	panels[panel_name] = {
		"node": panel_node,
		"shown_pos": shown_pos,
		"hidden_pos": hidden_pos,
		"direction": direction,
		"is_visible": false
	}
	panel_node.position = hidden_pos

func _calculate_hidden_pos(panel: Node2D, direction: SlideDirection, shown_pos: Vector2) -> Vector2:
	var size = panel.get_meta("size") if panel.has_meta("size") else Vector2(200, 200)
	match direction:
		SlideDirection.LEFT:
			return Vector2(-size.x - 50, shown_pos.y)
		SlideDirection.RIGHT:
			return Vector2(screen_size.x + 50, shown_pos.y)
		SlideDirection.TOP:
			return Vector2(shown_pos.x, -size.y - 50)
		SlideDirection.BOTTOM:
			return Vector2(shown_pos.x, screen_size.y + 50)
	return shown_pos

func show_panel(panel_name: String):
	if panels.has(panel_name):
		var data = panels[panel_name]
		var tween = create_tween().set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
		tween.tween_property(data["node"], "position", data["shown_pos"], 0.3)
		data["is_visible"] = true

func hide_panel(panel_name: String):
	if panels.has(panel_name):
		var data = panels[panel_name]
		var tween = create_tween().set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BACK)
		tween.tween_property(data["node"], "position", data["hidden_pos"], 0.3)
		data["is_visible"] = false

func toggle_panel(panel_name: String):
	if panels.has(panel_name):
		if panels[panel_name]["is_visible"]:
			hide_panel(panel_name)
		else:
			show_panel(panel_name)

func is_panel_visible(panel_name: String) -> bool:
	return panels.get(panel_name, {}).get("is_visible", false)

func setup_click_detection(element: Node2D, callback: Callable):
	var area = element.get_node_or_null("Area2D")
	if area:
		area.input_event.connect(func(_vp, event, _idx):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				callback.call()
		)
