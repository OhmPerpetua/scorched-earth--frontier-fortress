class_name MG1Scenery
extends Node2D
## Sky, drifting clouds, distant ruins and the ground plane. The horizon height lives HERE
## (horizon_ratio) and the minigame reads it, so there is a single place to change it.

const DESIGN := Vector2(1280, 720)

@export var horizon_ratio := 0.15
@export var cloud_speed := 5.0

var _cloud_x := 0.0
var _parallax := 0.0

@onready var _sky: Sprite2D = $Sky
@onready var _clouds: Control = $Clouds
@onready var _mountains: Control = $Mountains
@onready var _ground: Sprite2D = $Ground


func horizon_y() -> float:
	return DESIGN.y * horizon_ratio


func _ready() -> void:
	var h := horizon_y()
	_ground.position = Vector2(0.0, h)
	_mountains.position.y = h - 66.0
	_clouds.position.y = maxf(h - 100.0, 0.0)


## -1..1, from the mouse position: nudges the far layers for a little depth.
func set_parallax(value: float) -> void:
	_parallax = value


func _process(delta: float) -> void:
	_cloud_x += cloud_speed * delta
	_clouds.position.x = -1280.0 + fposmod(_cloud_x + _parallax * 6.0, 1280.0)
	_mountains.position.x = -1280.0 + _parallax * 14.0
