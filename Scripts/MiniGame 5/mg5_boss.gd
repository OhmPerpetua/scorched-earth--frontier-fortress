class_name MG5Boss
extends Node2D
## A giant eldritch plant. Behaviour loop: IDLE -> (GUARD | TELEGRAPH -> STRIKE -> RECOVER) -> IDLE.
##
## Hits: the player slashes through the air and the boss is hit wherever that PATH crosses its core
## (see receive_slash). There are no target points; the core is an area:
##  - the part of the core covered by guard plates (GUARD) takes only 15% damage
##  - a slash is rated by everything it crosses, so one that is half under a plate is half reduced
##  - hitting during RECOVER (after an attack) is a COUNTER: x1.5; during STAGGER: x2
## Attacks are MG5Attack nodes under the "Attacks" child. Everything is placeholder-animated
## by transforming the Body / Core / VineL / VineR nodes (Node2D groups of outlined ColorRects, MG3 style).

signal defeated
signal telegraph(lane: int, kind: int, duration: float)    # kind: 0 normal, 1 unblockable, 2 undodgeable
signal telegraph_ended
signal attack_resolved(outcome: String, attack_name: String)
signal phase_changed(phase: int)

enum Zone { TOP, RIGHT, BOTTOM, LEFT }
enum State { ENTERING, IDLE, TELEGRAPH, STRIKE, RECOVER, GUARD, STAGGER, DYING }

const ZONE_DIR := [Vector2(0, -1), Vector2(1, 0), Vector2(0, 1), Vector2(-1, 0)]
const GUARD_SETS := [[0], [2], [1, 3], [0, 2]]       # zones a guard can cover: top / bottom / both sides / top+bottom

@export var boss_name := "Boss"
@export var max_hp := 600.0
@export var face_radius := 105.0                       ## distance of the guard plates from the core centre (px; name kept for the player script)
@export var slash_hit_radius := 150.0                  ## a slash only counts where it passes this close to the core centre (px)
@export var guard_half_angle := 55.0                   ## degrees: how wide a petal guard covers around its direction

@export_group("Rhythm")
@export var idle_time := Vector2(0.9, 1.5)             ## min / max pause between actions
@export var guard_chance := 0.22                       ## chance to guard instead of attacking
@export var guard_duration := 2.2
@export var stagger_threshold := 40.0                  ## damage soaked during a wind-up that interrupts it
@export var stagger_time := 1.3
@export var phase_thresholds := PackedFloat32Array([0.66, 0.33])   ## hp fractions where phases 2 and 3 begin
@export var phase_speed := PackedFloat32Array([1.0, 1.15, 1.3])    ## timing multiplier per phase

var game
var player
var state: State = State.ENTERING
var hp := -1.0
var phase := 1
var dmg_mult := 1.0

var _attacks: Array[MG5Attack] = []
var _attack: MG5Attack = null
var _last_attack: MG5Attack = null
var _last_outcome := ""
var _timer := 0.0
var _tele_total := 1.0
var _strike_total := 0.2
var _hits_left := 0
var _resolved := false
var _guard_zones: Array = []
var _guard_cd := 0.0
var _stagger_acc := 0.0
var _stagger_immune := 0.0
var _t := 0.0
var _tele_k := 0.0
var _strike_k := 0.0
var _roar := 0.0
var _flash := 0.0
var _kick := 0.0
var _dying_t := 0.0

var _body_rest := Vector2.ZERO
var _core_rest := Vector2.ZERO
var _vl_rest := Vector2.ZERO
var _vr_rest := Vector2.ZERO

@onready var _body: Node2D = $Body
@onready var _core: Node2D = $Core
@onready var _vine_l: Node2D = $VineL
@onready var _vine_r: Node2D = $VineR
@onready var _shields: Array[Node2D] = [$Core/ShieldTop, $Core/ShieldRight, $Core/ShieldBottom, $Core/ShieldLeft]


## Call BEFORE add_child.
func setup(p_game, p_player, hp_mult: float, p_dmg_mult: float) -> void:
	game = p_game
	player = p_player
	max_hp *= hp_mult
	hp = max_hp
	dmg_mult = p_dmg_mult


func _ready() -> void:
	if hp < 0.0:
		hp = max_hp
	for c in $Attacks.get_children():
		var a := c as MG5Attack
		if a != null:
			_attacks.append(a)
	_body_rest = _body.position
	_core_rest = _core.position
	_vl_rest = _vine_l.position
	_vr_rest = _vine_r.position
	_update_shields()


func can_be_hit() -> bool:
	return state != State.ENTERING and state != State.DYING


func hp_fraction() -> float:
	return hp / max_hp


## The middle of the core in global (name kept: the player script calls it) coordinates (the arms place their swings around it).
func face_global_position() -> Vector2:
	return _core.to_global(Vector2.ZERO)


## Legacy: a point on the core in one of the four directions (only the debug keys use it now).
func zone_global_point(zone: int) -> Vector2:
	return _core.to_global(ZONE_DIR[zone] * face_radius)


func start_fight() -> void:
	state = State.IDLE
	_timer = 0.9
	_roar = 1.0


func _speed() -> float:
	return phase_speed[clampi(phase - 1, 0, phase_speed.size() - 1)]


# =================================================================== behaviour
func _process(delta: float) -> void:
	_t += delta
	_flash = maxf(0.0, _flash - delta * 6.0)
	_kick = lerpf(_kick, 0.0, 1.0 - exp(-10.0 * delta))
	_roar = lerpf(_roar, 0.0, 1.0 - exp(-3.0 * delta))
	_guard_cd = maxf(0.0, _guard_cd - delta)
	_stagger_acc = maxf(0.0, _stagger_acc - 12.0 * delta)
	_stagger_immune = maxf(0.0, _stagger_immune - delta)

	match state:
		State.IDLE:
			_timer -= delta
			if _timer <= 0.0:
				_decide()
		State.GUARD:
			_timer -= delta
			if _timer <= 0.0:
				_guard_zones.clear()
				_update_shields()
				state = State.IDLE
				_timer = 0.5
		State.TELEGRAPH:
			_timer -= delta
			_tele_k = clampf(1.0 - _timer / _tele_total, 0.0, 1.0)
			if _timer <= 0.0:
				state = State.STRIKE
				_strike_total = _attack.strike_time / _speed()
				_timer = _strike_total
				_resolved = false
				telegraph_ended.emit()
		State.STRIKE:
			_timer -= delta
			var k := clampf(1.0 - _timer / _strike_total, 0.0, 1.0)
			_tele_k = lerpf(_tele_k, 0.0, 1.0 - exp(-25.0 * delta))
			_strike_k = clampf(k * 3.0, 0.0, 1.0)
			if not _resolved and k >= 0.6:
				_resolved = true
				_resolve_attack()
			if _timer <= 0.0:
				_hits_left -= 1
				if _hits_left > 0:
					_begin_telegraph(_attack.hit_gap)
				else:
					state = State.RECOVER
					var extra := 1.35 if (_last_outcome == "dodged" or _last_outcome == "perfect" or _last_outcome == "parry") else 1.0
					_timer = _attack.recover_time * extra / _speed()
		State.RECOVER:
			_timer -= delta
			_strike_k = move_toward(_strike_k, 0.0, delta / 0.45)
			_tele_k = 0.0
			if _timer <= 0.0:
				state = State.IDLE
				_timer = randf_range(idle_time.x, idle_time.y) / _speed()
		State.STAGGER:
			_timer -= delta
			_strike_k = move_toward(_strike_k, 0.0, delta / 0.3)
			if _timer <= 0.0:
				state = State.IDLE
				_timer = 0.6
				_stagger_immune = 3.0
		State.DYING:
			_dying_t += delta
			if _dying_t > 2.4:
				queue_free()
	_apply_pose()


func _decide() -> void:
	if _guard_cd <= 0.0 and randf() < guard_chance:
		_enter_guard()
	else:
		_begin_attack(_pick_attack())


func _enter_guard() -> void:
	state = State.GUARD
	_timer = guard_duration
	_guard_cd = 5.0
	_guard_zones = (GUARD_SETS[randi() % GUARD_SETS.size()] as Array).duplicate()   # constants are read-only
	_update_shields()


func _pick_attack() -> MG5Attack:
	var pool: Array[MG5Attack] = []
	var total := 0.0
	for a in _attacks:
		if a.min_phase <= phase:
			pool.append(a)
			total += _weight_of(a)
	if pool.is_empty():
		return _attacks[0]
	var r := randf() * total
	for a in pool:
		r -= _weight_of(a)
		if r <= 0.0:
			return a
	return pool[pool.size() - 1]


func _weight_of(a: MG5Attack) -> float:
	return a.weight * (0.25 if a == _last_attack else 1.0)   # avoid repeating the same move


func _begin_attack(a: MG5Attack) -> void:
	_attack = a
	_last_attack = a
	_hits_left = a.hits
	_last_outcome = ""
	_begin_telegraph(a.telegraph_time)


func _begin_telegraph(duration: float) -> void:
	state = State.TELEGRAPH
	_tele_total = maxf(duration / _speed(), 0.05)
	_timer = _tele_total
	var kind := 0
	if _attack.unblockable:
		kind = 1
	elif _attack.undodgeable:
		kind = 2
	telegraph.emit(_attack.lane, kind, _tele_total)


func _resolve_attack() -> void:
	var outcome: String = player.receive_attack(_attack.lane, _attack.damage * dmg_mult, _attack.target, _attack.unblockable, _attack.undodgeable)
	_last_outcome = outcome
	attack_resolved.emit(outcome, _attack.attack_name)


# =================================================================== taking punches
## A SLASH hits the core wherever its path crosses it. `path` is the track of the fist through the
## air (global points). Every bit of the path that is inside the core is rated: under a guard
## plate it counts 0.15, anywhere else 1.0, and the damage is the average.
## Returns what happened so the minigame can react (it also says where, for the hit effect).
func receive_slash(path: PackedVector2Array, base_damage: float) -> Dictionary:
	if not can_be_hit() or path.size() < 2:
		return {"hit": false}
	var centre := _core.to_global(Vector2.ZERO)
	var core_scale := absf(_core.global_scale.x)
	var reach := slash_hit_radius * core_scale
	var half_angle := deg_to_rad(guard_half_angle)

	var count := 0
	var guard_count := 0
	var mult_sum := 0.0
	var pos_sum := Vector2.ZERO
	for i in path.size() - 1:
		var a := path[i]
		var b := path[i + 1]
		var steps := maxi(int(a.distance_to(b) / 8.0), 1)       # look at the path every few pixels
		for s in steps:
			var p := a.lerp(b, float(s) / float(steps))
			if p.distance_to(centre) > reach:
				continue
			count += 1
			pos_sum += p
			var guarded_here := false
			if state == State.GUARD:
				var local_angle := _core.to_local(p).angle()
				for zone in _guard_zones:
					if absf(angle_difference(local_angle, (ZONE_DIR[zone] as Vector2).angle())) <= half_angle:
						guarded_here = true
						break
			if guarded_here:
				guard_count += 1
				mult_sum += 0.15
			else:
				mult_sum += 1.0
	if count == 0:
		return {"hit": false}

	var guarded := guard_count * 10 >= count * 6               # most of the slash hit a guarded part
	return _apply_hit(base_damage, mult_sum / float(count), guarded, pos_sum / float(count))


## Legacy single-point hit (the debug keys). Not used by the player any more.
func receive_punch(zone: int, base_damage: float) -> Dictionary:
	if not can_be_hit():
		return {"hit": false}
	return _apply_hit(base_damage, 1.0, false, zone_global_point(zone))


func _apply_hit(base_damage: float, area_mult: float, guarded: bool, hit_pos: Vector2) -> Dictionary:
	var mult := area_mult
	var counter := state == State.RECOVER
	if counter:
		mult *= 1.5
	if state == State.STAGGER:
		mult *= 2.0
	var dmg := base_damage * mult

	hp -= dmg
	_flash = 1.0
	_kick = 1.0
	_update_phase()
	if hp <= 0.0:
		hp = 0.0
		_die()
	elif state == State.TELEGRAPH and not guarded and _stagger_immune <= 0.0:
		_stagger_acc += dmg
		if _stagger_acc >= stagger_threshold:
			_stagger()
	return {"hit": true, "damage": dmg, "guarded": guarded, "counter": counter, "position": hit_pos}


func _stagger() -> void:
	_stagger_acc = 0.0
	state = State.STAGGER
	_timer = stagger_time
	_tele_k = 0.0
	telegraph_ended.emit()


func _update_phase() -> void:
	var frac := hp / max_hp
	var new_phase := 1
	for th in phase_thresholds:
		if frac <= th:
			new_phase += 1
	if new_phase != phase:
		phase = new_phase
		_roar = 1.0
		phase_changed.emit(phase)


func _die() -> void:
	state = State.DYING
	_guard_zones.clear()
	_update_shields()
	telegraph_ended.emit()
	defeated.emit()


# =================================================================== visuals
func _update_shields() -> void:
	for z in 4:
		_shields[z].visible = _guard_zones.has(z)


func _apply_pose() -> void:
	var bob := sin(_t * 1.4) * 6.0
	var dying := state == State.DYING

	var core_pos := _core_rest + Vector2(0.0, bob)
	var core_scale := 1.0 + 0.04 * sin(_t * 2.1) + _roar * 0.12 - _kick * 0.06
	var core_rot := sin(_t * 0.9) * 0.04
	core_pos.y += _kick * 14.0
	var vl_rot := sin(_t * 1.1) * 0.06
	var vr_rot := sin(_t * 1.1 + 1.7) * 0.06
	var vl_scale := 1.0
	var vr_scale := 1.0
	var vl_pos := _vl_rest + Vector2(0.0, bob * 0.5)
	var vr_pos := _vr_rest + Vector2(0.0, bob * 0.5)

	if _attack != null and (state == State.TELEGRAPH or state == State.STRIKE or state == State.RECOVER):
		match _attack.limb:
			0:      # core lunges at you
				core_scale *= 1.0 - 0.10 * _tele_k + 0.45 * _strike_k
				core_pos += Vector2(0.0, -25.0 * _tele_k + 55.0 * _strike_k)
			1:      # left vine rears back left, then sweeps across
				vl_rot += 0.5 * _tele_k - 0.9 * _strike_k
				vl_scale = 1.0 + 0.5 * _strike_k
				vl_pos += Vector2(0.0, -30.0 * _tele_k + 50.0 * _strike_k)
			2:
				vr_rot += -0.5 * _tele_k + 0.9 * _strike_k
				vr_scale = 1.0 + 0.5 * _strike_k
				vr_pos += Vector2(0.0, -30.0 * _tele_k + 50.0 * _strike_k)

	if state == State.STAGGER:
		core_rot += sin(_t * 40.0) * 0.08
	if dying:
		_body.position = _body_rest + Vector2(0.0, _dying_t * 140.0)
		core_pos.y += _dying_t * 160.0
		core_rot += _dying_t * 0.5
		vl_rot += _dying_t * 0.6
		vr_rot -= _dying_t * 0.6
	else:
		_body.position = _body_rest + Vector2(0.0, bob * 0.5)

	_core.position = core_pos
	_core.scale = Vector2.ONE * core_scale
	_core.rotation = core_rot
	_vine_l.position = vl_pos
	_vine_l.rotation = vl_rot
	_vine_l.scale = Vector2.ONE * vl_scale
	_vine_r.position = vr_pos
	_vine_r.rotation = vr_rot
	_vine_r.scale = Vector2.ONE * vr_scale

	# Tint: the limb that is about to strike glows red; hits flash white.
	var warn := Color(1, 1, 1).lerp(Color(1.7, 0.5, 0.5), _tele_k)
	var flash := Color(1, 1, 1).lerp(Color(2.4, 2.4, 2.4), _flash)
	var fade := Color(1, 1, 1, clampf(1.0 - (_dying_t - 1.4) / 1.0, 0.0, 1.0)) if dying else Color.WHITE
	var core_hot := _attack != null and _attack.limb == 0
	var vl_hot := _attack != null and _attack.limb == 1
	var vr_hot := _attack != null and _attack.limb == 2
	_core.modulate = (warn if core_hot else Color.WHITE) * flash * fade
	_vine_l.modulate = (warn if vl_hot else Color.WHITE) * flash * fade
	_vine_r.modulate = (warn if vr_hot else Color.WHITE) * flash * fade
	_body.modulate = flash * fade
