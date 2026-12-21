class_name MG1Shatter
extends Node2D
## Death effect for MG1 monsters (see MG1Shatter.tscn): the outlined square breaks into a grid
## of small outlined squares that fly away from the blast, spin, and fade out fast.
## ONE node draws every piece in a single _draw() call, so a kill costs one node instead of
## dozens, and it frees itself after `lifetime` - cheap even on a MEGA KILL.
## Call setup() BEFORE add_child.

@export var grid := 3                  ## pieces per side (3 = 9 pieces)
@export var lifetime := 0.35           ## seconds until it is gone (keep it short)
@export var burst_speed := 240.0       ## outward speed of a piece at scale 1.0 (px/s)
@export var spin := 9.0                ## max rotation speed (rad/s)
@export var gravity := 380.0           ## pieces drop a little as they fly
@export var drag := 3.5                ## how quickly the burst slows down

var _count := 0
var _pos := PackedVector2Array()       # piece offsets from the monster's centre
var _vel := PackedVector2Array()
var _rot := PackedFloat32Array()
var _spin := PackedFloat32Array()
var _piece := 10.0
var _fill := Color.WHITE
var _edge := Color.BLACK
var _edge_px := 2.0
var _k := 1.0                          # size factor: far (small) monsters burst less
var _age := 0.0


## center / blast_pos are in the Effects container's space; side is the monster's on-screen size.
func setup(center: Vector2, side: float, fill: Color, edge: Color, edge_px: float, blast_pos: Vector2) -> void:
	position = center
	_fill = fill
	_edge = edge
	_edge_px = maxf(edge_px, 1.0)
	_k = clampf(side / 70.0, 0.35, 1.6)
	_piece = side / float(grid)
	_count = grid * grid
	_pos.resize(_count)
	_vel.resize(_count)
	_rot.resize(_count)
	_spin.resize(_count)
	var i := 0
	for gy in grid:
		for gx in grid:
			var off := Vector2((float(gx) + 0.5) / float(grid) - 0.5, (float(gy) + 0.5) / float(grid) - 0.5) * side
			# Fly away from the blast centre, with a bit of scatter.
			var away := center + off - blast_pos
			if away.length_squared() < 1.0:
				away = Vector2.from_angle(randf() * TAU)
			var dir := away.normalized().rotated(randf_range(-0.5, 0.5))
			_pos[i] = off
			_vel[i] = dir * burst_speed * _k * randf_range(0.6, 1.2)
			_rot[i] = randf_range(-0.3, 0.3)
			_spin[i] = randf_range(-spin, spin)
			i += 1


func _process(delta: float) -> void:
	_age += delta
	if _age >= lifetime:
		queue_free()
		return
	var damp := exp(-drag * delta)
	var g := gravity * _k * delta
	for i in _count:
		_vel[i] = _vel[i] * damp + Vector2(0.0, g)
		_pos[i] += _vel[i] * delta
		_rot[i] += _spin[i] * delta
	# Fully visible for the first 30%, then a quick fade.
	modulate.a = 1.0 - smoothstep(0.3, 1.0, _age / lifetime)
	queue_redraw()


func _draw() -> void:
	var s := _piece * (1.0 - 0.35 * (_age / lifetime))   # pieces shrink a little as they fade
	var h := s * 0.5
	var e := minf(_edge_px, h * 0.45)
	for i in _count:
		draw_set_transform(_pos[i], _rot[i])
		draw_rect(Rect2(-h, -h, s, s), _edge)
		draw_rect(Rect2(-h + e, -h + e, s - e * 2.0, s - e * 2.0), _fill)
