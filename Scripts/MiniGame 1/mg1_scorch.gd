class_name MG1Scorch
extends Node2D
## Burn mark left on the ground by a blast. Flattened to sit on the ground plane; fades out.

const LIFE := 3.5

var radius := 110.0

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= LIFE:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var fade := 1.0 - smoothstep(LIFE * 0.45, LIFE, _t)
	var pts := PackedVector2Array()
	var glow_pts := PackedVector2Array()
	for i in 24:
		var a := TAU * float(i) / 24.0
		var wobble := 0.9 + 0.1 * sin(a * 5.0)
		pts.append(Vector2(cos(a), sin(a) * 0.42) * radius * 0.82 * wobble)
		glow_pts.append(Vector2(cos(a), sin(a) * 0.42) * radius * 0.45)
	draw_colored_polygon(pts, Color(0.04, 0.03, 0.02, 0.55 * fade))
	var glow := maxf(0.0, 1.0 - _t / 0.9)
	if glow > 0.01:
		draw_colored_polygon(glow_pts, Color(1.0, 0.5, 0.1, 0.5 * glow))
