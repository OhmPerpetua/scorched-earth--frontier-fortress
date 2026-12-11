class_name MG2Hud
extends Control
## In-game HUD (HUD.tscn): armor plates, shotgun shells, weapon slots, score, time and a red
## flash when you are hurt. The minigame calls bind(player) every time a new player spawns.

@export var armor_icon_scene: PackedScene
@export var shell_icon_scene: PackedScene

@onready var _armor_box: HBoxContainer = %ArmorBox
@onready var _shell_box: HBoxContainer = %ShellBox
@onready var _score: Label = %ScoreLabel
@onready var _time: Label = %TimeLabel
@onready var _slots: Array[Control] = [%SlotShotgun, %SlotKnife]
@onready var _hurt: ColorRect = %HurtFlash
@onready var _armor_panel: Control = %ArmorPanel
@onready var _ammo_panel: Control = %AmmoPanel
@onready var _banner: Control = %Banner
@onready var _banner_title: Label = %BannerTitle
@onready var _banner_sub: Label = %BannerSub

## How far the bottom panels move up to make room for the on-screen buttons.
const TOUCH_SHIFT := 230.0

var _touch_layout := false
var _last_health: int = -1
var _hurt_tween: Tween
var _banner_tween: Tween


func bind(player: Player) -> void:
	player.health_changed.connect(_on_health_changed)
	player.ammo_changed.connect(_on_ammo_changed)
	player.score_changed.connect(_on_score_changed)
	player.weapon_changed.connect(_on_weapon_changed)
	_last_health = -1
	_hurt.color.a = 0.0
	_on_health_changed(player.health, player.max_health)
	_on_ammo_changed(player.current_ammo, player.max_ammo)
	_on_score_changed(player.score)
	_on_weapon_changed(int(player.current_weapon))


## Moves the armor and ammo panels up so the touch buttons don't cover them.
func set_touch_layout(enabled: bool) -> void:
	if enabled == _touch_layout:
		return
	_touch_layout = enabled
	var shift := -TOUCH_SHIFT if enabled else TOUCH_SHIFT
	for panel in [_armor_panel, _ammo_panel]:
		panel.offset_top += shift
		panel.offset_bottom += shift


func set_time(seconds: float) -> void:
	_time.text = MG2RunStats.format_time(seconds)


func _on_score_changed(new_score: int) -> void:
	_score.text = "Score  %s" % MG2RunStats.format_int(new_score)


func _on_health_changed(current: int, max_health: int) -> void:
	_sync_icons(_armor_box, armor_icon_scene, max_health, current)
	if _last_health >= 0 and current < _last_health:
		_flash_hurt()
	_last_health = current


func _on_ammo_changed(current: int, max_ammo: int) -> void:
	_sync_icons(_shell_box, shell_icon_scene, max_ammo, current)


func _on_weapon_changed(weapon: int) -> void:
	for i in _slots.size():
		_slots[i].modulate = Color(1.4, 1.25, 0.8) if i == weapon else Color(0.55, 0.58, 0.65)


## Makes box hold exactly `total` icons, the first `filled` of them lit.
func _sync_icons(box: HBoxContainer, scene: PackedScene, total: int, filled: int) -> void:
	while box.get_child_count() < total:
		box.add_child(scene.instantiate())
	while box.get_child_count() > total:
		var extra := box.get_child(box.get_child_count() - 1)
		box.remove_child(extra)
		extra.queue_free()
	for i in box.get_child_count():
		(box.get_child(i) as MG2HudIcon).set_filled(i < filled)


func _flash_hurt() -> void:
	if _hurt_tween != null:
		_hurt_tween.kill()
	_hurt.color.a = 0.45
	_hurt_tween = create_tween()
	_hurt_tween.tween_property(_hurt, "color:a", 0.0, 0.5)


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
