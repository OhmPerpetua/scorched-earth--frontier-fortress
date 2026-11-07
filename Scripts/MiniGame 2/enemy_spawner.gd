extends Node2D

@export var enemy_scene: PackedScene
@export var spawn_interval: float = 2.5

@onready var timer: Timer = $SpawnTimer

func _ready() -> void:
	timer.wait_time = spawn_interval
	timer.timeout.connect(_on_spawn_timer_timeout)

func start_spawning() -> void:
	timer.start()

func stop_spawning() -> void:
	timer.stop()

func _on_spawn_timer_timeout() -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	if not is_instance_valid(player): return
	
	if player.health <= 0:
		timer.stop()
		return
		
	var spawn_x := player.global_position.x + 800.0
	var spawn_y := player.global_position.y - randf_range(100.0, 300.0)
	
	var enemy := enemy_scene.instantiate() as Enemy
	get_parent().add_child(enemy)
	enemy.global_position = Vector2(spawn_x, spawn_y)
