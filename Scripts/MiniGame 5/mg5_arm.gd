class_name MG5Arm
extends Node2D
## One of the mech's arms, seen from the cockpit. A punch sends the fist to a zone of the
## boss's face, shrinking it to fake depth. Pressing D + J together raises BOTH arms into a
## block pose (see MG5Player); idle arms do not guard.
## Damaged arms punch slower and weaker; a destroyed arm hangs limp and does nothing.

signal punch_landed(zone: int, power: float, arm_side: int)

enum PunchState { REST, WINDUP, STRIKE, HOLD, RETURN }

@export_enum("Left", "Right") var side := 0
@export var rest_position := Vector2(470, 540)
@export var shoulder := Vector2(250, 830)            ## where the forearm attaches (off-screen below)
@export var rest_scale := 1.0
@export var strike_scale := 0.5                      ## fist size at the target (distance)
@export var arm_width := 150.0

@export_group("Block pose")
@export var block_position := Vector2(565, 455)      ## where this fist goes when blocking
@export var block_scale := 1.12

@export_group("Punches  (zones: TOP, RIGHT, BOTTOM, LEFT)")
@export var zone_damage := PackedFloat32Array([5.0, 8.0, 7.0, 8.0])
@export var zone_slowness := PackedFloat32Array([1.0, 1.3, 1.15, 1.3])   ## >1 = slower punch

@export_group("Timing")
@export var windup_time := 0.07
@export var strike_time := 0.11
@export var hold_time := 0.06
@export var return_time := 0.22

var target_func := Callable()      # (zone: int) -> Vector2 global point, or Vector2.INF when nothing can be hit
var alive := true
var state: PunchState = PunchState.REST
var blocking := false

var _zone := 0
var _t := 0.0
var _time := 0.0
var _flash := 0.0
var _stun_t := 0.0
var _condition := 1.0
var _fist_pos := Vector2.ZERO
var _fist_scale := 1.0
var _windup_dur := 0.07
var _strike_dur := 0.11
var _hold_dur := 0.06
var _return_dur := 0.22
var _from := Vector2.ZERO
var _from_scale := 1.0
var _strike_from := Vector2.ZERO
var _strike_from_scale := 1.0
var _target := Vector2.ZERO
var _ret_from := Vector2.ZERO
var _ret_from_scale := 1.0

@onready var _fist: Sprite2D = $Fist
@onready var _forearm: Line2D = $Forearm
@onready var _edge: Line2D = $ForearmEdge


func _ready() -> void:
	_fist.flip_h = side == 1
	reset()


func reset() -> void:
	alive = true
	state = PunchState.REST
	blocking = false
	_stun_t = 0.0
	_condition = 1.0
	_flash = 0.0
	_fist_pos = rest_position
	_fist_scale = rest_scale
	_update_visuals()


func set_condition(frac: float) -> void:
	_condition = frac


func set_destroyed(destroyed: bool) -> void:
	alive = not destroyed
	if destroyed:
		state = PunchState.REST
		blocking = false


func flash() -> void:
	_flash = 1.0


func is_guarding() -> bool:
	return alive and blocking


## Raise / lower the arm into the block pose. Raising cancels any punch in progress.
func set_blocking(on: bool) -> void:
	blocking = on and alive and _stun_t <= 0.0
	if blocking:
		state = PunchState.REST


## Abort a punch that hasn't landed yet (used when a block starts).
func cancel_punch() -> void:
	if state == PunchState.WINDUP or state == PunchState.STRIKE or state == PunchState.HOLD:
		state = PunchState.REST    # REST eases the fist back to the rest / block pose


## Guard break: the arm sags and can't punch or block for a moment.
func stun(seconds: float) -> void:
	_stun_t = seconds
	blocking = false
	state = PunchState.REST


func _speed_mult() -> float:
	if _condition >= 0.5:
		return 1.0
	return 0.85 if _condition >= 0.25 else 0.65


func _power_mult() -> float:
	if _condition >= 0.5:
		return 1.0
	return 0.85 if _condition >= 0.25 else 0.6


func _rest_pos() -> Vector2:
	if not alive:
		return rest_position + Vector2(-40.0 if side == 0 else 40.0, 200.0)   # hangs limp
	if blocking:
		return block_position + Vector2(sin(_time * 3.0 + float(side)) * 3.0, cos(_time * 3.4) * 3.0)
	var p := rest_position + Vector2(sin(_time * 1.7 + float(side) * 2.0) * 6.0, cos(_time * 2.3 + float(side)) * 5.0)
	if _stun_t > 0.0:
		p += Vector2(0.0, 70.0)                                                  # sagging after a guard break
	return p


## Returns true if the punch started.
func try_punch(zone: int) -> bool:
	if not alive or blocking or _stun_t > 0.0:
		return false
	var can := state == PunchState.REST or (state == PunchState.RETURN and _t > _return_dur * 0.45)
	if not can:
		return false
	_zone = zone
	var slow := zone_slowness[zone] / _speed_mult()
	_windup_dur = windup_time * slow
	_strike_dur = strike_time * slow
	_hold_dur = hold_time
	_return_dur = return_time * slow
	_from = _fist_pos
	_from_scale = _fist_scale
	state = PunchState.WINDUP
	_t = 0.0
	return true


func _current_target() -> Vector2:
	if target_func.is_valid():
		var g: Vector2 = target_func.call(_zone)
		if g.is_finite():
			return to_local(g)
	return Vector2(640.0, 400.0)   # swinging at air


func _control_point(a: Vector2, b: Vector2) -> Vector2:
	var mid := (a + b) * 0.5
	var outward := -1.0 if side == 0 else 1.0
	match _zone:
		0: return mid + Vector2(0.0, 40.0)                       # jab: nearly straight
		2: return mid + Vector2(outward * 60.0, 70.0)            # body blow: slight arc
		_: return mid + Vector2(outward * 280.0, 30.0)           # hooks: wide swing


func _bezier(a: Vector2, c: Vector2, b: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return a * (u * u) + c * (2.0 * u * t) + b * (t * t)


func _process(delta: float) -> void:
	_time += delta
	_flash = maxf(0.0, _flash - delta * 5.0)
	_stun_t = maxf(0.0, _stun_t - delta)
	var tilt := 0.0

	match state:
		PunchState.REST:
			_fist_pos = _fist_pos.lerp(_rest_pos(), 1.0 - exp(-14.0 * delta))
			_fist_scale = lerpf(_fist_scale, block_scale if blocking else rest_scale, 1.0 - exp(-14.0 * delta))
			if blocking:
				tilt = 0.35 if side == 0 else -0.35        # fists angle inward
		PunchState.WINDUP:
			_t += delta
			var k := clampf(_t / _windup_dur, 0.0, 1.0)
			var back := _from + Vector2(20.0 if side == 0 else -20.0, 36.0)
			_fist_pos = _from.lerp(back, 1.0 - pow(1.0 - k, 3.0))
			_fist_scale = lerpf(_from_scale, rest_scale * 1.08, k)
			if k >= 1.0:
				state = PunchState.STRIKE
				_t = 0.0
				_strike_from = _fist_pos
				_strike_from_scale = _fist_scale
				_target = _current_target()
		PunchState.STRIKE:
			_t += delta
			_target = _current_target()
			var k2 := clampf(_t / _strike_dur, 0.0, 1.0)
			var e := k2 * k2                                       # accelerates into the hit
			_fist_pos = _bezier(_strike_from, _control_point(_strike_from, _target), _target, e)
			_fist_scale = lerpf(_strike_from_scale, strike_scale, e)
			tilt = clampf((_target.x - _strike_from.x) * 0.0012, -0.5, 0.5) * k2
			if k2 >= 1.0:
				state = PunchState.HOLD
				_t = 0.0
				punch_landed.emit(_zone, zone_damage[_zone] * _power_mult(), side)
		PunchState.HOLD:
			_t += delta
			tilt = clampf((_target.x - _strike_from.x) * 0.0012, -0.5, 0.5)
			if _t >= _hold_dur:
				state = PunchState.RETURN
				_t = 0.0
				_ret_from = _fist_pos
				_ret_from_scale = _fist_scale
		PunchState.RETURN:
			_t += delta
			var k3 := clampf(_t / _return_dur, 0.0, 1.0)
			var e3 := 1.0 - pow(1.0 - k3, 3.0)
			_fist_pos = _ret_from.lerp(_rest_pos(), e3)
			_fist_scale = lerpf(_ret_from_scale, rest_scale, e3)
			if k3 >= 1.0:
				state = PunchState.REST

	_fist.rotation = lerp_angle(_fist.rotation, tilt, 1.0 - exp(-20.0 * delta))
	_update_visuals()


func _update_visuals() -> void:
	_fist.position = _fist_pos
	_fist.scale = Vector2.ONE * _fist_scale
	_edge.points = PackedVector2Array([shoulder, _fist_pos])
	_edge.width = arm_width * _fist_scale + 14.0
	_forearm.points = PackedVector2Array([shoulder, _fist_pos])
	_forearm.width = arm_width * _fist_scale
	var tint := Color(1, 1, 1).lerp(Color(2.5, 0.8, 0.8), _flash)
	if not alive:
		tint = Color(0.45, 0.45, 0.5)
	_fist.modulate = tint
	_forearm.modulate = tint
	_edge.modulate = tint
