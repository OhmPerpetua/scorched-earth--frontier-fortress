extends Area2D

@onready var despawn_timer: Timer = $DespawnTimer

func _ready() -> void:
	despawn_timer.timeout.connect(queue_free)
	body_entered.connect(_on_body_entered)

func _on_body_entered(body: Node2D) -> void:
	if body is Player:
		# Attempt to add ammo. If it succeeds (player isn't full), delete the pickup
		if body.add_ammo(1):
			queue_free()