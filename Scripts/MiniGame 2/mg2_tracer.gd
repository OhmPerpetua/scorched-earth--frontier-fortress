class_name MG2Tracer
extends Node2D
## One shotgun pellet's streak, plus a spark where it lands. The node sits at the origin of
## its parent (the minigame's Actors node), so it draws in world coordinates. Frees itself.

const SPEED := 4500.0
const SPARK_TIME := 0.14

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _hit_enemy := false
var _dur := 0.05
var _t := 0.0

func setup(from: Vector2, to: Vector2, hit_enemy: bool) -> void:
	_from = from
	_to = to
	_hit_enemy = hit_enemy
	_dur = maxf(from.distance_to(to) / SPEED, 0.02)

func _ready() -> void:
	z_index = 7

func _process(delta: float) -> void:
	_t += delta
	if _t >= _dur + SPARK_TIME:
		queue_free()
		return
	queue_redraw()

func _draw() -> void:
	var k := clampf(_t / _dur, 0.0, 1.0)
	if _t < _dur + 0.04:
		var head := _from.lerp(_to, k)
		var tail := _from.lerp(_to, clampf(k - 0.22, 0.0, 1.0))
		draw_line(tail, head, Color(1.0, 0.75, 0.3, 0.7), 3.0)
		draw_line(tail, head, Color(1.0, 0.97, 0.8, 1.0), 1.5)
	if _t >= _dur:
		var s := (_t - _dur) / SPARK_TIME
		var col := Color(0.6, 1.0, 0.45) if _hit_enemy else Color(1.0, 0.9, 0.6)
		for i in 5:
			var dir := Vector2.from_angle(TAU * float(i) / 5.0 + _to.x * 0.01)
			draw_line(_to + dir * (4.0 + 10.0 * s), _to + dir * (8.0 + 16.0 * s), Color(col.r, col.g, col.b, 1.0 - s), 2.0)
