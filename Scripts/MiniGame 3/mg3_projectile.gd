class_name MG3Projectile
extends Node2D
## Used by PlayerBullet.tscn (friendly = true) and EnemyBullet.tscn (friendly = false).
## Spawned by the minigame, which sets game / velocity / damage before add_child.

@export var friendly := true
@export var radius := 4.0
@export var life := 1.1

var game                          # minigame_3.gd
var velocity := Vector2.ZERO
var damage := 1.0


func _ready() -> void:
	rotation = velocity.angle()


func _process(delta: float) -> void:
	life -= delta
	if life <= 0.0:
		queue_free()
		return
	position += velocity * delta

	if friendly:
		if game.hit_enemy_at(position, radius, damage):
			queue_free()
	else:
		var p: MG3Player = game.player
		if p != null and p.alive and position.distance_to(p.position) < radius + MG3Player.RADIUS:
			p.take_hit()
			queue_free()   # bullet is absorbed even during i-frames
