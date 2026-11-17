class_name MG4GameOver
extends Control
## End-of-run screen (GameOver.tscn), used for both outcomes:
##  - show_results(): "MECH DESTROYED" with Retry
##  - show_victory(): "VICTORY!" with Continue (loops the stages, harder)

signal retry_pressed
signal continue_pressed
signal menu_pressed
signal exit_pressed

var _victory := false

@onready var _title: Label = %Title
@onready var _time_label: Label = %TimeLabel
@onready var _total_label: Label = %TotalLabel
@onready var _primary: Button = %RetryButton


func _ready() -> void:
	_primary.pressed.connect(_on_primary_pressed)
	%MainMenuButton.pressed.connect(func(): menu_pressed.emit())
	%ExitButton.pressed.connect(func(): exit_pressed.emit())


func _on_primary_pressed() -> void:
	if _victory:
		continue_pressed.emit()
	else:
		retry_pressed.emit()


func show_results(stats: MG4RunStats, stage_number: int) -> void:
	_fill(stats, false, stage_number)


func show_victory(stats: MG4RunStats, stage_number: int) -> void:
	_fill(stats, true, stage_number)


func _fill(stats: MG4RunStats, victory: bool, stage_number: int) -> void:
	_victory = victory
	if victory:
		_title.text = "VICTORY!"
		_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
		_primary.text = "Continue"
		_time_label.text = "All stages cleared in  %s" % MG4RunStats.format_time(stats.time)
	else:
		_title.text = "MECH DESTROYED"
		_title.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
		_primary.text = "Retry"
		_time_label.text = "You reached Stage %d  -  %s" % [stage_number, MG4RunStats.format_time(stats.time)]
	_set_row("Kills", str(stats.kills), stats.kill_points)
	_set_row("Time", MG4RunStats.format_time(stats.time), stats.time_points())
	_set_row("Stages", str(stats.stages_cleared), stats.stage_points())
	_set_row("Bosses", str(stats.bosses_killed), stats.boss_points())
	_total_label.text = "TOTAL SCORE   %s" % MG4RunStats.format_int(stats.total_points())
	visible = true
	_primary.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG4RunStats.format_int(points)
