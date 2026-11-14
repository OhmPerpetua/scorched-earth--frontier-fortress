class_name MG3EnemyData
extends Resource
## One enemy type. Each tier / boss is a .tres file using this script,
## so you can tune them in the inspector.

@export var label := "1"                       ## Text shown on the placeholder square
@export var unlock_time := 0.0                 ## Seconds survived before this tier can spawn
@export var hp := 1.0                          ## Base HP (scaled up over time by the spawner)
@export var speed := 75.0
@export var size := 22.0                       ## Square size in pixels
@export var color := Color.WHITE
@export_range(0.0, 1.0) var shoot_chance := 0.0  ## Chance an individual spawn is a shooter
@export var shoot_interval := 3.0
@export var bullet_speed := 250.0
@export var points := 10                       ## Score for killing it (bosses use the boss bonus instead)
@export var is_boss := false
