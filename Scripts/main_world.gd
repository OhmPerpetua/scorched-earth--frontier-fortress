extends Node3D

var ui_scene = preload("res://game_ui.tscn")
var ui_instance

func _ready():
	ui_instance = ui_scene.instantiate()
	add_child(ui_instance)
