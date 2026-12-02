class_name MG2Burst
extends Node2D
## Blood and torn leaves flying out of a zombie. Hand-drawn particles; frees itself.

@export var count: int = 12
@export var life: float = 0.75
@export var speed_min: float = 90.0
@export var speed_max: float = 340.0
@export var gravity: float = 900.0
@export var blood_color: Color = Color(0.45, 0.05, 0.08)
@export var leaf_color: Color = Color(0.3, 0.62, 0.22)
@export_range(0.0, 1.0) var leaf_ratio: float = 0.4

var _leaf_shape := PackedVector2Array([Vector2(-5, 0), Vector2(-1, -3), Vector2(6, 0), Vector2(-1, 3)])

var _pos := PackedVector2Array()
var _vel := PackedVector2Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _size := PackedFloat32Array()
var _is_leaf := PackedByteArray()
var _t: float = 0.0

func _ready() -> void:
	z_index = 9
	for i in count:
		var angle := randf_range(-PI * 0.95, -PI * 0.05)
		_pos.append(Vector2.ZERO)
		_vel.append(Vector2.from_angle(angle) * randf_range(speed_min, speed_max))
		_rot.append(randf() * TAU)
		_spin.append(randf_range(-9.0, 9.0))
		_size.append(randf_range(0.7, 1.5))
		_is_leaf.append(1 if randf() < leaf_ratio else 0)

func _process(delta: float) -> void:
	_t += delta
	if _t >= life:
		queue_free()
		return
	for i in _pos.size():
		_vel[i] += Vector2(0.0, gravity) * delta
		_pos[i] += _vel[i] * delta
		_rot[i] += _spin[i] * delta
	queue_redraw()

func _draw() -> void:
	var fade := 1.0 - smoothstep(0.5, 1.0, _t / life)
	for i in _pos.size():
		if _is_leaf[i] == 1:
			draw_set_transform(_pos[i], _rot[i], Vector2.ONE * _size[i])
			draw_colored_polygon(_leaf_shape, Color(leaf_color.r, leaf_color.g, leaf_color.b, fade))
		else:
			draw_set_transform(_pos[i], 0.0, Vector2.ONE)
			draw_circle(Vector2.ZERO, 2.6 * _size[i], Color(blood_color.r, blood_color.g, blood_color.b, fade))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
