class_name MG5GameOver
extends Control
## End-of-run screen (GameOver.tscn), used for both outcomes:
##  - show_results(): "SYSTEM FAILURE" with Retry
##  - show_victory(): "GAUNTLET CLEARED!" with Continue (fights the bosses again, tougher)

signal retry_pressed
signal continue_pressed
signal menu_pressed
signal exit_pressed

var _victory := false

@onready var _title: Label = %Title
@onready var _sub: Label = %SubLabel
@onready var _total: Label = %TotalLabel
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


func show_results(stats: MG5RunStats, round_number: int, reason: String) -> void:
	_fill(stats, false, "%s  -  fell in round %d" % [reason, round_number])


func show_victory(stats: MG5RunStats) -> void:
	_fill(stats, true, "Every boss defeated in  %s" % MG5RunStats.format_time(stats.time))


func _fill(stats: MG5RunStats, victory: bool, sub: String) -> void:
	_victory = victory
	if victory:
		_title.text = "GAUNTLET CLEARED!"
		_title.add_theme_color_override("font_color", Color(1.0, 0.9, 0.45))
		_primary.text = "Continue"
	else:
		_title.text = "SYSTEM FAILURE"
		_title.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35))
		_primary.text = "Retry"
	_sub.text = sub
	_set_row("Bosses", str(stats.bosses_defeated), stats.boss_points())
	_set_row("Damage", MG5RunStats.format_int(int(stats.damage_dealt)), stats.damage_points())
	_set_row("Combo", "x%d" % stats.best_combo, stats.combo_points())
	_set_row("Dodges", "%d (%d perfect)" % [stats.dodges + stats.perfects, stats.perfects], stats.dodge_points())
	_set_row("Condition", "%d%%" % int(stats.condition * 100.0), stats.condition_points())
	_total.text = "TOTAL SCORE   %s" % MG5RunStats.format_int(stats.total_points())
	visible = true
	_primary.grab_focus()


func _set_row(row: String, amount: String, points: int) -> void:
	get_node("%" + row + "Amount").text = amount
	get_node("%" + row + "Points").text = MG5RunStats.format_int(points)
