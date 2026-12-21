class_name MG5Arm
extends Node2D
## One of the mech's arms, seen from the cockpit. It is built like a human arm: THREE segments,
## upper arm -> forearm -> hand, joined at the shoulder, elbow and wrist.
##
## Every swing is a SLASH: the segments rotate through a set of poses (wound up -> mid-swing ->
## follow-through) and the knuckles cut an arc across the air. The forearm lags a little behind the
## upper arm and the hand lags behind the forearm, so the arm whips. A glowing streak (the Trail
## node) is left along the arc.
##
## There are no target points. The hit is the slash PATH: when the swing reaches full speed the arm
## emits `slashed` with the whole path of the knuckles, and whatever that path crosses is hit (the
## boss decides what that means, see MG5Boss.receive_slash).
##
## Each direction is a different technique. Seen from the arm itself (the LEFT arm as the example;
## the right arm is the mirror image):
##   swing outward (left)   = HOOK       bent arm, elbow flung out, a flat arc, wrist kept straight
##   swing across (right)   = BACKHAND   long straight arm, a wide high arc across the body, wrist snaps late
##   up                     = UPPERCUT   fist dips low, then drives up close to the body, elbow tucked
##   down                   = HAMMER     arm raised high, then chopped straight down, hand turns over
##
## Pressing D + J together raises BOTH arms into a block pose (see MG5Player); idle arms do not
## guard. Damaged arms swing slower and weaker; a destroyed arm hangs limp and does nothing.
##
## Scene nodes (see MG5Arm.tscn):  UpperEdge, ForeEdge, HandEdge, Upper, Fore, HandLine (Line2D, the plain
## flat-colour arm), UpperSprite, ForeSprite (Sprite2D, for custom upper arm / forearm art), Fist
## (Sprite2D, the hand art), Trail (Line2D, optional streak).
##
## CUSTOM ART: assign upper_arm_texture, forearm_texture and hand_texture. Draw each one for the LEFT
## arm, pointing UP (the shoulder / elbow / wrist end at the bottom); the right arm uses the same
## textures mirrored automatically. A segment with no texture is drawn as a plain flat-colour limb.

## The hit: `path` is where the knuckles go during the whole swing (global points), `power` the
## damage before the boss applies its own multipliers.
signal slashed(path: PackedVector2Array, power: float, arm_side: int, technique: int)

enum PunchState { REST, WINDUP, STRIKE, HOLD, RETURN }
enum Technique { HOOK, BACKHAND, UPPERCUT, HAMMER }

# Directions, the numbers MG5Player's key map uses.
const UP := 0
const RIGHT := 1
const DOWN := 2
const LEFT := 3

# Use this as a key's hand angle to keep the wrist STRAIGHT: the hand simply continues the forearm.
const STRAIGHT := 999.0

# Keyframes of each technique (indexed by Technique), authored for the LEFT arm, mirrored for the right:
# three poses, each [offset from the swing centre (x: + = outward, y), hand angle (radians, 0 = up,
# + = clockwise), bend (1 = a straight arm, lower = more bent), elbow side (+1 flung out, -1 tucked in)].
const KEYS := [
	[   # HOOK: from across the chest out to the side, elbow flared, the wrist kept straight
		[Vector2(-120.0, 60.0), STRAIGHT, 0.62, 1.0],
		[Vector2(140.0, 0.0), STRAIGHT, 0.70, 1.0],
		[Vector2(380.0, -10.0), STRAIGHT, 0.78, 1.0],
	],
	[   # BACKHAND: flung wide first, then a long high arc across the body, nearly straight
		[Vector2(475.0, 35.0), -0.55, 0.88, 1.0],
		[Vector2(100.0, -64.0), 0.35, 0.95, 1.0],
		[Vector2(-220.0, -50.0), 1.55, 0.95, 1.0],
	],
	[   # UPPERCUT: dips low, then explodes up along the body, elbow tucked
		[Vector2(80.0, 275.0), 0.0, 0.62, -1.0],
		[Vector2(60.0, 80.0), 0.10, 0.70, -1.0],
		[Vector2(10.0, -77.0), 0.35, 0.85, -1.0],
	],
	[   # HAMMER: arm raised high with the elbow out, then chopped down, the hand turning over
		[Vector2(110.0, -215.0), 0.15, 0.65, 1.0],
		[Vector2(80.0, -5.0), 1.55, 0.80, 1.0],
		[Vector2(55.0, 198.0), 2.95, 0.92, 1.0],
	],
]
const ACCEL := [1.8, 2.0, 1.5, 2.4]      # how late / hard each technique snaps (higher = later, harder)
const PATH_SAMPLES := 24                 # points in the slash path handed to the boss
const TRAIL_POINTS := 28

@export_enum("Left", "Right") var side := 0
@export var rest_position := Vector2(470, 540)       ## where the fist rests in the guard (screen space)
@export var shoulder := Vector2(250, 830)            ## where the arm attaches (off-screen below)
@export var rest_scale := 1.0
@export var strike_scale := 0.5                      ## fist size while it swings out in front (distance)
@export var arm_width := 150.0                       ## thickness of the upper arm at the shoulder

@export_group("Textures  (drawn for the LEFT arm, pointing up; mirrored for the right arm)")
@export var upper_arm_texture: Texture2D:
	set(value):
		upper_arm_texture = value
		if is_node_ready():
			_refresh_art()
@export var forearm_texture: Texture2D:
	set(value):
		forearm_texture = value
		if is_node_ready():
			_refresh_art()
@export var hand_texture: Texture2D:               ## the fist; leave empty to keep the texture set on Fist
	set(value):
		hand_texture = value
		if is_node_ready():
			_refresh_art()
@export var joint_overlap := 12.0                   ## px each textured segment extends past its joints, to hide gaps

@export_group("Block pose")
@export var block_position := Vector2(565, 455)      ## where this fist goes when blocking
@export var block_scale := 1.12

@export_group("Swings  (directions: UP, RIGHT, DOWN, LEFT)")
@export var zone_damage := PackedFloat32Array([5.0, 8.0, 7.0, 8.0])
@export var zone_slowness := PackedFloat32Array([1.0, 1.3, 1.15, 1.3])   ## >1 = slower swing

@export_group("Timing")
@export var windup_time := 0.07
@export var strike_time := 0.11
@export var hold_time := 0.06
@export var return_time := 0.22

@export_group("Arm segments")
@export var upper_length := 350.0          ## shoulder -> elbow
@export var fore_length := 340.0           ## elbow -> wrist
@export var hand_length := 120.0           ## wrist -> knuckles
@export var shoulder_scale := 1.2          ## the upper arm is this much wider (close to the camera)
@export var forearm_width := 0.8           ## forearm thickness, relative to arm_width
@export var hand_width := 0.62             ## hand thickness, relative to arm_width
@export var outline := 12.0                ## extra width of the dark outline lines

@export_group("Swing motion")
@export var swing_center := Vector2(640, 330)     ## used when the minigame gives no focus point
@export var shoulder_drive := 46.0                ## how far the shoulder pushes the arm along the swing
@export var joint_lag := Vector3(0.0, 0.08, 0.16) ## how late the upper arm / forearm / hand start (0..1 of the swing)

## The minigame / player sets this: () -> Vector2, the global centre the swings are placed around
## (the boss's face), or Vector2.INF to use swing_center. It only places the swing; it is never aimed at.
var focus_func := Callable()
var alive := true
var state: PunchState = PunchState.REST
var blocking := false

var _direction := 0
var _technique := Technique.HOOK
var _sw_accel := 1.8
var _sw_scale_end := 0.5
var _t := 0.0
var _time := 0.0
var _flash := 0.0
var _stun_t := 0.0
var _condition := 1.0
var _windup_dur := 0.07
var _strike_dur := 0.11
var _hold_dur := 0.06
var _return_dur := 0.22
var _u := 0.0                       # progress along the swing (0..1)
var _u_prev := 0.0
var _u_land := 0.67                 # swing progress at the moment the hit is registered
var _pose := Vector4.ZERO           # x upper-arm angle, y forearm angle, z hand angle, w length scale
var _from_pose := Vector4.ZERO
var _k0 := Vector4.ZERO             # the three swing poses
var _k1 := Vector4.ZERO
var _k2 := Vector4.ZERO
var _ret_from_pose := Vector4.ZERO
var _from_scale := 1.0
var _ret_from_scale := 1.0
var _fist_scale := 1.0
var _first_dir := Vector2.UP        # which way the arm first moves, and the way the whole swing goes
var _drive_dir := Vector2.RIGHT
var _shoulder_off := Vector2.ZERO
var _trail: Array[Vector2] = []

var _broken := false                # true when the scene is not the new MG5Arm.tscn
var _straight_wrist := false        # the technique keeps the hand in line with the forearm

@onready var _upper_edge: Line2D = get_node_or_null("UpperEdge") as Line2D
@onready var _fore_edge: Line2D = get_node_or_null("ForeEdge") as Line2D
@onready var _hand_edge: Line2D = get_node_or_null("HandEdge") as Line2D
@onready var _upper: Line2D = get_node_or_null("Upper") as Line2D
@onready var _fore: Line2D = get_node_or_null("Fore") as Line2D
@onready var _hand_line: Line2D = get_node_or_null("HandLine") as Line2D
@onready var _fist: Sprite2D = get_node_or_null("Fist") as Sprite2D
@onready var _upper_sprite: Sprite2D = get_node_or_null("UpperSprite") as Sprite2D
@onready var _fore_sprite: Sprite2D = get_node_or_null("ForeSprite") as Sprite2D
@onready var _fist_fallback: Node2D = get_node_or_null("Fist/FistFallback") as Node2D
@onready var _trail_line: Line2D = get_node_or_null("Trail") as Line2D


func _ready() -> void:
	# This script needs the segment nodes of MG5Arm.tscn. If the arm still uses an older scene,
	# say so once, clearly, instead of failing on every frame.
	var missing: Array[String] = []
	var nodes := {"UpperEdge": _upper_edge, "ForeEdge": _fore_edge, "HandEdge": _hand_edge,
			"Upper": _upper, "Fore": _fore, "HandLine": _hand_line, "Fist": _fist}
	for node_name in nodes:
		if nodes[node_name] == null:
			missing.append(node_name)
	if not missing.is_empty():
		_broken = true
		set_process(false)
		push_error("MG5Arm '%s' is missing the nodes %s. It looks like this arm still uses the OLD arm scene. Use MG5Arm.tscn for it (the old scene has no upper arm / forearm / hand segments)." % [name, ", ".join(missing)])
		return
	_refresh_art()
	reset()


func reset() -> void:
	if _broken:
		return
	alive = true
	state = PunchState.REST
	blocking = false
	_stun_t = 0.0
	_condition = 1.0
	_flash = 0.0
	_u = 0.0
	_fist_scale = rest_scale
	_shoulder_off = Vector2.ZERO
	_trail.clear()
	_pose = _rest_pose()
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


## Raise / lower the arm into the block pose. Raising cancels any swing in progress.
func set_blocking(on: bool) -> void:
	blocking = on and alive and _stun_t <= 0.0
	if blocking:
		state = PunchState.REST


## Abort a swing that hasn't landed yet (used when a block starts).
func cancel_punch() -> void:
	if state == PunchState.WINDUP or state == PunchState.STRIKE or state == PunchState.HOLD:
		state = PunchState.REST    # REST eases the arm back to the rest / block pose


## Guard break: the arm sags and can't swing or block for a moment.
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


func _outward() -> float:
	return -1.0 if side == 0 else 1.0


# =================================================================== the arm: IK for keyframes, FK in motion
## Angles are measured from "up", clockwise positive.
func _dir(angle: float) -> Vector2:
	return Vector2(sin(angle), -cos(angle))


func _angle_of(v: Vector2) -> float:
	return atan2(v.x, -v.y)


## Works out the pose that puts the knuckles at `tip` with the hand turned to `hand_angle`.
## `bend` is how straight the arm is (1 = fully stretched, lower = more bent: the segments are
## drawn shorter, as when an arm points towards the camera). `elbow_out` picks which way the elbow
## sticks out: +1 away from the body, -1 tucked in.
func _solve(from_pos: Vector2, tip: Vector2, hand_angle: float, bend: float, elbow_out: float) -> Vector4:
	var wrist := tip - _dir(hand_angle) * hand_length
	var to_wrist := wrist - from_pos
	var d := maxf(to_wrist.length(), 1.0)
	var s := clampf(d / ((upper_length + fore_length) * bend), 0.35, 1.0)
	var l1 := upper_length * s
	var l2 := fore_length * s
	d = minf(d, l1 + l2 - 0.01)                    # a tip that is too far just straightens the arm
	var dir := to_wrist.normalized()
	var a := (l1 * l1 - l2 * l2 + d * d) / (2.0 * d)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var n_out := Vector2(dir.y, -dir.x) * (-_outward())     # sideways, away from the body
	var elbow := from_pos + dir * a + n_out * (elbow_out * h)
	var wrist_p := from_pos + dir * d
	return Vector4(_angle_of(elbow - from_pos), _angle_of(wrist_p - elbow), hand_angle, s)


## Joint positions for a pose: [shoulder, elbow, wrist, knuckles].
func _fk(from_pos: Vector2, pose: Vector4) -> PackedVector2Array:
	var elbow := from_pos + _dir(pose.x) * upper_length * pose.w
	var wrist := elbow + _dir(pose.y) * fore_length * pose.w
	var tip := wrist + _dir(pose.z) * hand_length
	return PackedVector2Array([from_pos, elbow, wrist, tip])


## Makes the angles of `pose` continue from `prev` (no jumping the long way round).
func _unwrap(prev: Vector4, pose: Vector4) -> Vector4:
	return Vector4(prev.x + angle_difference(prev.x, pose.x), prev.y + angle_difference(prev.y, pose.y),
		prev.z + angle_difference(prev.z, pose.z), pose.w)


## A curve through three values at progress 0, 0.5 and 1.
func _quad(a: float, b: float, c: float, t: float) -> float:
	var l0 := (t - 0.5) * (t - 1.0) / 0.5
	var l1 := t * (t - 1.0) / (0.5 * -0.5)
	var l2 := t * (t - 0.5) / 0.5
	return a * l0 + b * l1 + c * l2


func _lagged(u: float, lag: float) -> float:
	return clampf((u - lag) / (1.0 - lag), 0.0, 1.0)


## The pose at swing progress u. The forearm and the hand start a little later than the upper arm.
func _swing_pose(u: float) -> Vector4:
	var u1 := _lagged(u, joint_lag.x)
	var u2 := _lagged(u, joint_lag.y)
	var u3 := _lagged(u, joint_lag.z)
	var pose := Vector4(_quad(_k0.x, _k1.x, _k2.x, u1), _quad(_k0.y, _k1.y, _k2.y, u2),
		_quad(_k0.z, _k1.z, _k2.z, u3), _quad(_k0.w, _k1.w, _k2.w, u1))
	if _straight_wrist:
		pose.z = pose.y                                       # no wrist bend at all
	return pose


func _swing_tip(u: float) -> Vector2:
	return _fk(shoulder + _drive_dir * shoulder_drive * u, _swing_pose(u))[3]


# =================================================================== art
## Applies the textures. The right arm uses the same textures flipped, so only one set is needed.
func _refresh_art() -> void:
	if _broken:
		return
	if hand_texture != null:
		_fist.texture = hand_texture
	_fist.flip_h = side == 1
	if _fist_fallback:
		_fist_fallback.visible = _fist.texture == null     # a plain blob until fist art is assigned
	if (upper_arm_texture != null or forearm_texture != null) and (_upper_sprite == null or _fore_sprite == null):
		push_warning("MG5Arm '%s': UpperSprite / ForeSprite nodes are missing, so the arm textures cannot be shown. Use the latest MG5Arm.tscn." % name)
	for pair in [[_upper_sprite, upper_arm_texture], [_fore_sprite, forearm_texture]]:
		var sprite: Sprite2D = pair[0]
		if sprite:
			if pair[1] != null:
				sprite.texture = pair[1]          # an empty export keeps whatever the sprite node already has
			sprite.flip_h = side == 1


# =================================================================== resting poses
func _rest_pose() -> Vector4:
	var m := -_outward()                                # mirrors hand angles for the right arm
	var from_pos := shoulder + _shoulder_off
	if not alive:
		# Hangs limp and sways like a pendulum
		var limp_tip := rest_position + Vector2(_outward() * 40.0 + sin(_time * 1.4 + float(side)) * 10.0, 190.0)
		return _solve(from_pos, limp_tip, PI - 0.25 * m, 0.85, 1.0)
	if blocking:
		var block_tip := block_position + Vector2(sin(_time * 3.0 + float(side)) * 3.0, cos(_time * 3.4) * 3.0)
		return _solve(from_pos, block_tip, 0.35 * m, 0.72, 1.0)       # fists angled in, elbows out
	var tip := rest_position + Vector2(sin(_time * 1.7 + float(side) * 2.0) * 6.0, cos(_time * 2.3 + float(side)) * 5.0)
	tip.y += 14.0 * (1.0 - _condition)                                # a damaged arm droops
	var bend := 0.9
	if _stun_t > 0.0:
		tip += Vector2(0.0, 70.0)                                     # sagging after a guard break
		bend = 0.8
	return _solve(from_pos, tip, 0.15 * m, bend, -1.0)


func _swing_focus() -> Vector2:
	if focus_func.is_valid():
		var g: Vector2 = focus_func.call()
		if g.is_finite():
			return to_local(g)
	return swing_center


## Returns true if the swing started. `direction` is UP, RIGHT, DOWN or LEFT.
func try_punch(direction: int) -> bool:
	if _broken or not alive or blocking or _stun_t > 0.0:
		return false
	var can := state == PunchState.REST or (state == PunchState.RETURN and _t > _return_dur * 0.45)
	if not can:
		return false
	_direction = direction
	_technique = _technique_for(direction)
	_sw_accel = ACCEL[_technique]
	_sw_scale_end = [strike_scale + 0.1, strike_scale, 0.7, strike_scale + 0.05][_technique]
	var slow := zone_slowness[direction] / _speed_mult()
	_windup_dur = windup_time * slow
	_strike_dur = strike_time * slow
	_hold_dur = hold_time
	_return_dur = return_time * slow
	_from_pose = _pose
	_from_scale = _fist_scale
	_build_keys()
	# Speed up to the hit during the strike, ease off during the follow-through. Choosing the
	# swing progress at the hit like this makes the speed match where the two phases meet.
	var a := _sw_accel / _strike_dur
	var b := 2.0 / _hold_dur
	_u_land = b / (a + b)
	state = PunchState.WINDUP
	_t = 0.0
	return true


## Which technique a direction is for this arm: swinging out to its own side is a hook,
## swinging back across the body is a backhand.
func _technique_for(direction: int) -> Technique:
	match direction:
		UP:
			return Technique.UPPERCUT
		DOWN:
			return Technique.HAMMER
	var dirx := 1.0 if direction == RIGHT else -1.0
	return Technique.HOOK if dirx == _outward() else Technique.BACKHAND


## Solves the three poses of the swing around the focus point (the boss's face).
func _build_keys() -> void:
	var out := _outward()
	var c := _swing_focus()
	var m := -out
	var prev := _from_pose
	var poses: Array[Vector4] = []
	var tips: Array[Vector2] = []
	_straight_wrist = false
	for key in KEYS[_technique]:
		var off: Vector2 = key[0]
		var tip := Vector2(c.x + out * off.x, c.y + off.y)
		var hand_angle := float(key[1])
		var pose: Vector4
		if hand_angle > 100.0:
			# Straight wrist: the hand continues the forearm. The forearm direction depends on where the
			# wrist ends up, so settle it by repeating the solve a few times.
			_straight_wrist = true
			var ha := _angle_of(tip - shoulder)
			for i in 8:
				pose = _solve(shoulder, tip, ha, float(key[2]), float(key[3]))
				ha = pose.y
			pose = Vector4(pose.x, pose.y, pose.y, pose.w)
		else:
			pose = _solve(shoulder, tip, hand_angle * m, float(key[2]), float(key[3]))
		pose = _unwrap(prev, pose)
		prev = pose
		poses.append(pose)
		tips.append(_fk(shoulder, pose)[3])
	_k0 = poses[0]
	_k1 = poses[1]
	_k2 = poses[2]
	_first_dir = (tips[1] - tips[0]).normalized()
	_drive_dir = (tips[2] - tips[0]).normalized()


## Where the knuckles travel during the whole swing, in global coordinates.
func _global_path() -> PackedVector2Array:
	var path := PackedVector2Array()
	for i in PATH_SAMPLES + 1:
		path.append(to_global(_swing_tip(float(i) / float(PATH_SAMPLES))))
	return path


func _ease_out_back(k: float) -> float:
	var c1 := 1.3
	var c3 := c1 + 1.0
	return 1.0 + c3 * pow(k - 1.0, 3.0) + c1 * pow(k - 1.0, 2.0)


func _process(delta: float) -> void:
	_time += delta
	_flash = maxf(0.0, _flash - delta * 5.0)
	_stun_t = maxf(0.0, _stun_t - delta)
	var shoulder_goal := Vector2.ZERO

	match state:
		PunchState.REST:
			_pose = _pose.lerp(_unwrap(_pose, _rest_pose()), 1.0 - exp(-14.0 * delta))
			_fist_scale = lerpf(_fist_scale, block_scale if blocking else rest_scale, 1.0 - exp(-14.0 * delta))
			shoulder_goal = Vector2(sin(_time * 1.1 + float(side)) * 4.0, cos(_time * 0.9) * 5.0)
		PunchState.WINDUP:
			_t += delta
			var k := clampf(_t / _windup_dur, 0.0, 1.0)
			var e := 1.0 - pow(1.0 - k, 3.0)
			_pose = _from_pose.lerp(_k0, e)                      # the whole arm is drawn back, ready to whip forward
			if _straight_wrist:
				_pose.z = lerp_angle(_from_pose.z, _pose.y, e)   # the hand settles in line with the forearm
			_fist_scale = lerpf(_from_scale, rest_scale * 1.1, e)
			shoulder_goal = -_first_dir * shoulder_drive * 0.4 + Vector2(0.0, 18.0)
			if k >= 1.0:
				state = PunchState.STRIKE
				_t = 0.0
				_u = 0.0
				_u_prev = 0.0
		PunchState.STRIKE:
			_t += delta
			var k2 := clampf(_t / _strike_dur, 0.0, 1.0)
			_u_prev = _u
			_u = _u_land * pow(k2, _sw_accel)                    # accelerates along the arc
			_pose = _swing_pose(_u)
			_fist_scale = lerpf(rest_scale * 1.1, _sw_scale_end, clampf(_u / 0.5, 0.0, 1.0))
			shoulder_goal = _drive_dir * shoulder_drive * _u
			_record_trail()
			if k2 >= 1.0:
				state = PunchState.HOLD
				_t = 0.0
				# The hit is the slash path, handed over at full speed. The swing carries on regardless.
				slashed.emit(_global_path(), zone_damage[_direction] * _power_mult(), side, _technique)
		PunchState.HOLD:
			_t += delta
			var kh := clampf(_t / _hold_dur, 0.0, 1.0)
			_u_prev = _u
			_u = _u_land + (1.0 - _u_land) * (1.0 - pow(1.0 - kh, 2.0))   # follow-through, easing off
			_pose = _swing_pose(_u)
			_fist_scale = _sw_scale_end
			shoulder_goal = _drive_dir * shoulder_drive * _u
			_record_trail()
			if _t >= _hold_dur:
				state = PunchState.RETURN
				_t = 0.0
				_ret_from_pose = _pose
				_ret_from_scale = _fist_scale
		PunchState.RETURN:
			_t += delta
			var k3 := clampf(_t / _return_dur, 0.0, 1.0)
			var e3 := _ease_out_back(k3)                       # overshoots the rest pose, then settles
			var rest_target := _unwrap(_ret_from_pose, _rest_pose())
			_pose = _ret_from_pose.lerp(rest_target, e3)
			if _straight_wrist:
				# stay in line with the forearm on the way back, only settling into the guard at the very end
				_pose.z = lerp_angle(_pose.y, rest_target.z, smoothstep(0.75, 1.0, k3))
			_fist_scale = lerpf(_ret_from_scale, rest_scale, clampf(e3, 0.0, 1.0))
			if k3 >= 1.0:
				state = PunchState.REST

	_shoulder_off = _shoulder_off.lerp(shoulder_goal, 1.0 - exp(-16.0 * delta))
	if state != PunchState.STRIKE and state != PunchState.HOLD and not _trail.is_empty():
		for i in 4:                                            # the streak fades out behind the arm
			if not _trail.is_empty():
				_trail.pop_front()
	_apply_trail()
	_update_visuals()


## Adds the knuckles' positions since the last frame to the streak (several per frame, so it is smooth).
func _record_trail() -> void:
	for i in range(1, 5):
		_trail.append(_swing_tip(lerpf(_u_prev, _u, float(i) / 4.0)))
	while _trail.size() > TRAIL_POINTS:
		_trail.pop_front()


func _apply_trail() -> void:
	if _trail_line:
		_trail_line.points = PackedVector2Array(_trail)


## One limb segment: custom art if a texture is set (stretched to the segment's current length and
## width), otherwise the plain flat-colour line with its outline.
func _place_segment(edge: Line2D, fill: Line2D, sprite: Sprite2D, from_pos: Vector2, to_pos: Vector2, width: float) -> void:
	if sprite != null and sprite.texture != null:
		var length := from_pos.distance_to(to_pos) + joint_overlap * 2.0
		sprite.visible = true
		sprite.position = (from_pos + to_pos) * 0.5
		sprite.rotation = _angle_of(to_pos - from_pos)
		sprite.scale = Vector2(width / float(sprite.texture.get_width()), length / float(sprite.texture.get_height()))
		edge.visible = false
		fill.visible = false
		return
	if sprite != null:
		sprite.visible = false
	edge.visible = true
	fill.visible = true
	edge.points = PackedVector2Array([from_pos, to_pos])
	edge.width = width + outline
	fill.points = PackedVector2Array([from_pos, to_pos])
	fill.width = width


func _update_visuals() -> void:
	var joints := _fk(shoulder + _shoulder_off, _pose)
	var hand_dir := _dir(_pose.z)
	var depth := _fist_scale

	# Thick at the shoulder (close to the camera), narrowing to the hand (far away)
	_place_segment(_upper_edge, _upper, _upper_sprite, joints[0], joints[1], arm_width * shoulder_scale * lerpf(1.0, depth, 0.33))
	_place_segment(_fore_edge, _fore, _fore_sprite, joints[1], joints[2], arm_width * forearm_width * lerpf(1.0, depth, 0.66))

	# The hand: its own art covers the wrist, so the plain hand capsule is only drawn without fist art
	var fist_art := _fist.texture != null
	_hand_edge.visible = not fist_art
	_hand_line.visible = not fist_art
	if not fist_art:
		_hand_edge.points = PackedVector2Array([joints[2], joints[2] + hand_dir * hand_length * 0.7])
		_hand_edge.width = arm_width * hand_width * depth + outline
		_hand_line.points = _hand_edge.points
		_hand_line.width = arm_width * hand_width * depth

	_fist.position = joints[2] + hand_dir * hand_length * 0.6
	_fist.rotation = _pose.z
	_fist.scale = Vector2.ONE * depth

	var tint := Color(1, 1, 1).lerp(Color(2.5, 0.8, 0.8), _flash)
	if not alive:
		tint = Color(0.45, 0.45, 0.5)
	for part in [_upper_edge, _fore_edge, _hand_edge, _upper, _fore, _hand_line, _fist, _upper_sprite, _fore_sprite]:
		if part:
			part.modulate = tint
