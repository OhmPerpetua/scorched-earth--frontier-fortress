extends Node2D

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"

@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/ExitButton

# NEW: Reference the World container
@onready var world: Node2D = $World

func _ready():
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	_show_menu()

func _show_menu():
	menu.visible = true
	world.visible = false # Hide the game world
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _start_game():
	menu.visible = false
	world.visible = true # Show the game world
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	# TODO: Reset player position to (0,0) here when you add gameplay logic

func _exit_to_main_world():
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)