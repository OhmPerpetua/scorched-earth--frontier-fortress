class_name MG4Boss
extends "res://Scripts/MiniGame 4/mg4_enemy.gd"
## Boss: enters from the top, then moves through its Phases (children of the Phases node).
## A phase ends when hp falls to its hp_threshold. Each phase owns its own Emitters
## and movement. Switching phase clears bullets and gives a short invulnerable beat.

@export var boss_name := "Boss"

var _phases: Array[MG4BossPhase] = []
var _phase_index := -1
var _entering := true
var _transition := 0.0

@onready var _phase_root: Node = $Phases


func _ready() -> void:
	super()
	is_boss = true
	invulnerable = true
	for c in _phase_root.get_children():
		var ph := c as MG4BossPhase
		if ph != null:
			_phases.append(ph)
			ph.deactivate()


func current_phase_name() -> String:
	if _phase_index >= 0 and _phase_index < _phases.size():
		return _phases[_phase_index].phase_name
	return ""


func _move(delta: float) -> void:
	if _phases.is_empty():
		return
	if _entering:
		var target: Vector2 = _phases[0].anchor_position
		position = position.move_toward(target, _phases[0].move_speed * delta)
		if position.distance_to(target) < 3.0:
			_entering = false
			invulnerable = false
			_enter_phase(0)
		return

	var ph := _phases[_phase_index]
	var sway := _t * TAU * ph.sway_frequency
	var tgt := ph.anchor_position + Vector2(sin(sway) * ph.sway_x, sin(sway * 2.0) * ph.sway_y)
	position = position.move_toward(tgt, ph.move_speed * delta)

	if _transition > 0.0:
		_transition -= delta
		if _transition <= 0.0:
			invulnerable = false
	if _phase_index < _phases.size() - 1 and hp / max_hp <= ph.hp_threshold:
		_enter_phase(_phase_index + 1)


func _enter_phase(index: int) -> void:
	if _phase_index >= 0:
		_phases[_phase_index].deactivate()
	_phase_index = index
	_phases[index].activate()
	if index > 0:
		game.clear_enemy_bullets()
		invulnerable = true
		_transition = 1.2
		_flash = 1.0


func _check_bounds() -> void:
	pass   # bosses never leave


func die() -> void:
	for ph in _phases:
		ph.deactivate()
	super()
