class_name MG1Shell
extends Node2D
## The cannon shell: flies from the barrel to the aimed point, shrinking to fake distance,
## then reports where it landed so the minigame can detonate the blast there.

signal landed(pos: Vector2)

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _dur := 0.12
var _t := 0.0


func setup(from: Vector2, to: Vector2, duration: float) -> void:
	_from = from
	_to = to
	_dur = maxf(duration, 0.02)
	position = from


func _process(delta: float) -> void:
	_t += delta
	var k := clampf(_t / _dur, 0.0, 1.0)
	position = _from.lerp(_to, k)
	scale = Vector2.ONE * lerpf(1.0, 0.4, k)
	queue_redraw()
	if k >= 1.0:
		landed.emit(_to)
		queue_free()


func _draw() -> void:
	var back := (_from - _to).normalized() * 46.0
	draw_line(Vector2.ZERO, back, Color(1.0, 0.7, 0.3, 0.55), 6.0)
	draw_line(Vector2.ZERO, back * 0.55, Color(1.0, 0.95, 0.7, 0.9), 3.0)
	draw_circle(Vector2.ZERO, 11.0, Color(1.0, 0.55, 0.15, 0.35))
	draw_circle(Vector2.ZERO, 7.0, Color(1.0, 0.8, 0.35))
	draw_circle(Vector2.ZERO, 3.5, Color(1.0, 1.0, 0.9))
