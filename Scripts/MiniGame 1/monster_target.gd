class_name MonsterTarget
extends Node2D
## A monster walking toward the player (see MonsterTarget / MonsterRunner / MonsterBrute scenes).
## The minigame moves and scales it for the perspective effect; this script animates the walk
## (two frames + a hop), takes blast damage, and dies or escapes.

signal escaped(target)
signal killed(target)

@export var max_hp := 1
@export var points := 10
@export var half_size := 34.0          ## hit radius at scale 1.0 (px)
@export var speed_mult := 1.0          ## multiplies the perspective speed
@export var walk_interval := 0.3       ## seconds per walk frame
@export var bob_height := 6.0
@export var frame_a: Texture2D
@export var frame_b: Texture2D
## Used when frame_a / frame_b are not set (missing textures): the monster becomes a plain square.
@export var fallback_color := Color(0.85, 0.2, 0.2)

var direction := Vector2.DOWN
var speed := 120.0
var alive := true
var hp := 1

var _t := 0.0
var _frame := 0
var _frame_timer := 0.0
var _flash := 0.0
var _use_fallback := false
var _visual_y := 0.0                   # resting y of whichever visual is showing

@onready var _body: Sprite2D = $Body
@onready var _fallback: ColorRect = $Fallback
@onready var _visual: CanvasItem = _body


func _ready() -> void:
	hp = max_hp
	_use_fallback = frame_a == null or frame_b == null
	if _use_fallback:
		# No textures: show a square (sized from half_size) instead of the sprite.
		_body.visible = false
		_fallback.visible = true
		_fallback.size = Vector2(half_size, half_size) * 2.0
		_fallback.position = Vector2(-half_size, -half_size)
		_fallback.pivot_offset = _fallback.size * 0.5
		_fallback.color = fallback_color
		_visual = _fallback
		_visual_y = -half_size
	else:
		_body.texture = frame_a
	_t = randf() * 3.0
	_frame_timer = randf() * walk_interval


func _process(delta: float) -> void:
	if not alive:
		return
	position += direction * speed * delta
	_t += delta

	_frame_timer += delta
	if _frame_timer >= walk_interval:
		_frame_timer -= walk_interval
		_frame = 1 - _frame
		if _use_fallback:
			_fallback.color = fallback_color.lightened(0.18) if _frame == 1 else fallback_color   # walk "frames"
		else:
			_body.texture = frame_b if _frame == 1 else frame_a

	# Hop with every step, squash a little on landing.
	var phase := (_frame_timer / walk_interval)
	var hop := sin(phase * PI)
	_visual.position.y = _visual_y - hop * bob_height
	_visual.scale = Vector2(1.0 + (1.0 - hop) * 0.04, 1.0 - (1.0 - hop) * 0.05)

	_flash = maxf(0.0, _flash - delta * 7.0)
	var hurt := 1.0 - float(hp) / float(max_hp)                  # damaged brutes look scorched
	var base := Color(1, 1, 1).lerp(Color(1.0, 0.7, 0.6), hurt * 0.8)
	_visual.modulate = base.lerp(Color(2.5, 2.5, 2.5), _flash)


## Returns true if this hit killed it.
func take_damage(amount: int) -> bool:
	if not alive:
		return false
	hp -= amount
	_flash = 1.0
	if hp <= 0:
		_die()
		return true
	return false


func _die() -> void:
	alive = false
	killed.emit(self)
	var tween := create_tween()
	tween.tween_property(self, "scale", scale * 1.25, 0.06)
	tween.tween_property(self, "scale", Vector2.ZERO, 0.14).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	tween.parallel().tween_property(self, "modulate", Color(1, 1, 1, 0), 0.14)
	tween.tween_callback(queue_free)


## Reached the player's side of the field.
func escape() -> void:
	if not alive:
		return
	alive = false
	escaped.emit(self)
	queue_free()
