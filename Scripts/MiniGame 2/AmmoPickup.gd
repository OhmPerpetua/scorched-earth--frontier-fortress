extends Area2D
## Shotgun shell pickup: bobs in place and blinks before it despawns.

@onready var despawn_timer: Timer = $DespawnTimer
@onready var visual: Node2D = $Visual

var _t: float = 0.0

func _ready() -> void:
	despawn_timer.timeout.connect(queue_free)
	body_entered.connect(_on_body_entered)
	_t = randf() * TAU

func _process(delta: float) -> void:
	_t += delta * 4.0
	visual.position.y = sin(_t) * 3.0
	visual.rotation = sin(_t * 0.5) * 0.15
	# Blink during the last 3 seconds
	visual.visible = despawn_timer.time_left > 3.0 or int(despawn_timer.time_left * 8.0) % 2 == 0

func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		# Attempt to add ammo. If it succeeds (player isn't full), delete the pickup
		if body.add_ammo(1):
			queue_free()
