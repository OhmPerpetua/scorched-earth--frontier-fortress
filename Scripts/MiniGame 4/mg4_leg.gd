class_name MG4Leg
extends Node2D
## One mech leg built from RIGID pieces (nothing is stretched or deformed):
##   Upper (hip -> knee), Lower (knee -> foot), Knee joint with a sideways jet, Foot.
## A two-bone IK solve places the knee every frame, so the leg bends at the knee and
## flexes as the foot is dragged around by sliding. The knee always bends OUTWARD
## (sideways), like in the design sketch.
##
## Rest pose is given for one quadrant and mirrored by `side`, so all four legs share it.

@export var side := Vector2(-1, -1)          ## x: -1 left / +1 right,  y: -1 front / +1 back
@export_group("Rest pose (positive quadrant, in pixels from the mech centre)")
@export var hip := Vector2(9, 9)
@export var knee_rest := Vector2(28, 17)
@export var foot_rest := Vector2(24, 32)
@export_group("Behaviour")
@export var foot_drag := 16.0                ## how far sliding drags the foot (px at full drag)
@export var nozzle_offset := 9.0             ## how far the jet flame starts out from the knee
@export var piece_overlap := 8.0             ## extra length of the leg pieces so joints hide the seams

var _l1 := 1.0
var _l2 := 1.0

@onready var _jet: MG4JetFlame = $Jet
@onready var _lower: Sprite2D = $Lower
@onready var _upper: Sprite2D = $Upper
@onready var _knee: Sprite2D = $Knee
@onready var _foot: Sprite2D = $Foot


func _ready() -> void:
	var h := hip * side
	var k := knee_rest * side
	var f := foot_rest * side
	_l1 = h.distance_to(k)
	_l2 = k.distance_to(f)
	# Fit each piece to its (constant) bone length once; the pieces are never stretched afterwards.
	_upper.scale.x = (_l1 + piece_overlap) / _upper.texture.get_width()
	_lower.scale.x = (_l2 + piece_overlap) / _lower.texture.get_width()
	_knee.flip_h = side.x < 0.0     # the knee texture's nozzle points right
	pose(Vector2.ZERO, 0.0)


## drag: the player's spring-smoothed drag vector (the feet trail along it).
## thrust: smoothed horizontal input, -1..1 (jets fire against it).
func pose(drag: Vector2, thrust: float) -> void:
	var h := hip * side
	var foot := foot_rest * side + drag * foot_drag
	var to_foot := foot - h
	var dist := to_foot.length()
	var dir := to_foot / dist if dist > 0.001 else Vector2(side.x, side.y).normalized()
	dist = clampf(dist, absf(_l1 - _l2) + 0.5, _l1 + _l2 - 0.5)   # the leg can't over-stretch
	foot = h + dir * dist

	# Two-bone IK: intersection of the two bone circles; pick the outward (sideways) solution.
	var a := (_l1 * _l1 - _l2 * _l2 + dist * dist) / (2.0 * dist)
	var height := sqrt(maxf(_l1 * _l1 - a * a, 0.0))
	var perp := Vector2(-dir.y, dir.x)
	var knee_a := h + dir * a + perp * height
	var knee_b := h + dir * a - perp * height
	var knee := knee_a if knee_a.x * side.x > knee_b.x * side.x else knee_b

	_place(_upper, h, knee)
	_place(_lower, knee, foot)
	_knee.position = knee
	_foot.position = foot

	# Jet on the knee, pointing sideways, firing against the strafe direction.
	_jet.position = knee + Vector2(side.x * nozzle_offset, 0.0)
	_jet.set_flame(Vector2(side.x, 0.0), maxf(0.0, -thrust * side.x))


func _place(piece: Sprite2D, from: Vector2, to: Vector2) -> void:
	piece.position = (from + to) * 0.5
	piece.rotation = (to - from).angle()
