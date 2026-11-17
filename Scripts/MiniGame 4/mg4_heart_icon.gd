class_name MG4HeartIcon
extends Control

const FILLED := Color(0.95, 0.2, 0.3)
const EMPTY := Color(0.2, 0.2, 0.25, 0.85)

@onready var _fill: Polygon2D = $Fill


func set_filled(filled: bool) -> void:
	_fill.color = FILLED if filled else EMPTY
