extends Node2D
## Minigame 2 - side-scrolling zombie shooter. Root script of Minigame2.tscn.
##
## You are a soldier in an exoskeleton. Infected zombies (overgrown with parasitic ivy) shamble in
## from the right. The shotgun has limited ammo, the knife is unlimited but you have to get
## close; knife kills drop ammo far more often. Three hits and you are done.
##
## World coordinates are real pixels; the camera scales a 1280x720 view to the window and
## masks whatever is outside it. The player is re-created on every run (it frees itself
## when it dies), so everything the run spawns lives under World/Actors and is cleared together.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"
const DESIGN := Vector2(1280, 720)

const BANNER_PC := "A / D move   -   Click or Space shoot   -   Right click or F knife"
const BANNER_TOUCH := "Arrows move   -   SHOOT fires the shotgun   -   SWING uses the knife"
const MENU_CONTROLS_TOUCH := "Arrow buttons = move   -   SHOOT = shotgun   -   SWING = knife\nThe shotgun has limited ammo. Knife kills drop shells far more often.\nPAUSE button = pause"

@export_group("Scenes")
@export var player_scene: PackedScene
@export var popup_scene: PackedScene

@export_group("Camera")
@export var camera_offset := Vector2(400.0, -90.0)   ## where the camera looks, relative to the soldier
@export var camera_follow := 7.0

@export_group("Rules")
@export var game_over_delay := 1.6                    ## how long you watch yourself ragdoll

@export_group("Drops")
## Chance (0-1) that a killed zombie drops one neural fibers. 0.05 = 5%.
@export_range(0.0, 1.0, 0.005) var neural_fibers_drop_chance := 0.05

enum State { MENU, PLAYING, PAUSED, DYING, GAME_OVER }
var state: State = State.MENU

var stats := MG2RunStats.new()
var player: Player = null

var _death_timer := 0.0
var _touch_move := 0.0
var _shake := 0.0

@onready var camera: Camera2D = $Camera2D
@onready var sky_layer: CanvasLayer = $SkyLayer
@onready var world: Node2D = $World
@onready var actors: Node2D = $World/Actors
@onready var spawner: Node2D = $World/EnemySpawner

@onready var mask_top: ColorRect = $UILayer/Masks/MaskTop
@onready var mask_bottom: ColorRect = $UILayer/Masks/MaskBottom
@onready var mask_left: ColorRect = $UILayer/Masks/MaskLeft
@onready var mask_right: ColorRect = $UILayer/Masks/MaskRight
@onready var hud: MG2Hud = $UILayer/HUD
@onready var pause_menu: MG2PauseMenu = $UILayer/PauseMenu
@onready var game_over: MG2GameOver = $UILayer/GameOver
@onready var menu: Control = $UILayer/MainMenu
@onready var touch_controls: MG2TouchControls = $UILayer/TouchControls
@onready var menu_controls_label: Label = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/Controls
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/Screen/MenuBox/ExitButton


# =================================================================== setup / flow
func _ready() -> void:
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)
	pause_menu.resume_pressed.connect(_resume)
	pause_menu.menu_pressed.connect(_return_to_menu)
	pause_menu.exit_pressed.connect(_exit_to_main_world)
	game_over.retry_pressed.connect(_start_game)
	game_over.menu_pressed.connect(_return_to_menu)
	game_over.exit_pressed.connect(_exit_to_main_world)

	touch_controls.move_changed.connect(_on_touch_move_changed)
	touch_controls.shoot_pressed.connect(_on_touch_attack.bind(Player.Weapon.SHOTGUN))
	touch_controls.swing_pressed.connect(_on_touch_attack.bind(Player.Weapon.KNIFE))
	touch_controls.pause_pressed.connect(_on_touch_pause)
	hud.set_touch_layout(PlatformManager.is_touch)
	if PlatformManager.is_touch:
		menu_controls_label.text = MENU_CONTROLS_TOUCH

	camera.make_current()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	_show_menu()


## Scales the 1280x720 view to the window and masks whatever is outside it.
func _fit_camera() -> void:
	var vp := get_viewport_rect().size
	var z := minf(vp.x / DESIGN.x, vp.y / DESIGN.y)
	camera.zoom = Vector2(z, z)
	var side := maxf((vp.x - DESIGN.x * z) * 0.5, 0.0)
	var vert := maxf((vp.y - DESIGN.y * z) * 0.5, 0.0)
	mask_left.offset_right = side
	mask_right.offset_left = -side
	mask_top.offset_bottom = vert
	mask_bottom.offset_top = -vert


func _show_menu() -> void:
	state = State.MENU
	_set_world_active(false)
	world.visible = false
	sky_layer.visible = false
	menu.visible = true
	hud.visible = false
	_update_touch_controls()
	pause_menu.visible = false
	game_over.visible = false
	spawner.stop_spawning()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _start_game() -> void:
	menu.visible = false
	pause_menu.visible = false
	game_over.visible = false
	_clear_actors()
	stats.reset()
	_shake = 0.0

	player = player_scene.instantiate() as Player
	actors.add_child(player)
	player.global_position = Vector2.ZERO
	player.died.connect(_on_player_died)
	player.hurt.connect(_on_player_hurt)
	player.shot_fired.connect(_on_shot_fired)
	player.enemy_killed.connect(_on_enemy_killed)
	player.touch_move_x = _touch_move
	hud.bind(player)
	hud.set_time(0.0)

	camera.global_position = player.global_position + camera_offset
	world.visible = true
	sky_layer.visible = true
	_set_world_active(true)
	hud.visible = true
	state = State.PLAYING
	_update_touch_controls()
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	spawner.start_spawning()
	hud.show_banner("SURVIVE", BANNER_TOUCH if PlatformManager.is_touch else BANNER_PC, 3.0)


func _clear_actors() -> void:
	for c in actors.get_children():
		actors.remove_child(c)
		c.queue_free()
	player = null


func _set_world_active(active: bool) -> void:
	world.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func _pause() -> void:
	state = State.PAUSED
	_update_touch_controls()
	_set_world_active(false)
	pause_menu.open()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _resume() -> void:
	state = State.PLAYING
	_update_touch_controls()
	_set_world_active(true)
	pause_menu.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


func _return_to_menu() -> void:
	spawner.stop_spawning()
	_clear_actors()
	_show_menu()


func _exit_to_main_world() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)


## The on-screen buttons only exist while you are actually playing, on a touch device.
func _update_touch_controls() -> void:
	touch_controls.visible = PlatformManager.is_touch and state == State.PLAYING


func _on_touch_move_changed(direction: float) -> void:
	_touch_move = direction
	if is_instance_valid(player):
		player.touch_move_x = direction


func _on_touch_attack(weapon: Player.Weapon) -> void:
	if state == State.PLAYING and is_instance_valid(player):
		player.attack_with(weapon)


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


# =================================================================== per frame
func _process(delta: float) -> void:
	match state:
		State.PLAYING:
			stats.time += delta
			hud.set_time(stats.time)
			_follow_camera(delta)
		State.DYING:
			_follow_camera(delta)
			_death_timer -= delta
			if _death_timer <= 0.0:
				_show_game_over()

	if _shake > 0.0:
		camera.offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = move_toward(_shake, 0.0, 40.0 * delta)
	else:
		camera.offset = Vector2.ZERO


func _follow_camera(delta: float) -> void:
	if is_instance_valid(player):
		var target := player.global_position + camera_offset
		camera.global_position = camera.global_position.lerp(target, 1.0 - exp(-camera_follow * delta))


# =================================================================== events
func _on_shot_fired() -> void:
	_shake = maxf(_shake, 4.0)


func _on_player_hurt() -> void:
	_shake = maxf(_shake, 12.0)


func _on_enemy_killed(weapon_type: String, points: int, pos: Vector2) -> void:
	stats.add_kill(weapon_type, points)
	TokenManager.add_score("minigame_2", points)  # tokens advance construction and research
	if weapon_type == "knife":
		_spawn_popup(pos + Vector2(0.0, -200.0), "+%d  KNIFE" % points, Color(1.0, 0.82, 0.3), 34)
	else:
		_spawn_popup(pos + Vector2(0.0, -200.0), "+%d" % points, Color(1, 1, 1), 28)
	if randf() < neural_fibers_drop_chance:
		_award_neural_fibers(pos)


## Gives the player one neural fibers (goes straight into the global ResourceManager).
func _award_neural_fibers(pos: Vector2) -> void:
	ResourceManager.add_amount("neural_fibers", 1)
	_spawn_popup(pos + Vector2(0.0, -250.0), "+1 NEURAL FIBERS", ResourceManager.get_color("neural_fibers"), 30)


func _on_player_died() -> void:
	state = State.DYING
	_update_touch_controls()
	_death_timer = game_over_delay
	spawner.stop_spawning()
	_shake = maxf(_shake, 16.0)


func _show_game_over() -> void:
	state = State.GAME_OVER
	_update_touch_controls()
	_set_world_active(false)
	hud.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_results(stats)


func _spawn_popup(pos: Vector2, text: String, color: Color, font_size: int) -> void:
	if popup_scene == null:
		return
	var p := popup_scene.instantiate() as MG2Popup
	p.text = text
	p.color = color
	p.font_size = font_size
	actors.add_child(p)
	p.global_position = pos
