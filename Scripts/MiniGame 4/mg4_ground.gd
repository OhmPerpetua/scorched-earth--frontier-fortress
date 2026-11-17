class_name MG4Ground
extends Node2D
## Endless grassland: a big tiled grass rectangle that slides down and wraps every tile
## (the mech is moving forward). A solid green Base sits under it so the ground is
## never empty.

const TILE := 128.0
const REST_TOP := -1408.0     # Grass top offset at scroll 0 (see Ground.tscn)

@export var scroll_speed := 140.0

var _scroll := 0.0

@onready var _grass: Control = $Grass


func _process(delta: float) -> void:
	_scroll = fposmod(_scroll + scroll_speed * delta, TILE)
	_grass.position.y = REST_TOP + _scroll
