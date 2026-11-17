class_name MG4Emitter
extends Node2D
## Bullet pattern generator. Add Emitter nodes under an enemy (or a boss phase),
## move them to where the bullets should come from, and tune the exports.
## The pattern is just maths: count / arc / layers / spin. A few recipes:
##   Aimed shot ........ bullet_count 1, aim_at_player on
##   Aimed fan ......... bullet_count 5, arc_degrees 40, aim_at_player on
##   Ring .............. bullet_count 12, arc_degrees 360
##   Spiral ............ ring (or 2-3 bullets over 360) + short interval + spin_degrees 15
##   Layered ring ...... layers 3 + layer_speed_step
## Angles use Godot's convention: 0 = right, 90 = DOWN, 180 = left, -90 = up.

@export_enum("Small orb", "Large orb", "Pellet") var bullet_type := 0
@export var bullet_speed := 200.0
@export var bullet_accel := 0.0                 ## px/s^2 along the bullet's direction (negative = slows down)

@export_group("Timing")
@export var start_delay := 1.0
@export var interval := 1.5                     ## seconds between volleys
@export var volleys_per_burst := 0              ## 0 = fire forever; otherwise pause after this many volleys
@export var burst_pause := 2.0

@export_group("Shape")
@export var bullet_count := 1                   ## bullets per layer per volley
@export var arc_degrees := 0.0                  ## fan width; 360 or more = full ring
@export var layers := 1                         ## concentric copies at different speeds
@export var layer_speed_step := 40.0
@export var aim_at_player := false
@export var angle_degrees := 90.0               ## base direction when not aiming (90 = down)
@export var spin_degrees := 0.0                 ## rotation added after every volley (spirals)
@export var spin_flip_every := 0                ## reverse the spin every N volleys (0 = never)
@export var jitter_degrees := 0.0               ## random angle error per bullet

@export_group("Behaviour")
@export var only_on_screen := true

var _enemy                                      # the enemy / boss that owns this emitter
var _timer := 0.0
var _volley := 0
var _angle_offset := 0.0
var _spin_dir := 1.0


func _ready() -> void:
	_enemy = owner
	reset()


func reset() -> void:
	_timer = start_delay
	_volley = 0
	_angle_offset = 0.0
	_spin_dir = 1.0


func _process(delta: float) -> void:
	if _enemy == null or _enemy.dead:
		return
	var game = _enemy.game
	if game == null or not game.player.alive:
		return
	if only_on_screen and not game.playfield.has_point(global_position):
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_fire_volley(game)
	_volley += 1
	if volleys_per_burst > 0 and _volley % volleys_per_burst == 0:
		_timer = burst_pause
	else:
		_timer = interval


func _fire_volley(game) -> void:
	var base := deg_to_rad(angle_degrees)
	if aim_at_player:
		base = (game.player.position - global_position).angle()
	base += deg_to_rad(_angle_offset)

	var n := maxi(bullet_count, 1)
	var arc := deg_to_rad(arc_degrees)
	for layer in layers:
		var spd := bullet_speed + layer_speed_step * float(layer)
		for i in n:
			var a := base
			if n > 1:
				if arc_degrees >= 359.9:
					a += TAU * float(i) / float(n)
				else:
					a += (float(i) / float(n - 1) - 0.5) * arc
			if jitter_degrees > 0.0:
				a += deg_to_rad(randf_range(-jitter_degrees, jitter_degrees))
			game.spawn_enemy_bullet(bullet_type, global_position, Vector2.from_angle(a) * spd, bullet_accel)

	_angle_offset += spin_degrees * _spin_dir
	if spin_flip_every > 0 and (_volley + 1) % spin_flip_every == 0:
		_spin_dir = -_spin_dir
