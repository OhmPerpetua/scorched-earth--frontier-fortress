extends Node2D
## Minigame 1 - shooting gallery. Root script of Minigame1.tscn.
##
## Monsters spawn at the horizon and walk toward you, growing and speeding up as they get
## closer (a cheap perspective effect). Let `max_escaped` of them through and it is over.
## Your twin-barrel cannon fires one shell at a time (the barrels alternate). A shell flies to
## where you aimed and detonates in a BLAST SPHERE: every monster inside takes damage, more
## near the centre. Killing several with one blast earns a multi-kill bonus.
##
## World coordinates are a fixed 1280x720 screen; the camera scales it to the window.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"
const DESIGN := Vector2(1280, 720)

@export_group("Scenes")
## Monster scenes (MonsterTarget): grunt, runner, brute - in that order.
@export var monster_scenes: Array = []
@export var shell_scene: PackedScene
@export var explosion_scene: PackedScene
@export var scorch_scene: PackedScene
@export var popup_scene: PackedScene
@export var shatter_scene: PackedScene        ## MG1Shatter: death effect of a monster

@export_group("Gallery")
@export var max_escaped := 5
@export var spawn_interval_min := 1.0
@export var spawn_interval_max := 2.4
@export var far_scale := 0.22                ## monster size right at the horizon (they grow as they approach)
@export var near_scale := 1.1
@export var far_speed := 42.0                 ## px/s at the horizon
@export var near_speed := 105.0               ## px/s at the near end of the field
@export var speed_ramp_per_score := 250.0     ## score needed for +1.0x speed (higher = slower ramp)
@export var max_speed_mult := 2.5
@export var far_margin_below_horizon := 6.0   ## monsters spawn this far below the horizon line (smaller = further back)
@export var near_margin_above_bottom := 200.0
@export var spawn_x_margin := 80.0
@export var escape_y_padding := 100.0
@export var brute_unlock_score := 120         ## brutes (2 hp) only appear after this score

@export_group("Cannon")
@export var blast_radius := 110.0             ## blast sphere radius in px at the near end of the field
@export var blast_far_scale := 0.45           ## ...and this fraction of it at the horizon
@export var shell_travel_time := 0.2

@export_group("Drops")
## Chance (0-1) that a killed monster drops one hardwood. 0.03 = 3%.
@export_range(0.0, 1.0, 0.005) var hardwood_drop_chance := 0.03

enum State { MENU, PLAYING, PAUSED, GAME_OVER }
var state: State = State.MENU

var stats := MG1RunStats.new()

var _spawn_timer := 0.0
var _next_spawn := 0.0
var _shake := 0.0
var _grace := 0.0
var _rng := RandomNumberGenerator.new()

@onready var camera: Camera2D = $Camera2D
@onready var game: Node2D = $Game
@onready var shake_root: Node2D = $Game/ShakeRoot
@onready var scenery: MG1Scenery = $Game/ShakeRoot/Scenery
@onready var scorch_layer: Node2D = $Game/ShakeRoot/ScorchLayer
@onready var targets_container: Node2D = $Game/ShakeRoot/TargetsContainer
@onready var effects: Node2D = $Game/ShakeRoot/Effects
@onready var turret: Node3D = $Game/ShakeRoot/TurretDisplay/TurretViewport/Turret3D
@onready var turret_camera: Camera3D = $Game/ShakeRoot/TurretDisplay/TurretViewport/TurretCamera
@onready var crosshair: MG1Crosshair = $Game/Crosshair

@onready var mask_top: ColorRect = $UILayer/Masks/MaskTop
@onready var mask_bottom: ColorRect = $UILayer/Masks/MaskBottom
@onready var mask_left: ColorRect = $UILayer/Masks/MaskLeft
@onready var mask_right: ColorRect = $UILayer/Masks/MaskRight
@onready var hud: MG1Hud = $UILayer/Hud
@onready var pause_menu: MG1PauseMenu = $UILayer/PauseMenu
@onready var game_over: MG1GameOver = $UILayer/GameOver
@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/ExitButton


# =================================================================== setup / flow
func _ready() -> void:
	_rng.randomize()
	# The exported values are the BASE; Cannon Workshop upgrades are applied on top each run
	_base_blast_radius = blast_radius
	_base_max_escaped = max_escaped
	_base_shell_travel_time = shell_travel_time
	_base_fire_interval = turret.fire_interval
	_base_barrel_reload = turret.barrel_reload
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	pause_menu.resume_pressed.connect(_resume)
	pause_menu.menu_pressed.connect(_return_to_menu)
	pause_menu.exit_pressed.connect(_exit_to_main_world)
	game_over.retry_pressed.connect(_start_game)
	game_over.menu_pressed.connect(_return_to_menu)
	game_over.exit_pressed.connect(_exit_to_main_world)

	camera.make_current()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	_show_menu()


## Scales the fixed 1280x720 view to the window and masks whatever is outside it.
func _fit_camera() -> void:
	var vp := get_viewport_rect().size
	var z := minf(vp.x / DESIGN.x, vp.y / DESIGN.y)
	camera.zoom = Vector2(z, z)
	camera.position = DESIGN * 0.5
	var side := maxf((vp.x - DESIGN.x * z) * 0.5, 0.0)
	var vert := maxf((vp.y - DESIGN.y * z) * 0.5, 0.0)
	mask_left.offset_right = side
	mask_right.offset_left = -side
	mask_top.offset_bottom = vert
	mask_bottom.offset_top = -vert


func _show_menu() -> void:
	state = State.MENU
	_set_game_active(false)
	game.visible = false
	menu.visible = true
	hud.visible = false
	pause_menu.visible = false
	game_over.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_clear_field()


# Base values and the Cannon Workshop upgrades (UpgradeManager) applied on top of them.
var _base_blast_radius: float
var _base_max_escaped: int
var _base_shell_travel_time: float
var _base_fire_interval: float
var _base_barrel_reload: float

func _apply_cannon_upgrades() -> void:
	blast_radius = _base_blast_radius * (1.0 + UpgradeManager.get_active_stat("cannon_blast", "blast_radius") / 100.0)
	max_escaped = _base_max_escaped + int(UpgradeManager.get_active_stat("cannon_barricade", "allowed_escapes"))
	shell_travel_time = _base_shell_travel_time * (1.0 + UpgradeManager.get_active_stat("cannon_shells", "flight_time") / 100.0)
	# +100% attack speed = twice as many shots, so both timers are divided.
	var fire_rate := 1.0 + UpgradeManager.get_active_stat("cannon_loader", "fire_rate") / 100.0
	turret.fire_interval = _base_fire_interval / fire_rate
	turret.barrel_reload = _base_barrel_reload / fire_rate


func _start_game() -> void:
	menu.visible = false
	pause_menu.visible = false
	game_over.visible = false
	_clear_field()
	stats.reset()
	_tokens_awarded = 0.0
	_apply_cannon_upgrades()
	_spawn_timer = 0.0
	_next_spawn = 0.5
	_shake = 0.0
	_grace = 0.25
	game.visible = true
	_set_game_active(true)
	hud.visible = true
	hud.set_escaped(0, max_escaped)
	state = State.PLAYING
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


func _clear_field() -> void:
	for container in [targets_container, effects, scorch_layer]:
		for c in container.get_children():
			container.remove_child(c)
			c.queue_free()


func _set_game_active(active: bool) -> void:
	game.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func _pause() -> void:
	state = State.PAUSED
	_set_game_active(false)
	pause_menu.open()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _resume() -> void:
	state = State.PLAYING
	_set_game_active(true)
	pause_menu.visible = false
	_grace = 0.25
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


func _return_to_menu() -> void:
	_show_menu()


# Score already reported to TokenManager this run (tokens advance construction and research).
var _tokens_awarded: float = 0.0

## Reports newly gained score to TokenManager. Cheap, so it can run every frame.
func _sync_tokens() -> void:
	var score := float(stats.combat_score())
	if score > _tokens_awarded:
		TokenManager.add_score("minigame_1", score - _tokens_awarded)
		_tokens_awarded = score


func _exit_to_main_world() -> void:
	_sync_tokens()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)


func _end_game() -> void:
	_sync_tokens()
	state = State.GAME_OVER
	_set_game_active(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_results(stats, _speed_mult())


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
	if state != State.PLAYING:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_try_fire()


# =================================================================== per frame
func _process(delta: float) -> void:
	if state != State.PLAYING:
		return
	stats.time += delta
	_grace = maxf(0.0, _grace - delta)

	var mouse := get_global_mouse_position()
	crosshair.position = mouse
	crosshair.blast_radius = _blast_radius_at(mouse.y)
	crosshair.ready_to_fire = turret.can_fire()
	turret.aim_screen_pos = mouse
	scenery.set_parallax((mouse.x / DESIGN.x - 0.5) * 2.0)

	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _grace <= 0.0:
		_try_fire()                      # holding the button keeps firing, barrels alternating

	_update_targets()

	_spawn_timer += delta
	if _spawn_timer >= _next_spawn:
		_spawn_timer = 0.0
		_spawn_target()
		_roll_next_spawn_time()

	_update_hud()
	if _shake > 0.0:
		shake_root.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = move_toward(_shake, 0.0, 30.0 * delta)
	else:
		shake_root.position = Vector2.ZERO


func _update_hud() -> void:
	_sync_tokens()
	hud.set_score(stats.combat_score())
	hud.set_escaped(stats.escaped, max_escaped)
	hud.set_threat(_speed_mult())
	hud.set_barrels(turret.next_barrel, turret.barrel_charge(0), turret.barrel_charge(1))


# =================================================================== perspective + targets
func _speed_mult() -> float:
	return minf(1.0 + float(stats.combat_score()) / speed_ramp_per_score, max_speed_mult)


## 0 at the far end of the field, 1 at the near end.
func _depth_t(y: float) -> float:
	var far_y := scenery.horizon_y() + far_margin_below_horizon
	var near_y := DESIGN.y - near_margin_above_bottom
	return clampf((y - far_y) / maxf(near_y - far_y, 1.0), 0.0, 1.0)


func _perspective_scale(y: float) -> float:
	return lerpf(far_scale, near_scale, _depth_t(y))


func _blast_radius_at(y: float) -> float:
	return blast_radius * lerpf(blast_far_scale, near_scale, _depth_t(y))


func _update_targets() -> void:
	var escape_y := DESIGN.y + escape_y_padding
	var speed_mult := _speed_mult()
	for node in targets_container.get_children():
		var target := node as MonsterTarget
		if target == null or not target.alive:
			continue
		var t := _depth_t(target.global_position.y)
		target.scale = Vector2.ONE * lerpf(far_scale, near_scale, t)
		target.speed = lerpf(far_speed, near_speed, t) * speed_mult * target.speed_mult
		if target.global_position.y > escape_y:
			target.escape()


func _roll_next_spawn_time() -> void:
	var difficulty := 1.0 + float(stats.combat_score()) / 200.0
	_next_spawn = _rng.randf_range(spawn_interval_min / difficulty, spawn_interval_max / difficulty)


func _pick_monster() -> PackedScene:
	var weights := [0.6, 0.25, 0.15 if stats.combat_score() >= brute_unlock_score else 0.0]
	var n := mini(weights.size(), monster_scenes.size())
	var total := 0.0
	for i in n:
		total += weights[i]
	var r := _rng.randf() * total
	for i in n:
		r -= weights[i]
		if r <= 0.0:
			return monster_scenes[i]
	return monster_scenes[0]


func _spawn_target() -> void:
	if monster_scenes.is_empty():
		return
	var spawn_y := scenery.horizon_y() + far_margin_below_horizon
	var spawn_x := _rng.randf_range(spawn_x_margin, DESIGN.x - spawn_x_margin)
	var target := (_pick_monster() as PackedScene).instantiate() as MonsterTarget
	target.position = Vector2(spawn_x, spawn_y)
	target.scale = Vector2.ONE * far_scale
	target.direction = Vector2.DOWN
	target.speed = far_speed * _speed_mult() * target.speed_mult
	target.escaped.connect(_on_target_escaped)
	targets_container.add_child(target)


func _on_target_escaped(_target) -> void:
	stats.escaped += 1
	_shake = maxf(_shake, 6.0)
	if stats.escaped >= max_escaped:
		_end_game()


# =================================================================== firing
func _try_fire() -> void:
	if not turret.can_fire():
		return
	var aim := get_global_mouse_position()
	aim = Vector2(clampf(aim.x, 0.0, DESIGN.x), clampf(aim.y, 0.0, DESIGN.y))
	var muzzle: Vector3 = turret.fire()
	var from := turret_camera.unproject_position(muzzle)
	stats.shots += 1
	_shake = maxf(_shake, 3.0)
	if shell_scene == null:
		_detonate(aim)
		return
	var shell := shell_scene.instantiate() as MG1Shell
	shell.setup(from, aim, shell_travel_time)
	shell.landed.connect(_detonate)
	effects.add_child(shell)


## The blast sphere: damages every monster inside it - 2 near the centre, 1 further out.
func _detonate(pos: Vector2) -> void:
	if state != State.PLAYING:
		return
	var radius := _blast_radius_at(pos.y)
	_spawn_blast_visuals(pos, radius)

	var kills := 0
	var gained := 0
	var damaged_any := false
	for node in targets_container.get_children():
		var target := node as MonsterTarget
		if target == null or not target.alive:
			continue
		var reach := target.half_size * target.scale.x
		var gap := maxf(target.global_position.distance_to(pos) - reach, 0.0)
		if gap > radius:
			continue
		damaged_any = true
		var dmg := 2 if gap <= radius * 0.5 else 1
		var points := target.points
		if target.take_damage(dmg):
			kills += 1
			gained += points
			_spawn_shatter(target, pos)
			_spawn_popup(target.global_position + Vector2(0.0, -30.0 * target.scale.x), "+%d" % points, Color(1, 1, 1), 28)
			if _rng.randf() < hardwood_drop_chance:
				_award_hardwood(target.global_position)

	var bonus := stats.add_blast(kills, gained, damaged_any)
	if kills >= 2:
		var title := "DOUBLE KILL" if kills == 2 else ("TRIPLE KILL" if kills == 3 else "MEGA KILL  x%d" % kills)
		_spawn_popup(pos + Vector2(0.0, -radius - 20.0), "%s  +%d" % [title, bonus], Color(1.0, 0.85, 0.3), 36)
		_shake = maxf(_shake, 8.0)
	elif kills == 1:
		_shake = maxf(_shake, 4.0)


## Gives the player one hardwood (goes straight into the global ResourceManager).
func _award_hardwood(pos: Vector2) -> void:
	ResourceManager.add_amount("hardwood", 1)
	_spawn_popup(pos + Vector2(0.0, -60.0), "+1 HARDWOOD", ResourceManager.get_color("hardwood"), 30)


func _spawn_blast_visuals(pos: Vector2, radius: float) -> void:
	if explosion_scene != null:
		var fx := explosion_scene.instantiate() as MG1Explosion
		fx.radius = radius
		fx.position = pos
		effects.add_child(fx)
	if scorch_scene != null:
		var mark := scorch_scene.instantiate() as MG1Scorch
		mark.radius = radius
		mark.position = pos
		scorch_layer.add_child(mark)


func _spawn_popup(pos: Vector2, text: String, color: Color, font_size: int) -> void:
	if popup_scene == null:
		return
	var p := popup_scene.instantiate() as MG1Popup
	p.text = text
	p.color = color
	p.font_size = font_size
	p.position = pos
	effects.add_child(p)


## The monster breaks into pieces that fly away from the blast centre (see MG1Shatter).
func _spawn_shatter(target: MonsterTarget, blast_pos: Vector2) -> void:
	if shatter_scene == null:
		return
	var fx := shatter_scene.instantiate() as MG1Shatter
	var side := target.half_size * 2.0 * target.scale.x
	fx.setup(target.global_position, side, target.fallback_color, target.outline_color, target.outline_width * target.scale.x, blast_pos)
	effects.add_child(fx)
