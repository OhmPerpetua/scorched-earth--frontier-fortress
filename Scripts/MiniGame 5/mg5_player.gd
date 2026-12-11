class_name MG5Player
extends Node2D
## The giant mech seen from the cockpit: two arms, dodging, and a BODY DAMAGE system.
##
## Parts: HEAD (cockpit), CORE (torso), ARM_L, ARM_R - each has its own hp.
##  - Head or core destroyed, or both arms destroyed  => game over.
##  - Damaged arms punch slower and weaker; a destroyed arm hangs limp.
##  - Damaged core makes dodging recover slower. Damaged head cracks / glitches the view.
##
## Controls: W A S D = left arm, I J K L = right arm. Each key swings that arm in a direction, and
## the direction is a technique: up = uppercut, down = hammer strike, and sideways a hook (out to the
## arm's own side) or a backhand (back across the body). Nothing is aimed: the swing is a slash through
## the air and the boss is hit wherever the slash crosses its face. Q / O = lean left / right.
## BLOCK: press D and J together (the two "inside" keys) and hold: both arms come up and absorb
## most of any blockable hit (the arms take the damage). Idle arms do NOT guard. Holding drains a
## guard meter; a block raised just before impact is a PARRY (no damage); an empty meter = GUARD BREAK.

signal part_changed(part: int, hp: float, max_hp: float)
signal damaged(part: int, amount: float, outcome: String)    # outcome: "hit" or "blocked"
signal avoided(perfect: bool)
signal parried
signal guard_broken
signal slashed(path: PackedVector2Array, power: float, arm_side: int, technique: int)   # the fist's track through the air (global points)
signal destroyed(reason: String)

enum Part { HEAD, CORE, ARM_L, ARM_R }

# physical key -> [arm (0 = left, 1 = right), swing direction (0 UP, 1 RIGHT, 2 DOWN, 3 LEFT)]
const KEYMAP := {
	KEY_W: [0, 0], KEY_D: [0, 1], KEY_S: [0, 2], KEY_A: [0, 3],
	KEY_I: [1, 0], KEY_L: [1, 1], KEY_K: [1, 2], KEY_J: [1, 3],
}

@export_group("Durability")
@export var max_hp := PackedFloat32Array([60.0, 110.0, 80.0, 80.0])   ## HEAD, CORE, ARM_L, ARM_R
@export var guard_absorb := 0.35        ## fraction of a blocked hit that gets through (to the arms)

@export_group("Block  (hold D + J together)")
@export var guard_absorb_single := 0.65 ## with only one working arm the block is weaker
@export var block_chord_window := 0.12  ## D and J pressed within this many seconds start a block (and cancel the punches)
@export var parry_window := 0.2         ## a block raised this late before an impact is a PARRY: no damage at all
@export var block_drain := 0.2          ## guard meter used per second while holding the block
@export var block_regen := 0.35         ## guard meter regained per second while not blocking
@export var block_regen_delay := 0.5
@export var guard_break_time := 1.0     ## arms are stunned this long when the guard meter empties

@export_group("Dodge")
@export var dodge_duration := 0.5
@export var dodge_iframes := 0.4        ## invulnerable (to dodgeable attacks) for this long
@export var dodge_cooldown := 1.0       ## from the moment you press; slower when the core is damaged
@export var perfect_window := 0.22      ## dodging this late before impact counts as PERFECT

var boss                                 # current MG5Boss (set by the minigame)
var input_enabled := false
var alive := true
var lean := 0.0                          # -1..1, smoothed; the minigame shifts the view with it
var hp := PackedFloat32Array([60.0, 110.0, 80.0, 80.0])

var blocking := false
var block_meter := 1.0                   # 0..1 guard meter

var _block_t := 0.0
var _touch_block := false             # both guard buttons held on the touch controls
var _block_stun := 0.0
var _regen_delay := 0.0
var _t_d := -99.0                        # last press times of the two inside keys (for the block chord)
var _t_j := -99.0
var _dodge_dir := 0
var _dodge_t := 99.0
var _dodge_cd := 0.0
var _dodge_cd_max := 1.0

@onready var arm_l: MG5Arm = $ArmL
@onready var arm_r: MG5Arm = $ArmR


func _ready() -> void:
	arm_l.focus_func = _swing_focus
	arm_r.focus_func = _swing_focus
	arm_l.slashed.connect(_on_arm_slash)
	arm_r.slashed.connect(_on_arm_slash)
	reset()


func reset() -> void:
	alive = true
	hp = max_hp.duplicate()
	lean = 0.0
	_dodge_dir = 0
	_dodge_t = 99.0
	_dodge_cd = 0.0
	blocking = false
	block_meter = 1.0
	_block_t = 0.0
	_block_stun = 0.0
	_regen_delay = 0.0
	_t_d = -99.0
	_t_j = -99.0
	_touch_block = false
	arm_l.reset()
	arm_r.reset()
	for p in 4:
		part_changed.emit(p, hp[p], max_hp[p])


## Between bosses: restores a fraction of every part's max hp and revives destroyed arms.
func repair(fraction: float) -> void:
	for p in 4:
		hp[p] = minf(hp[p] + max_hp[p] * fraction, max_hp[p])
		part_changed.emit(p, hp[p], max_hp[p])
	_sync_arm(Part.ARM_L)
	_sync_arm(Part.ARM_R)


func condition() -> float:
	var total := 0.0
	for p in 4:
		total += hp[p] / max_hp[p]
	return total / 4.0


func dodge_ready() -> float:
	return 1.0 - clampf(_dodge_cd / _dodge_cd_max, 0.0, 1.0)


func _sync_arm(part: int) -> void:
	var arm := arm_l if part == Part.ARM_L else arm_r
	arm.set_condition(hp[part] / max_hp[part])
	arm.set_destroyed(hp[part] <= 0.0)


# =================================================================== input
func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled or not alive:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var code := key.physical_keycode
	if code == KEY_Q:
		_dodge(-1)
		return
	if code == KEY_O:
		_dodge(1)
		return
	if not KEYMAP.has(code) or blocking:
		return                      # while blocking the arms are locked up

	# BLOCK chord: the two inside keys, D (left arm) + J (right arm), pressed together.
	var now := Time.get_ticks_msec() / 1000.0
	if code == KEY_D:
		if Input.is_physical_key_pressed(KEY_J) and now - _t_j <= block_chord_window and _can_block():
			_start_block()
			return
		_t_d = now
	elif code == KEY_J:
		if Input.is_physical_key_pressed(KEY_D) and now - _t_d <= block_chord_window and _can_block():
			_start_block()
			return
		_t_j = now

	var map: Array = KEYMAP[code]
	var arm := arm_l if map[0] == 0 else arm_r
	arm.try_punch(map[1])


# =================================================================== touch controls
## Same as pressing a punch key: arm 0 = left, 1 = right; direction 0 UP, 1 RIGHT, 2 DOWN, 3 LEFT.
func touch_swing(arm_index: int, direction: int) -> void:
	if not input_enabled or not alive or blocking:
		return                      # while blocking the arms are locked up
	var arm := arm_l if arm_index == 0 else arm_r
	arm.try_punch(direction)


## Same as Q (-1) / O (1).
func touch_dodge(direction: int) -> void:
	if not input_enabled or not alive:
		return
	_dodge(direction)


## Both guard buttons held = block (same as holding D + J); letting go of either ends it.
func set_touch_block(held: bool) -> void:
	_touch_block = held
	if held and input_enabled and alive and not blocking and _can_block():
		_start_block()


# =================================================================== blocking
func _can_block() -> bool:
	return _block_stun <= 0.0 and block_meter >= 0.12 and (arm_l.alive or arm_r.alive)


func _start_block() -> void:
	blocking = true
	_block_t = 0.0
	arm_l.cancel_punch()
	arm_r.cancel_punch()
	arm_l.set_blocking(true)
	arm_r.set_blocking(true)


func _end_block() -> void:
	blocking = false
	_regen_delay = block_regen_delay
	arm_l.set_blocking(false)
	arm_r.set_blocking(false)


## The guard meter ran out: the arms sag and can't punch or block for a moment.
func _break_guard() -> void:
	blocking = false
	_block_stun = guard_break_time
	_regen_delay = 1.0
	arm_l.stun(guard_break_time)
	arm_r.stun(guard_break_time)
	guard_broken.emit()


func _dodge(dir: int) -> void:
	if _dodge_cd > 0.0:
		return
	_dodge_dir = dir
	_dodge_t = 0.0
	_dodge_cd_max = dodge_cooldown * (1.0 + (1.0 - hp[Part.CORE] / max_hp[Part.CORE]))
	_dodge_cd = _dodge_cd_max


func _process(delta: float) -> void:
	_dodge_t += delta
	_dodge_cd = maxf(0.0, _dodge_cd - delta)
	var target_lean := 0.0
	if _dodge_dir != 0 and _dodge_t < dodge_duration:
		var k := _dodge_t / dodge_duration
		target_lean = float(_dodge_dir) * smoothstep(0.0, 0.25, k) * (1.0 - smoothstep(0.7, 1.0, k))
	lean = lerpf(lean, target_lean, 1.0 - exp(-18.0 * delta))

	if blocking:
		_block_t += delta
		block_meter = maxf(0.0, block_meter - block_drain * delta)
		if not alive or not input_enabled:
			_end_block()
		elif block_meter <= 0.0:
			_break_guard()
		elif not (_touch_block or (Input.is_physical_key_pressed(KEY_D) and Input.is_physical_key_pressed(KEY_J))):
			_end_block()      # released one of the keys
	else:
		_block_stun = maxf(0.0, _block_stun - delta)
		_regen_delay = maxf(0.0, _regen_delay - delta)
		if _regen_delay <= 0.0:
			block_meter = minf(1.0, block_meter + block_regen * delta)


# =================================================================== swings
## Where the arms place their swings: around the boss's face. It only places them, nothing is aimed at.
func _swing_focus() -> Vector2:
	if boss != null and is_instance_valid(boss):
		return boss.face_global_position()
	return Vector2.INF


func _on_arm_slash(path: PackedVector2Array, power: float, arm_side: int, technique: int) -> void:
	slashed.emit(path, power, arm_side, technique)


# =================================================================== taking damage
## Called by the boss when an attack lands. Returns "perfect", "dodged", "parry", "blocked" or "hit".
func receive_attack(lane: int, dmg: float, target: int, unblockable: bool, undodgeable: bool) -> String:
	if not alive:
		return "none"

	# 1. Dodge: lean AWAY from the lane (centre attacks can be dodged either way).
	if not undodgeable and _dodge_dir != 0 and _dodge_t < dodge_iframes:
		var avoids := lane == 1 or (lane == 0 and _dodge_dir > 0) or (lane == 2 and _dodge_dir < 0)
		if avoids:
			var perfect := _dodge_t <= perfect_window
			avoided.emit(perfect)
			return "perfect" if perfect else "dodged"

	# 2. Block: both arms up (D + J held) soak the hit. Raised just before impact = PARRY.
	if not unblockable and blocking and (arm_l.alive or arm_r.alive):
		if _block_t <= parry_window:
			parried.emit()
			return "parry"
		var living: Array[MG5Arm] = []
		if arm_l.alive:
			living.append(arm_l)
		if arm_r.alive:
			living.append(arm_r)
		var soaked := dmg * (guard_absorb if living.size() == 2 else guard_absorb_single)
		for arm in living:
			_damage_part(Part.ARM_L if arm == arm_l else Part.ARM_R, soaked / float(living.size()))
		block_meter = maxf(0.0, block_meter - clampf(dmg * 0.012, 0.05, 0.4))
		damaged.emit(-1, soaked, "blocked")
		if block_meter <= 0.0 and blocking:
			_break_guard()
		return "blocked"

	# 3. It lands on the target part.
	var part := _target_part(target, lane)
	damaged.emit(part, dmg, "hit")
	_damage_part(part, dmg)
	return "hit"


func _target_part(target: int, lane: int) -> int:
	match target:
		0: return Part.HEAD
		1: return Part.CORE
	if lane == 0:
		return Part.ARM_L
	if lane == 2:
		return Part.ARM_R
	return Part.ARM_L if randf() < 0.5 else Part.ARM_R


func _damage_part(part: int, amount: float) -> void:
	if not alive:
		return
	if (part == Part.ARM_L or part == Part.ARM_R) and hp[part] <= 0.0:
		part = Part.CORE        # a limp arm can't take more: the shot goes through to the core
		amount *= 0.6
	hp[part] = maxf(0.0, hp[part] - amount)
	part_changed.emit(part, hp[part], max_hp[part])
	if part == Part.ARM_L or part == Part.ARM_R:
		_sync_arm(part)
		(arm_l if part == Part.ARM_L else arm_r).flash()
	_check_destroyed()


func _check_destroyed() -> void:
	var reason := ""
	if hp[Part.HEAD] <= 0.0:
		reason = "Cockpit destroyed"
	elif hp[Part.CORE] <= 0.0:
		reason = "Core breach"
	elif hp[Part.ARM_L] <= 0.0 and hp[Part.ARM_R] <= 0.0:
		reason = "Both arms disabled"
	if reason != "":
		alive = false
		destroyed.emit(reason)
