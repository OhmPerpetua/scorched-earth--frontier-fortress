class_name MonsterTarget
extends Node2D
## A monster walking toward the player (MonsterTarget / MonsterRunner / MonsterBrute scenes).
## The minigame moves and scales it for the perspective effect; this script animates the walk
## (two colour frames + a hop), takes blast damage, and dies or escapes.
##
## Look (same as the MG3 enemies): a dark outlined square, Outline (ColorRect) > Fill (ColorRect).
## Size comes from half_size, the outline from outline_width, the colours from the exports below,
## so the numbers in the scene's ColorRects are only an editor preview.
## On death the monster just disappears; the minigame spawns the MG1Shatter effect in its place.

signal escaped(target)
signal killed(target)

@export var max_hp := 1
@export var points := 10
@export var half_size := 34.0          ## hit radius at scale 1.0 (px), also the square's half-width
@export var speed_mult := 1.0          ## multiplies the perspective speed
@export var walk_interval := 0.3       ## seconds per walk frame
@export var bob_height := 6.0
@export_group("Look")
@export var fallback_color := Color(0.85, 0.2, 0.2)   ## square fill colour
@export var outline_color := Color(0.05, 0.05, 0.08)
@export var outline_width := 4.0       ## px at scale 1.0

var direction := Vector2.DOWN
var speed := 120.0
var alive := true
var hp := 1

var _t := 0.0
var _frame := 0
var _frame_timer := 0.0
var _flash := 0.0

@onready var _outline: ColorRect = $Outline
@onready var _fill: ColorRect = $Outline/Fill


func _ready() -> void:
	hp = max_hp
	_outline.size = Vector2(half_size, half_size) * 2.0
	_outline.position = Vector2(-half_size, -half_size)
	_outline.pivot_offset = _outline.size * 0.5
	_outline.color = outline_color
	# The fill follows the outline's size; the inset is what shows as the outline.
	_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fill.offset_left = outline_width
	_fill.offset_top = outline_width
	_fill.offset_right = -outline_width
	_fill.offset_bottom = -outline_width
	_update_colors()
	_t = randf() * 3.0
	_frame_timer = randf() * walk_interval


func _process(delta: float) -> void:
	if not alive:
		return
	position += direction * speed * delta
	_t += delta

	var stepped := false
	_frame_timer += delta
	if _frame_timer >= walk_interval:
		_frame_timer -= walk_interval
		_frame = 1 - _frame
		stepped = true

	# Hop with every step, squash a little on landing.
	var phase := (_frame_timer / walk_interval)
	var hop := sin(phase * PI)
	_outline.position.y = -half_size - hop * bob_height
	_outline.scale = Vector2(1.0 + (1.0 - hop) * 0.04, 1.0 - (1.0 - hop) * 0.05)

	# Only touch the colours when something changed (walk frame or hit flash).
	var was_flashing := _flash > 0.0
	_flash = maxf(0.0, _flash - delta * 7.0)
	if stepped or was_flashing:
		_update_colors()


## Fill colour like MG3: walk frames brighten it a little, damage scorches it, hits flash it white.
## The outline stays dark the whole time.
func _update_colors() -> void:
	var hurt := 1.0 - float(hp) / float(max_hp)
	var base := fallback_color.lightened(0.18) if _frame == 1 else fallback_color
	base = base.lerp(Color(0.2, 0.08, 0.05), hurt * 0.55)
	_fill.color = base.lerp(Color.WHITE, _flash)


## Returns true if this hit killed it.
func take_damage(amount: int) -> bool:
	if not alive:
		return false
	hp -= amount
	_flash = 1.0
	_update_colors()
	if hp <= 0:
		_die()
		return true
	return false


func _die() -> void:
	alive = false
	killed.emit(self)
	visible = false          # the minigame spawns MG1Shatter where it stood
	queue_free()


## Reached the player's side of the field.
func escape() -> void:
	if not alive:
		return
	alive = false
	escaped.emit(self)
	queue_free()
