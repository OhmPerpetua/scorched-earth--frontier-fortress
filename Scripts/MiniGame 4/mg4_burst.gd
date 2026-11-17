class_name MG4Burst
extends Node2D
## Tiny explosion ring effect. Frees itself.

@export var max_radius := 40.0
@export var duration := 0.4
@export var color := Color(1.0, 0.7, 0.3)

var _t := 0.0


func _ready() -> void:
	z_index = 6


func _process(delta: float) -> void:
	_t += delta
	if _t >= duration:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / duration
	var r := max_radius * (1.0 - pow(1.0 - k, 3.0))
	draw_circle(Vector2.ZERO, r * 0.8, Color(color.r, color.g, color.b, 0.35 * (1.0 - k)))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 32, Color(1.0, 1.0, 0.8, 1.0 - k), 3.0, true)
