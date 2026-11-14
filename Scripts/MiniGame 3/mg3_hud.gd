class_name MG3Hud
extends Control
## In-game HUD (Hud.tscn). The minigame pushes values in; this just displays them.

@onready var _hearts: MG3HeartsUI = %HeartsBox
@onready var _time_label: Label = %TimeLabel
@onready var _score_label: Label = %ScoreLabel
@onready var _kills_label: Label = %KillsLabel
@onready var _boss_bar: ProgressBar = %BossBar
@onready var _exp_bar: ProgressBar = %ExpBar
@onready var _level_label: Label = %LevelLabel


func set_health(hp: int, max_hp: int) -> void:
	_hearts.set_health(hp, max_hp)


func set_time(seconds: float) -> void:
	_time_label.text = MG3RunStats.format_time(seconds)


func set_score(points: int) -> void:
	_score_label.text = "Score  %s" % MG3RunStats.format_int(points)


func set_kills(kills: int) -> void:
	_kills_label.text = "Kills  %d" % kills


func set_xp(xp: int, needed: int, level: int) -> void:
	_exp_bar.max_value = needed
	_exp_bar.value = xp
	_level_label.text = "LV %d" % level


func set_boss(hp: float, max_hp: float) -> void:
	_boss_bar.visible = true
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp


func hide_boss() -> void:
	_boss_bar.visible = false
