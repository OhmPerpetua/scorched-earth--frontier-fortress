class_name MG4Player
extends Node2D
## 4-legged GROUND mech planted on the grass; it SLIDES on jets.
## Each leg is an MG4Leg scene (rigid upper leg, lower leg, knee, foot + IK), so the knees
## bend outward. A spring tracks the velocity and drags the feet AGAINST the movement:
## the legs flex and trail behind when you slide, like they resist.
## Jets on the four knees point sideways and only fire when you strafe: a left-facing
## jet fires when you move right, a right-facing jet when you move left.

signal hit
signal died
signal health_changed(hp: int, max_hp: int)
signal fired(pos: Vector2, vel: Vector2, damage: float)

const START_HP := 3
const INVULN_TIME := 2.0

@export_group("Movement")
@export var max_speed := 340.0
@export var accel := 2400.0
@export var friction := 1500.0
@export var focus_speed_mult := 0.45   ## hold Shift to move slowly and show the hitbox
@export var hit_radius := 6.0

@export_group("Weapon")
@export var fire_rate := 14.0          ## volleys per second (every muzzle fires each volley)
@export var shot_speed := 1000.0
@export var shot_damage := 1.0
@export var shot_jitter := 0.02        ## radians

@export_group("Legs")
@export var spring_k := 150.0
@export var spring_damping := 16.0
@export var forward_drag := 0.0        ## constant backward drag of the feet (0 = none). Foot reach is set on each Leg.

var hp := START_HP
var max_hp := START_HP
var velocity := Vector2.ZERO
## Set by the on-screen joystick (length 0..1). Keyboard input is added on top.
var touch_input := Vector2.ZERO
var alive := true
var invuln := 0.0
var bounds := Rect2(0, 0, 576, 768)   # set by the minigame

var _fire_cd := 0.0
var _base := {}                    # editor values, captured once; every run starts from these
var _hitbox_base_scale := Vector2.ONE
var _invuln_time := INVULN_TIME    # INVULN_TIME with the Mech Bay recovery upgrade applied
var _drag := Vector2.ZERO
var _drag_vel := Vector2.ZERO
var _input_x := 0.0
var _thrust := 0.0
var _focusing := false

@onready var _legs: Array[MG4Leg] = [$LegNW, $LegNE, $LegSW, $LegSE]
@onready var _body: Sprite2D = $Body
@onready var _hitbox: Node2D = $Hitbox
@onready var _muzzles: Array[Marker2D] = [$MuzzleL, $MuzzleR]


func _ready() -> void:
	z_index = 3
	_base = {
		"max_speed": max_speed, "focus_speed_mult": focus_speed_mult, "hit_radius": hit_radius,
		"fire_rate": fire_rate, "shot_speed": shot_speed, "shot_damage": shot_damage,
	}
	_hitbox_base_scale = _hitbox.scale


## Called at the start of every run (after bounds is set).
func reset() -> void:
	_apply_mech_bay_upgrades()
	max_hp = START_HP + int(UpgradeManager.get_active_stat("mech4_hull", "start_health"))
	hp = max_hp
	velocity = Vector2.ZERO
	alive = true
	invuln = 0.0
	visible = true
	modulate = Color.WHITE
	position = Vector2(bounds.get_center().x, bounds.end.y - 40.0)
	_drag = Vector2.ZERO
	_drag_vel = Vector2.ZERO
	_thrust = 0.0
	_input_x = 0.0
	_fire_cd = 0.3
	health_changed.emit(hp, max_hp)


## Medium Mech Bay upgrades (UpgradeManager). Every run starts from the editor values in _base
## and applies the ACTIVE upgrade levels on top, so nothing stacks from run to run and a level
## that is switched off in the Mech Bay menu really is off.
func _apply_mech_bay_upgrades() -> void:
	max_speed = float(_base["max_speed"]) * (1.0 + UpgradeManager.get_active_stat("mech4_jets", "move_speed") / 100.0)
	focus_speed_mult = float(_base["focus_speed_mult"]) * (1.0 + UpgradeManager.get_active_stat("mech4_jets", "focus_speed") / 100.0)
	hit_radius = float(_base["hit_radius"]) * (1.0 + UpgradeManager.get_active_stat("mech4_evasion", "hitbox") / 100.0)
	fire_rate = float(_base["fire_rate"]) * (1.0 + UpgradeManager.get_active_stat("mech4_cannons", "fire_rate") / 100.0)
	shot_damage = float(_base["shot_damage"]) * (1.0 + UpgradeManager.get_active_stat("mech4_rounds", "damage") / 100.0)
	shot_speed = float(_base["shot_speed"]) * (1.0 + UpgradeManager.get_active_stat("mech4_rounds", "shot_speed") / 100.0)
	_invuln_time = INVULN_TIME * (1.0 + UpgradeManager.get_active_stat("mech4_evasion", "recovery") / 100.0)
	# The hitbox shown while focusing follows the real one
	_hitbox.scale = _hitbox_base_scale * (hit_radius / float(_base["hit_radius"]))


func _process(delta: float) -> void:
	if not alive:
		return
	_handle_movement(delta)
	_handle_shooting(delta)
	_animate(delta)
	_update_invuln(delta)


func _read_input() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_physical_key_pressed(KEY_A) or Input.is_physical_key_pressed(KEY_LEFT):
		v.x -= 1.0
	if Input.is_physical_key_pressed(KEY_D) or Input.is_physical_key_pressed(KEY_RIGHT):
		v.x += 1.0
	if Input.is_physical_key_pressed(KEY_W) or Input.is_physical_key_pressed(KEY_UP):
		v.y -= 1.0
	if Input.is_physical_key_pressed(KEY_S) or Input.is_physical_key_pressed(KEY_DOWN):
		v.y += 1.0
	return (v.normalized() + touch_input).limit_length(1.0)


func _handle_movement(delta: float) -> void:
	_focusing = Input.is_physical_key_pressed(KEY_SHIFT)
	var top_speed := max_speed * (focus_speed_mult if _focusing else 1.0)
	var input := _read_input()
	_input_x = input.x
	if input != Vector2.ZERO:
		velocity = velocity.move_toward(input * top_speed, accel * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, friction * delta)
	position += velocity * delta
	position = position.clamp(bounds.position, bounds.end)
	if position.x <= bounds.position.x or position.x >= bounds.end.x:
		velocity.x = 0.0
	if position.y <= bounds.position.y or position.y >= bounds.end.y:
		velocity.y = 0.0


func _handle_shooting(delta: float) -> void:
	_fire_cd -= delta
	if _fire_cd > 0.0:
		return
	_fire_cd = 1.0 / fire_rate
	for m in _muzzles:
		var a := -PI * 0.5 + randf_range(-shot_jitter, shot_jitter)
		fired.emit(m.global_position, Vector2.from_angle(a) * shot_speed, shot_damage)


# =================================================================== legs + jets
func _animate(delta: float) -> void:
	# Feet trail opposite to the motion (the legs "resist" when you slide).
	var target := Vector2(0.0, forward_drag) - velocity / max_speed
	_drag_vel += (spring_k * (target - _drag) - spring_damping * _drag_vel) * delta
	_drag += _drag_vel * delta
	_drag = _drag.limit_length(1.6)

	# Jets fire against the strafe direction (smoothed so the flames fade in and out).
	_thrust = lerpf(_thrust, _input_x, 1.0 - exp(-16.0 * delta))
	for leg in _legs:
		leg.pose(_drag, _thrust)

	_hitbox.visible = _focusing


# =================================================================== health
func _update_invuln(delta: float) -> void:
	if invuln > 0.0:
		invuln = maxf(0.0, invuln - delta)
		var blink := int(invuln * 16.0) % 2 == 0
		modulate = Color(1.0, 0.5, 0.5, 0.5) if blink else Color.WHITE
	else:
		modulate = Color.WHITE


## Returns true if the hit landed (false while invulnerable).
func take_hit() -> bool:
	if not alive or invuln > 0.0:
		return false
	hp -= 1
	invuln = _invuln_time
	health_changed.emit(hp, max_hp)
	hit.emit()
	if hp <= 0:
		alive = false
		died.emit()
	return true


func heal(amount: int) -> void:
	hp = mini(hp + amount, max_hp)
	health_changed.emit(hp, max_hp)
