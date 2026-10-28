extends Node2D

# Main Game UI Controller
# Handles the main HUD, menus, and building mode transitions
# Designed for PC and mobile

signal building_selected(building_type: String)
signal building_cancelled
signal resource_updated(resource_name: String, amount: int)
signal building_move_requested(building: Node3D)
signal building_destroy_confirmed(building: Node3D)
signal building_deselected()

enum UIState { MAIN, BUILDING_MODE, BUILDING_SELECTED }
enum SlideDirection { LEFT, RIGHT, TOP, BOTTOM }

# Current UI state
var current_state: UIState = UIState.MAIN

# Zmień na inną rozdielczość dla mniejszego UI.
@export var reference_size: Vector2 = Vector2(1920, 1080)

# [RESP] Aktualny współczynnik skali UI (screen vs reference)
var ui_scale: float = 1.0

# [RESP] Kontener na całe UI — skalowany i pozycjonowany przy każdej zmianie okna
var ui_root: Node2D = null

# [RESP] Ta zmienna zawsze = reference_size. Nazwa zachowana dla kompatybilności
# z istniejącym kodem (wewnętrzne pozycje są w przestrzeni referencyjnej).
var screen_size: Vector2

# Animation settings
@export var slide_duration: float = 0.3
@export var button_hover_scale: float = 1.1

# ============================================
# TEXTURE PATHS - Edit these to change UI appearance
# ============================================
const TEXTURE_PATH := "res://Textures/Menu/"

# Panel texture paths
const PANEL_TEXTURE_PATHS := {
	"resource_bar": "res://Textures/Menu/bar.png",
	"inventory": "res://Textures/Menu/panels.png",
	"button_bar": "res://Textures/Menu/panels.png",
	"build_bar": "res://Textures/Menu/panels.png",
	"build_info": "res://Textures/Menu/panels.png",
	"settings_menu": "res://Textures/Menu/panels.png",
	"research_menu": "res://Textures/Menu/panels.png",
	"deployment_menu": "res://Textures/Menu/panels.png",
}

# Button texture paths
const BUTTON_TEXTURE_PATHS := {
	# Main menu buttons
	"build": "res://Textures/Menu/panels.png",
	"research": "res://Textures/Menu/panels.png",
	"deployment": "res://Textures/Menu/panels.png",
	"settings": "res://Textures/Menu/panels.png",
	"cancel": "res://Textures/Menu/panels.png",
	"close": "res://Textures/Menu/panels.png",
	# Building buttons
	"building_house": "res://Textures/Menu/panels.png",
	"building_farm": "res://Textures/Menu/panels.png",
	"building_barracks": "res://Textures/Menu/panels.png",
	"building_mine": "res://Textures/Menu/panels.png",
	"building_tower": "res://Textures/Menu/panels.png",
	"building_wall": "res://Textures/Menu/panels.png",
}

# NinePatch margins (left, right, top, bottom)
const PANEL_NINEPATCH_MARGINS := Vector4(16, 16, 16, 16)
const BUTTON_NINEPATCH_MARGINS := Vector4(8, 8, 8, 8)
const RESOURCE_BAR_NINEPATCH_MARGINS := Vector4(16, 16, 16, 16)

@export_group("Panel Sizes")
@export var resource_bar_size: Vector2 = Vector2(700, 50)  # Width, Height of top resource bar
@export var inventory_size: Vector2 = Vector2(600, 400)  # Width, Height of inventory panel
@export var build_bar_size: Vector2 = Vector2(700, 120)  # Width, Height of building bar
@export var settings_menu_size: Vector2 = Vector2(400, 500)
@export var units_menu_size: Vector2 = Vector2(350, 450)
@export var research_menu_size: Vector2 = Vector2(600, 400)
@export var diplomacy_menu_size: Vector2 = Vector2(500, 350)
@export var build_info_size: Vector2 = Vector2(200, 300)
@export var building_selection_size: Vector2 = Vector2(280, 220)
@export var confirm_dialog_size: Vector2 = Vector2(300, 150)

@export_group("Panel Positions")
@export var resource_bar_y: float = 35.0  # Y position of resource bar
@export var inventory_shown_y: float = 250.0  # Y position when inventory is shown

# Signal to notify camera to block zoom (emitted when mouse is over scrollable UI)
signal ui_scroll_active(is_active: bool)

# Track if mouse is over a scrollable panel
var mouse_over_scrollable: bool = false

# Panel tracking
var panels: Dictionary = {}
var buttons: Dictionary = {}
var active_tweens: Dictionary = {}

# Resources are now managed by ResourceManager autoload
# Access via: ResourceManager.get_amount("gold"), ResourceManager.add_amount("wood", 50), etc.

# Building data - now fetched from BuildingManager autoload
# The UI uses BuildingManager.get_building_definition(id) for costs, etc.

var selected_building: String = ""

# Currently selected placed building (for building info panel)
var selected_placed_building: Node3D = null
var awaiting_destroy_confirm: bool = false

# Scroll tracking for panels
var scroll_data: Dictionary = {}  # panel_name -> {offset, content_height, view_height, is_dragging, drag_start}
var scroll_sensitivity: float = 30.0
var touch_scroll_sensitivity: float = 1.0

# Loaded textures (populated by _load_textures())
var button_textures: Dictionary = {}
var panel_textures: Dictionary = {}

# Tooltip system
var tooltip_node: Node2D = null
var tooltip_visible: bool = false
var tooltip_text: String = ""
var tooltip_offset: Vector2 = Vector2(15, 15)  # Offset from mouse
var touch_hold_timer: Timer = null
var touch_hold_threshold: float = 0.5  # Seconds to hold for tooltip on mobile
var pending_tooltip_text: String = ""

func _ready():
	# Add to group so camera can find us
	add_to_group("ui_controller")
	
	# Load all textures from paths
	_load_textures()
	
	# [RESP] "screen_size" to teraz rozdzielczość referencyjna — wszystkie
	# wewnętrzne pozycje/rozmiary są w tej przestrzeni. Faktyczne skalowanie
	# odbywa się przez ui_root.scale.
	screen_size = reference_size
	
	# [RESP] Utwórz kontener na całe UI. Będzie skalowany jednolicie.
	ui_root = Node2D.new()
	ui_root.name = "UIRoot"
	add_child(ui_root)
	_update_ui_transform()
	
	get_tree().root.size_changed.connect(_on_screen_resized)
	
	# Connect to ResourceManager signals for automatic UI updates
	ResourceManager.resource_changed.connect(_on_resource_changed)
	ResourceManager.resources_loaded.connect(_on_resources_loaded)
	
	_create_tooltip()
	_create_main_ui()
	_create_building_ui()
	_create_menus()
	
	# Start with main UI visible
	_show_main_ui(false)  # No animation on start

# [RESP] Główna funkcja skalująca całe UI do aktualnego okna.
# Skala = min(szerokość, wysokość) — całość zawsze mieści się na ekranie.
# UI jest wyśrodkowane, więc na ultra-wide pojawią się puste pasy po bokach,
# a na telefonach z notchem UI nie wjedzie pod krawędź.
func _update_ui_transform() -> void:
	if not ui_root:
		return
	var actual_size = get_viewport().get_visible_rect().size
	if actual_size.x <= 0 or actual_size.y <= 0:
		return
	
	ui_scale = min(actual_size.x / reference_size.x, actual_size.y / reference_size.y)
	ui_root.scale = Vector2(ui_scale, ui_scale)
	
	# Wyśrodkuj skalowane UI w oknie
	var scaled_size = reference_size * ui_scale
	var offset = (actual_size - scaled_size) / 2.0
	ui_root.position = offset

# [RESP] Pomocnicza: konwertuje pozycję z przestrzeni ekranu do przestrzeni
# referencyjnej UI. Używane przez is_mouse_over_ui() i tooltip.
func _screen_to_ui(screen_pos: Vector2) -> Vector2:
	if not ui_root or ui_scale <= 0:
		return screen_pos
	return (screen_pos - ui_root.position) / ui_scale

func _load_textures():
	"""Load all UI textures from the defined paths"""
	# Load panel textures
	for panel_key in PANEL_TEXTURE_PATHS.keys():
		var path = PANEL_TEXTURE_PATHS[panel_key]
		if ResourceLoader.exists(path):
			panel_textures[panel_key] = load(path)
		else:
			panel_textures[panel_key] = null
			push_warning("UI texture not found: " + path)
	
	# Load button textures
	for button_key in BUTTON_TEXTURE_PATHS.keys():
		var path = BUTTON_TEXTURE_PATHS[button_key]
		if ResourceLoader.exists(path):
			button_textures[button_key] = load(path)
		else:
			button_textures[button_key] = null
			push_warning("UI texture not found: " + path)

func _on_screen_resized():
	# [RESP] Nie zmieniamy screen_size (zostaje = reference_size).
	# Zamiast tego przeliczamy skalę całego ui_root.
	_update_ui_transform()

# ============================================
# TOOLTIP SYSTEM
# ============================================

func _create_tooltip():
	"""Create the tooltip node that follows the mouse"""
	tooltip_node = Node2D.new()
	tooltip_node.name = "Tooltip"
	tooltip_node.z_index = 100  # Always on top
	tooltip_node.visible = false
	
	# Background panel
	var bg = NinePatchRect.new()
	bg.name = "Background"
	bg.size = Vector2(200, 80)
	bg.position = Vector2(0, 0)
	
	# Try to use the panel texture
	if panel_textures.has("build_info") and panel_textures["build_info"] != null:
		bg.texture = panel_textures["build_info"]
		bg.patch_margin_left = int(PANEL_NINEPATCH_MARGINS.x)
		bg.patch_margin_right = int(PANEL_NINEPATCH_MARGINS.y)
		bg.patch_margin_top = int(PANEL_NINEPATCH_MARGINS.z)
		bg.patch_margin_bottom = int(PANEL_NINEPATCH_MARGINS.w)
	else:
		# Fallback: dark semi-transparent background
		var style = StyleBoxFlat.new()
		style.bg_color = Color(0.1, 0.1, 0.15, 0.95)
		style.border_color = Color(0.4, 0.4, 0.5)
		style.set_border_width_all(2)
		style.set_corner_radius_all(6)
		var panel_ctrl = Panel.new()
		panel_ctrl.size = Vector2(200, 80)
		panel_ctrl.add_theme_stylebox_override("panel", style)
		tooltip_node.add_child(panel_ctrl)
	
	tooltip_node.add_child(bg)
	
	# Title label
	var title_label = Label.new()
	title_label.name = "TitleLabel"
	title_label.text = "Upgrade"
	title_label.add_theme_font_size_override("font_size", 14)
	title_label.add_theme_color_override("font_color", Color(1, 0.9, 0.5))
	title_label.position = Vector2(10, 8)
	tooltip_node.add_child(title_label)
	
	# Description label
	var desc_label = Label.new()
	desc_label.name = "DescLabel"
	desc_label.text = ""
	desc_label.add_theme_font_size_override("font_size", 12)
	desc_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.9))
	desc_label.position = Vector2(10, 28)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_label.custom_minimum_size = Vector2(180, 0)
	tooltip_node.add_child(desc_label)
	
	# Cost label
	var cost_label = Label.new()
	cost_label.name = "CostLabel"
	cost_label.text = ""
	cost_label.add_theme_font_size_override("font_size", 12)
	cost_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	cost_label.position = Vector2(10, 50)
	tooltip_node.add_child(cost_label)
	
	# [RESP] Tooltip jest dzieckiem ui_root, żeby skalował się razem z UI
	ui_root.add_child(tooltip_node)
	
	# Setup touch hold timer for mobile (nie skaluje się — zostaje na self)
	touch_hold_timer = Timer.new()
	touch_hold_timer.name = "TouchHoldTimer"
	touch_hold_timer.one_shot = true
	touch_hold_timer.timeout.connect(_on_touch_hold_timeout)
	add_child(touch_hold_timer)

func _process(_delta: float):
	if tooltip_visible and tooltip_node:
		# [RESP] Pozycja myszy w przestrzeni referencyjnej UI
		var mouse_pos = _screen_to_ui(get_viewport().get_mouse_position())
		var tooltip_size = tooltip_node.get_node("Background").size
		
		# Keep tooltip on screen (w przestrzeni referencyjnej)
		var new_pos = mouse_pos + tooltip_offset
		if new_pos.x + tooltip_size.x > reference_size.x:
			new_pos.x = mouse_pos.x - tooltip_size.x - 10
		if new_pos.y + tooltip_size.y > reference_size.y:
			new_pos.y = mouse_pos.y - tooltip_size.y - 10
		
		tooltip_node.position = new_pos

func show_tooltip(title: String, description: String, cost_text: String = ""):
	"""Show the tooltip with the given content"""
	if not tooltip_node:
		return
	
	var title_label = tooltip_node.get_node("TitleLabel")
	var desc_label = tooltip_node.get_node("DescLabel")
	var cost_label = tooltip_node.get_node("CostLabel")
	var bg = tooltip_node.get_node("Background")
	
	title_label.text = title
	desc_label.text = description
	cost_label.text = cost_text
	
	# Adjust background size based on content
	var height = 65
	if cost_text != "":
		height += 20
	bg.size.y = height
	
	tooltip_visible = true
	tooltip_node.visible = true

func hide_tooltip():
	"""Hide the tooltip"""
	tooltip_visible = false
	if tooltip_node:
		tooltip_node.visible = false
	if touch_hold_timer:
		touch_hold_timer.stop()

func _on_touch_hold_timeout():
	"""Called when touch is held long enough to show tooltip"""
	if pending_tooltip_text != "":
		_show_upgrade_tooltip_content()

func _show_upgrade_tooltip_content():
	"""Show upgrade tooltip for the currently selected building"""
	if not selected_placed_building or not "building_id" in selected_placed_building:
		return
	
	var upgrade_info = BuildingManager.get_upgrade_info(selected_placed_building.building_id)
	if upgrade_info.is_empty():
		show_tooltip("Max Level", "This building cannot be upgraded further.", "")
		return
	
	var target_name = upgrade_info.get("target_name", "Unknown")
	var cost = upgrade_info.get("upgrade_cost", {})
	var target_prod = upgrade_info.get("target_production", null)
	
	# Build description
	var desc = "Upgrade to " + target_name
	if target_prod and target_prod is Dictionary:
		var res = target_prod.get("resource", "")
		var amt = target_prod.get("amount", 0)
		var interval = target_prod.get("interval", 1.0)
		if res != "":
			desc += "\nProduces: " + str(amt / interval) + " " + res.capitalize() + "/s"
	
	# Build cost string
	var cost_parts = []
	for res in cost.keys():
		cost_parts.append(str(cost[res]) + " " + res.capitalize())
	var cost_text = "Cost: " + ", ".join(cost_parts)
	
	# Color cost based on affordability
	var cost_label = tooltip_node.get_node("CostLabel")
	if ResourceManager.can_afford(cost):
		cost_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
	else:
		cost_label.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4))
	
	show_tooltip("Upgrade Available", desc, cost_text)

func _setup_upgrade_button_tooltip(btn: Node2D):
	"""Setup hover and touch-hold tooltip for the upgrade button"""
	var area = btn.get_node_or_null("Area2D")
	if not area:
		return
	
	# Mouse hover - add tooltip show/hide (button already has hover effect from _create_button)
	area.mouse_entered.connect(_show_upgrade_tooltip_content)
	area.mouse_exited.connect(hide_tooltip)
	
	# Touch hold for mobile
	area.input_event.connect(func(_viewport, event, _idx):
		if event is InputEventScreenTouch:
			if event.pressed:
				# Start hold timer
				pending_tooltip_text = "upgrade"
				touch_hold_timer.start(touch_hold_threshold)
			else:
				# Touch released - hide tooltip and stop timer
				hide_tooltip()
				touch_hold_timer.stop()
	)

# ============================================
# MAIN UI CREATION
# ============================================

func _create_main_ui():
	# Main UI container (rests at bottom of screen)
	var main_ui = Node2D.new()
	main_ui.name = "MainUI"
	# [RESP] Dodawane do ui_root (skalowane), nie do self
	ui_root.add_child(main_ui)
	
	# --- Resource Bar (top) ---
	var resource_bar = _create_panel("ResourceBar", resource_bar_size, "resource_bar")
	resource_bar.position = Vector2(screen_size.x / 2, resource_bar_y)
	main_ui.add_child(resource_bar)
	panels["resource_bar"] = {
		"node": resource_bar,
		"shown_pos": Vector2(screen_size.x / 2, resource_bar_y),
		"hidden_pos": Vector2(screen_size.x / 2, -resource_bar_size.y - 20),
		"direction": SlideDirection.TOP
	}
	_populate_resource_bar(resource_bar)
	_setup_panel_click(resource_bar, func(): _toggle_panel("inventory"))
	
	# --- Inventory Panel (slides down from under resource bar) ---
	var inventory = _create_panel("Inventory", inventory_size, "inventory")
	inventory.position = Vector2(screen_size.x / 2, -inventory_size.y - 100)  # Start hidden above
	main_ui.add_child(inventory)
	panels["inventory"] = {
		"node": inventory,
		"shown_pos": Vector2(screen_size.x / 2, inventory_shown_y),  # Below resource bar
		"hidden_pos": Vector2(screen_size.x / 2, -inventory_size.y - 100),
		"direction": SlideDirection.TOP
	}
	_populate_inventory(inventory)
	
	# --- Bottom Button Bar ---
	var button_bar = Node2D.new()
	button_bar.name = "ButtonBar"
	button_bar.position = Vector2(screen_size.x / 2, screen_size.y - 50)
	main_ui.add_child(button_bar)
	
	# Set size meta for the button bar area (covers all buttons)
	var button_bar_size = Vector2(400, 100)  # Wide enough for 3 buttons with spacing
	button_bar.set_meta("size", button_bar_size)
	
	panels["button_bar"] = {
		"node": button_bar,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y - 50),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + 80),
		"direction": SlideDirection.BOTTOM
	}
	
	# Create main buttons (Build, Research, Deployment)
	var button_names = ["Build", "Research", "Deployment"]
	var button_spacing = 120
	var start_x = -((button_names.size() - 1) * button_spacing) / 2
	
	for i in range(button_names.size()):
		var btn_key = button_names[i].to_lower()
		var btn = _create_button(button_names[i], Vector2(100, 70), btn_key)
		btn.position = Vector2(start_x + i * button_spacing, 0)
		button_bar.add_child(btn)
		
		buttons[btn_key] = btn
		
		# Connect button clicks
		_setup_button_click(btn, func(): _on_main_button_pressed(btn_key))
	
	# --- Settings Button (top right, next to resource bar) ---
	var settings_btn = _create_button("Settings", Vector2(50, 50), "settings")
	settings_btn.position = Vector2(screen_size.x - 40, 35)
	main_ui.add_child(settings_btn)
	buttons["settings"] = settings_btn
	panels["settings_btn"] = {
		"node": settings_btn,
		"shown_pos": Vector2(screen_size.x - 40, 35),
		"hidden_pos": Vector2(screen_size.x + 40, 35),
		"direction": SlideDirection.RIGHT
	}
	_setup_button_click(settings_btn, func(): _toggle_panel("settings_menu"))
	


func _populate_resource_bar(bar: Node2D):
	# Get resources marked for bar display from ResourceManager (sorted by priority)
	var display_resources = ResourceManager.get_resources_for_bar()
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
	
	# Get resource definition from ResourceManager
	var res_def = ResourceManager.get_definition(resource_name)
	var res_color = ResourceManager.get_color(resource_name)
	
	# Icon
	var icon = Sprite2D.new()
	icon.name = "Icon"
	var icon_path = ResourceManager.get_icon_path(resource_name)
	if icon_path != "" and FileAccess.file_exists(icon_path):
		icon.texture = load(icon_path)
	icon.position = Vector2(-35, 0)
	icon.modulate = res_color
	container.add_child(icon)
	
	# Amount label
	var label = Label.new()
	label.name = "AmountLabel"
	label.text = str(ResourceManager.get_amount(resource_name))
	label.position = Vector2(-15, -12)
	label.add_theme_font_size_override("font_size", 18)
	label.add_theme_color_override("font_color", res_color)
	container.add_child(label)
	
	# Store reference for updates
	container.set_meta("resource_name", resource_name)
	container.set_meta("label", label)
	
	return container

# ============================================
# BUILDING UI CREATION
# ============================================

func _create_building_ui():
	# Building mode UI container (starts hidden)
	var building_ui = Node2D.new()
	building_ui.name = "BuildingUI"
	# [RESP] Dodawane do ui_root
	ui_root.add_child(building_ui)
	
	# --- Building Selection Bar (bottom) ---
	var build_bar = _create_panel("BuildBar", build_bar_size, "build_bar")
	build_bar.position = Vector2(screen_size.x / 2, screen_size.y + build_bar_size.y)  # Start hidden
	building_ui.add_child(build_bar)
	panels["build_bar"] = {
		"node": build_bar,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y - build_bar_size.y / 2 - 20),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + build_bar_size.y),
		"direction": SlideDirection.BOTTOM
	}
	_populate_building_bar(build_bar)
	
	# --- Cancel Button (top right in building mode) ---
	var cancel_btn = _create_button("Cancel", Vector2(100, 40), "cancel")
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
	var info_panel = _create_panel("BuildInfo", build_info_size, "build_info")
	info_panel.position = Vector2(-build_info_size.x, screen_size.y / 2)  # Start hidden
	building_ui.add_child(info_panel)
	panels["build_info"] = {
		"node": info_panel,
		"shown_pos": Vector2(build_info_size.x / 2 + 20, screen_size.y / 2),
		"hidden_pos": Vector2(-build_info_size.x, screen_size.y / 2),
		"direction": SlideDirection.LEFT
	}

func _populate_building_bar(bar: Node2D):
	# Create scroll container for horizontal scrolling
	var scroll_content = Node2D.new()
	scroll_content.name = "ScrollContent"
	bar.add_child(scroll_content)
	
	# Get building IDs from BuildingManager
	var building_ids = BuildingManager.get_all_building_ids()
	var spacing = 110
	var start_x = -((building_ids.size() - 1) * spacing) / 2
	
	for i in range(building_ids.size()):
		var building_id = building_ids[i]
		var building_btn = _create_building_button(building_id)
		building_btn.position = Vector2(start_x + i * spacing, 0)
		scroll_content.add_child(building_btn)
		buttons["building_" + building_id] = building_btn
		
		_setup_button_click(building_btn, func(): _on_building_button_pressed(building_id))
	
	# Calculate content width for horizontal scroll
	var content_width = building_ids.size() * spacing
	var view_width = screen_size.x - 150  # Visible scroll area width
	
	# Register horizontal scrollable
	_setup_scrollable_horizontal("build_bar", bar, scroll_content, content_width, view_width)

func _create_building_button(building_id: String) -> Node2D:
	var def = BuildingManager.get_building_definition(building_id)
	var display_name = def.get("name", building_id.capitalize())
	var btn = _create_button(display_name, Vector2(100, 90), "building_" + building_id)
	btn.set_meta("building_type", building_id)
	btn.set_meta("cost", def.get("cost", {}))
	return btn

# ============================================
# MENUS CREATION
# ============================================

func _create_menus():
	# --- Settings Menu (slides from right) ---
	var settings_menu = _create_panel("SettingsMenu", settings_menu_size, "settings_menu")
	settings_menu.position = Vector2(screen_size.x + settings_menu_size.x, screen_size.y / 2)
	ui_root.add_child(settings_menu)
	panels["settings_menu"] = {
		"node": settings_menu,
		"shown_pos": Vector2(screen_size.x - settings_menu_size.x / 2 - 20, screen_size.y / 2),
		"hidden_pos": Vector2(screen_size.x + settings_menu_size.x, screen_size.y / 2),
		"direction": SlideDirection.RIGHT
	}
	_populate_settings_menu(settings_menu)
	
	# --- Units Menu (slides from left) ---
	var units_menu = _create_panel("UnitsMenu", units_menu_size, "inventory")
	units_menu.position = Vector2(-units_menu_size.x, screen_size.y / 2)
	ui_root.add_child(units_menu)
	panels["units_menu"] = {
		"node": units_menu,
		"shown_pos": Vector2(units_menu_size.x / 2 + 20, screen_size.y / 2),
		"hidden_pos": Vector2(-units_menu_size.x, screen_size.y / 2),
		"direction": SlideDirection.LEFT
	}
	
	# --- Research Menu (slides from top) ---
	var research_menu = _create_panel("ResearchMenu", research_menu_size, "research_menu")
	research_menu.position = Vector2(screen_size.x / 2, -research_menu_size.y)
	ui_root.add_child(research_menu)
	panels["research_menu"] = {
		"node": research_menu,
		"shown_pos": Vector2(screen_size.x / 2, research_menu_size.y / 2 + 60),
		"hidden_pos": Vector2(screen_size.x / 2, -research_menu_size.y),
		"direction": SlideDirection.TOP
	}
	
	# --- Deployment Menu (slides from bottom) ---
	var deployment_menu = _create_panel("DeploymentMenu", diplomacy_menu_size, "deployment_menu")
	deployment_menu.position = Vector2(screen_size.x / 2, screen_size.y + diplomacy_menu_size.y)
	ui_root.add_child(deployment_menu)
	panels["deployment_menu"] = {
		"node": deployment_menu,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y / 2),
		"hidden_pos": Vector2(screen_size.x / 2, screen_size.y + diplomacy_menu_size.y),
		"direction": SlideDirection.BOTTOM
	}
	_populate_deployment_menu(deployment_menu)

	# --- Building Selection Panel (slides from left when a placed building is clicked) ---
	var building_selection = _create_panel("BuildingSelection", building_selection_size, "build_info")
	building_selection.position = Vector2(-building_selection_size.x, screen_size.y / 2)
	ui_root.add_child(building_selection)
	panels["building_selection"] = {
		"node": building_selection,
		"shown_pos": Vector2(building_selection_size.x / 2 + 20, screen_size.y / 2),
		"hidden_pos": Vector2(-building_selection_size.x, screen_size.y / 2),
		"direction": SlideDirection.LEFT
	}
	_populate_building_selection(building_selection)
	
	# --- Destroy Confirmation Dialog (center) ---
	var confirm_dialog = _create_panel("ConfirmDialog", confirm_dialog_size, "settings_menu")
	confirm_dialog.position = Vector2(screen_size.x / 2, -confirm_dialog_size.y)
	ui_root.add_child(confirm_dialog)
	panels["confirm_dialog"] = {
		"node": confirm_dialog,
		"shown_pos": Vector2(screen_size.x / 2, screen_size.y / 2),
		"hidden_pos": Vector2(screen_size.x / 2, -confirm_dialog_size.y),
		"direction": SlideDirection.TOP
	}
	_populate_confirm_dialog(confirm_dialog)

func _populate_deployment_menu(menu: Node2D):
	var panel_size = diplomacy_menu_size

	var title = Label.new()
	title.name = "DeploymentTitle"
	title.text = "Choose a Minigame"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.size = Vector2(panel_size.x - 80, 35)
	title.position = Vector2(-title.size.x / 2, -panel_size.y / 2 + 25)
	menu.add_child(title)

	var close_btn = _create_button("X", Vector2(35, 35), "close")
	close_btn.position = Vector2(panel_size.x / 2 - 25, -panel_size.y / 2 + 25)
	menu.add_child(close_btn)
	_setup_button_click(close_btn, func(): _hide_panel("deployment_menu"))

	var minigame_names = ["Minigame 1", "Minigame 2", "Minigame 3", "Minigame 4", "Minigame 5"]
	var button_size = Vector2(panel_size.x - 80, 42)
	var start_y = -panel_size.y / 2 + 85
	var spacing = 48

	for i in range(minigame_names.size()):
		var minigame_btn = _create_button(minigame_names[i], button_size, "deployment")
		minigame_btn.position = Vector2(0, start_y + i * spacing)
		menu.add_child(minigame_btn)
		buttons["deployment_minigame_" + str(i + 1)] = minigame_btn
		if i == 0:
			_setup_button_click(minigame_btn, _open_minigame)

func _populate_building_selection(panel: Node2D):
	"""Populate the building selection panel with info and action buttons"""
	var panel_size = building_selection_size
	
	# Close button (top right)
	var close_btn = _create_button("X", Vector2(35, 35), "close")
	close_btn.position = Vector2(panel_size.x / 2 - 25, -panel_size.y / 2 + 25)
	panel.add_child(close_btn)
	_setup_button_click(close_btn, _deselect_building)
	
	# Building name label
	var name_label = Label.new()
	name_label.name = "BuildingNameLabel"
	name_label.text = "Building Name"
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 18)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size = Vector2(panel_size.x - 60, 30)
	name_label.position = Vector2(-panel_size.x / 2 + 30, -panel_size.y / 2 + 15)
	panel.add_child(name_label)
	
	# Level label
	var level_label = Label.new()
	level_label.name = "LevelLabel"
	level_label.text = "Level 1"
	level_label.add_theme_font_size_override("font_size", 14)
	level_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.6))
	level_label.position = Vector2(-panel_size.x / 2 + 20, -panel_size.y / 2 + 45)
	panel.add_child(level_label)
	
	# Production info label
	var production_label = Label.new()
	production_label.name = "ProductionLabel"
	production_label.text = "Produces: ---"
	production_label.add_theme_font_size_override("font_size", 14)
	production_label.add_theme_color_override("font_color", Color(0.6, 0.9, 0.6))
	production_label.position = Vector2(-panel_size.x / 2 + 20, -panel_size.y / 2 + 70)
	panel.add_child(production_label)
	
	# Separator line (visual)
	var separator = ColorRect.new()
	separator.color = Color(0.5, 0.5, 0.5, 0.5)
	separator.size = Vector2(panel_size.x - 40, 2)
	separator.position = Vector2(-panel_size.x / 2 + 20, -panel_size.y / 2 + 100)
	panel.add_child(separator)
	
	# Action buttons container
	var buttons_start_y = -panel_size.y / 2 + 115
	var button_height = 35
	var button_spacing = 8
	
	# Upgrade cost label (above upgrade button)
	var upgrade_cost_label = Label.new()
	upgrade_cost_label.name = "UpgradeCostLabel"
	upgrade_cost_label.text = ""
	upgrade_cost_label.add_theme_font_size_override("font_size", 12)
	upgrade_cost_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.4))
	upgrade_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	upgrade_cost_label.size = Vector2(panel_size.x - 40, 20)
	upgrade_cost_label.position = Vector2(-panel_size.x / 2 + 20, buttons_start_y - 20)
	panel.add_child(upgrade_cost_label)
	
	# Upgrade button
	var upgrade_btn = _create_button("Upgrade", Vector2(panel_size.x - 40, button_height), "build")
	upgrade_btn.position = Vector2(0, buttons_start_y)
	panel.add_child(upgrade_btn)
	buttons["upgrade_building"] = upgrade_btn
	_setup_button_click(upgrade_btn, _on_upgrade_building)
	_setup_upgrade_button_tooltip(upgrade_btn)
	
	# Move button
	var move_btn = _create_button("Move", Vector2(panel_size.x - 40, button_height), "build")
	move_btn.position = Vector2(0, buttons_start_y + button_height + button_spacing)
	panel.add_child(move_btn)
	buttons["move_building"] = move_btn
	_setup_button_click(move_btn, _on_move_building)
	
	# Destroy button (red tint)
	var destroy_btn = _create_button("Destroy", Vector2(panel_size.x - 40, button_height), "cancel")
	destroy_btn.position = Vector2(0, buttons_start_y + (button_height + button_spacing) * 2)
	panel.add_child(destroy_btn)
	buttons["destroy_building"] = destroy_btn
	_setup_button_click(destroy_btn, _on_destroy_building_request)

func _populate_confirm_dialog(panel: Node2D):
	"""Populate the destroy confirmation dialog"""
	var panel_size = confirm_dialog_size
	
	# Title
	var title_label = Label.new()
	title_label.name = "ConfirmTitle"
	title_label.text = "Destroy Building?"
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.add_theme_font_size_override("font_size", 18)
	title_label.add_theme_color_override("font_color", Color(1, 0.4, 0.4))
	title_label.size = Vector2(panel_size.x - 40, 30)
	title_label.position = Vector2(-panel_size.x / 2 + 20, -panel_size.y / 2 + 20)
	panel.add_child(title_label)
	
	# Warning message
	var warning_label = Label.new()
	warning_label.name = "WarningLabel"
	warning_label.text = "This cannot be undone!"
	warning_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	warning_label.add_theme_font_size_override("font_size", 14)
	warning_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.8))
	warning_label.size = Vector2(panel_size.x - 40, 25)
	warning_label.position = Vector2(-panel_size.x / 2 + 20, -panel_size.y / 2 + 50)
	panel.add_child(warning_label)
	
	# Buttons container
	var btn_y = panel_size.y / 2 - 50
	var btn_width = 100
	var btn_spacing = 20
	
	# Cancel button
	var cancel_btn = _create_button("Cancel", Vector2(btn_width, 40), "build")
	cancel_btn.position = Vector2(-btn_width / 2 - btn_spacing / 2, btn_y)
	panel.add_child(cancel_btn)
	_setup_button_click(cancel_btn, _on_destroy_cancel)
	
	# Confirm button
	var confirm_btn = _create_button("Confirm", Vector2(btn_width, 40), "cancel")
	confirm_btn.position = Vector2(btn_width / 2 + btn_spacing / 2, btn_y)
	panel.add_child(confirm_btn)
	_setup_button_click(confirm_btn, _on_destroy_confirm)

func _populate_settings_menu(menu: Node2D):
	# Add close button to settings
	var close_btn = _create_button("X", Vector2(40, 40), "close")
	close_btn.position = Vector2(180, -230)
	menu.add_child(close_btn)
	_setup_button_click(close_btn, func(): _hide_panel("settings_menu"))

# ============================================
# UI ELEMENT FACTORIES
# ============================================

func _create_panel(panel_name: String, size: Vector2, texture_key: String = "", custom_margins: Dictionary = {}) -> Node2D:
	var panel = Node2D.new()
	panel.name = panel_name
	
	# Background using NinePatchRect for proper scaling
	var bg = NinePatchRect.new()
	bg.name = "Background"
	bg.size = size
	bg.position = -size / 2  # Center the background
	
	# Determine which texture to use based on texture_key
	var tex: Texture2D = null
	if texture_key != "" and panel_textures.has(texture_key):
		tex = panel_textures[texture_key]
	elif panel_textures.has(panel_name.to_lower()):
		tex = panel_textures[panel_name.to_lower()]
	else:
		# Fallback to generic panel texture
		tex = panel_textures.get("inventory")  # Default panel texture
	
	if not tex:
		# Last resort fallback
		var default_path = "res://Textures/Menu/panel.png"
		if ResourceLoader.exists(default_path):
			tex = load(default_path)
	
	# Apply texture and margins
	if tex:
		bg.texture = tex
		bg.patch_margin_left = int(custom_margins.get("left", PANEL_NINEPATCH_MARGINS.x))
		bg.patch_margin_right = int(custom_margins.get("right", PANEL_NINEPATCH_MARGINS.y))
		bg.patch_margin_top = int(custom_margins.get("top", PANEL_NINEPATCH_MARGINS.z))
		bg.patch_margin_bottom = int(custom_margins.get("bottom", PANEL_NINEPATCH_MARGINS.w))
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

func _create_button(text: String, size: Vector2, texture_key: String = "", custom_margins: Dictionary = {}) -> Node2D:
	var btn = Node2D.new()
	btn.name = text + "Button"
	
	# Button background using NinePatchRect
	var bg = NinePatchRect.new()
	bg.name = "Background"
	bg.size = size
	bg.position = -size / 2  # Center the background
	
	# Determine which texture to use based on texture_key
	var tex: Texture2D = null
	if texture_key != "" and button_textures.has(texture_key):
		tex = button_textures[texture_key]
	else:
		# Try to find any button texture as fallback
		for key in button_textures.keys():
			if button_textures[key] != null:
				tex = button_textures[key]
				break
	
	if not tex:
		# Last resort fallback
		var default_path = "res://Textures/Menu/panel.png"
		if ResourceLoader.exists(default_path):
			tex = load(default_path)
	
	# Apply texture and margins
	if tex:
		bg.texture = tex
		bg.patch_margin_left = int(custom_margins.get("left", BUTTON_NINEPATCH_MARGINS.x))
		bg.patch_margin_right = int(custom_margins.get("right", BUTTON_NINEPATCH_MARGINS.y))
		bg.patch_margin_top = int(custom_margins.get("top", BUTTON_NINEPATCH_MARGINS.z))
		bg.patch_margin_bottom = int(custom_margins.get("bottom", BUTTON_NINEPATCH_MARGINS.w))
	btn.add_child(bg)
	
	# Button label
	var label = Label.new()
	label.name = "Label"
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.size = size
	label.position = -size / 2
	label.add_theme_font_size_override("font_size", 14)
	btn.add_child(label)
	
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
				get_viewport().set_input_as_handled()  # Only consume clicks, not drags
				callback.call()
		elif event is InputEventScreenTouch:
			if event.pressed:
				get_viewport().set_input_as_handled()
				callback.call()
	)

func _on_button_hover(btn: Node2D, is_hovering: bool):
	btn.set_meta("is_hovered", is_hovering)
	var target_scale = Vector2(button_hover_scale, button_hover_scale) if is_hovering else Vector2.ONE
	
	var tween = create_tween()
	tween.tween_property(btn, "scale", target_scale, 0.1)

# Apply texture to a button
func _apply_button_texture(btn: Node2D, texture_key: String):
	if button_textures.has(texture_key) and button_textures[texture_key] != null:
		var bg = btn.get_node("Background")
		bg.texture = button_textures[texture_key]

# Apply texture to a panel
func _apply_panel_texture(panel: Node2D, texture_key: String):
	if panel_textures.has(texture_key) and panel_textures[texture_key] != null:
		var bg = panel.get_node("Background")
		bg.texture = panel_textures[texture_key]

# Set a button texture at runtime
func set_button_texture(button_key: String, texture: Texture2D):
	button_textures[button_key] = texture
	if buttons.has(button_key):
		_apply_button_texture(buttons[button_key], button_key)

# Set a panel texture at runtime
func set_panel_texture(panel_key: String, texture: Texture2D):
	panel_textures[panel_key] = texture
	if panels.has(panel_key):
		_apply_panel_texture(panels[panel_key]["node"], panel_key)

func _setup_panel_click(panel: Node2D, callback: Callable):
	var area = panel.get_node("Area2D")
	# Only consume tap/click, let drag events pass to camera
	area.input_event.connect(func(_viewport, event, _idx):
		if event is InputEventMouseButton:
			if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				get_viewport().set_input_as_handled()
				callback.call()
		elif event is InputEventScreenTouch:
			if event.pressed:
				get_viewport().set_input_as_handled()
				callback.call()
	)

func _populate_inventory(inventory_panel: Node2D):
	# Get inventory size for clipping
	var inv_size = inventory_size
	
	# Create a clip container using Control node with clip_contents
	var clip_container = Control.new()
	clip_container.name = "ClipContainer"
	clip_container.clip_contents = true
	clip_container.size = Vector2(inv_size.x - 40, inv_size.y - 80)  # Leave margin for borders
	clip_container.position = Vector2(-clip_container.size.x / 2, -clip_container.size.y / 2 + 20)  # Center it
	clip_container.mouse_filter = Control.MOUSE_FILTER_STOP
	inventory_panel.add_child(clip_container)
	
	# Add close button OUTSIDE the clip container (so it's always visible)
	var close_btn = _create_button("X", Vector2(40, 40), "close")
	close_btn.position = Vector2(inv_size.x / 2 - 30, -inv_size.y / 2 + 30)
	inventory_panel.add_child(close_btn)
	_setup_button_click(close_btn, func(): _hide_panel("inventory"))
	
	# Create scroll content INSIDE the clip container
	var scroll_content = Control.new()
	scroll_content.name = "ScrollContent"
	clip_container.add_child(scroll_content)
	
	# Inventory content - organized by category from ResourceManager
	var categories = ResourceManager.get_all_categories()
	var columns = 3
	var cell_width = 180
	var cell_height = 80
	var category_header_height = 65  # Increased spacing below category headers
	var start_x = 100  # Left margin inside clip area
	var current_y = 20  # Top margin inside clip area
	
	for category_id in categories:
		var category_resources = ResourceManager.get_resources_by_category(category_id)
		if category_resources.is_empty():
			continue
		
		# Category header
		var header = _create_category_header(category_id)
		header.position = Vector2(start_x + 180, current_y)
		scroll_content.add_child(header)
		current_y += category_header_height
		
		# Resources in this category
		for i in range(category_resources.size()):
			var res_name = category_resources[i]
			var col = i % columns
			var row = i / columns
			
			var item = _create_inventory_item(res_name)
			item.position = Vector2(start_x + col * cell_width, current_y + row * cell_height)
			scroll_content.add_child(item)
		
		var rows_in_category = ceil(float(category_resources.size()) / columns)
		current_y += rows_in_category * cell_height + 20  # Add spacing between categories
	
	# Calculate total content height
	var content_height = current_y + 50
	var view_height = clip_container.size.y  # Visible scroll area height
	
	# Ustaw wszystkie dzieci wewnątrz scroll_content na MOUSE_FILTER_IGNORE,
	# żeby nie przechwytywały hovera i nie blokowały scrolla.
	_set_ignore_mouse_recursive(scroll_content)
	
	# Register scrollable panel with the clip container
	_setup_scrollable_control("inventory", clip_container, scroll_content, content_height, view_height)

func _create_category_header(category_id: String) -> Node2D:
	"""Create a header label for inventory category"""
	var header = Node2D.new()
	header.name = category_id + "_header"
	
	var label = Label.new()
	label.name = "HeaderLabel"
	label.text = "── " + ResourceManager.get_category_name(category_id) + " ──"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", 16)
	label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.6))
	label.position = Vector2(-100, 0)
	header.add_child(label)
	
	return header

func _create_inventory_item(resource_name: String) -> Node2D:
	var item = Node2D.new()
	item.name = resource_name + "_inventory_item"
	item.set_meta("resource_name", resource_name)
	
	var res_def = ResourceManager.get_definition(resource_name)
	var res_color = ResourceManager.get_color(resource_name)
	
	# Background panel
	var bg = ColorRect.new()
	bg.color = Color(0.2, 0.2, 0.2, 0.8)
	bg.size = Vector2(160, 70)
	bg.position = Vector2(-80, -35)
	item.add_child(bg)
	
	# Icon
	var icon = Sprite2D.new()
	icon.name = "Icon"
	var icon_path = ResourceManager.get_icon_path(resource_name)
	if icon_path != "" and FileAccess.file_exists(icon_path):
		icon.texture = load(icon_path)
	icon.position = Vector2(-50, 0)
	icon.modulate = res_color
	item.add_child(icon)
	
	# Resource name
	var name_label = Label.new()
	name_label.name = "NameLabel"
	name_label.text = res_def.get("name", resource_name.capitalize())
	name_label.position = Vector2(-25, -20)
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", res_color)
	item.add_child(name_label)
	
	# Amount label
	var amount_label = Label.new()
	amount_label.name = "AmountLabel"
	amount_label.text = str(ResourceManager.get_amount(resource_name))
	amount_label.position = Vector2(-25, 0)
	amount_label.add_theme_font_size_override("font_size", 20)
	amount_label.add_theme_color_override("font_color", Color.WHITE)
	item.add_child(amount_label)
	item.set_meta("amount_label", amount_label)
	
	return item

# ============================================
# SCROLLING SYSTEM
# ============================================

# Rekursywnie ustawia mouse_filter = IGNORE na wszystkich węzłach Control.
# Dzięki temu hover nie jest "zjadany" przez dzieci (ColorRect, Label itp.)
# i scroll działa poprawnie.
func _set_ignore_mouse_recursive(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_ignore_mouse_recursive(child)

func _setup_scrollable(panel_name: String, panel: Node2D, content: Node2D, content_height: float, view_height: float):
	scroll_data[panel_name] = {
		"content": content,
		"offset": 0.0,
		"content_size": content_height,
		"view_size": view_height,
		"is_horizontal": false,
		"is_dragging": false,
		"drag_start_pos": Vector2.ZERO,
		"drag_start_offset": 0.0
	}
	
	# Setup scroll input on panel's Area2D
	var area = panel.get_node("Area2D")
	area.input_event.connect(func(_viewport, event, _idx):
		_handle_scroll_input(panel_name, event)
	)
	
	# Track mouse enter/exit to block camera zoom
	area.mouse_entered.connect(func():
		mouse_over_scrollable = true
		ui_scroll_active.emit(true)
	)
	area.mouse_exited.connect(func():
		mouse_over_scrollable = false
		ui_scroll_active.emit(false)
	)

func _setup_scrollable_control(panel_name: String, clip_container: Control, content: Control, content_height: float, view_height: float):
	"""Setup scrollable for Control-based containers (used for clipped inventory)"""
	scroll_data[panel_name] = {
		"content": content,
		"offset": 0.0,
		"content_size": content_height,
		"view_size": view_height,
		"is_horizontal": false,
		"is_dragging": false,
		"drag_start_pos": Vector2.ZERO,
		"drag_start_offset": 0.0
	}
	
	# Setup scroll input on the clip container itself
	clip_container.gui_input.connect(func(event):
		_handle_scroll_input(panel_name, event)
	)
	
	# Track mouse enter/exit to block camera zoom
	clip_container.mouse_entered.connect(func():
		mouse_over_scrollable = true
		ui_scroll_active.emit(true)
	)
	clip_container.mouse_exited.connect(func():
		mouse_over_scrollable = false
		ui_scroll_active.emit(false)
	)

func _setup_scrollable_horizontal(panel_name: String, panel: Node2D, content: Node2D, content_width: float, view_width: float):
	scroll_data[panel_name] = {
		"content": content,
		"offset": 0.0,
		"content_size": content_width,
		"view_size": view_width,
		"is_horizontal": true,
		"is_dragging": false,
		"drag_start_pos": Vector2.ZERO,
		"drag_start_offset": 0.0
	}
	
	# Setup scroll input on panel's Area2D
	var area = panel.get_node("Area2D")
	area.input_event.connect(func(_viewport, event, _idx):
		_handle_scroll_input(panel_name, event)
	)
	
	# Track mouse enter/exit to block camera zoom
	area.mouse_entered.connect(func():
		mouse_over_scrollable = true
		ui_scroll_active.emit(true)
	)
	area.mouse_exited.connect(func():
		mouse_over_scrollable = false
		ui_scroll_active.emit(false)
	)

func _handle_scroll_input(panel_name: String, event: InputEvent):
	if not scroll_data.has(panel_name):
		return
	
	var data = scroll_data[panel_name]
	var max_scroll = max(0, data["content_size"] - data["view_size"])
	
	# Mouse wheel scrolling (vertical panels)
	if event is InputEventMouseButton:
		if not data["is_horizontal"]:
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				data["offset"] = max(0, data["offset"] - scroll_sensitivity)
				_apply_scroll(panel_name)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				data["offset"] = min(max_scroll, data["offset"] + scroll_sensitivity)
				_apply_scroll(panel_name)
				get_viewport().set_input_as_handled()
		else:
			# Horizontal scroll with shift+wheel or just wheel on horizontal panels
			if event.button_index == MOUSE_BUTTON_WHEEL_UP:
				data["offset"] = max(-max_scroll / 2, data["offset"] - scroll_sensitivity)
				_apply_scroll(panel_name)
				get_viewport().set_input_as_handled()
			elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				data["offset"] = min(max_scroll / 2, data["offset"] + scroll_sensitivity)
				_apply_scroll(panel_name)
				get_viewport().set_input_as_handled()
	
	# Touch/mouse drag scrolling
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				data["is_dragging"] = true
				data["drag_start_pos"] = event.position
				data["drag_start_offset"] = data["offset"]
			else:
				data["is_dragging"] = false
	
	if event is InputEventMouseMotion and data["is_dragging"]:
		var delta = event.position - data["drag_start_pos"]
		if data["is_horizontal"]:
			data["offset"] = clamp(data["drag_start_offset"] - delta.x * touch_scroll_sensitivity, -max_scroll / 2, max_scroll / 2)
		else:
			data["offset"] = clamp(data["drag_start_offset"] - delta.y * touch_scroll_sensitivity, 0, max_scroll)
		_apply_scroll(panel_name)
		get_viewport().set_input_as_handled()
	
	# Touch screen drag
	if event is InputEventScreenTouch:
		if event.pressed:
			data["is_dragging"] = true
			data["drag_start_pos"] = event.position
			data["drag_start_offset"] = data["offset"]
		else:
			data["is_dragging"] = false
	
	if event is InputEventScreenDrag:
		if data["is_horizontal"]:
			data["offset"] = clamp(data["offset"] - event.relative.x * touch_scroll_sensitivity, -max_scroll / 2, max_scroll / 2)
		else:
			data["offset"] = clamp(data["offset"] - event.relative.y * touch_scroll_sensitivity, 0, max_scroll)
		_apply_scroll(panel_name)
		get_viewport().set_input_as_handled()

func _apply_scroll(panel_name: String):
	if not scroll_data.has(panel_name):
		return
	
	var data = scroll_data[panel_name]
	var content = data["content"]
	
	if data["is_horizontal"]:
		content.position.x = -data["offset"]
	else:
		content.position.y = -data["offset"]

func reset_scroll(panel_name: String):
	if scroll_data.has(panel_name):
		scroll_data[panel_name]["offset"] = 0.0
		_apply_scroll(panel_name)

# ============================================
# STATE TRANSITIONS
# ============================================

func _show_main_ui(animated: bool = true):
	current_state = UIState.MAIN
	selected_placed_building = null
	_hide_panel("deployment_menu")
	_hide_panel("research_menu")
	_hide_panel("settings_menu")
	
	if animated:
		_show_panel("resource_bar")
		_show_panel("button_bar")
		_show_panel("settings_btn")
		
		_hide_panel("build_bar")
		_hide_panel("cancel_btn")
		_hide_panel("build_info")
		_hide_panel("building_selection")
		_hide_panel("confirm_dialog")
	else:
		# Instant positioning
		panels["resource_bar"]["node"].position = panels["resource_bar"]["shown_pos"]
		panels["button_bar"]["node"].position = panels["button_bar"]["shown_pos"]
		panels["settings_btn"]["node"].position = panels["settings_btn"]["shown_pos"]
		
		panels["build_bar"]["node"].position = panels["build_bar"]["hidden_pos"]
		panels["cancel_btn"]["node"].position = panels["cancel_btn"]["hidden_pos"]
		panels["build_info"]["node"].position = panels["build_info"]["hidden_pos"]
		panels["building_selection"]["node"].position = panels["building_selection"]["hidden_pos"]
		panels["confirm_dialog"]["node"].position = panels["confirm_dialog"]["hidden_pos"]

func _show_building_ui():
	current_state = UIState.BUILDING_MODE
	selected_placed_building = null
	
	# Hide main UI
	_hide_panel("resource_bar")
	_hide_panel("button_bar")
	_hide_panel("inventory")
	_hide_panel("settings_btn")
	_hide_panel("building_selection")
	_hide_panel("confirm_dialog")
	
	# Hide any open menus
	_hide_panel("settings_menu")
	_hide_panel("research_menu")
	_hide_panel("deployment_menu")
	
	# Show building UI
	_show_panel("build_bar")
	_show_panel("cancel_btn")
	_show_panel("build_info")

func _show_building_selection_ui(building: Node3D):
	"""Show the building selection panel for a placed building"""
	# Deselect previous building if any
	if selected_placed_building and selected_placed_building != building:
		if selected_placed_building.has_method("deselect"):
			selected_placed_building.deselect()
	
	current_state = UIState.BUILDING_SELECTED
	selected_placed_building = building
	
	# Make sure the building shows its selection indicator
	if "is_selected" in building:
		building.is_selected = true
	if building.has_method("_set_highlight"):
		building._set_highlight(true)
	
	# Hide main buttons
	_hide_panel("button_bar")
	_hide_panel("inventory")
	
	# Hide any open menus
	_hide_panel("settings_menu")
	_hide_panel("research_menu")
	_hide_panel("deployment_menu")
	
	# Keep resource bar and settings visible
	_show_panel("resource_bar")
	_show_panel("settings_btn")
	
	# Show building selection panel
	_show_panel("building_selection")
	
	# Update panel content
	_update_building_selection_info(building)

func _update_building_selection_info(building: Node3D):
	"""Update the building selection panel with building info"""
	var panel = panels["building_selection"]["node"]
	
	# Get building info
	var building_display_name = "Building"
	var level = 1
	var produces_resource = ""
	var production_amount = 0
	var production_interval = 1.0
	
	if "building_name" in building:
		building_display_name = building.building_name
	if "level" in building:
		level = building.level
	if "produces_resource" in building:
		produces_resource = building.produces_resource
	if "production_amount" in building:
		production_amount = building.production_amount
	if "production_interval" in building:
		production_interval = building.production_interval
	
	# Update labels
	var name_label = panel.get_node_or_null("BuildingNameLabel")
	if name_label:
		name_label.text = building_display_name
	
	var level_label = panel.get_node_or_null("LevelLabel")
	if level_label:
		level_label.text = "Level " + str(level)
	
	var production_label = panel.get_node_or_null("ProductionLabel")
	if production_label:
		if produces_resource != "" and production_amount > 0:
			var rate = production_amount / production_interval
			production_label.text = "Produces: " + str(rate) + " " + produces_resource.capitalize() + "/s"
		else:
			production_label.text = "Produces: ---"
	
	# Update upgrade info
	var upgrade_cost_label = panel.get_node_or_null("UpgradeCostLabel")
	var upgrade_btn = buttons.get("upgrade_building", null)
	
	if "building_id" in building:
		var upgrade_info = BuildingManager.get_upgrade_info(building.building_id)
		
		if not upgrade_info.is_empty():
			# Building can be upgraded - show cost
			var cost = upgrade_info.get("upgrade_cost", {})
			var cost_text = "Upgrade: "
			var cost_parts = []
			for res in cost.keys():
				cost_parts.append(str(cost[res]) + " " + res.capitalize())
			cost_text += ", ".join(cost_parts)
			
			if upgrade_cost_label:
				upgrade_cost_label.text = cost_text
				# Color based on affordability
				if ResourceManager.can_afford(cost):
					upgrade_cost_label.add_theme_color_override("font_color", Color(0.4, 0.9, 0.4))
				else:
					upgrade_cost_label.add_theme_color_override("font_color", Color(0.9, 0.4, 0.4))
			
			if upgrade_btn:
				upgrade_btn.modulate = Color.WHITE if ResourceManager.can_afford(cost) else Color(0.5, 0.5, 0.5)
		else:
			# No upgrade available
			if upgrade_cost_label:
				upgrade_cost_label.text = "Max Level"
				upgrade_cost_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
			if upgrade_btn:
				upgrade_btn.modulate = Color(0.5, 0.5, 0.5)

func _deselect_building():
	"""Close building selection and return to main UI"""
	if selected_placed_building and selected_placed_building.has_method("deselect"):
		selected_placed_building.deselect()
	selected_placed_building = null
	awaiting_destroy_confirm = false
	
	_hide_panel("building_selection")
	_hide_panel("confirm_dialog")
	
	building_deselected.emit()
	_show_main_ui()

func _on_upgrade_building():
	"""Handle upgrade button press"""
	if not selected_placed_building:
		return
	
	# Check if building can be upgraded
	if not BuildingManager.can_upgrade_building(selected_placed_building):
		# Could show "Cannot upgrade" message
		print("Cannot upgrade: insufficient resources or no upgrade path")
		return
	
	# Deselect the old building first (to clear its visual state)
	if selected_placed_building.has_method("deselect"):
		selected_placed_building.deselect()
	
	# Perform the upgrade
	var new_building = BuildingManager.upgrade_building(selected_placed_building)
	
	if new_building:
		# Update selection to the new building
		selected_placed_building = new_building
		_update_building_selection_info(new_building)
		
		# Select the new building to show its indicator
		if new_building.has_method("select"):
			new_building.select()

func _on_move_building():
	"""Handle move button press"""
	if not selected_placed_building:
		return
	building_move_requested.emit(selected_placed_building)
	# Close selection panel (move mode will be handled by BuildingManager)
	_hide_panel("building_selection")

func _on_destroy_building_request():
	"""Show confirmation dialog before destroying"""
	if not selected_placed_building:
		return
	awaiting_destroy_confirm = true
	_show_panel("confirm_dialog")

func _on_destroy_cancel():
	"""Cancel the destroy action"""
	awaiting_destroy_confirm = false
	_hide_panel("confirm_dialog")

func _on_destroy_confirm():
	"""Confirm and destroy the building"""
	if not selected_placed_building:
		_hide_panel("confirm_dialog")
		return
	
	awaiting_destroy_confirm = false
	var building_to_destroy = selected_placed_building
	
	# Emit signal for main_world to handle via BuildingManager
	building_destroy_confirmed.emit(building_to_destroy)
	
	# Close UI
	_hide_panel("confirm_dialog")
	_hide_panel("building_selection")
	selected_placed_building = null
	_show_main_ui()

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

# [RESP] Nie trzeba już nic przeliczać — pozycje są w przestrzeni referencyjnej,
# a ui_root skaluje całość.
func _recalculate_positions():
	pass

# ============================================
# BUTTON CALLBACKS
# ============================================

func _on_main_button_pressed(button_name: String):
	match button_name:
		"build":
			_show_building_ui()
		"research":
			_toggle_panel("research_menu")
		"deployment":
			_toggle_panel("deployment_menu")
		"settings":
			_toggle_panel("settings_menu")

func _open_minigame():
	var minigame_scene_path = "res://Scenes/Minigame 1/Minigame1.tscn"
	if ResourceLoader.exists(minigame_scene_path):
		get_tree().change_scene_to_file(minigame_scene_path)
	else:
		push_error("Minigame scene not found: " + minigame_scene_path)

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
# RESOURCE MANAGEMENT (delegated to ResourceManager)
# ============================================

# These functions now wrap ResourceManager for convenience
# You can also call ResourceManager directly from other scripts

func update_resource(resource_name: String, amount: int):
	ResourceManager.set_amount(resource_name, amount)
	# Signal and display update handled by _on_resource_changed

func add_resource(resource_name: String, amount: int):
	ResourceManager.add_amount(resource_name, amount)
	# Signal and display update handled by _on_resource_changed

func can_afford(costs: Dictionary) -> bool:
	return ResourceManager.can_afford(costs)

func spend_resources(costs: Dictionary) -> bool:
	return ResourceManager.spend(costs)

func _on_resource_changed(resource_name: String, _old_amount: int, new_amount: int):
	"""Called when ResourceManager reports a resource change"""
	resource_updated.emit(resource_name, new_amount)
	_refresh_resource_display(resource_name)

func _on_resources_loaded():
	"""Called when ResourceManager finishes loading (e.g., after scene change)"""
	_refresh_all_resource_displays()

func _refresh_resource_display(resource_name: String):
	# Update resource bar display
	var resource_bar = panels["resource_bar"]["node"]
	var display = resource_bar.get_node_or_null(resource_name + "_display")
	if display and display.has_meta("label"):
		var label = display.get_meta("label") as Label
		if label:
			label.text = str(ResourceManager.get_amount(resource_name))
	
	# Update inventory display if open
	if panels.has("inventory"):
		var inventory = panels["inventory"]["node"]
		# Path changed: now inside ClipContainer/ScrollContent
		var clip_container = inventory.get_node_or_null("ClipContainer")
		if clip_container:
			var scroll_content = clip_container.get_node_or_null("ScrollContent")
			if scroll_content:
				var inv_item = scroll_content.get_node_or_null(resource_name + "_inventory_item")
				if inv_item and inv_item.has_meta("amount_label"):
					var amount_label = inv_item.get_meta("amount_label") as Label
					if amount_label:
						amount_label.text = str(ResourceManager.get_amount(resource_name))

func _refresh_all_resource_displays():
	"""Refresh all resource displays (called after loading)"""
	for resource_id in ResourceManager.get_all_resource_ids():
		_refresh_resource_display(resource_id)

# ============================================
# INPUT HANDLING
# ============================================

func _input(event):
	if event.is_action_pressed("ui_cancel"):
		if awaiting_destroy_confirm:
			_on_destroy_cancel()
		elif current_state == UIState.BUILDING_SELECTED:
			_deselect_building()
		elif current_state == UIState.BUILDING_MODE:
			_on_cancel_building()
		else:
			# Close any open menus
			_hide_panel("settings_menu")
			_hide_panel("research_menu")
			_hide_panel("deployment_menu")
			_hide_panel("inventory")
	
	# Keyboard shortcuts
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_B:
				if current_state == UIState.MAIN:
					_show_building_ui()
				elif current_state == UIState.BUILDING_MODE:
					_on_cancel_building()
			KEY_I:
				if current_state == UIState.MAIN:
					_toggle_panel("inventory")
			KEY_D:
				if current_state == UIState.MAIN:
					_toggle_panel("deployment_menu")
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

func is_building_selected() -> bool:
	return current_state == UIState.BUILDING_SELECTED

func select_placed_building(building: Node3D):
	"""Called by main_world when a placed building is clicked"""
	if current_state == UIState.BUILDING_MODE:
		return  # Don't select buildings while in placement mode
	_show_building_selection_ui(building)

func deselect_placed_building():
	"""Called to close the building selection panel"""
	_deselect_building()

func get_current_selected_placed_building() -> Node3D:
	return selected_placed_building

func get_selected_building() -> String:
	return selected_building

func get_building_cost(building_name: String) -> Dictionary:
	return BuildingManager.get_building_cost(building_name)

func is_mouse_over_ui() -> bool:
	"""Check if the mouse/touch position is over any visible UI panel or button.
	Used to prevent clicks from passing through UI to 3D world."""
	# [RESP] Konwertujemy pozycję myszy z ekranu na przestrzeń referencyjną UI
	var mouse_pos = _screen_to_ui(get_viewport().get_mouse_position())
	
	# Check all panels
	for panel_name in panels.keys():
		var data = panels[panel_name]
		var node = data["node"]
		if not is_instance_valid(node):
			continue
		
		# Check if panel is visible (at or near shown position)
		var is_shown = node.position.distance_to(data["shown_pos"]) < 50
		if not is_shown:
			continue
		
		# Get panel size from meta or fallback
		var size = node.get_meta("size", Vector2(100, 100))
		
		# Calculate panel rect (centered on node position)
		var rect = Rect2(node.position - size / 2, size)
		
		if rect.has_point(mouse_pos):
			return true
	
	# Check all buttons (including those nested in button_bar)
	for btn_name in buttons.keys():
		var btn = buttons[btn_name]
		if not is_instance_valid(btn):
			continue
		if not btn.visible:
			continue
		
		# Calculate global position by walking up the parent chain
		var global_pos = btn.position
		var parent = btn.get_parent()
		while parent and parent is Node2D:
			global_pos += parent.position
			parent = parent.get_parent()
		
		var size = btn.get_meta("size", Vector2(100, 50))
		var rect = Rect2(global_pos - size / 2, size)
		
		if rect.has_point(mouse_pos):
			return true
	
	# Check tooltip (tooltip position jest już w przestrzeni referencyjnej ui_root)
	if tooltip_visible and tooltip_node and tooltip_node.visible:
		var bg = tooltip_node.get_node_or_null("Background")
		if bg:
			var rect = Rect2(tooltip_node.position, bg.size)
			if rect.has_point(mouse_pos):
				return true
	
	return false
