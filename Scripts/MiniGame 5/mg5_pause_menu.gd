class_name MG5PauseMenu
extends Control

signal resume_pressed
signal menu_pressed
signal exit_pressed


func _ready() -> void:
	%ResumeButton.pressed.connect(func(): resume_pressed.emit())
	%MainMenuButton.pressed.connect(func(): menu_pressed.emit())
	%ExitButton.pressed.connect(func(): exit_pressed.emit())


func open() -> void:
	visible = true
	%ResumeButton.grab_focus()
