class_name MG3Enemy
extends Node2D
## Placeholder enemy (see Enemy.tscn): a numbered square that walks at the player.
## The Body node (square + nose) rotates to face the player; the number stays upright.
## Shooters get a red outline for a moment before firing so hits feel fair.
## Visuals come from a tier dictionary (see tier_defs in minigame_3.gd). Keep the Enemies container at (0,0).

signal shot(pos: Vector2, dir: Vector2, speed: float)
signal died(enemy: MG3Enemy)

const SHOOT_RANGE := 700.0
const TELEGRAPH_TIME := 0.4
const TURN_SMOOTHING := 10.0
const OUTLINE_NORMAL := Color(0.05, 0.05, 0.08)
const OUTLINE_TELEGRAPH := Color(1.0, 0.15, 0.15)

var game                          # minigame_3.gd (spatial grid lookups)
var target: MG3Player
var data: Dictionary

var size := 24.0
var hp := 1.0
var max_hp := 1.0
var speed := 80.0
var is_boss := false
var shooter := false
var knock := Vector2.ZERO
var dead := false

var _shoot_cd := 0.0
var _boss_shots := 0
var _flash := 0.0
var _telegraph := false

@onready var _body: Node2D = $Body
@onready var _outline: ColorRect = $Body/Outline
@onready var _fill: ColorRect = $Body/Outline/Fill
@onready var _nose: Polygon2D = $Body/Nose
@onready var _label: Label = $NumberLabel


## Call BEFORE add_child.
func setup(p_game, p_target: MG3Player, p_data: Dictionary, hp_mult: float, speed_mult: float) -> void:
	game = p_game
	target = p_target
	data = p_data
	size = float(data["size"])
	max_hp = float(data["hp"]) * hp_mult
	hp = max_hp
	speed = float(data["spd"]) * speed_mult
	is_boss = bool(data.get("boss", false))
	shooter = is_boss or randf() < float(data.get("shoot", 0.0))
	_shoot_cd = randf_range(1.0, maxf(1.0, _shoot_interval()))


func _ready() -> void:
	z_index = 2 if is_boss else 0
	var h := size * 0.5
	_outline.size = Vector2(size, size)
	_outline.position = Vector2(-h, -h)
	# Small "beak" on the front edge so the facing direction is readable.
	_nose.polygon = PackedVector2Array([Vector2(h, -h * 0.35), Vector2(h + h * 0.4, 0.0), Vector2(h, h * 0.35)])
	_label.size = Vector2(size, size)
	_label.position = Vector2(-h, -h)
	_label.text = str(data["label"])
	_label.add_theme_font_size_override("font_size", int(size * 0.6))
	if is_boss:
		_label.add_theme_color_override("font_color", Color.WHITE)
	if target != null:
		_body.rotation = (target.global_position - position).angle()
	_update_colors()


func _process(delta: float) -> void:
	if dead or target == null or not is_instance_valid(target):
		return

	var to_player: Vector2 = target.global_position - position
	var dist := to_player.length()
	var dir := Vector2.ZERO
	if dist > 0.001:
		dir = to_player / dist
		_body.rotation = lerp_angle(_body.rotation, to_player.angle(), 1.0 - exp(-TURN_SMOOTHING * delta))

	knock = knock.move_toward(Vector2.ZERO, 1400.0 * delta)
	# Non-boss enemies follow the global speed multiplier (reset + slow-down on boss spawn).
	var speed_mult := 1.0 if is_boss else float(game.enemy_speed_mult)
	position += (dir * speed * speed_mult + knock) * delta
	_separate(delta)

	if dist < size * 0.5 + MG3Player.RADIUS * 0.8:
		target.take_hit()

	_update_shooting(delta, dist)

	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 8.0)
		_update_colors()


func _update_colors() -> void:
	var base: Color = data["color"]
	_fill.color = base.lerp(Color.WHITE, _flash)
	var edge := OUTLINE_TELEGRAPH if _telegraph else OUTLINE_NORMAL
	_outline.color = edge
	_nose.color = edge


## Soft push so enemies don't stack into a single square.
func _separate(delta: float) -> void:
	var push := Vector2.ZERO
	for o in game.get_nearby_enemies(position):
		if not is_instance_valid(o):
			continue
		var other: MG3Enemy = o
		if other == self or other.dead:
			continue
		var off: Vector2 = position - other.position
		var min_d := (size + other.size) * 0.5 * 0.85
		var d2 := off.length_squared()
		if d2 < min_d * min_d:
			if d2 < 0.0001:
				off = Vector2(randf() - 0.5, randf() - 0.5)
				d2 = off.length_squared()
			var d := sqrt(d2)
			push += off / d * (min_d - d)
	if is_boss:
		push *= 0.1
	position += push * minf(1.0, 8.0 * delta) * 0.5


func _update_shooting(delta: float, dist: float) -> void:
	if not shooter or dist > SHOOT_RANGE:
		return
	_shoot_cd -= delta
	var tele := _shoot_cd < TELEGRAPH_TIME
	if tele != _telegraph:
		_telegraph = tele
		_update_colors()
	if _shoot_cd <= 0.0:
		_fire()
		_shoot_cd = _shoot_interval() * randf_range(0.8, 1.3)


func _fire() -> void:
	var aim := (target.global_position - position).angle()
	if is_boss:
		_boss_attack(aim)
	else:
		shot.emit(position, Vector2.from_angle(aim), _bullet_speed())


## Boss alternates between an aimed 5-shot fan and a 16-bullet ring.
func _boss_attack(aim: float) -> void:
	_boss_shots += 1
	if _boss_shots % 2 == 1:
		for i in range(-2, 3):
			shot.emit(position, Vector2.from_angle(aim + float(i) * 0.22), _bullet_speed())
	else:
		var start := randf() * TAU
		for i in 16:
			shot.emit(position, Vector2.from_angle(start + TAU * float(i) / 16.0), _bullet_speed() * 0.8)


func _shoot_interval() -> float:
	return float(data.get("interval", 3.0))


func _bullet_speed() -> float:
	return float(data.get("bspeed", 250.0))


func take_damage(amount: float) -> void:
	if dead:
		return
	hp -= amount
	_flash = 1.0
	_update_colors()
	if hp <= 0.0:
		dead = true
		died.emit(self)
		queue_free()