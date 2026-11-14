class_name MG3ExpGem
extends Node2D
## Experience pickup (ExpGem.tscn). Gets pulled toward the mech inside its pickup radius.

const COLLECT_RADIUS := 14.0

var value := 1
var _speed := 0.0
var _attracted := false

@onready var _player := get_tree().get_first_node_in_group("mg3_player") as MG3Player


func _ready() -> void:
	# Bigger gems for bigger values.
	scale = Vector2.ONE * clampf(0.9 + float(value) * 0.05, 1.0, 2.2)


func _process(delta: float) -> void:
	if _player == null or not _player.alive:
		return
	var d := position.distance_to(_player.position)
	if _attracted or d < _player.pickup_radius:
		_attracted = true
		_speed = minf(_speed + 1500.0 * delta, 900.0)
		position = position.move_toward(_player.position, _speed * delta)
		if position.distance_to(_player.position) < COLLECT_RADIUS:
			_player.collect_xp(value)
			queue_free()
