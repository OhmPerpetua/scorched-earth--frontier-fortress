extends Node2D
## Minigame 4 - vertically scrolling bullet hell. Root script of Minigame4.tscn.
##
## Flow: Stage N timeline (waves, 3 min) -> boss warning -> boss -> "STAGE CLEAR"
## -> next stage. After the last stage's boss: victory screen. "Continue" loops the
## stages again with tougher enemies. World coordinates == playfield coordinates
## (0,0 top-left, playfield_size bottom-right); the camera just scales it to the window.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"

@export_group("Playfield")
## Logical play area in pixels. Wave paths / boss anchors are authored in these coordinates.
@export var playfield_size := Vector2(576, 768)

@export_group("Stages")
## Stage scenes (MG4Stage), played in order.
@export var stages: Array = []

@export_group("Scenes")
@export var burst_scene: PackedScene

@export_group("Rules")
@export var heal_on_boss := 1                ## hearts restored when a boss dies (0 = none)
@export var boss_warning_time := 3.0
@export var stage_clear_time := 4.0
@export var loop_hp_growth := 0.75           ## +75% enemy hp per completed loop (after Continue)
@export var loop_bullet_speed_growth := 0.08 ## +8% enemy bullet speed per loop

@export_group("Drops")
## Chance (0-1) that a regular enemy drops one luminous pollen. 0.03 = 3%.
@export_range(0.0, 1.0, 0.005) var luminous_pollen_drop_chance := 0.03
## Luminous pollen a boss always drops.
@export var luminous_pollen_per_boss := 2

enum State { MENU, PLAYING, PAUSED, DYING, VICTORY, GAME_OVER }
var state: State = State.MENU

var playfield := Rect2()
var stats := MG4RunStats.new()
var enemies: Array[MG4Enemy] = []
var boss: MG4Boss = null
var stage_index := 0
var loop := 0

var _stage: MG4Stage
var _victory_shown := false
var _boss_countdown := 0.0
var _clear_countdown := 0.0
var _death_countdown := 0.0
var _shake := 0.0

@onready var world: Node2D = $World
@onready var camera: Camera2D = $World/Camera2D
@onready var ground: MG4Ground = $World/Ground
@onready var stage_holder: Node2D = $World/StageHolder
@onready var enemies_node: Node2D = $World/Enemies
@onready var effects_node: Node2D = $World/Effects
@onready var player: MG4Player = $World/Player
@onready var player_bullets: MG4BulletField = $World/PlayerBullets
@onready var enemy_bullets: MG4BulletField = $World/EnemyBullets

@onready var mask_top: ColorRect = $UILayer/Masks/MaskTop
@onready var mask_bottom: ColorRect = $UILayer/Masks/MaskBottom
@onready var mask_left: ColorRect = $UILayer/Masks/MaskLeft
@onready var mask_right: ColorRect = $UILayer/Masks/MaskRight
@onready var hud: MG4Hud = $UILayer/Hud
@onready var pause_menu: MG4PauseMenu = $UILayer/PauseMenu
@onready var game_over: MG4GameOver = $UILayer/GameOver
@onready var touch_controls: MG4TouchControls = $UILayer/TouchControls
@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/ExitButton


# =================================================================== flow
func _ready() -> void:
	randomize()
	playfield = Rect2(Vector2.ZERO, playfield_size)
	player.bounds = playfield.grow(-28.0)
	player_bullets.game = self
	enemy_bullets.game = self

	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	touch_controls.move_changed.connect(_on_touch_move_changed)
	touch_controls.pause_pressed.connect(_on_touch_pause)

	player.fired.connect(_on_player_fired)
	player.hit.connect(_on_player_hit)
	player.died.connect(_on_player_died)
	player.health_changed.connect(hud.set_health)
	pause_menu.resume_pressed.connect(_resume)
	pause_menu.menu_pressed.connect(_return_to_menu)
	pause_menu.exit_pressed.connect(_exit_to_main_world)
	game_over.retry_pressed.connect(_start_game)
	game_over.continue_pressed.connect(_continue_endless)
	game_over.menu_pressed.connect(_return_to_menu)
	game_over.exit_pressed.connect(_exit_to_main_world)

	camera.make_current()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	_show_menu()


## Scales the playfield to fit the window and masks whatever is outside it.
func _fit_camera() -> void:
	var vp := get_viewport_rect().size
	var z := minf(vp.x / playfield_size.x, vp.y / playfield_size.y)
	camera.zoom = Vector2(z, z)
	camera.position = playfield_size * 0.5
	var pf_px := playfield_size * z
	var side := maxf((vp.x - pf_px.x) * 0.5, 0.0)
	var vert := maxf((vp.y - pf_px.y) * 0.5, 0.0)
	mask_left.offset_right = side
	mask_right.offset_left = -side
	mask_top.offset_bottom = vert
	mask_bottom.offset_top = -vert


func _show_menu() -> void:
	state = State.MENU
	_set_world_active(false)
	world.visible = false
	menu.visible = true
	hud.visible = false
	pause_menu.visible = false
	game_over.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _start_game() -> void:
	menu.visible = false
	pause_menu.visible = false
	game_over.visible = false
	_reset_run()
	world.visible = true
	_set_world_active(true)
	hud.visible = true
	state = State.PLAYING
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	_begin_stage(0)


func _reset_run() -> void:
	_clear_container(enemies_node)
	_clear_container(effects_node)
	_clear_stage()
	enemies.clear()
	player_bullets.clear()
	enemy_bullets.clear()
	boss = null
	stage_index = 0
	loop = 0
	_victory_shown = false
	_boss_countdown = 0.0
	_clear_countdown = 0.0
	_death_countdown = 0.0
	_shake = 0.0
	stats.reset()
	_tokens_awarded = 0.0
	hud.hide_boss()
	player.reset()


func _clear_container(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


func _clear_stage() -> void:
	if _stage != null and is_instance_valid(_stage):
		stage_holder.remove_child(_stage)
		_stage.queue_free()
	_stage = null


func _set_world_active(active: bool) -> void:
	world.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func _pause() -> void:
	state = State.PAUSED
	_set_world_active(false)
	pause_menu.open()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _resume() -> void:
	state = State.PLAYING
	_set_world_active(true)
	pause_menu.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


func _return_to_menu() -> void:
	_clear_container(enemies_node)
	_clear_container(effects_node)
	_clear_stage()
	enemies.clear()
	player_bullets.clear()
	enemy_bullets.clear()
	_show_menu()


# Score already reported to TokenManager this run (tokens advance construction and research).
var _tokens_awarded: float = 0.0

## Reports newly gained score to TokenManager. Cheap, so it can run every frame.
func _sync_tokens() -> void:
	var score := float(stats.total_points())
	if score > _tokens_awarded:
		TokenManager.add_score("minigame_4", score - _tokens_awarded)
		_tokens_awarded = score


func _exit_to_main_world() -> void:
	_sync_tokens()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)


func _process(delta: float) -> void:
	_update_touch_controls()
	match state:
		State.PLAYING:
			stats.time += delta
			_tick_timers(delta)
			_update_hud(delta)
		State.DYING:
			_death_countdown -= delta
			if _death_countdown <= 0.0:
				_show_game_over()


## The joystick only exists while you are actually playing, on a touch device.
func _update_touch_controls() -> void:
	touch_controls.visible = PlatformManager.is_touch and state == State.PLAYING


func _on_touch_move_changed(vector: Vector2) -> void:
	player.touch_input = vector


func _on_touch_pause() -> void:
	if state == State.PLAYING:
		_pause()


## Android Back button (called by SaveManager). Returns true when handled.
func handle_back_request() -> bool:
	match state:
		State.PLAYING:
			_pause()
		State.PAUSED:
			_resume()
		State.MENU, State.GAME_OVER:
			_exit_to_main_world()
	# Other states (level up, death, victory) ignore Back.
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if state == State.PLAYING:
			_pause()
		elif state == State.PAUSED:
			_resume()
		return
	# Debug helpers (editor / debug builds only).
	if state == State.PLAYING and OS.is_debug_build() and event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			if key.keycode == KEY_F1 and _stage != null:
				_stage.elapsed = _stage.duration          # jump to the boss
			elif key.keycode == KEY_F2 and boss != null and is_instance_valid(boss):
				boss.take_damage(boss.max_hp * 0.3)      # chew through the boss


# =================================================================== stages + bosses
func _stage_number() -> int:
	return stage_index + 1 + loop * stages.size()


func _hp_mult() -> float:
	return 1.0 + loop_hp_growth * float(loop)


func _begin_stage(index: int) -> void:
	_clear_stage()
	stage_index = index
	var packed := stages[index] as PackedScene
	_stage = packed.instantiate() as MG4Stage
	stage_holder.add_child(_stage)
	_stage.finished.connect(_on_stage_finished)
	_stage.begin(self)
	ground.scroll_speed = _stage.scroll_speed
	hud.show_banner("STAGE %d" % _stage_number(), _stage.stage_name, 3.0)


func _on_stage_finished() -> void:
	_boss_countdown = boss_warning_time
	hud.show_banner("WARNING", "A large signature is approaching", boss_warning_time)


func _tick_timers(delta: float) -> void:
	if _boss_countdown > 0.0:
		_boss_countdown -= delta
		if _boss_countdown <= 0.0:
			_spawn_boss()
	if _clear_countdown > 0.0:
		_clear_countdown -= delta
		if _clear_countdown <= 0.0:
			_after_stage_clear()


func _spawn_boss() -> void:
	if _stage == null or _stage.boss_scene == null:
		_after_stage_clear()   # stage without a boss: just move on
		return
	var b := _stage.boss_scene.instantiate() as MG4Boss
	b.position = Vector2(playfield_size.x * 0.5, -150.0)
	add_enemy(b)
	boss = b


func _on_boss_killed() -> void:
	boss = null
	enemy_bullets.clear()
	for m in enemies.duplicate():
		m.kill_silently()   # minions and any stragglers
	stats.bosses_killed += 1
	stats.stages_cleared += 1
	player.heal(heal_on_boss)
	hud.hide_boss()
	ResourceManager.add_amount("luminous_pollen", luminous_pollen_per_boss)
	hud.show_banner("STAGE CLEAR", "+%d Luminous Pollen" % luminous_pollen_per_boss, stage_clear_time)
	_clear_countdown = stage_clear_time


func _after_stage_clear() -> void:
	_clear_stage()
	var next := stage_index + 1
	if next >= stages.size():
		if not _victory_shown:
			_victory_shown = true
			state = State.VICTORY
			_set_world_active(false)
			hud.visible = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			game_over.show_victory(stats, _stage_number())
			return
		next = 0
		loop += 1
	_begin_stage(next)


## "Continue" on the victory screen: loop the stages again, tougher.
func _continue_endless() -> void:
	game_over.visible = false
	hud.visible = true
	enemy_bullets.clear()
	loop += 1
	player.invuln = maxf(player.invuln, 2.0)
	state = State.PLAYING
	_set_world_active(true)
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	_begin_stage(0)


# =================================================================== enemies + bullets
## Used by waves, minions and bosses. Set e.position (or a path) before calling.
func add_enemy(e: MG4Enemy) -> void:
	e.setup(self, player, _hp_mult())
	e.died.connect(on_enemy_killed)
	e.left.connect(_on_enemy_left)
	enemies_node.add_child(e)
	enemies.append(e)


func spawn_minion(scene: PackedScene, pos: Vector2) -> void:
	var e := scene.instantiate() as MG4Enemy
	e.position = pos
	e.is_minion = true
	add_enemy(e)


func count_minions() -> int:
	var n := 0
	for e in enemies:
		if e.is_minion and not e.dead:
			n += 1
	return n


func spawn_enemy_bullet(type: int, pos: Vector2, vel: Vector2, accel: float) -> void:
	enemy_bullets.spawn(type, pos, vel * (1.0 + loop_bullet_speed_growth * float(loop)), accel)


func clear_enemy_bullets() -> void:
	enemy_bullets.clear()


func _on_player_fired(pos: Vector2, vel: Vector2, damage: float) -> void:
	player_bullets.spawn(0, pos, vel, 0.0, damage)


## Used by the player's bullet field. Damages the first enemy overlapping the point.
func hit_enemy_at(pos: Vector2, radius: float, damage: float) -> bool:
	for e in enemies:
		if e.dead:
			continue
		var reach := e.hit_radius + radius
		if pos.distance_squared_to(e.position) < reach * reach:
			e.take_damage(damage)
			return true
	return false


func _on_enemy_left(e: MG4Enemy) -> void:
	enemies.erase(e)


func on_enemy_killed(e: MG4Enemy) -> void:
	enemies.erase(e)
	_spawn_burst(e.position, e.hit_radius * (3.0 if e.is_boss else 1.6))
	if e.silent:
		return
	if e.is_boss:
		_on_boss_killed()
	else:
		stats.add_kill(e.points)
		if randf() < luminous_pollen_drop_chance:
			ResourceManager.add_amount("luminous_pollen", 1)


func _spawn_burst(pos: Vector2, radius: float) -> void:
	if burst_scene == null:
		return
	var b := burst_scene.instantiate() as MG4Burst
	b.position = pos
	b.max_radius = radius
	effects_node.add_child(b)


# =================================================================== player events
func _on_player_hit() -> void:
	_shake = 10.0
	enemy_bullets.clear()
	_spawn_burst(player.position, 50.0)


func _on_player_died() -> void:
	state = State.DYING
	_death_countdown = 1.0
	_spawn_burst(player.position, 90.0)
	player.visible = false


func _show_game_over() -> void:
	_sync_tokens()
	state = State.GAME_OVER
	_set_world_active(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_results(stats, _stage_number())


# =================================================================== HUD
func _update_hud(delta: float) -> void:
	_sync_tokens()
	hud.set_score(stats.total_points())
	if boss != null and is_instance_valid(boss) and not boss.dead:
		hud.set_boss(boss.boss_name, boss.current_phase_name(), boss.hp, boss.max_hp)
		hud.set_stage_text("STAGE %d  -  BOSS" % _stage_number())
	else:
		hud.hide_boss()
		if _stage != null and is_instance_valid(_stage):
			var left := maxf(_stage.duration - _stage.elapsed, 0.0)
			hud.set_stage_text("STAGE %d  -  %s" % [_stage_number(), MG4RunStats.format_time(left)])

	if _shake > 0.0:
		camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = move_toward(_shake, 0.0, 30.0 * delta)
	else:
		camera.offset = Vector2.ZERO
