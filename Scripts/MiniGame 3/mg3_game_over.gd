class_name MG3GameOver
extends Control
## Game over screen (GameOver.tscn): time survived + score breakdown.

signal retry_pressed
signal menu_pressed
signal exit_pressed

@onready var _time_label: Label = %TimeLabel
@onready var _total_label: Label = %TotalLabel


func _ready() -> void:
	%RetryButton.pressed.connect(func(): retry_pressed.emit())
	%MainMenuButton.pressed.connect(func(): menu_pressed.emit())
	%ExitButton.pressed.connect(func(): exit_pressed.emit())


func show_results(stats: MG3RunStats) -> void:
	_time_label.text = "You lasted  %s" % MG3RunStats.format_time(stats.time)
	_set_row("Kills", str(stats.kills), stats.kill_points)
	_set_row("Time", MG3RunStats.format_time(stats.time), stats.time_points())
	_set_row("Upgrades", str(stats.upgrades), stats.upgrade_points())
	_set_row("Health", str(stats.max_hp), stats.max_hp_points())
	_set_row("Bosses", str(stats.bosses_killed), stats.boss_points())
	_total_label.text = "TOTAL SCORE   %s" % MG3RunStats.format_int(stats.total_points())
	visible = true
	%RetryButton.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG3RunStats.format_int(points)
