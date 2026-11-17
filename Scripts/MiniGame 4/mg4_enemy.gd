class_name MG4Enemy
extends Node2D
## Base enemy (see Scenes/MiniGame 4/Enemies). Moves along the Path2D of the wave that
## spawned it (or straight, for minions), and shoots through its Emitter children.

signal died(enemy: MG4Enemy)
signal left(enemy: MG4Enemy)

@export var hp := 3.0
@export var hit_radius := 16.0
@export var points := 100
@export var is_minion := false
@export var contact_damage := true
@export_enum("Path", "Straight") var move_mode := 0
@export var speed := 160.0                       ## px/s (a wave's own speed overrides this)
@export_group("Straight mode")
@export var straight_direction_degrees := 90.0   ## 90 = down
@export var sway_amplitude := 0.0
@export var sway_frequency := 0.5
@export_group("")
@export var max_lifetime := 90.0

var game                                          # minigame_4.gd
var player: MG4Player
var max_hp := 0.0
var dead := false
var silent := false                               # true = killed without score (cleanup)
var is_boss := false
var invulnerable := false

var _curve: Curve2D
var _xform := Transform2D.IDENTITY
var _mirror := false
var _x_offset := 0.0
var _hold := 0.0
var _dist := 0.0
var _path_len := 0.0
var _path_ended := false
var _exit_dir := Vector2.DOWN
var _base := Vector2.ZERO
var _t := 0.0
var _entered := false
var _flash := 0.0

@onready var _body: Sprite2D = $Body


## Call BEFORE add_child.
func setup(p_game, p_player: MG4Player, hp_mult: float) -> void:
	game = p_game
	player = p_player
	hp *= hp_mult
	max_hp = hp


## Called by MG4Wave before add_child. Switches the enemy to path movement.
func setup_path(curve: Curve2D, xform: Transform2D, path_speed: float, mirror: bool, x_offset: float, hold: float) -> void:
	_curve = curve
	_xform = xform
	_mirror = mirror
	_x_offset = x_offset
	_hold = hold
	if path_speed > 0.0:
		speed = path_speed
	if curve != null and curve.point_count >= 2:
		move_mode = 0
		_path_len = curve.get_baked_length()
	else:
		move_mode = 1


func _ready() -> void:
	if max_hp <= 0.0:
		max_hp = hp
	if move_mode == 0 and _curve != null and _path_len > 0.0:
		position = _path_pos(0.0)
	_base = position


func _path_pos(d: float) -> Vector2:
	var p := _xform * _curve.sample_baked(d, true)
	if _mirror:
		p.x = game.playfield.size.x - p.x
	p.x += _x_offset
	return p


func _process(delta: float) -> void:
	if dead:
		return
	_t += delta
	_move(delta)
	_check_bounds()
	_check_contact()
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 8.0)
		_body.modulate = Color(1, 1, 1).lerp(Color(2.2, 2.2, 2.2), _flash)


## Overridden by bosses.
func _move(delta: float) -> void:
	if move_mode == 0 and _curve != null and _path_len > 0.0:
		_move_path(delta)
	else:
		_move_straight(delta)


func _move_path(delta: float) -> void:
	if not _path_ended:
		_dist += speed * delta
		if _dist >= _path_len:
			_dist = _path_len
			_path_ended = true
			var dir := _path_pos(_path_len) - _path_pos(maxf(_path_len - 4.0, 0.0))
			_exit_dir = dir.normalized() if dir.length() > 0.001 else Vector2.DOWN
		position = _path_pos(_dist)
	elif _hold > 0.0:
		_hold -= delta
	else:
		position += _exit_dir * speed * delta


func _move_straight(delta: float) -> void:
	var dir := Vector2.from_angle(deg_to_rad(straight_direction_degrees))
	_base += dir * speed * delta
	var perp := Vector2(-dir.y, dir.x)
	position = _base + perp * sin(_t * TAU * sway_frequency) * sway_amplitude


## Overridden by bosses (they never leave).
func _check_bounds() -> void:
	var inside: bool = game.playfield.grow(120.0).has_point(position)
	if inside:
		_entered = true
	if (not inside and (_entered or _t > 8.0)) or _t > max_lifetime:
		dead = true
		left.emit(self)
		queue_free()


func _check_contact() -> void:
	if contact_damage and player.alive and position.distance_to(player.position) < hit_radius + player.hit_radius + 2.0:
		player.take_hit()


func take_damage(amount: float) -> void:
	if dead or invulnerable:
		return
	if not game.playfield.grow(8.0).has_point(position):
		return   # can't be hurt while off-screen
	hp -= amount
	_flash = 1.0
	if hp <= 0.0:
		die()


func kill_silently() -> void:
	silent = true
	die()


func die() -> void:
	if dead:
		return
	dead = true
	died.emit(self)
	queue_free()
