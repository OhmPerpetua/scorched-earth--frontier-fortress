class_name MG3Player
extends Node2D
## Two-legged mech (see Player.tscn).
##  - Torso: Sprite2D that auto-aims at the closest enemy inside the range ring and fires.
##  - Legs: two Polygon2D ribbons rebuilt every frame from a 2-bone IK solve
##    (hip -> knee -> foot) = the "sprite deformation" walk cycle.
##
## Upgrade hooks: change range_diameter / fire_rate / bullet_damage / move_speed etc.
## at runtime. The white range ring follows range_diameter automatically.

signal hit
signal died
signal health_changed(hp: int, max_hp: int)
signal fired(pos: Vector2, dir: Vector2, speed: float, damage: float)
signal xp_collected(amount: int)

const RADIUS := 15.0
const START_HP := 3
const MAX_HP_CAP := 10
const INVULN_TIME := 1.3
const ACCEL := 1600.0
const FRICTION := 2000.0
const BULLET_SPREAD := 0.03        # radians
const AIM_TOLERANCE := 0.2         # radians; torso must be this close to the target to fire
const RETARGET_INTERVAL := 0.1

# ---- leg rig (local space, +X = walking direction; the Legs node rotates to face movement)
const HIP_Y := 5.0
const FOOT_Y := 21.0
const STRIDE := 15.0
const THIGH := 15.0
const SHIN := 15.0
const KNEE_FORWARD := true         # false = bird-style backwards knees
const SEGMENTS := 10               # mesh resolution of each leg
const LEG_WIDTH_HIP := 9.0
const LEG_WIDTH_FOOT := 5.0
const STEP_RATE := 0.004            # walk-cycle revolutions per pixel travelled

@export_group("Stats (upgrade targets)")
@export var move_speed := 230.0
@export var fire_rate := 3.0       ## shots per second
@export var bullet_speed := 800.0
@export var bullet_damage := 1.0
@export var turn_smoothing := 20.0 ## higher = torso snaps to targets faster
@export var pickup_radius := 90.0  ## exp gems inside this radius get pulled in
## Diameter of the white ring. Enemies inside it get targeted.
@export var range_diameter := 420.0:
	set(value):
		range_diameter = value
		if is_node_ready():
			range_ring.diameter = value

@export_group("Art")
## Optional leg texture: X axis runs hip -> foot, Y axis spans the leg width.
@export var leg_texture: Texture2D

var hp := START_HP
var max_hp := START_HP
var velocity := Vector2.ZERO
## Set by the on-screen joystick (length 0..1). Keyboard input is added on top.
var touch_input := Vector2.ZERO
var alive := true
var invuln := 0.0
var target: MG3Enemy = null

var weapons := {}                  # weapon id -> MG3Weapon, collected from Torso/Weapons in Player.tscn

var _base := {}                    # starting stats, restored on reset()
var _fire_cd := 0.0
var _retarget_cd := 0.0
var _recoil := 0.0
var _phase := 0.0
var _gait := 0.0                   # 0 = standing, 1 = full walk blend

@onready var range_ring: MG3RangeRing = $RangeRing
@onready var camera: Camera2D = $Camera2D
@onready var _legs: Node2D = $Legs
@onready var _torso: Node2D = $Torso
@onready var _sprite: Sprite2D = $Torso/Sprite
@onready var _muzzle: Marker2D = $Torso/Muzzle
@onready var _weapon_layer: Node2D = $Torso/Weapons
@onready var _leg_polys: Array[Polygon2D] = [$Legs/LegL, $Legs/LegR]
@onready var _foot_polys: Array[Polygon2D] = [$Legs/FootL, $Legs/FootR]


func _ready() -> void:
	range_ring.diameter = range_diameter
	_collect_weapons()
	_base = {
		"move_speed": move_speed, "fire_rate": fire_rate, "bullet_speed": bullet_speed,
		"bullet_damage": bullet_damage, "range_diameter": range_diameter, "pickup_radius": pickup_radius,
	}
	if leg_texture:
		for leg in _leg_polys:
			leg.texture = leg_texture
	camera.make_current()


## Called by the minigame at the start of every run.
func reset() -> void:
	move_speed = float(_base["move_speed"])
	fire_rate = float(_base["fire_rate"])
	bullet_speed = float(_base["bullet_speed"])
	bullet_damage = float(_base["bullet_damage"])
	range_diameter = float(_base["range_diameter"])
	pickup_radius = float(_base["pickup_radius"])
	_apply_mech_bay_upgrades()
	for w in weapons.values():
		(w as MG3Weapon).lock()
	max_hp = mini(START_HP + int(UpgradeManager.get_active_stat("mech_armor", "start_health")), MAX_HP_CAP)
	hp = max_hp
	velocity = Vector2.ZERO
	alive = true
	invuln = 0.0
	target = null
	position = Vector2.ZERO
	modulate = Color.WHITE
	camera.offset = Vector2.ZERO
	_torso.rotation = 0.0
	_legs.rotation = 0.0
	_fire_cd = 0.0
	_gait = 0.0
	_phase = 0.0
	_recoil = 0.0
	health_changed.emit(hp, max_hp)


## Small Mech Bay upgrades (UpgradeManager), applied on top of the base stats at the start of
## every run, so they never stack. They read the ACTIVE level, so switching a level off in the
## Mech Bay menu really switches it off here. fire_rate is changed directly (it is not part of
## _base), so cooldown_scale() speeds up every weapon too, just like the in-run Overclock pick.
func _apply_mech_bay_upgrades() -> void:
	move_speed *= 1.0 + UpgradeManager.get_active_stat("mech_servos", "move_speed") / 100.0
	pickup_radius *= 1.0 + UpgradeManager.get_active_stat("mech_servos", "pickup_radius") / 100.0
	range_diameter *= 1.0 + UpgradeManager.get_active_stat("mech_targeting", "range") / 100.0
	fire_rate *= 1.0 + UpgradeManager.get_active_stat("mech_targeting", "fire_rate") / 100.0
	bullet_damage *= 1.0 + UpgradeManager.get_active_stat("mech_ordnance", "damage") / 100.0


# =================================================================== per frame
func _process(delta: float) -> void:
	if not alive:
		return
	_handle_movement(delta)
	_update_target(delta)
	_handle_aim_and_fire(delta)
	_animate_legs(delta)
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
	var input := _read_input()
	if input != Vector2.ZERO:
		velocity = velocity.move_toward(input * move_speed, ACCEL * delta)
	else:
		velocity = velocity.move_toward(Vector2.ZERO, FRICTION * delta)
	position += velocity * delta


# =================================================================== targeting + shooting
func _update_target(delta: float) -> void:
	_retarget_cd -= delta
	var max_r := range_diameter * 0.5
	var still_valid := is_instance_valid(target) and not target.dead \
		and global_position.distance_to(target.global_position) <= max_r
	if not still_valid or _retarget_cd <= 0.0:
		_retarget_cd = RETARGET_INTERVAL
		target = _find_closest(max_r)


func _find_closest(max_r: float) -> MG3Enemy:
	var best: MG3Enemy = null
	var best_d2 := max_r * max_r
	for n in get_tree().get_nodes_in_group("mg3_enemies"):
		var e := n as MG3Enemy
		if e == null or e.dead:
			continue
		var d2 := global_position.distance_squared_to(e.global_position)
		if d2 <= best_d2:
			best_d2 = d2
			best = e
	return best


func _handle_aim_and_fire(delta: float) -> void:
	_fire_cd -= delta
	_recoil = move_toward(_recoil, 0.0, 60.0 * delta)
	_sprite.position.x = -_recoil

	if is_instance_valid(target):
		var ang := (target.global_position - global_position).angle()
		_torso.rotation = lerp_angle(_torso.rotation, ang, 1.0 - exp(-turn_smoothing * delta))
		if _fire_cd <= 0.0 and absf(angle_difference(_torso.rotation, ang)) < AIM_TOLERANCE:
			_fire_cd = 1.0 / fire_rate
			_recoil = 4.0
			var dir := Vector2.from_angle(_torso.rotation + randf_range(-BULLET_SPREAD, BULLET_SPREAD))
			fired.emit(_muzzle.global_position, dir, bullet_speed, bullet_damage)
	elif velocity.length() > 15.0:
		# Nothing to shoot: let the torso drift to face the walking direction.
		_torso.rotation = lerp_angle(_torso.rotation, velocity.angle(), 1.0 - exp(-6.0 * delta))


# =================================================================== leg deformation
func _animate_legs(delta: float) -> void:
	var speed := velocity.length()
	var moving := speed > 15.0
	_gait = move_toward(_gait, 1.0 if moving else 0.0, delta * 6.0)
	if moving:
		_phase += speed * delta * STEP_RATE * TAU
		_legs.rotation = lerp_angle(_legs.rotation, velocity.angle(), 1.0 - exp(-14.0 * delta))

	for i in 2:
		var side := -1.0 if i == 0 else 1.0           # -Y = left of travel direction
		var p := _phase + (0.0 if i == 0 else PI)     # legs are half a cycle apart
		var foot_x := STRIDE * _gait * sin(p)         # swings front/back
		var lift := maxf(0.0, cos(p)) * _gait         # > 0 while the foot is in the air

		var hip := Vector2(0.0, side * HIP_Y)
		var foot := Vector2(foot_x, side * FOOT_Y)
		var knee := _solve_knee(hip, foot)

		_build_leg_mesh(_leg_polys[i], hip, knee, foot, 1.0 + 0.18 * lift)
		_foot_polys[i].position = foot
		_foot_polys[i].scale = Vector2.ONE * (1.0 + 0.3 * lift)   # lifted foot looks closer to camera

	_torso.scale = Vector2.ONE * (1.0 + 0.025 * sin(_phase * 2.0) * _gait)


## Two-bone IK: returns the knee position for a hip/foot pair.
func _solve_knee(hip: Vector2, foot: Vector2) -> Vector2:
	var to_foot := foot - hip
	var d := clampf(to_foot.length(), 0.001, THIGH + SHIN - 0.01)
	var dir := to_foot.normalized()
	var a := (THIGH * THIGH - SHIN * SHIN + d * d) / (2.0 * d)
	var h := sqrt(maxf(THIGH * THIGH - a * a, 0.0))
	var n := Vector2(-dir.y, dir.x)
	if (n.x < 0.0) == KNEE_FORWARD:
		n = -n
	return hip + dir * a + n * h


## Rebuilds a tapered ribbon polygon passing through hip, knee and foot.
func _build_leg_mesh(poly: Polygon2D, hip: Vector2, knee: Vector2, foot: Vector2, width_mul: float) -> void:
	# Quadratic bezier whose midpoint lands exactly on the knee.
	var ctrl := knee * 2.0 - (hip + foot) * 0.5
	var pts: Array[Vector2] = []
	for i in SEGMENTS + 1:
		var t := float(i) / float(SEGMENTS)
		pts.append(hip.lerp(ctrl, t).lerp(ctrl.lerp(foot, t), t))

	var left := PackedVector2Array()
	var right := PackedVector2Array()
	for i in pts.size():
		var prev := pts[maxi(i - 1, 0)]
		var next := pts[mini(i + 1, pts.size() - 1)]
		var tangent := (next - prev).normalized()
		var normal := Vector2(-tangent.y, tangent.x)
		var w := lerpf(LEG_WIDTH_HIP, LEG_WIDTH_FOOT, float(i) / float(SEGMENTS)) * 0.5 * width_mul
		left.append(pts[i] + normal * w)
		right.append(pts[i] - normal * w)
	right.reverse()
	left.append_array(right)
	poly.polygon = left

	if leg_texture:
		var tex_size := leg_texture.get_size()
		var uv_a := PackedVector2Array()
		var uv_b := PackedVector2Array()
		for i in pts.size():
			var u := tex_size.x * float(i) / float(SEGMENTS)
			uv_a.append(Vector2(u, 0.0))
			uv_b.append(Vector2(u, tex_size.y))
		uv_b.reverse()
		uv_a.append_array(uv_b)
		poly.uv = uv_a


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
	invuln = INVULN_TIME
	health_changed.emit(hp, max_hp)
	hit.emit()
	if hp <= 0:
		alive = false
		died.emit()
	return true


## Heal if damaged; if already full, raise max health by 1 (new slot comes filled).
func collect_heart() -> void:
	if hp < max_hp:
		hp += 1
	elif max_hp < MAX_HP_CAP:
		max_hp += 1
		hp += 1
	health_changed.emit(hp, max_hp)


func add_max_hp(amount: int) -> void:
	max_hp = mini(max_hp + amount, MAX_HP_CAP)
	hp = mini(hp + amount, max_hp)
	health_changed.emit(hp, max_hp)


func heal(amount: int) -> void:
	hp = mini(hp + amount, max_hp)
	health_changed.emit(hp, max_hp)


# =================================================================== xp
func collect_xp(amount: int) -> void:
	xp_collected.emit(amount)


# =================================================================== weapons
## Weapons share this so upgrades to fire rate speed them all up.
func cooldown_scale() -> float:
	return float(_base["fire_rate"]) / fire_rate


func fire_bullet(pos: Vector2, dir: Vector2, speed: float, damage: float) -> void:
	fired.emit(pos, dir, speed, damage)


func has_weapon(id: String) -> bool:
	return weapons.has(id)


func weapon_level(id: String) -> int:
	if weapons.has(id):
		return (weapons[id] as MG3Weapon).level
	return 0


## Weapons are nodes placed under Torso/Weapons in Player.tscn; this indexes them by weapon_id.
func _collect_weapons() -> void:
	for c in _weapon_layer.get_children():
		var w := c as MG3Weapon
		if w == null:
			continue
		if w.weapon_id == "":
			push_warning("Weapon node '%s' has no weapon_id and was ignored." % w.name)
			continue
		w.player = self
		weapons[w.weapon_id] = w


## Mounts (reveals) a placed weapon at level 1.
func unlock_weapon(id: String) -> void:
	if weapons.has(id):
		(weapons[id] as MG3Weapon).unlock()


func upgrade_weapon(id: String) -> void:
	if weapons.has(id):
		(weapons[id] as MG3Weapon).level_up()