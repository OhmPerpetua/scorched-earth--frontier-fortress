extends Node2D
## Spawns zombies off-screen to the right of the player. Spawning ramps up over time:
## the gap between spawns shrinks, later spawns can come in pairs, and some zombies are
## "overgrown" (tougher). There is a cap on how many can be alive at once.

@export var enemy_scene: PackedScene
## Where spawned zombies are added (the minigame's Actors node). Defaults to this node's parent.
@export var spawn_parent_path: NodePath

@export_group("Difficulty")
@export var start_interval: float = 1.2          ## seconds between spawns at the start
@export var min_interval: float = 0.55            ## ...and after ramp_time seconds
@export var ramp_time: float = 150.0
@export var max_alive: int = 18
@export var initial_wave: int = 5                ## zombies already on their way at the start
@export var tough_after: float = 45.0            ## overgrown zombies start appearing after this
@export_range(0.0, 1.0) var tough_chance_max: float = 0.35
@export var double_spawn_after: float = 90.0
@export_range(0.0, 1.0) var double_spawn_chance: float = 0.25

@onready var timer: Timer = $SpawnTimer

var _elapsed: float = 0.0
var _running: bool = false

func _ready() -> void:
	timer.one_shot = true
	timer.timeout.connect(_on_spawn_timer_timeout)

func start_spawning() -> void:
	_elapsed = 0.0
	_running = true
	timer.start(start_interval)
	var player := get_tree().get_first_node_in_group("player") as Player
	if is_instance_valid(player):
		for i in initial_wave:
			# Just off-screen, spread out so they arrive one after another.
			_spawn_one(player, -650.0 + i * 170.0)

func stop_spawning() -> void:
	_running = false
	timer.stop()

func _process(delta: float) -> void:
	if _running:
		_elapsed += delta

func _on_spawn_timer_timeout() -> void:
	if not _running:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if not is_instance_valid(player) or player.health <= 0:
		stop_spawning()
		return

	var alive := get_tree().get_nodes_in_group("enemies").size()
	if alive < max_alive:
		_spawn_one(player, 0.0)
		if _elapsed >= double_spawn_after and randf() < double_spawn_chance and alive + 1 < max_alive:
			_spawn_one(player, 140.0)

	var t := clampf(_elapsed / ramp_time, 0.0, 1.0)
	timer.start(lerpf(start_interval, min_interval, t))

func _spawn_one(player: Player, extra_x: float) -> void:
	var spawn_x := player.global_position.x + 1800.0 + extra_x
	var spawn_y := player.global_position.y - randf_range(100.0, 300.0)

	var enemy := enemy_scene.instantiate() as Enemy
	if _elapsed >= tough_after:
		var ramp := clampf((_elapsed - tough_after) / maxf(ramp_time, 1.0), 0.0, 1.0)
		enemy.tough = randf() < lerpf(0.1, tough_chance_max, ramp)

	var parent := get_node_or_null(spawn_parent_path)
	if parent == null:
		parent = get_parent()
	parent.add_child(enemy)
	enemy.global_position = Vector2(spawn_x, spawn_y)
