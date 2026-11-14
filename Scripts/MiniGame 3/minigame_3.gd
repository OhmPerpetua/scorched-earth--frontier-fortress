extends Node2D
## Minigame 3 - top-down mech survivor. Root script of Minigame3.tscn.
## Everything visible lives in scenes; this script just runs the match:
## spawning, difficulty, scoring, pause / game over flow.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"

@export_group("Scenes")
@export var enemy_scene: PackedScene
@export var player_bullet_scene: PackedScene
@export var enemy_bullet_scene: PackedScene
@export var heart_scene: PackedScene

@export_group("Difficulty")
@export var boss_interval := 600.0          ## seconds between bosses (10 min)
@export var max_enemies := 250
@export var spawn_rate_base := 1.2          ## enemies / second at t = 0
@export var spawn_rate_per_minute := 0.7    ## extra enemies / second per minute survived
@export var hp_growth_linear := 0.10        ## hp multiplier = 1 + lin*min + quad*min^2
@export var hp_growth_quad := 0.005
@export var speed_growth_per_minute := 0.01
@export var speed_growth_cap := 0.3
@export var hit_clear_radius := 240.0       ## on player hit: shove enemies / clear bullets within this

const GRID_CELL := 64.0                     # spatial hash cell size

# Enemy tiers, ordered by unlock time ("t" = seconds survived before the tier can spawn).
# "shoot" = chance an individual spawn is a shooter. "points" = score for a kill.
var tier_defs := [
	{"label": "1", "t": 0.0,   "hp": 1.0,  "spd": 75.0,  "size": 22.0, "color": Color(0.49, 0.78, 0.89), "shoot": 0.0,  "points": 10},
	{"label": "2", "t": 45.0,  "hp": 2.0,  "spd": 90.0,  "size": 24.0, "color": Color(0.56, 0.89, 0.53), "shoot": 0.0,  "points": 15},
	{"label": "3", "t": 120.0, "hp": 3.0,  "spd": 100.0, "size": 26.0, "color": Color(0.95, 0.91, 0.43), "shoot": 0.15, "interval": 3.5, "bspeed": 240.0, "points": 25},
	{"label": "4", "t": 210.0, "hp": 5.0,  "spd": 110.0, "size": 28.0, "color": Color(0.96, 0.64, 0.35), "shoot": 0.25, "interval": 3.0, "bspeed": 250.0, "points": 40},
	{"label": "5", "t": 330.0, "hp": 8.0,  "spd": 120.0, "size": 30.0, "color": Color(0.94, 0.44, 0.42), "shoot": 0.30, "interval": 2.6, "bspeed": 260.0, "points": 60},
	{"label": "6", "t": 450.0, "hp": 12.0, "spd": 130.0, "size": 32.0, "color": Color(0.78, 0.49, 1.0),  "shoot": 0.35, "interval": 2.2, "bspeed": 270.0, "points": 90},
	{"label": "7", "t": 600.0, "hp": 18.0, "spd": 140.0, "size": 34.0, "color": Color(1.0, 0.30, 0.55),  "shoot": 0.40, "interval": 2.0, "bspeed": 280.0, "points": 130},
	{"label": "8", "t": 780.0, "hp": 26.0, "spd": 150.0, "size": 36.0, "color": Color(0.95, 0.95, 0.95), "shoot": 0.45, "interval": 1.8, "bspeed": 300.0, "points": 200},
]

var boss_def := {
	"label": "B", "hp": 250.0, "spd": 55.0, "size": 72.0, "color": Color(0.85, 0.12, 0.2),
	"shoot": 1.0, "interval": 2.0, "bspeed": 300.0, "points": 0, "boss": true,
}

enum State { MENU, PLAYING, PAUSED, GAME_OVER }
var state: State = State.MENU

var stats := MG3RunStats.new()
var enemies: Array[MG3Enemy] = []
var grid := {}
var boss: MG3Enemy = null

var _spawn_accum := 0.0
var _next_boss_time := 0.0
var _shake := 0.0

@onready var world: Node2D = $World
@onready var player: MG3Player = $World/Player
@onready var enemies_node: Node2D = $World/Enemies
@onready var projectiles_node: Node2D = $World/Projectiles
@onready var pickups_node: Node2D = $World/Pickups

@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/ExitButton
@onready var hud: MG3Hud = $UILayer/Hud
@onready var pause_menu: MG3PauseMenu = $UILayer/PauseMenu
@onready var game_over: MG3GameOver = $UILayer/GameOver


# =================================================================== flow
func _ready() -> void:
	randomize()
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)

	player.fired.connect(_on_player_fired)
	player.hit.connect(_on_player_hit)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_player_health_changed)

	pause_menu.resume_pressed.connect(_resume)
	pause_menu.menu_pressed.connect(_return_to_menu)
	pause_menu.exit_pressed.connect(_exit_to_main_world)
	game_over.retry_pressed.connect(_start_game)
	game_over.menu_pressed.connect(_return_to_menu)
	game_over.exit_pressed.connect(_exit_to_main_world)

	_show_menu()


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


func _reset_run() -> void:
	_clear_container(enemies_node)
	_clear_container(projectiles_node)
	_clear_container(pickups_node)
	enemies.clear()
	grid.clear()
	boss = null
	_spawn_accum = 0.0
	_next_boss_time = boss_interval
	_shake = 0.0
	stats.reset(MG3Player.START_HP)
	hud.hide_boss()
	player.reset()


func _clear_container(node: Node) -> void:
	for c in node.get_children():
		node.remove_child(c)
		c.queue_free()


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
	_clear_container(projectiles_node)
	_clear_container(pickups_node)
	enemies.clear()
	grid.clear()
	_show_menu()


func _exit_to_main_world() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)


func _process(delta: float) -> void:
	if state != State.PLAYING:
		return
	stats.time += delta
	_rebuild_grid()
	_update_spawning(delta)
	_update_hud(delta)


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
			if key.keycode == KEY_F1:
				_spawn_boss()
			elif key.keycode == KEY_F2:
				stats.time += 60.0


## Call this whenever the player picks an upgrade; it feeds the final score.
func register_upgrade() -> void:
	stats.upgrades += 1


# =================================================================== spawning
func _update_spawning(delta: float) -> void:
	var minutes := stats.time / 60.0
	_spawn_accum += (spawn_rate_base + spawn_rate_per_minute * minutes) * delta
	while _spawn_accum >= 1.0:
		_spawn_accum -= 1.0
		if enemies.size() < max_enemies:
			_spawn_enemy(_pick_tier())
	if stats.time >= _next_boss_time:
		_next_boss_time += boss_interval
		_spawn_boss()


func _hp_mult() -> float:
	var m := stats.time / 60.0
	return 1.0 + hp_growth_linear * m + hp_growth_quad * m * m


func _speed_mult() -> float:
	return 1.0 + minf(stats.time / 60.0 * speed_growth_per_minute, speed_growth_cap)


func _pick_tier() -> Dictionary:
	var latest := 0
	for i in tier_defs.size():
		if stats.time >= float(tier_defs[i]["t"]):
			latest = i
	var weights: Array[float] = []
	var total := 0.0
	for i in range(latest + 1):
		var age: float = stats.time - float(tier_defs[i]["t"])
		# Newly unlocked tiers ramp up in weight; old tiers fade out.
		var w: float = (0.35 + clampf(age / 120.0, 0.0, 1.0)) * pow(0.6, float(latest - i))
		weights.append(w)
		total += w
	var r := randf() * total
	for i in weights.size():
		r -= weights[i]
		if r <= 0.0:
			return tier_defs[i]
	return tier_defs[latest]


func _random_spawn_pos() -> Vector2:
	var radius := get_viewport_rect().size.length() * 0.5 + 80.0
	return player.position + Vector2.from_angle(randf() * TAU) * radius


func _spawn_enemy(data: Dictionary) -> MG3Enemy:
	var e := enemy_scene.instantiate() as MG3Enemy
	e.setup(self, player, data, _hp_mult(), 1.0 if data.get("boss", false) else _speed_mult())
	e.position = _random_spawn_pos()
	e.shot.connect(_on_enemy_shot)
	e.died.connect(on_enemy_killed)
	enemies_node.add_child(e)
	enemies.append(e)
	return e


func _spawn_boss() -> void:
	boss = _spawn_enemy(boss_def)


func _on_player_fired(pos: Vector2, dir: Vector2, speed: float, damage: float) -> void:
	_spawn_bullet(player_bullet_scene, pos, dir, speed, damage)


func _on_enemy_shot(pos: Vector2, dir: Vector2, speed: float) -> void:
	_spawn_bullet(enemy_bullet_scene, pos, dir, speed, 1.0)


func _spawn_bullet(scene: PackedScene, pos: Vector2, dir: Vector2, speed: float, damage: float) -> void:
	var b := scene.instantiate() as MG3Projectile
	b.game = self
	b.velocity = dir * speed
	b.damage = damage
	b.position = pos
	projectiles_node.add_child(b)


# =================================================================== spatial hash
func _cell_of(pos: Vector2) -> Vector2i:
	return Vector2i(floori(pos.x / GRID_CELL), floori(pos.y / GRID_CELL))


func _rebuild_grid() -> void:
	grid.clear()
	for e in enemies:
		var c := _cell_of(e.position)
		if grid.has(c):
			grid[c].append(e)
		else:
			grid[c] = [e]


## Enemies in the 3x3 cells around pos (may include dead-but-not-yet-freed ones; check .dead).
func get_nearby_enemies(pos: Vector2) -> Array:
	var c := _cell_of(pos)
	var out: Array = []
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var cell_list = grid.get(Vector2i(c.x + dx, c.y + dy))
			if cell_list != null:
				out.append_array(cell_list)
	return out


## Used by player bullets. Damages the first enemy overlapping the point.
func hit_enemy_at(pos: Vector2, radius: float, damage: float) -> bool:
	for e in get_nearby_enemies(pos):
		var enemy: MG3Enemy = e
		if enemy.dead:
			continue
		var half := enemy.size * 0.5 + radius
		var d: Vector2 = (pos - enemy.position).abs()
		if d.x < half and d.y < half:
			enemy.take_damage(damage)
			return true
	return false


# =================================================================== events
func on_enemy_killed(e: MG3Enemy) -> void:
	enemies.erase(e)
	stats.add_kill(e.data)
	if e.is_boss:
		var heart := heart_scene.instantiate() as MG3Heart
		heart.position = e.position
		pickups_node.add_child(heart)
		if boss == e:
			boss = null


func _on_player_health_changed(hp: int, max_hp: int) -> void:
	stats.max_hp = max_hp
	hud.set_health(hp, max_hp)


func _on_player_hit() -> void:
	_shake = 14.0
	# Give the player breathing room: shove nearby enemies away, wipe nearby bullets.
	for e in enemies:
		var off: Vector2 = e.position - player.position
		var d := off.length()
		if d < hit_clear_radius:
			var dir := Vector2.RIGHT
			if d > 0.01:
				dir = off / d
			var power := 700.0 * (1.0 - 0.5 * d / hit_clear_radius)
			if e.is_boss:
				power *= 0.25
			e.knock = dir * power
	for b in get_tree().get_nodes_in_group("mg3_enemy_bullets"):
		var bullet: Node2D = b
		if bullet.position.distance_to(player.position) < hit_clear_radius:
			bullet.queue_free()


func _on_player_died() -> void:
	state = State.GAME_OVER
	# Let the killing blow play out for a moment before showing the screen.
	await get_tree().create_timer(0.6).timeout
	if state != State.GAME_OVER:
		return
	_set_world_active(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_results(stats)


# =================================================================== HUD
func _update_hud(delta: float) -> void:
	hud.set_time(stats.time)
	hud.set_score(stats.total_points())
	hud.set_kills(stats.kills)

	if boss != null and is_instance_valid(boss) and not boss.dead:
		hud.set_boss(boss.hp, boss.max_hp)
	else:
		hud.hide_boss()

	if _shake > 0.0:
		player.camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = move_toward(_shake, 0.0, 40.0 * delta)
	else:
		player.camera.offset = Vector2.ZERO