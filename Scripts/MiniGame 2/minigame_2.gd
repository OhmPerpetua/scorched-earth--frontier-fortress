extends Node2D

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"

@onready var menu: Control = $UILayer/MainMenu
@onready var game_over: Control = $UILayer/GameOver
@onready var hud: Control = $UILayer/HUD
@onready var world: Node2D = $World
@onready var spawner: Node2D = $World/EnemySpawner

# Buttons
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/ExitButton
@onready var play_again_button: Button = $UILayer/GameOver/VBoxContainer/PlayAgainButton
@onready var gameover_exit_button: Button = $UILayer/GameOver/VBoxContainer/ExitButton
@onready var final_score_label: Label = $UILayer/GameOver/VBoxContainer/FinalScoreLabel

func _ready() -> void:
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	play_again_button.pressed.connect(_restart_game)
	gameover_exit_button.pressed.connect(_exit_to_main_world)
	
	_show_menu()

func _show_menu() -> void:
	menu.visible = true
	game_over.visible = false
	hud.visible = false
	world.visible = false
	spawner.stop_spawning()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)

func _start_game() -> void:
	menu.visible = false
	game_over.visible = false
	hud.visible = true
	world.visible = true
	
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	
	# Find the player and listen for death
	var player = get_tree().get_first_node_in_group("player")
	if player and not player.died.is_connected(_on_player_died):
		player.died.connect(_on_player_died)
		
	spawner.start_spawning()

func _on_player_died() -> void:
	# Wait a brief moment so the player sees themselves die/ragdoll
	await get_tree().create_timer(1.5).timeout
	
	game_over.visible = true
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	
	# Get final score from player
	var player = get_tree().get_first_node_in_group("player")
	if player:
		final_score_label.text = "Final Score: %d" % player.score

func _restart_game() -> void:
	# Reloading the scene is the cleanest way to clear out all ragdolls, enemies, and reset scores.
	get_tree().reload_current_scene()

func _exit_to_main_world() -> void:
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)
