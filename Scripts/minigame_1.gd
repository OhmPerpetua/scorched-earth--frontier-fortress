extends Node2D

const MAIN_WORLD_SCENE := "res://Scenes/MainWorld.tscn"

func _ready():
	$ExitButton.pressed.connect(_on_exit_pressed)

func _on_exit_pressed():
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)
