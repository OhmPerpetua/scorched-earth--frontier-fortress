class_name ParasiteVines
extends Node2D
## A cluster of parasitic ivy (a scene made of Line2D vines, wound marks and leaf "hands").
## It only animates the leaf-hands: they flex slowly, as if they were still digging in.
## Mark the leaf-hand nodes with the group "leaf_hands". The cluster root is in the group
## "ragdoll_decor" so it follows its bone when the zombie turns into a ragdoll.

@export var twitch_speed: float = 2.2
@export var twitch_amount: float = 0.14

var _hands: Array[Node2D] = []
var _base_rot := PackedFloat32Array()
var _phase := PackedFloat32Array()
var _t: float = 0.0

func _ready() -> void:
	for c in get_children():
		if c.is_in_group("leaf_hands"):
			_hands.append(c as Node2D)
			_base_rot.append((c as Node2D).rotation)
			_phase.append(randf() * TAU)

func _process(delta: float) -> void:
	_t += delta * twitch_speed
	for i in _hands.size():
		_hands[i].rotation = _base_rot[i] + sin(_t + _phase[i]) * twitch_amount
		_hands[i].scale = Vector2.ONE * (1.0 + 0.07 * sin(_t * 1.7 + _phase[i]))
