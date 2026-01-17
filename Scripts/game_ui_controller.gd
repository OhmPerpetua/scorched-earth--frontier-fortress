extends Node2D

# Main Game UI Controller
# Handles the main HUD, menus, and building mode transitions
# Designed for PC and mobile city builder

signal building_selected(building_type: String)
signal building_cancelled
signal resource_updated(resource_name: String, amount: int)

enum UIState { MAIN, BUILDING_MODE }
enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

# Current UI state
var current_state: UIState = UIState.MAIN

# Screen size
var screen_size: Vector2

# Animation settings
@export var slide_duration: float = 0.3
@export var button_hover_scale: float = 1.1

# Panel tracking
var panels: Dictionary = {}
var buttons: Dictionary = {}
var active_tweens: Dictionary = {}

# Resources
var resources := {
	"gold": 500,
	"wood": 200,
	"stone": 100,
	"iron": 50,
	"food": 300,
	"population": 10
}

# Building data
var available_buildings := {
	"house": {"cost": {"wood": 50, "stone": 20}, "icon": null},
	"farm": {"cost": {"wood": 30, "gold": 25}, "icon": null},
	"barracks": {"cost": {"wood": 100, "stone": 75, "iron": 30}, "icon": null},
	"mine": {"cost": {"wood": 80, "stone": 50}, "icon": null},
	"tower": {"cost": {"stone": 100, "iron": 50}, "icon": null},
	"wall": {"cost": {"stone": 40}, "icon": null}
}

var selected_building: String = ""

func _ready():
	screen_size = get_viewport().get_visible_rect().size
	get_tree().root.size_changed.connect(_on_screen_resized)
	
	_create_main_ui()
	_create_building_ui()
	_create_menus()
	
	# Start with main UI visible
	_show_main_ui(false)  # No animation on start

func _on_screen_resized():
	screen_size = get_viewport().get_visible_rect().size
	_recalculate_positions()

# ============================================
# MAIN UI CREATION
# ============================================

func _create_main_ui():
	# Main UI container (rests at bottom of screen)
	var main_ui = Node2D.new()
	main_ui.name = "MainUI"
	add_child(main_ui)
	
	# --- Resource Bar (top) ---
	var resource_bar = _create_panel("ResourceBar", Vector2(screen_size.x - 40, 50))
	resource_bar.position = Vector2(screen_size.x / 2, 35)
	main_ui.add_child(resource_bar)
	panels["resource_bar"] = {
		"node": resource_bar,
		"shown_pos": Vector2(screen_size.x / 2, 35),
		"hidden_pos": Vector2(screen_size.x / 2, -60),
		"direction": SlideDirection.TOP
	}
	_populate_resource_bar(resource_bar)
	_setup_panel_click(resource_bar, func(): _toggle_panel("inventory"))
	
	# --- Inventory Panel (slides down from under resource bar) ---
	var inventory = _create_panel("Inventory", Vector2(screen_size.x - 100, 300))
	inventory.position = Vector2(screen_size.x / 2, -200)  # Start hidden above
	main_ui.add_child(inventory)
	panels["inventory"] = {
		"node": inventory,
		"shown_pos": Vector2(screen_size.x / 2, 200),  # Below resource bar
		"hidden_pos": Vector2(screen_size.x / 2, -200),
		"direction": SlideDirection.TOP
	}
	_populate_inventory(inventory)
	
	# --- Bottom Button Bar ---
	var button_bar = Node2D.new()
	button_bar.name = "ButtonBar"
	button_bar.position = Vector2(screen_size.x / 2, screen_size.y - 50)
	main_ui.add_child(button_bar)
	panels["button_bar"] = {
		"node": button_bar,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y - 50),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + 80),
		"direction": SlideDirection.BOTTOM
	}
	
	# Create main buttons
	var button_names = ["Build", "Units", "Research", "Diplomacy", "Settings"]
	var button_spacing = 100
	var start_x = -((button_names.size() - 1) * button_spacing) / 2
	
	for i in range(button_names.size()):
		var btn = _create_button(button_names[i], Vector2(80, 60))
		btn.position = Vector2(start_x + i * button_spacing, 0)
		button_bar.add_child(btn)
		buttons[button_names[i].to_lower()] = btn
		
		# Connect button clicks
		var btn_name = button_names[i].to_lower()
		_setup_button_click(btn, func(): _on_main_button_pressed(btn_name))
	


func _populate_resource_bar(bar: Node2D):
	var display_resources = ["gold", "wood", "stone", "iron", "food", "population"]
	var spacing = 120
	var start_x = -((display_resources.size() - 1) * spacing) / 2
	
	for i in range(display_resources.size()):
		var res_name = display_resources[i]
		var res_display = _create_resource_display(res_name)
		res_display.position = Vector2(start_x + i * spacing, 0)
		bar.add_child(res_display)

func _create_resource_display(resource_name: String) -> Node2D:
	var container = Node2D.new()
	container.name = resource_name + "_display"
	
	# Icon placeholder
	var icon = Sprite2D.new()
	icon.name = "Icon"
	# icon.texture = load("res://Textures/icons/" + resource_name + ".png")
	icon.position = Vector2(-25, 0)
	container.add_child(icon)
	
	# Amount label (using Label in a SubViewport or just store reference)
	var label_container = Node2D.new()
	label_container.name = "LabelContainer"
	container.add_child(label_container)
	
	# Store reference for updates
	container.set_meta("resource_name", resource_name)
	container.set_meta("amount", resources[resource_name])
	
	return container

# ============================================
# BUILDING UI CREATION
# ============================================

func _create_building_ui():
	# Building mode UI container (starts hidden)
	var building_ui = Node2D.new()
	building_ui.name = "BuildingUI"
	add_child(building_ui)
	
	# --- Building Selection Bar (bottom) ---
	var build_bar = _create_panel("BuildBar", Vector2(screen_size.x - 100, 120))
	build_bar.position = Vector2(screen_size.x / 2, screen_size.y + 100)  # Start hidden
	building_ui.add_child(build_bar)
	panels["build_bar"] = {
		"node": build_bar,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y - 80),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + 100),
		"direction": SlideDirection.BOTTOM
	}
	_populate_building_bar(build_bar)
	
	# --- Cancel Button (top right in building mode) ---
	var cancel_btn = _create_button("Cancel", Vector2(100, 40))
	cancel_btn.position = Vector2(screen_size.x + 80, 50)  # Start hidden
	building_ui.add_child(cancel_btn)
	panels["cancel_btn"] = {
		"node": cancel_btn,
		"shown_pos": Vector2(screen_size.x - 70, 50),
		"hidden_pos": Vector2(screen_size.x + 80, 50),
		"direction": SlideDirection.RIGHT
	}
	buttons["cancel"] = cancel_btn
	_setup_button_click(cancel_btn, _on_cancel_building)
	
	# --- Building Info Panel (left side) ---
	var info_panel = _create_panel("BuildInfo", Vector2(200, 300))
	info_panel.position = Vector2(-150, screen_size.y / 2)  # Start hidden
	building_ui.add_child(info_panel)
	panels["build_info"] = {
		"node": info_panel,
		"shown_pos": Vector2(120, screen_size.y / 2),
		"hidden_pos": Vector2(-150, screen_size.y / 2),
		"direction": SlideDirection.LEFT
	}

func _populate_building_bar(bar: Node2D):
	var building_names = available_buildings.keys()
	var spacing = 110
	var start_x = -((building_names.size() - 1) * spacing) / 2
	
	for i in range(building_names.size()):
		var building_name = building_names[i]
		var building_btn = _create_building_button(building_name)
		building_btn.position = Vector2(start_x + i * spacing, 0)
		bar.add_child(building_btn)
		buttons["building_" + building_name] = building_btn
		
		_setup_button_click(building_btn, func(): _on_building_button_pressed(building_name))

func _create_building_button(building_name: String) -> Node2D:
	var btn = _create_button(building_name.capitalize(), Vector2(100, 90))
	btn.set_meta("building_type", building_name)
	btn.set_meta("cost", available_buildings[building_name]["cost"])
	return btn

# ============================================
# MENUS CREATION
# ============================================

func _create_menus():
	# --- Settings Menu (slides from right) ---
	var settings_menu = _create_panel("SettingsMenu", Vector2(400, 500))
	settings_menu.position = Vector2(screen_size.x + 250, screen_size.y / 2)
	add_child(settings_menu)
	panels["settings_menu"] = {
		"node": settings_menu,
		"shown_pos": Vector2(screen_size.x - 220, screen_size.y / 2),
		"hidden_pos": Vector2(screen_size.x + 250, screen_size.y / 2),
		"direction": SlideDirection.RIGHT
	}
	_populate_settings_menu(settings_menu)
	
	# --- Units Menu (slides from left) ---
	var units_menu = _create_panel("UnitsMenu", Vector2(350, 450))
	units_menu.position = Vector2(-200, screen_size.y / 2)
	add_child(units_menu)
	panels["units_menu"] = {
		"node": units_menu,
		"shown_pos": Vector2(200, screen_size.y / 2),
		"hidden_pos": Vector2(-200, screen_size.y / 2),
		"direction": SlideDirection.LEFT
	}
	
	# --- Research Menu (slides from top) ---
	var research_menu = _create_panel("ResearchMenu", Vector2(600, 400))
	research_menu.position = Vector2(screen_size.x / 2, -250)
	add_child(research_menu)
	panels["research_menu"] = {
		"node": research_menu,
		"shown_pos": Vector2(screen_size.x / 2, 250),
		"hidden_pos": Vector2(screen_size.x / 2, -250),
		"direction": SlideDirection.TOP
	}
	
	# --- Diplomacy Menu (slides from bottom) ---
	var diplomacy_menu = _create_panel("DiplomacyMenu", Vector2(500, 350))
	diplomacy_menu.position = Vector2(screen_size.x / 2, screen_size.y + 200)
	add_child(diplomacy_menu)
	panels["diplomacy_menu"] = {
		"node": diplomacy_menu,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y / 2),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + 200),
		"direction": SlideDirection.BOTTOM
	}

func _populate_settings_menu(menu: Node2D):
	# Add close button to settings
	var close_btn = _create_button("X", Vector2(40, 40))
	close_btn.position = Vector2(180, -230)
	menu.add_child(close_btn)
	_setup_button_click(close_btn, func(): _hide_panel("settings_menu"))

# ============================================
# UI ELEMENT FACTORIES
# ============================================

func _create_panel(panel_name: String, size: Vector2) -> Node2D:
	var panel = Node2D.new()
	panel.name = panel_name
	
	# Background sprite
	var bg = Sprite2D.new()
	bg.name = "Background"
	# You can set a texture here or use a ColorRect equivalent
	panel.add_child(bg)
	
	# Area2D for interaction - lower priority so camera can still get drags
	var area = Area2D.new()
	area.name = "Area2D"
	area.input_pickable = true
	area.set_meta("is_ui", true)  # Tag as UI element
	
	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	area.add_child(collision)
	panel.add_child(area)
	
	panel.set_meta("size", size)
	return panel

func _create_button(text: String, size: Vector2) -> Node2D:
	var btn = Node2D.new()
	btn.name = text + "Button"
	
	# Button background
	var bg = Sprite2D.new()
	bg.name = "Background"
	btn.add_child(bg)
	
	# Area2D for click detection - lower priority so camera can still get drags
	var area = Area2D.new()
	area.name = "Area2D"
	area.input_pickable = true
	area.set_meta("is_ui", true)  # Tag as UI element
	
	var collision = CollisionShape2D.new()
	var shape = RectangleShape2D.new()
	shape.size = size
	collision.shape = shape
	area.add_child(collision)
	btn.add_child(area)
	
	btn.set_meta("size", size)
	btn.set_meta("text", text)
	btn.set_meta("is_hovered", false)
	
	# Hover effects
	area.mouse_entered.connect(func(): _on_button_hover(btn, true))
	area.mouse_exited.connect(func(): _on_button_hover(btn, false))
	
	return btn

func _setup_button_click(btn: Node2D, callback: Callable):
	var area = btn.get_node("Area2D")
	# Set to detect but not consume input - allows drag to pass through
	area.input_event.connect(func(_viewport, event, _idx):
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				callback.call()
				get_viewport().set_input_as_handled()  # Only consume clicks, not drags
		elif event is InputEventScreenTouch:
			if event.pressed:
				callback.call()
				get_viewport().set_input_as_handled()
	)

func _on_button_hover(btn: Node2D, is_hovering: bool):
	btn.set_meta("is_hovered", is_hovering)
	var target_scale = Vector2(button_hover_scale, button_hover_scale) if is_hovering else Vector2.ONE
	
	var tween = create_tween()
	tween.tween_property(btn, "scale", target_scale, 0.1)

func _setup_panel_click(panel: Node2D, callback: Callable):
	var area = panel.get_node("Area2D")
	# Only consume tap/click, let drag events pass to camera
	area.input_event.connect(func(_viewport, event, _idx):
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				callback.call()
				get_viewport().set_input_as_handled()
		elif event is InputEventScreenTouch:
			if event.pressed:
				callback.call()
				get_viewport().set_input_as_handled()
	)

func _populate_inventory(inventory_panel: Node2D):
	# Add close button at top of inventory
	var close_btn = _create_button("X", Vector2(40, 40))
	close_btn.position = Vector2((screen_size.x - 100) / 2 - 30, -130)
	inventory_panel.add_child(close_btn)
	_setup_button_click(close_btn, func(): _hide_panel("inventory"))
	
	# Inventory content - grid of all resources with detailed info
	var all_resources = resources.keys()
	var columns = 3
	var cell_width = 180
	var cell_height = 80
	var start_x = -((columns - 1) * cell_width) / 2
	var start_y = -80
	
	for i in range(all_resources.size()):
		var res_name = all_resources[i]
		var col = i % columns
		var row = i / columns
		
		var item = Node2D.new()
		item.name = res_name + "_inventory_item"
		item.position = Vector2(start_x + col * cell_width, start_y + row * cell_height)
		item.set_meta("resource_name", res_name)
		inventory_panel.add_child(item)

# ============================================
# STATE TRANSITIONS
# ============================================

func _show_main_ui(animated: bool = true):
	current_state = UIState.MAIN
	
	if animated:
		_show_panel("resource_bar")
		_show_panel("button_bar")
		
		_hide_panel("build_bar")
		_hide_panel("cancel_btn")
		_hide_panel("build_info")
	else:
		# Instant positioning
		panels["resource_bar"]["node"].position = panels["resource_bar"]["shown_pos"]
		panels["button_bar"]["node"].position = panels["button_bar"]["shown_pos"]
		
		panels["build_bar"]["node"].position = panels["build_bar"]["hidden_pos"]
		panels["cancel_btn"]["node"].position = panels["cancel_btn"]["hidden_pos"]
		panels["build_info"]["node"].position = panels["build_info"]["hidden_pos"]

func _show_building_ui():
	current_state = UIState.BUILDING_MODE
	
	# Hide main UI
	_hide_panel("resource_bar")
	_hide_panel("button_bar")
	_hide_panel("inventory")
	
	# Hide any open menus
	_hide_panel("settings_menu")
	_hide_panel("units_menu")
	_hide_panel("research_menu")
	_hide_panel("diplomacy_menu")
	
	# Show building UI
	_show_panel("build_bar")
	_show_panel("cancel_btn")
	_show_panel("build_info")

# ============================================
# PANEL ANIMATIONS
# ============================================

func _show_panel(panel_name: String):
	if not panels.has(panel_name):
		return
	
	var data = panels[panel_name]
	_cancel_tween(panel_name)
	
	var tween = create_tween()
	tween.set_ease(Tween.EASE_OUT)
	tween.set_trans(Tween.TRANS_BACK)
	tween.tween_property(data["node"], "position", data["shown_pos"], slide_duration)
	active_tweens[panel_name] = tween

func _hide_panel(panel_name: String):
	if not panels.has(panel_name):
		return
	
	var data = panels[panel_name]
	_cancel_tween(panel_name)
	
	var tween = create_tween()
	tween.set_ease(Tween.EASE_IN)
	tween.set_trans(Tween.TRANS_BACK)
	tween.tween_property(data["node"], "position", data["hidden_pos"], slide_duration)
	active_tweens[panel_name] = tween

func _toggle_panel(panel_name: String):
	if not panels.has(panel_name):
		return
	
	var data = panels[panel_name]
	var is_shown = data["node"].position.distance_to(data["shown_pos"]) < 10
	
	if is_shown:
		_hide_panel(panel_name)
	else:
		_show_panel(panel_name)

func _cancel_tween(panel_name: String):
	if active_tweens.has(panel_name) and active_tweens[panel_name].is_valid():
		active_tweens[panel_name].kill()
		active_tweens.erase(panel_name)

func _recalculate_positions():
	# Update positions based on new screen size
	# This would recalculate all shown_pos and hidden_pos values
	pass

# ============================================
# BUTTON CALLBACKS
# ============================================

func _on_main_button_pressed(button_name: String):
	match button_name:
		"build":
			_show_building_ui()
		"units":
			_toggle_panel("units_menu")
		"research":
			_toggle_panel("research_menu")
		"diplomacy":
			_toggle_panel("diplomacy_menu")
		"settings":
			_toggle_panel("settings_menu")

func _on_building_button_pressed(building_name: String):
	selected_building = building_name
	building_selected.emit(building_name)
	_update_building_info(building_name)

func _on_cancel_building():
	selected_building = ""
	building_cancelled.emit()
	_show_main_ui()

func _update_building_info(building_name: String):
	# Update the build info panel with selected building details
	var info_panel = panels["build_info"]["node"]
	# Update labels, costs, etc.
	pass

# ============================================
# RESOURCE MANAGEMENT
# ============================================

func update_resource(resource_name: String, amount: int):
	if resources.has(resource_name):
		resources[resource_name] = amount
		resource_updated.emit(resource_name, amount)
		_refresh_resource_display(resource_name)

func add_resource(resource_name: String, amount: int):
	if resources.has(resource_name):
		resources[resource_name] += amount
		resource_updated.emit(resource_name, resources[resource_name])
		_refresh_resource_display(resource_name)

func can_afford(costs: Dictionary) -> bool:
	for resource_name in costs.keys():
		if resources.get(resource_name, 0) < costs[resource_name]:
			return false
	return true

func spend_resources(costs: Dictionary) -> bool:
	if not can_afford(costs):
		return false
	
	for resource_name in costs.keys():
		resources[resource_name] -= costs[resource_name]
		_refresh_resource_display(resource_name)
	return true

func _refresh_resource_display(resource_name: String):
	# Find and update the resource display
	var resource_bar = panels["resource_bar"]["node"]
	var display = resource_bar.get_node_or_null(resource_name + "_display")
	if display:
		display.set_meta("amount", resources[resource_name])
		# Update visual label here

# ============================================
# INPUT HANDLING
# ============================================

func _input(event):
	if event.is_action_pressed("ui_cancel"):
		if current_state == UIState.BUILDING_MODE:
			_on_cancel_building()
		else:
			# Close any open menus
			_hide_panel("settings_menu")
			_hide_panel("units_menu")
			_hide_panel("research_menu")
			_hide_panel("diplomacy_menu")
	
	# Keyboard shortcuts
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_B:
				if current_state == UIState.MAIN:
					_show_building_ui()
				else:
					_on_cancel_building()
			KEY_I:
				if current_state == UIState.MAIN:
					_toggle_panel("inventory")
			KEY_U:
				if current_state == UIState.MAIN:
					_toggle_panel("units_menu")
			KEY_R:
				if current_state == UIState.MAIN:
					_toggle_panel("research_menu")

# ============================================
# PUBLIC API
# ============================================

func enter_building_mode():
	_show_building_ui()

func exit_building_mode():
	_on_cancel_building()

func is_in_building_mode() -> bool:
	return current_state == UIState.BUILDING_MODE

func get_selected_building() -> String:
	return selected_building

func get_building_cost(building_name: String) -> Dictionary:
	if available_buildings.has(building_name):
		return available_buildings[building_name]["cost"]
	return {}
