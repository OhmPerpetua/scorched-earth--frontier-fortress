extends Node2D
## Minigame 3 - top-down mech survivor. Root script of Minigame3.tscn.
## Everything visible lives in scenes; this script runs the match:
## spawning, difficulty, exp / level-ups, scoring, pause / game over flow.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"

@export_group("Scenes")
@export var enemy_scene: PackedScene
@export var player_bullet_scene: PackedScene
@export var enemy_bullet_scene: PackedScene
@export var heart_scene: PackedScene
@export var exp_gem_scene: PackedScene

@export_group("Difficulty")
@export var boss_times: Array[float] = [600.0, 1200.0, 2400.0, 3600.0]  ## when bosses 1-4 are due (10, 20, 40, 60 min)
@export var endless_boss_interval := 1200.0 ## after the listed bosses, another is due this often (endless mode)
@export var victory_boss_count := 4         ## killing this many bosses shows the victory screen
@export var max_enemies := 250
@export var spawn_rate_base := 1.2          ## enemies / second at t = 0
@export var spawn_rate_per_minute := 0.7    ## extra enemies / second per minute survived
@export var hp_growth_linear := 0.10        ## hp multiplier = 1 + lin*min + quad*min^2
@export var hp_growth_quad := 0.005
@export var speed_growth_per_minute := 0.01
@export var speed_growth_cap := 0.3
@export var boss_slow_factor := 0.5         ## enemy speed multiplier right after a boss spawns
@export var boss_slow_duration := 60.0      ## seconds for that slow-down to fade back to normal
@export var hit_clear_radius := 240.0       ## on player hit: shove enemies / clear bullets within this

@export_group("Drops")
## Chance (0-1) that a regular enemy drops one spore sac. 0.005 = 0.5% (you kill a LOT of them).
@export_range(0.0, 1.0, 0.001) var spore_sac_drop_chance := 0.005
## Spore sacs a boss always drops.
@export var spore_sacs_per_boss := 3

const GRID_CELL := 64.0                     # spatial hash cell size
const MAX_PICKUPS := 350                    # above this, new gems give their exp instantly

# Enemy tiers, ordered by unlock time ("t" = seconds survived before the tier can spawn).
# "shoot" = chance an individual spawn is a shooter. "points" = score per kill. "xp" = exp dropped.
var tier_defs := [
	{"label": "1", "t": 0.0,   "hp": 1.0,  "spd": 75.0,  "size": 22.0, "color": Color(0.49, 0.78, 0.89), "shoot": 0.0,  "points": 10,  "xp": 1},
	{"label": "2", "t": 45.0,  "hp": 2.0,  "spd": 90.0,  "size": 24.0, "color": Color(0.56, 0.89, 0.53), "shoot": 0.0,  "points": 15,  "xp": 1},
	{"label": "3", "t": 120.0, "hp": 3.0,  "spd": 100.0, "size": 26.0, "color": Color(0.95, 0.91, 0.43), "shoot": 0.15, "interval": 3.5, "bspeed": 240.0, "points": 25,  "xp": 2},
	{"label": "4", "t": 210.0, "hp": 5.0,  "spd": 110.0, "size": 28.0, "color": Color(0.96, 0.64, 0.35), "shoot": 0.25, "interval": 3.0, "bspeed": 250.0, "points": 40,  "xp": 3},
	{"label": "5", "t": 330.0, "hp": 8.0,  "spd": 120.0, "size": 30.0, "color": Color(0.94, 0.44, 0.42), "shoot": 0.30, "interval": 2.6, "bspeed": 260.0, "points": 60,  "xp": 4},
	{"label": "6", "t": 450.0, "hp": 12.0, "spd": 130.0, "size": 32.0, "color": Color(0.78, 0.49, 1.0),  "shoot": 0.35, "interval": 2.2, "bspeed": 270.0, "points": 90,  "xp": 6},
	{"label": "7", "t": 600.0, "hp": 18.0, "spd": 140.0, "size": 34.0, "color": Color(1.0, 0.30, 0.55),  "shoot": 0.40, "interval": 2.0, "bspeed": 280.0, "points": 130, "xp": 8},
	{"label": "8", "t": 780.0, "hp": 26.0, "spd": 150.0, "size": 36.0, "color": Color(0.95, 0.95, 0.95), "shoot": 0.45, "interval": 1.8, "bspeed": 300.0, "points": 200, "xp": 12},
]

var boss_def := {
	"label": "B", "hp": 250.0, "spd": 55.0, "size": 72.0, "color": Color(0.85, 0.12, 0.2),
	"shoot": 1.0, "interval": 2.0, "bspeed": 300.0, "points": 0, "xp": 40, "boss": true,
}

# Stat upgrades. "max" = how many times each can be picked in one run.
var upgrade_pool := [
	{"id": "fire_rate", "name": "Overclock",        "desc": "+15% fire rate on every weapon.",         "max": 8},
	{"id": "damage",    "name": "Heavy Rounds",     "desc": "+25% damage on every weapon.",            "max": 8},
	{"id": "range",     "name": "Long-Range Radar", "desc": "Attack range ring grows by 15%.",         "max": 6},
	{"id": "speed",     "name": "Servo Boost",      "desc": "+10% movement speed.",                    "max": 5},
	{"id": "magnet",    "name": "Salvage Magnet",   "desc": "+40% exp pickup radius.",                 "max": 5},
	{"id": "armor",     "name": "Armor Plating",    "desc": "+1 max health and heal 1.",               "max": 3},
	{"id": "repair",    "name": "Repair Kit",       "desc": "Restore 1 health.",                       "max": 999},
]

# Weapons are not listed here: every MG3Weapon node under Player > Torso > Weapons
# is offered automatically (first pick mounts it, later picks level it up).

enum State { MENU, PLAYING, PAUSED, LEVEL_UP, VICTORY, GAME_OVER }
var state: State = State.MENU

var stats := MG3RunStats.new()
var enemies: Array[MG3Enemy] = []
var grid := {}
var boss: MG3Enemy = null

var xp := 0
var level := 1
var xp_needed := 6
var upgrade_counts := {}
var _pending_levels := 0
var _current_options: Array = []

## Live speed multiplier applied to every non-boss enemy each frame (see _update_enemy_speed).
var enemy_speed_mult := 1.0

var _speed_growth_start := 0.0     # time the speed growth counts from; resets when a boss spawns
var _slow_t := 999.0               # seconds since the last boss spawned
var _spawn_accum := 0.0
var _boss_index := 0              # how many bosses have come due so far
var _bosses_due := 0               # due but waiting for the living boss to die
var _victory_shown := false
var _shake := 0.0

@onready var world: Node2D = $World
@onready var player: MG3Player = $World/Player
@onready var enemies_node: Node2D = $World/Enemies
@onready var projectiles_node: Node2D = $World/Projectiles
@onready var pickups_node: Node2D = $World/Pickups

@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/ExitButton
@onready var hud: MG3Hud = $UILayer/Hud
@onready var pause_menu: MG3PauseMenu = $UILayer/PauseMenu
@onready var level_up: MG3LevelUp = $UILayer/LevelUp
@onready var game_over: MG3GameOver = $UILayer/GameOver
@onready var touch_controls: MG3TouchControls = $UILayer/TouchControls


# =================================================================== flow
func _ready() -> void:
	randomize()
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)

	touch_controls.move_changed.connect(_on_touch_move_changed)
	touch_controls.pause_pressed.connect(_on_touch_pause)

	player.fired.connect(_on_player_fired)
	player.hit.connect(_on_player_hit)
	player.died.connect(_on_player_died)
	player.health_changed.connect(_on_player_health_changed)
	player.xp_collected.connect(_on_xp_collected)

	pause_menu.resume_pressed.connect(_resume)
	pause_menu.menu_pressed.connect(_return_to_menu)
	pause_menu.exit_pressed.connect(_exit_to_main_world)
	level_up.chosen.connect(_on_upgrade_chosen)
	game_over.retry_pressed.connect(_start_game)
	game_over.continue_pressed.connect(_continue_endless)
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
	level_up.visible = false
	game_over.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _start_game() -> void:
	menu.visible = false
	pause_menu.visible = false
	level_up.visible = false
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
	_boss_index = 0
	_bosses_due = 0
	_victory_shown = false
	_speed_growth_start = 0.0
	_slow_t = 999.0
	enemy_speed_mult = 1.0
	_shake = 0.0
	xp = 0
	level = 1
	xp_needed = _xp_for_level(1)
	upgrade_counts.clear()
	_pending_levels = 0
	_current_options = []
	stats.reset(MG3Player.START_HP)
	_tokens_awarded = 0.0
	hud.hide_boss()
	player.reset()
	_refresh_xp_hud()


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


# Score already reported to TokenManager this run (tokens advance construction and research).
var _tokens_awarded: float = 0.0

## Reports newly gained score to TokenManager. Cheap, so it can run every frame.
func _sync_tokens() -> void:
	var score := float(stats.total_points())
	if score > _tokens_awarded:
		TokenManager.add_score("minigame_3", score - _tokens_awarded)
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
	if state != State.PLAYING:
		return
	stats.time += delta
	_slow_t += delta
	_update_enemy_speed()
	_rebuild_grid()
	_update_spawning(delta)
	_update_hud(delta)


## The joystick only exists while you are actually playing, on a touch device.
## (During level-ups it is hidden so the upgrade cards can be tapped.)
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
			if key.keycode == KEY_F1:
				_bosses_due += 1
			elif key.keycode == KEY_F2:
				stats.time += 60.0
			elif key.keycode == KEY_F3:
				_on_xp_collected(xp_needed)   # instant level-up


# =================================================================== exp + level ups
func _xp_for_level(l: int) -> int:
	return int(6.0 + 5.0 * float(l - 1) + 0.8 * pow(float(l - 1), 2.0))


func _refresh_xp_hud() -> void:
	hud.set_xp(xp, xp_needed, level)


func _spawn_gem(pos: Vector2, value: int) -> void:
	if exp_gem_scene == null or pickups_node.get_child_count() >= MAX_PICKUPS:
		_on_xp_collected(value)
		return
	var g := exp_gem_scene.instantiate() as MG3ExpGem
	g.value = value
	g.position = pos + Vector2(randf_range(-8.0, 8.0), randf_range(-8.0, 8.0))
	pickups_node.add_child(g)


func _on_xp_collected(amount: int) -> void:
	xp += amount
	while xp >= xp_needed:
		xp -= xp_needed
		level += 1
		xp_needed = _xp_for_level(level)
		_pending_levels += 1
	_refresh_xp_hud()
	if _pending_levels > 0 and state == State.PLAYING:
		_open_level_up()


func _open_level_up() -> void:
	var options := _roll_options()
	if options.is_empty():
		_pending_levels = 0
		return
	_current_options = options
	state = State.LEVEL_UP
	_set_world_active(false)
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	level_up.open(options, level - _pending_levels + 1)


func _close_level_up() -> void:
	level_up.visible = false
	state = State.PLAYING
	_set_world_active(true)
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


func _on_upgrade_chosen(index: int) -> void:
	if state != State.LEVEL_UP or index >= _current_options.size():
		return
	_apply_upgrade(_current_options[index])
	_pending_levels -= 1
	if _pending_levels > 0:
		_open_level_up()   # several levels gained at once: offer the next choice
	if _pending_levels <= 0:
		_close_level_up()


## Builds up to 3 random, distinct choices from everything still available.
func _roll_options() -> Array:
	var candidates: Array = []
	for u in upgrade_pool:
		var id: String = u["id"]
		var count: int = upgrade_counts.get(id, 0)
		if count >= int(u["max"]):
			continue
		if id == "repair" and player.hp >= player.max_hp:
			continue
		if id == "armor" and player.max_hp >= MG3Player.MAX_HP_CAP:
			continue
		var tag := "UPGRADE" if count == 0 else "UPGRADE  (taken x%d)" % count
		candidates.append({"id": id, "name": u["name"], "desc": u["desc"], "tag": tag})
	for node in player.weapons.values():
		var weapon: MG3Weapon = node
		if weapon.level >= weapon.max_level:
			continue
		if weapon.level == 0:
			candidates.append({"id": weapon.weapon_id, "name": weapon.display_name, "desc": weapon.desc_new, "tag": "NEW WEAPON"})
		else:
			candidates.append({"id": weapon.weapon_id, "name": weapon.display_name, "desc": weapon.desc_up,
				"tag": "WEAPON  Lv %d -> %d" % [weapon.level, weapon.level + 1]})
	candidates.shuffle()
	return candidates.slice(0, 3)


func _apply_upgrade(opt: Dictionary) -> void:
	var id: String = opt["id"]
	upgrade_counts[id] = int(upgrade_counts.get(id, 0)) + 1
	match id:
		"fire_rate": player.fire_rate *= 1.15
		"damage": player.bullet_damage *= 1.25
		"range": player.range_diameter *= 1.15
		"speed": player.move_speed *= 1.10
		"magnet": player.pickup_radius *= 1.4
		"armor": player.add_max_hp(1)
		"repair": player.heal(1)
		_:
			if player.weapon_level(id) == 0:
				player.unlock_weapon(id)
			else:
				player.upgrade_weapon(id)
	register_upgrade()


## Counts toward the final score.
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
	while stats.time >= _next_boss_time():
		_boss_index += 1
		_bosses_due += 1
	# Only one boss at a time: a due boss waits until the living one is dead.
	if _bosses_due > 0 and not _boss_alive():
		_bosses_due -= 1
		_spawn_boss()


## Time (seconds) the next boss becomes due. After the listed ones, endless bosses
## keep coming every endless_boss_interval.
func _next_boss_time() -> float:
	if _boss_index < boss_times.size():
		return boss_times[_boss_index]
	var last := 0.0
	if not boss_times.is_empty():
		last = boss_times[boss_times.size() - 1]
	return last + endless_boss_interval * float(_boss_index - boss_times.size() + 1)


func _boss_alive() -> bool:
	for e in enemies:
		if e.is_boss and not e.dead:
			return true
	return false


func _hp_mult() -> float:
	var m := stats.time / 60.0
	return 1.0 + hp_growth_linear * m + hp_growth_quad * m * m


## Speed growth restarts from 1.0 whenever a boss spawns, and a temporary slow-down
## (boss_slow_factor) eases back to 1.0 over boss_slow_duration so enemies ramp up
## gradually instead of snapping back to full speed.
func _update_enemy_speed() -> void:
	var growth_minutes := (stats.time - _speed_growth_start) / 60.0
	var growth := 1.0 + minf(growth_minutes * speed_growth_per_minute, speed_growth_cap)
	var slow := 1.0
	if _slow_t < boss_slow_duration:
		slow = lerpf(boss_slow_factor, 1.0, _slow_t / boss_slow_duration)
	enemy_speed_mult = growth * slow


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
	e.setup(self, player, data, _hp_mult(), 1.0)
	e.position = _random_spawn_pos()
	e.shot.connect(_on_enemy_shot)
	e.died.connect(on_enemy_killed)
	enemies_node.add_child(e)
	enemies.append(e)
	return e


func _spawn_boss() -> void:
	boss = _spawn_enemy(boss_def)
	# Reset enemy speed scaling and start the temporary slow-down.
	_speed_growth_start = stats.time
	_slow_t = 0.0
	_update_enemy_speed()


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


## Used by player bullets. Damages the first enemy overlapping the point
## (circle test, so rotated squares hit consistently).
func hit_enemy_at(pos: Vector2, radius: float, damage: float) -> bool:
	for e in get_nearby_enemies(pos):
		if not is_instance_valid(e):
			continue
		var enemy: MG3Enemy = e
		if enemy.dead:
			continue
		var reach := enemy.size * 0.55 + radius
		if pos.distance_squared_to(enemy.position) < reach * reach:
			enemy.take_damage(damage)
			return true
	return false


# =================================================================== events
func on_enemy_killed(e: MG3Enemy) -> void:
	enemies.erase(e)
	stats.add_kill(e.data)
	var xp_value := int(e.data.get("xp", 1))
	if e.is_boss:
		var heart := heart_scene.instantiate() as MG3Heart
		heart.position = e.position
		pickups_node.add_child(heart)
		if boss == e:
			boss = null
		# Bosses burst into a ring of gems.
		var per_gem := maxi(1, floori(xp_value / 8.0))
		for i in 8:
			_spawn_gem(e.position + Vector2.from_angle(TAU * float(i) / 8.0) * 30.0, per_gem)
		ResourceManager.add_amount("spore_sacs", spore_sacs_per_boss)
		if not _victory_shown and stats.bosses_killed >= victory_boss_count:
			_on_victory()
	else:
		_spawn_gem(e.position, xp_value)
		if randf() < spore_sac_drop_chance:
			ResourceManager.add_amount("spore_sacs", 1)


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


func _on_victory() -> void:
	_victory_shown = true
	state = State.VICTORY
	# Brief beat so the boss's death (and its gem burst) is visible before the screen.
	await get_tree().create_timer(1.0).timeout
	if state != State.VICTORY:
		return   # the player died during the beat
	_set_world_active(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_victory(stats)


## "Continue" on the victory screen: keep playing with everything intact (endless mode).
func _continue_endless() -> void:
	game_over.visible = false
	hud.visible = true
	for b in get_tree().get_nodes_in_group("mg3_enemy_bullets"):
		b.queue_free()
	player.invuln = maxf(player.invuln, 2.0)   # short grace period
	state = State.PLAYING
	_set_world_active(true)
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	if _pending_levels > 0:
		_open_level_up()   # level-ups earned during the victory beat


func _on_player_died() -> void:
	_sync_tokens()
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
	_sync_tokens()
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
