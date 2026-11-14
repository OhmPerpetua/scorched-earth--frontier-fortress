class_name MG3Heart
extends Node2D
## Dropped by bosses (HeartPickup.tscn). Never despawns.
## Heals 1 if you're hurt, otherwise raises max health by 1.

const PICKUP_RADIUS := 24.0
const MAGNET_RADIUS := 140.0
const MAGNET_SPEED := 420.0

var _t := 0.0

@onready var _player := get_tree().get_first_node_in_group("mg3_player") as MG3Player


func _process(delta: float) -> void:
	_t += delta
	scale = Vector2.ONE * (1.0 + 0.1 * sin(_t * 5.0))

	if _player == null or not _player.alive:
		return
	var d := position.distance_to(_player.position)
	if d < MAGNET_RADIUS:
		position = position.move_toward(_player.position, MAGNET_SPEED * delta)
	if d < PICKUP_RADIUS + MG3Player.RADIUS:
		_player.collect_heart()
		queue_free()
