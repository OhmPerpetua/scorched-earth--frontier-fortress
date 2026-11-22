class_name MG1GameOver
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


func show_results(stats: MG1RunStats, threat: float) -> void:
	_sub.text = "Threat level x%.1f reached" % threat
	_set_row("Kills", str(stats.kills), stats.kill_points)
	_set_row("Multi", "best x%d" % stats.best_multi, stats.multi_points)
	_set_row("Accuracy", "%d%%" % int(stats.accuracy() * 100.0), stats.accuracy_points())
	_set_row("Time", MG1RunStats.format_time(stats.time), stats.time_points())
	_total.text = "TOTAL SCORE   %s" % MG1RunStats.format_int(stats.total_points())
	visible = true
	%RetryButton.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG1RunStats.format_int(points)
