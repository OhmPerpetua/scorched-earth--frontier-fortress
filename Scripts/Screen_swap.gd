extends Area2D

# Set the path to your target scene in the Inspector
@export var target_scene: String = "res://Scenes/city builder/MainWorld.tscn"

func _ready():
	# Enable input processing for this area
	input_pickable = true
	# Connect the input_event signal
	input_event.connect(_on_input_event)

func _on_input_event(viewport: Node, event: InputEvent, shape_idx: int):
	# Check for mouse click (PC) or touch (Mobile)
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			change_scene()
	elif event is InputEventScreenTouch:
		if event.pressed:
			change_scene()

func change_scene():
	# Verify the scene path exists
	if ResourceLoader.exists(target_scene):
		# Persist before switching (keeps buildings, saves resources earned here)
		SaveManager.save_game()
		get_tree().change_scene_to_file(target_scene)
	else:
		push_error("Scene not found: " + target_scene)
