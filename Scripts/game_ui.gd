extends Control

# Top bar (compact view)
@onready var resource_bar = $ResourceBar
@onready var resource_bar_container = $ResourceBar/HBoxContainer

# Full screen resource panel (expanded view)
@onready var full_resource_panel = $FullResourcePanel
@onready var resource_grid = $FullResourcePanel/MarginContainer/VBoxContainer/ScrollContainer/GridContainer
@onready var close_resources_button = $FullResourcePanel/MarginContainer/VBoxContainer/CloseButton

# Menu panels
@onready var settings_panel = $SettingsPanel

# Buttons
@onready var options_button = $OptionsButton

# Resource values - ADD YOUR RESOURCES HERE
var resources := {
	"gold": 0,
	"wood": 0,
	"stone": 0,
	"iron": 0,
	"food": 0,
	"population": 0,
	"energy": 0,
	"water": 0,
	"oil": 0,
	"gems": 0
}

# Which resources to show in the compact top bar (max 5 recommended)
var top_bar_resources := ["gold", "wood", "stone", "iron", "food"]

func _ready():
	# Hide panels initially
	full_resource_panel.visible = false
	settings_panel.visible = false
	
	# Connect button signals
	options_button.pressed.connect(_on_options_pressed)
	
	# Only connect if the button exists
	var settings_close_btn = settings_panel.get_node_or_null("CloseButton")
	if settings_close_btn:
		settings_close_btn.pressed.connect(_on_settings_close)
	
	resource_bar.gui_input.connect(_on_resource_bar_clicked)
	close_resources_button.pressed.connect(_on_close_resources)
	
	# Create UI elements
	_create_top_bar_resources()
	_create_full_resource_panel()
	
	# Update initial display
	update_resources()

# Create compact resource display in top bar
func _create_top_bar_resources():
	# Clear existing children
	for child in resource_bar_container.get_children():
		child.queue_free()
	
	# Add only the main resources to top bar
	for resource_name in top_bar_resources:
		var resource_item = HBoxContainer.new()
		resource_item.custom_minimum_size = Vector2(80, 40)
		
		# Icon (TextureRect - you can set textures later)
		var icon = TextureRect.new()
		icon.custom_minimum_size = Vector2(32, 32)
		icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# Uncomment and set your icon path:
		# icon.texture = load("res://assets/icons/" + resource_name + ".png")
		resource_item.add_child(icon)
		
		# Label
		var label = Label.new()
		label.name = resource_name + "_label"
		label.text = "0"
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		resource_item.add_child(label)
		
		resource_bar_container.add_child(resource_item)

# Create full screen resource panel with all resources
func _create_full_resource_panel():
	# Clear existing
	for child in resource_grid.get_children():
		child.queue_free()
	
	# Set grid columns
	resource_grid.columns = 3  # Adjust as needed
	
	# Add all resources to grid
	for resource_name in resources.keys():
		var resource_item = PanelContainer.new()
		resource_item.custom_minimum_size = Vector2(200, 100)
		
		var vbox = VBoxContainer.new()
		vbox.alignment = BoxContainer.ALIGNMENT_CENTER
		
		# Icon
		var icon = TextureRect.new()
		icon.custom_minimum_size = Vector2(48, 48)
		icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		# Uncomment and set your icon path:
		# icon.texture = load("res://assets/icons/" + resource_name + ".png")
		vbox.add_child(icon)
		
		# Name label
		var name_label = Label.new()
		name_label.text = resource_name.capitalize()
		name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(name_label)
		
		# Amount label
		var amount_label = Label.new()
		amount_label.name = resource_name + "_full_label"
		amount_label.text = "0"
		amount_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(amount_label)
		
		resource_item.add_child(vbox)
		resource_grid.add_child(resource_item)

# Update all resource displays
func update_resources():
	# Update top bar
	for resource_name in top_bar_resources:
		var _container = null
		for child in resource_bar_container.get_children():
			var label = child.get_node_or_null(resource_name + "_label")
			if label:
				label.text = str(resources[resource_name])
				break
	
	# Update full panel
	for resource_name in resources.keys():
		for panel in resource_grid.get_children():
			if panel.get_child_count() > 0:
				var vbox = panel.get_child(0)
				for vbox_child in vbox.get_children():
					if vbox_child.name == resource_name + "_full_label":
						vbox_child.text = str(resources[resource_name])
						break

# Public functions to modify resources from other scripts
func add_resource(resource_name: String, amount: int):
	if resources.has(resource_name):
		resources[resource_name] += amount
		update_resources()
	else:
		push_warning("Resource '" + resource_name + "' does not exist!")

func set_resource(resource_name: String, amount: int):
	if resources.has(resource_name):
		resources[resource_name] = amount
		update_resources()
	else:
		push_warning("Resource '" + resource_name + "' does not exist!")

func get_resource(resource_name: String) -> int:
	if resources.has(resource_name):
		return resources[resource_name]
	return 0

# Add a new resource type dynamically
func add_resource_type(resource_name: String, initial_value: int = 0, show_in_top_bar: bool = false):
	resources[resource_name] = initial_value
	if show_in_top_bar and not top_bar_resources.has(resource_name):
		top_bar_resources.append(resource_name)
	# Recreate UI to show new resource
	_create_top_bar_resources()
	_create_full_resource_panel()
	update_resources()

# Button callbacks
func _on_options_pressed():
	settings_panel.visible = !settings_panel.visible

func _on_settings_close():
	settings_panel.visible = false

func _on_resource_bar_clicked(event: InputEvent):
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			full_resource_panel.visible = true
	elif event is InputEventScreenTouch:
		if event.pressed:
			full_resource_panel.visible = true

func _on_close_resources():
	full_resource_panel.visible = false
