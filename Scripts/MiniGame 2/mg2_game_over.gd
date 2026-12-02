class_name MG2GameOver
extends Control
## Game over screen (GameOver.tscn) with the score breakdown.

signal retry_pressed
signal menu_pressed
signal exit_pressed

@onready var _sub: Label = %SubLabel
@onready var _total: Label = %TotalLabel


func _ready() -> void:
	%RetryButton.pressed.connect(func(): retry_pressed.emit())
	%MainMenuButton.pressed.connect(func(): menu_pressed.emit())
	%ExitButton.pressed.connect(func(): exit_pressed.emit())


func show_results(stats: MG2RunStats) -> void:
	_sub.text = "%d infected put down" % stats.kills()
	_set_row("Shotgun", str(stats.shotgun_kills), stats.shotgun_points)
	_set_row("Knife", str(stats.knife_kills), stats.knife_points)
	_set_row("Time", MG2RunStats.format_time(stats.time), stats.time_points())
	_total.text = "TOTAL SCORE   %s" % MG2RunStats.format_int(stats.total_points())
	visible = true
	%RetryButton.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG2RunStats.format_int(points)
