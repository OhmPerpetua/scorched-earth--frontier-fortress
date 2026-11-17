class_name MG4Hud
extends Control
## In-game HUD (Hud.tscn). The minigame pushes values in; this just displays them.

@onready var _hearts: MG4HeartsUI = %HeartsBox
@onready var _score_label: Label = %ScoreLabel
@onready var _stage_label: Label = %StageLabel
@onready var _boss_bar: ProgressBar = %BossBar
@onready var _boss_name: Label = %BossName
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSub

var _banner_tween: Tween


func set_health(hp: int, max_hp: int) -> void:
	_hearts.set_health(hp, max_hp)


func set_score(points: int) -> void:
	_score_label.text = "Score  %s" % MG4RunStats.format_int(points)


func set_stage_text(text: String) -> void:
	_stage_label.text = text


func set_boss(boss_name: String, phase_name: String, hp: float, max_hp: float) -> void:
	_boss_bar.visible = true
	_boss_name.visible = true
	_boss_name.text = boss_name if phase_name == "" else "%s  -  %s" % [boss_name, phase_name]
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp


func hide_boss() -> void:
	_boss_bar.visible = false
	_boss_name.visible = false


## Big centre text that fades out after `duration` seconds.
func show_banner(title: String, sub: String = "", duration: float = 2.5) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner.visible = true
	_banner.modulate.a = 1.0
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_interval(maxf(duration - 0.6, 0.1))
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.6)
	_banner_tween.tween_callback(func(): _banner.visible = false)
