extends Node2D

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"
const TARGET_SCENE := preload("res://Scenes/Minigame 1/MonsterTarget.tscn")

const MAX_ESCAPED := 5
const HORIZON_RATIO := 0.15
const POINTS_PER_HIT := 10
const SPAWN_INTERVAL_MIN := 0.8
const SPAWN_INTERVAL_MAX := 2.0
const FAR_SCALE := 0.4
const NEAR_SCALE := 1.1
const FAR_SPEED := 90.0
const NEAR_SPEED := 200.0
const FAR_MARGIN_BELOW_HORIZON := 40.0
const NEAR_MARGIN_ABOVE_BOTTOM := 200.0
const SPAWN_X_MARGIN := 80.0
const ESCAPE_Y_PADDING := 100.0

@onready var menu: Control = $Menu
@onready var game: Node2D = $Game
@onready var game_over: Control = $GameOver
@onready var targets_container: Node2D = $Game/TargetsContainer
@onready var turret: Node3D = $Game/TurretDisplay/TurretViewport/Turret3D
@onready var crosshair: Node2D = $Game/Crosshair
@onready var score_label: Label = $Game/HUD/ScoreLabel
@onready var escaped_label: Label = $Game/HUD/EscapedLabel
@onready var final_score_label: Label = $GameOver/FinalScoreLabel

@onready var play_button: Button = $Menu/PlayButton
@onready var menu_exit_button: Button = $Menu/ExitButton
@onready var play_again_button: Button = $GameOver/PlayAgainButton
@onready var gameover_exit_button: Button = $GameOver/ExitButton

var score: int = 0
var escaped_count: int = 0
var playing: bool = false
var spawn_timer: float = 0.0
var next_spawn_time: float = 0.0
var rng := RandomNumberGenerator.new()

func _ready():
	rng.randomize()
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	play_again_button.pressed.connect(_start_game)
	gameover_exit_button.pressed.connect(_exit_to_main_world)
	_show_menu()

func _show_menu():
	playing = false
	menu.visible = true
	game.visible = false
	game_over.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_clear_targets()

func _start_game():
	score = 0
	escaped_count = 0
	spawn_timer = 0.0
	next_spawn_time = 0.5
	playing = true
	menu.visible = false
	game.visible = true
	game_over.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	_clear_targets()
	_update_hud()

func _end_game():
	playing = false
	game_over.visible = true
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	final_score_label.text = "Final Score: %d" % score

func _exit_to_main_world():
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)

func _process(delta):
	if not playing:
		return

	var mouse_pos := get_global_mouse_position()
	crosshair.position = mouse_pos
	turret.aim_screen_pos = mouse_pos

	_update_targets()

	spawn_timer += delta
	if spawn_timer >= next_spawn_time:
		spawn_timer = 0.0
		_spawn_target()
		_roll_next_spawn_time()

# ============================================
# TARGET LIFECYCLE (perspective approximation)
# ============================================

func _update_targets():
	# Monsters spawn at the horizon and walk toward the player (down the
	# screen). As their global Y increases they grow toward NEAR_SCALE and
	# speed up toward NEAR_SPEED, giving a cheap but convincing perspective
	# effect. Once past the bottom edge, they count as escaped.
	var vp := get_viewport_rect().size
	var horizon_y := vp.y * HORIZON_RATIO
	var far_y := horizon_y + FAR_MARGIN_BELOW_HORIZON
	var near_y := vp.y - NEAR_MARGIN_ABOVE_BOTTOM
	var escape_y := vp.y + ESCAPE_Y_PADDING
	var y_range := maxf(near_y - far_y, 1.0)

	var difficulty: float = 1.0 + score / 150.0
	var speed_mult := minf(difficulty, 3.0)

	for target in targets_container.get_children():
		if not is_instance_valid(target) or not target.alive:
			continue

		var t: float = clampf((target.global_position.y - far_y) / y_range, 0.0, 1.0)
		target.scale = Vector2.ONE * lerpf(FAR_SCALE, NEAR_SCALE, t)
		target.speed = lerpf(FAR_SPEED, NEAR_SPEED, t) * speed_mult

		if target.global_position.y > escape_y:
			# Meta flag prevents a double-emit in case the target scene
			# also runs its own bounds check.
			if not target.has_meta("escaped"):
				target.set_meta("escaped", true)
				target.escaped.emit(target)
			target.queue_free()

func _roll_next_spawn_time():
	var difficulty: float = 1.0 + score / 200.0
	next_spawn_time = rng.randf_range(
		SPAWN_INTERVAL_MIN / difficulty,
		SPAWN_INTERVAL_MAX / difficulty
	)

func _spawn_target():
	var vp := get_viewport_rect().size
	var horizon_y := vp.y * HORIZON_RATIO
	var spawn_y := horizon_y + FAR_MARGIN_BELOW_HORIZON

	# Random horizontal lane, with margins so monsters aren't cut by
	# the screen edge at full NEAR_SCALE.
	var spawn_x := rng.randf_range(SPAWN_X_MARGIN, vp.x - SPAWN_X_MARGIN)

	var target = TARGET_SCENE.instantiate()
	targets_container.add_child(target)

	target.global_position = Vector2(spawn_x, spawn_y)
	target.scale = Vector2.ONE * FAR_SCALE
	target.direction = Vector2.DOWN

	var difficulty: float = 1.0 + score / 150.0
	target.speed = FAR_SPEED * minf(difficulty, 3.0)

	target.escaped.connect(_on_target_escaped)
	target.hit.connect(_on_target_hit)

# ============================================
# SCORE / HUD
# ============================================

func _on_target_escaped(_target):
	escaped_count += 1
	_update_hud()
	if escaped_count >= MAX_ESCAPED:
		_end_game()

func _on_target_hit(_target):
	score += POINTS_PER_HIT
	_update_hud()

func _update_hud():
	score_label.text = "Score: %d" % score
	escaped_label.text = "Escaped: %d / %d" % [escaped_count, MAX_ESCAPED]

func _clear_targets():
	for child in targets_container.get_children():
		child.queue_free()

# ============================================
# INPUT
# ============================================

func _unhandled_input(event: InputEvent):
	if not playing:
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			_fire()

func _fire():
	turret.fire()

	var world_pos := get_global_mouse_position()
	var best_target = null
	var best_dist := INF
	for target in targets_container.get_children():
		if not is_instance_valid(target) or not target.alive:
			continue
		if not target.contains_point(world_pos):
			continue
		var d: float = target.global_position.distance_squared_to(world_pos)
		if d < best_dist:
			best_dist = d
			best_target = target
	if best_target:
		best_target.take_hit()
