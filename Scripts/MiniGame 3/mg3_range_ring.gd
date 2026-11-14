class_name MG3RangeRing
extends Node2D
## White ring showing the mech's attack range. Driven by MG3Player.range_diameter.

@export var diameter := 420.0:
	set(value):
		diameter = value
		queue_redraw()
@export var ring_color := Color(1, 1, 1, 0.55):
	set(value):
		ring_color = value
		queue_redraw()
@export var line_width := 2.0


func _draw() -> void:
	draw_arc(Vector2.ZERO, diameter * 0.5, 0.0, TAU, 96, ring_color, line_width, true)
