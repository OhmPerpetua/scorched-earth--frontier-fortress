class_name MG1Crosshair
extends Node2D
## Crosshair that also previews the blast sphere: the ring is the area your shell will damage
## at this height on the field (it shrinks toward the horizon). Dims while the cannon reloads.

var blast_radius := 110.0
var ready_to_fire := true


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var col := Color(1, 1, 1, 0.9) if ready_to_fire else Color(1.0, 0.4, 0.35, 0.75)
	draw_circle(Vector2.ZERO, blast_radius, Color(col.r, col.g, col.b, 0.05))
	draw_arc(Vector2.ZERO, blast_radius, 0.0, TAU, 64, Color(col.r, col.g, col.b, 0.4), 2.0, true)
	draw_circle(Vector2.ZERO, 2.5, col)
	for i in 4:
		var dir := Vector2.from_angle(PI * 0.5 * float(i))
		draw_line(dir * 7.0, dir * 15.0, col, 2.0)
