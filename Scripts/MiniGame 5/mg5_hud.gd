class_name MG5Hud
extends Control
## In-game HUD (Hud.tscn). The minigame pushes values in; this just displays them.
## Includes the body-damage doll (head / core / arms), boss bar, combo, banner and the
## lane warnings that flash while a boss attack winds up.

@onready var _doll: Array[ColorRect] = [%DollHead, %DollCore, %DollArmL, %DollArmR]
@onready var _dodge_bar: ProgressBar = %DodgeBar
@onready var _block_bar: ProgressBar = %BlockBar
@onready var _boss_bar: ProgressBar = %BossBar
@onready var _boss_name: Label = %BossName
@onready var _combo: Label = %ComboLabel
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSub
@onready var _warn: Array[ColorRect] = [%WarnLeft, %WarnCenter, %WarnRight]
@onready var _warn_text: Label = %WarnText

var _banner_tween: Tween
var _warn_lane := -1
var _warn_color := Color(1, 0.15, 0.15)
var _warn_t := 0.0


func _ready() -> void:
	clear_warning()


## part: 0 HEAD, 1 CORE, 2 ARM_L, 3 ARM_R
func set_part(part: int, hp: float, max_hp: float) -> void:
	var frac := hp / max_hp
	if hp <= 0.0:
		_doll[part].color = Color(0.12, 0.12, 0.14)
	else:
		_doll[part].color = Color(0.95, 0.2, 0.2).lerp(Color(0.3, 0.9, 0.4), clampf(frac * 1.2, 0.0, 1.0))


func set_dodge(frac: float) -> void:
	_dodge_bar.value = frac * 100.0


## Guard meter. Brighter while the block is up.
func set_block(frac: float, active: bool) -> void:
	_block_bar.value = frac * 100.0
	_block_bar.modulate = Color(1.4, 1.3, 0.8) if active else Color(1, 1, 1)


func set_boss(boss_name: String, hp: float, max_hp: float) -> void:
	_boss_bar.visible = true
	_boss_name.visible = true
	_boss_name.text = boss_name
	_boss_bar.max_value = max_hp
	_boss_bar.value = hp


func hide_boss() -> void:
	_boss_bar.visible = false
	_boss_name.visible = false


func set_combo(count: int, mult: float) -> void:
	if count < 2:
		_combo.visible = false
		return
	_combo.visible = true
	_combo.text = "x%d COMBO\n+%d%% dmg" % [count, int(round((mult - 1.0) * 100.0))]


## kind: 0 normal (red), 1 unblockable (purple: dodge!), 2 undodgeable (orange: guard!)
func show_warning(lane: int, kind: int, _duration: float) -> void:
	_warn_lane = lane
	match kind:
		1:
			_warn_color = Color(0.7, 0.25, 1.0)
			_warn_text.text = "DODGE!"
		2:
			_warn_color = Color(1.0, 0.6, 0.1)
			_warn_text.text = "BLOCK!  (D + J)"
		_:
			_warn_color = Color(1.0, 0.15, 0.15)
			_warn_text.text = "DODGE or BLOCK"
	for i in 3:
		_warn[i].visible = i == lane
	_warn_text.visible = true


func clear_warning() -> void:
	_warn_lane = -1
	for w in _warn:
		w.visible = false
	_warn_text.visible = false


func _process(delta: float) -> void:
	if _warn_lane >= 0:
		_warn_t += delta
		var a := 0.20 + 0.14 * sin(_warn_t * 18.0)
		_warn[_warn_lane].color = Color(_warn_color.r, _warn_color.g, _warn_color.b, a)
		_warn_text.add_theme_color_override("font_color", _warn_color)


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
