extends Node2D

# Custom UI system using sprites and Area2D for detection
# UI elements rest outside screen and roll in/out when called

signal menu_opened(menu_name: String)
signal menu_closed(menu_name: String)

# Screen dimensions (will be set on ready)
var screen_size: Vector2

# Animation settings
@export var slide_duration: float = 0.4
@export var slide_ease: Tween.EaseType = Tween.EASE_OUT
@export var slide_trans: Tween.TransitionType = Tween.TRANS_BACK

# Dictionary to track UI panels and their states
# Format: { "panel_name": { "node": Node2D, "hidden_pos": Vector2, "shown_pos": Vector2, "is_visible": bool } }
var ui_panels: Dictionary = {}

# Active tweens for each panel (to cancel if needed)
var active_tweens: Dictionary = {}

# Slide directions
enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

func _ready():
	screen_size = get_viewport().get_visible_rect().size
	# Listen for window resize
	get_tree().root.size_changed.connect(_on_screen_resized)

func _on_screen_resized():
	screen_size = get_viewport().get_visible_rect().size
	_recalculate_panel_positions()

# Recalculate all panel positions when screen size changes
func _recalculate_panel_positions():
	for panel_name in ui_panels.keys():
		var panel_data = ui_panels[panel_name]
		var node = panel_data["node"]
		var direction = panel_data["direction"]
		var shown_pos = panel_data["shown_pos"]
		
		# Recalculate hidden position based on direction
		var hidden_pos = _calculate_hidden_position(node, direction, shown_pos)
		panel_data["hidden_pos"] = hidden_pos
		
		# If panel is currently hidden, move it to new hidden position
		if not panel_data["is_visible"]:
			node.position = hidden_pos

# Register a UI panel that will slide in/out
# panel_node: The Node2D containing the UI element (sprite + Area2D)
# shown_position: Where the panel should be when visible
# slide_from: Which direction to slide from (LEFT, RIGHT, TOP, BOTTOM)
func register_panel(panel_name: String, panel_node: Node2D, shown_position: Vector2, slide_from: SlideDirection):
	var hidden_pos = _calculate_hidden_position(panel_node, slide_from, shown_position)
	
	ui_panels[panel_name] = {
		"node": panel_node,
		"hidden_pos": hidden_pos,
		"shown_pos": shown_position,
		"direction": slide_from,
		"is_visible": false
	}
	
	# Start with panel hidden (off-screen)
	panel_node.position = hidden_pos

# Calculate position off-screen based on direction
func _calculate_hidden_position(panel_node: Node2D, direction: SlideDirection, shown_pos: Vector2) -> Vector2:
	# Get the panel size (try to get from sprite or collision shape)
	var panel_size = _get_panel_size(panel_node)
	var margin = 50  # Extra margin to ensure fully off-screen
	
	match direction:
		SlideDirection.LEFT:
			return Vector2(-panel_size.x - margin, shown_pos.y)
		SlideDirection.RIGHT:
			return Vector2(screen_size.x + margin, shown_pos.y)
		SlideDirection.TOP:
			return Vector2(shown_pos.x, -panel_size.y - margin)
		SlideDirection.BOTTOM:
			return Vector2(shown_pos.x, screen_size.y + margin)
	
	return shown_pos

# Try to get panel size from sprite or collision shape
func _get_panel_size(panel_node: Node2D) -> Vector2:
	# Check for Sprite2D
	var sprite = panel_node.get_node_or_null("Sprite2D")
	if sprite and sprite is Sprite2D and sprite.texture:
		return sprite.texture.get_size() * sprite.scale
	
	# Check for Area2D with CollisionShape2D
	var area = panel_node.get_node_or_null("Area2D")
	if area:
		var collision = area.get_node_or_null("CollisionShape2D")
		if collision and collision.shape:
			if collision.shape is RectangleShape2D:
				return collision.shape.size * 2
	
	# Default fallback
	return Vector2(200, 200)

# Show a panel (slide in)
func show_panel(panel_name: String):
	if not ui_panels.has(panel_name):
		push_warning("Panel '" + panel_name + "' not registered!")
		return
	
	var panel_data = ui_panels[panel_name]
	if panel_data["is_visible"]:
		return  # Already visible
	
	_cancel_active_tween(panel_name)
	
	var tween = create_tween()
	tween.set_ease(slide_ease)
	tween.set_trans(slide_trans)
	tween.tween_property(panel_data["node"], "position", panel_data["shown_pos"], slide_duration)
	
	active_tweens[panel_name] = tween
	panel_data["is_visible"] = true
	
	tween.finished.connect(func(): 
		active_tweens.erase(panel_name)
		menu_opened.emit(panel_name)
	)

# Hide a panel (slide out)
func hide_panel(panel_name: String):
	if not ui_panels.has(panel_name):
		push_warning("Panel '" + panel_name + "' not registered!")
		return
	
	var panel_data = ui_panels[panel_name]
	if not panel_data["is_visible"]:
		return  # Already hidden
	
	_cancel_active_tween(panel_name)
	
	var tween = create_tween()
	tween.set_ease(Tween.EASE_IN)
	tween.set_trans(slide_trans)
	tween.tween_property(panel_data["node"], "position", panel_data["hidden_pos"], slide_duration)
	
	active_tweens[panel_name] = tween
	panel_data["is_visible"] = false
	
	tween.finished.connect(func(): 
		active_tweens.erase(panel_name)
		menu_closed.emit(panel_name)
	)

# Toggle a panel
func toggle_panel(panel_name: String):
	if not ui_panels.has(panel_name):
		push_warning("Panel '" + panel_name + "' not registered!")
		return
	
	if ui_panels[panel_name]["is_visible"]:
		hide_panel(panel_name)
	else:
		show_panel(panel_name)

# Check if panel is visible
func is_panel_visible(panel_name: String) -> bool:
	if ui_panels.has(panel_name):
		return ui_panels[panel_name]["is_visible"]
	return false

# Cancel any active tween for a panel
func _cancel_active_tween(panel_name: String):
	if active_tweens.has(panel_name):
		active_tweens[panel_name].kill()
		active_tweens.erase(panel_name)

# Hide all panels
func hide_all_panels():
	for panel_name in ui_panels.keys():
		hide_panel(panel_name)

# Utility to create a clickable UI element with sprite and Area2D
# Returns a Node2D with Sprite2D and Area2D children
func create_ui_element(texture: Texture2D, size: Vector2 = Vector2.ZERO) -> Node2D:
	var element = Node2D.new()
	
	# Create sprite
	var sprite = Sprite2D.new()
	sprite.name = "Sprite2D"
	sprite.texture = texture
	if size != Vector2.ZERO and texture:
		sprite.scale = size / texture.get_size()
	element.add_child(sprite)
	
	# Create Area2D for click detection
	var area = Area2D.new()
	area.name = "Area2D"
	area.input_pickable = true
	
	# Create collision shape
	var collision = CollisionShape2D.new()
	collision.name = "CollisionShape2D"
	var shape = RectangleShape2D.new()
	if texture:
		shape.size = texture.get_size() * sprite.scale
	else:
		shape.size = size if size != Vector2.ZERO else Vector2(100, 100)
	collision.shape = shape
	
	area.add_child(collision)
	element.add_child(area)
	
	return element

# Connect click detection for a UI element
# Returns the Area2D so you can connect additional signals
func setup_click_detection(element: Node2D, on_click: Callable) -> Area2D:
	var area = element.get_node_or_null("Area2D")
	if area:
		area.input_event.connect(func(_viewport, event, _shape_idx):
			if event is InputEventMouseButton:
				if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
					on_click.call()
			elif event is InputEventScreenTouch:
				if event.pressed:
					on_click.call()
		)
		return area
	return null
