class_name MG4Wave
extends Node2D
## A group of enemies that all fly the SAME path. Put one under a Stage scene, then:
##  1. Edit the child "Path" (Path2D): add / drag curve points on the canvas.
##     The first point is where enemies appear (above the top edge, y < 0 is fine),
##     the last point is where the path ends. Playfield is x 0..576, y 0..768.
##  2. Pick the enemy_scene and set count / spawn_interval / speed.
##  3. Set start_time (seconds into the stage).
## After the path ends an enemy keeps flying along the last direction (or waits
## hold_at_end seconds first, shooting) until it leaves the screen.

@export var start_time := 0.0
@export var enemy_scene: PackedScene
@export var count := 5
@export var spawn_interval := 0.5
@export var speed := 180.0                        ## px/s along the path (overrides the enemy's own speed)
@export_enum("None", "Mirrored", "Alternate") var mirror_mode := 0   ## flip the path left<->right (Alternate: every other enemy)
@export var x_offset := 0.0                       ## shifts the whole path sideways
@export var hold_at_end := 0.0                    ## seconds each enemy waits at the end of the path

var game
var _spawned := 0
var _timer := 0.0
var _path: Path2D


func _ready() -> void:
	_path = get_node_or_null("Path") as Path2D
	set_process(false)


func begin(p_game) -> void:
	game = p_game
	_spawned = 0
	_timer = 0.0
	set_process(true)


func cancel() -> void:
	_spawned = count
	set_process(false)


func _process(delta: float) -> void:
	_timer -= delta
	while _timer <= 0.0 and _spawned < count:
		_spawn_one(_spawned)
		_spawned += 1
		_timer += spawn_interval
	if _spawned >= count:
		set_process(false)


func _spawn_one(index: int) -> void:
	if enemy_scene == null:
		return
	var e := enemy_scene.instantiate() as MG4Enemy
	var mirror := mirror_mode == 1 or (mirror_mode == 2 and index % 2 == 1)
	var curve: Curve2D = null
	var xform := global_transform
	if _path != null:
		curve = _path.curve
		xform = _path.global_transform
	e.setup_path(curve, xform, speed, mirror, x_offset, hold_at_end)
	game.add_enemy(e)
