class_name MG4JetFlame
extends Node2D
## Placeholder jet fire: two flickering polygons. Call set_flame() every frame:
## dir = where the exhaust points, power = 0..1 (hidden when ~0).

var _power := 0.0
var _flick := 1.0


func set_flame(dir: Vector2, power: float) -> void:
	_power = clampf(power, 0.0, 1.0)
	visible = _power > 0.04
	if dir.length() > 0.001:
		rotation = dir.angle() - PI * 0.5   # the flame polygon points along +Y


func _process(delta: float) -> void:
	if not visible:
		return
	_flick = lerpf(_flick, randf_range(0.8, 1.2), 1.0 - exp(-30.0 * delta))
	scale = Vector2(1.0 + (_flick - 1.0) * 0.6, (0.35 + 1.4 * _power) * _flick)
