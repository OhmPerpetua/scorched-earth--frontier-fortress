class_name MG3GameOver
extends Control
## End-of-run screen (GameOver.tscn), used for both outcomes:
##  - show_results():  "MECH DESTROYED" with a Retry button
##  - show_victory():  "VICTORY!" with a Continue button (keeps playing, endless mode)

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


func show_results(stats: MG3RunStats) -> void:
	_fill(stats, false)


func show_victory(stats: MG3RunStats) -> void:
	_fill(stats, true)


func _fill(stats: MG3RunStats, victory: bool) -> void:
	_victory = victory
	if victory:
		_title.text = "YOU SURVIVED!"
		_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
		_primary.text = "Continue"
		_time_label.text = "Final boss defeated at  %s" % MG3RunStats.format_time(stats.time)
	else:
		_title.text = "MECH DESTROYED"
		_title.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
		_primary.text = "Retry"
		_time_label.text = "You lasted  %s" % MG3RunStats.format_time(stats.time)
	_set_row("Kills", str(stats.kills), stats.kill_points)
	_set_row("Time", MG3RunStats.format_time(stats.time), stats.time_points())
	_set_row("Upgrades", str(stats.upgrades), stats.upgrade_points())
	_set_row("Health", str(stats.max_hp), stats.max_hp_points())
	_set_row("Bosses", str(stats.bosses_killed), stats.boss_points())
	_total_label.text = "TOTAL SCORE   %s" % MG3RunStats.format_int(stats.total_points())
	visible = true
	_primary.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG3RunStats.format_int(points)