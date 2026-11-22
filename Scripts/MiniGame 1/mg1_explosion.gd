class_name MG1Explosion
extends Node2D
## The blast sphere: a glowing fireball that expands to `radius`, plus a shockwave ring and
## sparks. The minigame applies the area damage; this is just the look.

const DURATION := 0.55

var radius := 110.0

var _t := 0.0


func _process(delta: float) -> void:
	_t += delta
	if _t >= DURATION:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var k := _t / DURATION
	var grow := 1.0 - pow(1.0 - minf(k * 2.4, 1.0), 3.0)         # bursts out fast, then lingers
	var r := radius * grow
	var fade := 1.0 - smoothstep(0.3, 1.0, k)

	# Glowing sphere: layered discs from a red-orange rim to a white-hot core.
	for i in 6:
		var f := float(i) / 5.0
		var col := Color(1.0, 0.35, 0.08).lerp(Color(1.0, 0.98, 0.8), f)
		draw_circle(Vector2.ZERO, r * (1.0 - f * 0.78), Color(col.r, col.g, col.b, fade * (0.16 + 0.14 * f)))
	draw_circle(Vector2(-r * 0.18, -r * 0.22), r * 0.22, Color(1.0, 1.0, 0.95, fade * 0.35))   # specular highlight

	# Shockwave ring at the true blast radius.
	var ring := radius * (0.35 + 0.65 * minf(k * 1.6, 1.0))
	draw_arc(Vector2.ZERO, ring, 0.0, TAU, 56, Color(1.0, 0.92, 0.7, (1.0 - k) * 0.85), 4.0 * (1.0 - k) + 1.0, true)

	# Sparks.
	for i in 14:
		var a := TAU * float(i) / 14.0 + sin(float(i) * 12.9898) * 0.25
		var dir := Vector2.from_angle(a)
		var d := radius * (0.45 + 0.75 * minf(k * 1.4, 1.0)) * (0.8 + 0.2 * sin(float(i) * 7.3))
		draw_line(dir * d * 0.72, dir * d, Color(1.0, 0.85, 0.5, (1.0 - k) * 0.9), 2.5)
