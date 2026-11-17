class_name MG4BossPhase
extends Node2D
## One phase of a boss. Put Emitter nodes under it for this phase's bullet patterns.
## Inactive phases are fully disabled; activate() restarts their emitters.

@export var phase_name := "Phase"
## The phase ends when the boss's hp fraction drops to this value (0 for the last phase).
@export_range(0.0, 1.0) var hp_threshold := 0.66

@export_group("Movement")
@export var anchor_position := Vector2(288, 150)   ## playfield coordinates
@export var move_speed := 320.0
@export var sway_x := 120.0
@export var sway_y := 0.0
@export var sway_frequency := 0.3                  ## cycles per second

@export_group("Minions")
@export var minion_scene: PackedScene
@export var minion_interval := 4.0
@export var max_minions := 3
@export var minion_spawn_offset := Vector2(0, 40)

var _boss                                          # owning MG4Boss
var _minion_timer := 0.0


func _ready() -> void:
	_boss = owner


func activate() -> void:
	process_mode = Node.PROCESS_MODE_INHERIT
	_minion_timer = minion_interval * 0.5
	for c in get_children():
		if c is MG4Emitter:
			(c as MG4Emitter).reset()


func deactivate() -> void:
	process_mode = Node.PROCESS_MODE_DISABLED


func _process(delta: float) -> void:
	if minion_scene == null or _boss == null or _boss.dead:
		return
	_minion_timer -= delta
	if _minion_timer <= 0.0:
		_minion_timer = minion_interval
		if _boss.game.count_minions() < max_minions:
			_boss.game.spawn_minion(minion_scene, _boss.position + minion_spawn_offset)
