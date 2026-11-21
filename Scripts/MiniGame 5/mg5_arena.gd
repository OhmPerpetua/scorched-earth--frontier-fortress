class_name MG5Arena
extends Node2D
## Scrolling swamp backdrop: three horizontally seamless layers at different speeds.
## The minigame calls scroll_by() while the mech "turns around" to face the next boss.

const W := 1280.0

@export var far_factor := 0.12
@export var mid_factor := 0.45
@export var ground_factor := 1.0

var offset_x := 0.0

@onready var _far: Control = $Far
@onready var _mid: Control = $Mid
@onready var _ground: Control = $Ground


func _ready() -> void:
	_apply()


func scroll_by(dx: float) -> void:
	offset_x += dx
	_apply()


func _apply() -> void:
	_far.position.x = -W + fposmod(offset_x * far_factor, W)
	_mid.position.x = -W + fposmod(offset_x * mid_factor, W)
	_ground.position.x = -W + fposmod(offset_x * ground_factor, W)
