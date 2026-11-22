class_name MG1Hud
extends Control
## In-game HUD (Hud.tscn): score, escaped pips, threat level, per-barrel reload bars and banner.

@onready var _score: Label = %ScoreLabel
@onready var _pips: Array[Node] = %EscapeBox.get_children()
@onready var _threat: Label = %ThreatLabel
@onready var _bar_l: ProgressBar = %BarrelBarL
@onready var _bar_r: ProgressBar = %BarrelBarR
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSub

var _banner_tween: Tween


func set_score(points: int) -> void:
	_score.text = "Score  %s" % MG1RunStats.format_int(points)


## One pip per allowed escape; red = a monster got through.
func set_escaped(count: int, limit: int) -> void:
	for i in _pips.size():
		var pip := _pips[i] as ColorRect
		pip.visible = i < limit
		pip.color = Color(0.95, 0.25, 0.25) if i < count else Color(0.25, 0.3, 0.38)


func set_threat(mult: float) -> void:
	_threat.text = "THREAT  x%.1f" % mult


## Reload progress of each barrel; the one that fires next is brighter.
func set_barrels(next_barrel: int, charge_l: float, charge_r: float) -> void:
	_bar_l.value = charge_l * 100.0
	_bar_r.value = charge_r * 100.0
	_bar_l.modulate = Color(1.5, 1.4, 1.0) if next_barrel == 0 else Color(0.7, 0.7, 0.75)
	_bar_r.modulate = Color(1.5, 1.4, 1.0) if next_barrel == 1 else Color(0.7, 0.7, 0.75)


## Big centre text that fades out after `duration` seconds.
func show_banner(title: String, sub: String = "", duration: float = 2.0) -> void:
	_banner_title.text = title
	_banner_sub.text = sub
	_banner.visible = true
	_banner.modulate.a = 1.0
	if _banner_tween != null:
		_banner_tween.kill()
	_banner_tween = create_tween()
	_banner_tween.tween_interval(maxf(duration - 0.5, 0.1))
	_banner_tween.tween_property(_banner, "modulate:a", 0.0, 0.5)
	_banner_tween.tween_callback(func(): _banner.visible = false)
