class_name MG3PulseRing
extends Node2D
## Expanding ring effect for the Pulse Emitter. Frees itself when done.

const DURATION := 0.35

var max_radius := 200.0
var _t := 0.0


func _ready() -> void:
	z_index = -2


func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / DURATION
	var r := max_radius * (1.0 - pow(1.0 - k, 3.0))
	draw_circle(Vector2.ZERO, r, Color(0.4, 0.9, 1.0, 0.12 * (1.0 - k)))
	draw_arc(Vector2.ZERO, r, 0.0, TAU, 96, Color(0.5, 0.95, 1.0, 1.0 - k), 4.0, true)
