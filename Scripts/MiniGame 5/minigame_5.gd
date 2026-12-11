extends Node2D
## Minigame 5 - first-person mech boxing against giant eldritch plants (a boss gauntlet).
## Root script of Minigame5.tscn.
##
## Flow: TURNING (the mech turns around, the next boss slides in) -> FIGHTING -> boss dies
## -> CLEARING (repair, banner) -> TURNING ... After the last boss: victory screen;
## "Continue" fights them all again, tougher.
## World coordinates are a fixed 1280x720 screen; the camera scales it to the window.

const MAIN_WORLD_SCENE := "res://Scenes/city builder/MainWorld.tscn"
const DESIGN := Vector2(1280, 720)
const TURN_OFFSET := 1500.0            # how far off-screen (right) a boss starts

const HINT_TOUCH := "Flick = punch   -   Tap = dodge   -   hold both GUARD buttons = block"
const MENU_CONTROLS_TOUCH := "Flick on the left / right half of the screen = left / right fist\nFlick up / down / left / right = which part of the face to hit\nTap = dodge that way   -   hold both GUARD buttons = BLOCK (idle fists do NOT guard)"

@export_group("Scenes")
@export var hit_fx_scene: PackedScene

@export_group("Bosses")
## Boss scenes (MG5Boss), fought in order.
@export var bosses: Array = []

@export_group("Rules")
@export var repair_fraction := 0.35          ## share of every part's max hp restored between bosses
@export var turn_time := 2.6                 ## seconds the "turn around" takes
@export var turn_scroll_speed := 2400.0
@export var clear_time := 2.8                ## pause after a boss dies
@export var loop_hp_growth := 0.6            ## +60% boss hp per completed gauntlet (after Continue)
@export var loop_damage_growth := 0.15

@export_group("Drops")
## Chance (0-1) that a defeated boss yields one titan heart. 0.35 = 35%.
@export_range(0.0, 1.0, 0.01) var titan_heart_drop_chance := 0.35

enum State { MENU, TURNING, FIGHTING, CLEARING, PAUSED, DYING, VICTORY, GAME_OVER }
var state: State = State.MENU

var stats := MG5RunStats.new()
var boss: MG5Boss = null
var boss_index := 0
var loop := 0

var _paused_from: State = State.FIGHTING
var _turn_t := 0.0
var _clear_countdown := 0.0
var _death_countdown := 0.0
var _death_reason := ""
var _victory_shown := false
var _combo := 0
var _combo_timer := 0.0
var _shake := 0.0

@onready var world: Node2D = $World
@onready var camera: Camera2D = $World/Camera2D
@onready var shake_root: Node2D = $World/ShakeRoot
@onready var lean_root: Node2D = $World/ShakeRoot/LeanRoot
@onready var arena: MG5Arena = $World/ShakeRoot/LeanRoot/Arena
@onready var enemy_slot: Node2D = $World/ShakeRoot/LeanRoot/EnemySlot
@onready var effects: Node2D = $World/ShakeRoot/LeanRoot/Effects
@onready var player: MG5Player = $World/ShakeRoot/Player
@onready var cockpit: MG5Cockpit = $World/Cockpit

@onready var mask_top: ColorRect = $UILayer/Masks/MaskTop
@onready var mask_bottom: ColorRect = $UILayer/Masks/MaskBottom
@onready var mask_left: ColorRect = $UILayer/Masks/MaskLeft
@onready var mask_right: ColorRect = $UILayer/Masks/MaskRight
@onready var hud: MG5Hud = $UILayer/Hud
@onready var pause_menu: MG5PauseMenu = $UILayer/PauseMenu
@onready var game_over: MG5GameOver = $UILayer/GameOver
@onready var touch_controls: MG5TouchControls = $UILayer/TouchControls
@onready var menu_controls_label: Label = $UILayer/MainMenu/CenterContainer/MenuBox/Controls
@onready var menu: Control = $UILayer/MainMenu
@onready var play_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/PlayButton
@onready var menu_exit_button: Button = $UILayer/MainMenu/CenterContainer/MenuBox/ExitButton


# =================================================================== setup / flow
func _ready() -> void:
	randomize()
	play_button.pressed.connect(_start_game)
	menu_exit_button.pressed.connect(_exit_to_main_world)

	touch_controls.swing.connect(player.touch_swing)
	touch_controls.dodge.connect(player.touch_dodge)
	touch_controls.block_changed.connect(player.set_touch_block)
	touch_controls.pause_pressed.connect(_on_touch_pause)
	if PlatformManager.is_touch:
		menu_controls_label.text = MENU_CONTROLS_TOUCH

	player.slashed.connect(_on_slash)
	player.part_changed.connect(_on_part_changed)
	player.damaged.connect(_on_player_damaged)
	player.avoided.connect(_on_avoided)
	player.parried.connect(_on_parried)
	player.guard_broken.connect(_on_guard_broken)
	player.destroyed.connect(_on_player_destroyed)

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
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	_begin_turn()


func _reset_run() -> void:
	_clear_slot()
	stats.reset()
	boss_index = 0
	loop = 0
	_victory_shown = false
	_combo = 0
	_combo_timer = 0.0
	_shake = 0.0
	_clear_countdown = 0.0
	_death_countdown = 0.0
	lean_root.rotation = 0.0
	arena.offset_x = 0.0
	player.input_enabled = false
	player.reset()
	cockpit.set_damage(1.0)
	hud.set_block(1.0, false)
	hud.hide_boss()
	hud.clear_warning()
	hud.set_combo(0, 1.0)


func _clear_slot() -> void:
	for c in enemy_slot.get_children():
		enemy_slot.remove_child(c)
		c.queue_free()
	for c in effects.get_children():
		effects.remove_child(c)
		c.queue_free()
	boss = null
	player.boss = null


func _set_world_active(active: bool) -> void:
	world.process_mode = Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED


func _return_to_menu() -> void:
	_clear_slot()
	_show_menu()


func _exit_to_main_world() -> void:
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	if ResourceLoader.exists(MAIN_WORLD_SCENE):
		get_tree().change_scene_to_file(MAIN_WORLD_SCENE)
	else:
		push_error("Main world scene not found: " + MAIN_WORLD_SCENE)


func _pause() -> void:
	_paused_from = state
	state = State.PAUSED
	_set_world_active(false)
	pause_menu.open()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)


func _resume() -> void:
	state = _paused_from
	_set_world_active(true)
	pause_menu.visible = false
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)


## The touch controls only exist during a fight (turning, fighting, clearing), on a touch device.
func _update_touch_controls() -> void:
	touch_controls.visible = PlatformManager.is_touch \
		and (state == State.TURNING or state == State.FIGHTING or state == State.CLEARING)


func _on_touch_pause() -> void:
	if state == State.FIGHTING or state == State.TURNING or state == State.CLEARING:
		_pause()


## Android's back button pauses instead of quitting.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		if state == State.FIGHTING or state == State.TURNING or state == State.CLEARING:
			_pause()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if state == State.FIGHTING or state == State.TURNING or state == State.CLEARING:
			_pause()
		elif state == State.PAUSED:
			_resume()
		return
	# Debug helpers (editor / debug builds only).
	if state == State.FIGHTING and OS.is_debug_build() and event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo and boss != null and is_instance_valid(boss):
			if key.keycode == KEY_F1:
				boss.receive_punch(0, boss.max_hp * 0.25)      # chunk of damage
			elif key.keycode == KEY_F2:
				boss.receive_punch(0, boss.max_hp)             # kill it


# =================================================================== boss sequence
func _round_number() -> int:
	return boss_index + 1 + loop * bosses.size()


## "The mech turns around": the backdrop whips past while the next boss slides in from the side.
func _begin_turn() -> void:
	var packed := bosses[boss_index] as PackedScene
	boss = packed.instantiate() as MG5Boss
	boss.setup(self, player, 1.0 + loop_hp_growth * float(loop), 1.0 + loop_damage_growth * float(loop))
	boss.position = Vector2(TURN_OFFSET, 0.0)
	boss.defeated.connect(_on_boss_defeated)
	boss.telegraph.connect(hud.show_warning)
	boss.telegraph_ended.connect(hud.clear_warning)
	enemy_slot.add_child(boss)
	player.boss = boss
	player.input_enabled = false
	hud.hide_boss()
	hud.clear_warning()
	_turn_t = 0.0
	state = State.TURNING


func _finish_turn() -> void:
	lean_root.rotation = 0.0
	state = State.FIGHTING
	player.input_enabled = true
	boss.start_fight()
	var hint := ""
	if _round_number() == 1:
		hint = HINT_TOUCH if PlatformManager.is_touch else "W A S D / I J K L aim your fists   -   Q / O dodge"
	hud.show_banner("ROUND %d" % _round_number(), "%s\n%s" % [boss.boss_name, hint], 2.6)


# Extra token score for beating a boss (on top of the damage dealt).
const TOKEN_SCORE_PER_BOSS := 100.0

func _on_boss_defeated() -> void:
	stats.bosses_defeated += 1
	TokenManager.add_score("minigame_5", TOKEN_SCORE_PER_BOSS)
	player.input_enabled = false
	hud.hide_boss()
	hud.clear_warning()
	_break_combo()
	_shake = 14.0
	_clear_countdown = clear_time
	state = State.CLEARING
	var drop_text := ""
	if randf() < titan_heart_drop_chance:
		ResourceManager.add_amount("titan_heart", 1)
		drop_text = "+1 Titan Heart"
	hud.show_banner("BOSS DEFEATED", drop_text, clear_time)


func _after_clear() -> void:
	player.repair(repair_fraction)
	hud.show_banner("REPAIRING", "Systems partially restored", 1.6)
	boss_index += 1
	if boss_index >= bosses.size():
		if not _victory_shown:
			_victory_shown = true
			state = State.VICTORY
			_set_world_active(false)
			hud.visible = false
			stats.condition = player.condition()
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
			game_over.show_victory(stats)
			return
		boss_index = 0
		loop += 1
	_clear_slot()
	_begin_turn()


## "Continue" on the victory screen: the same bosses again, tougher.
func _continue_endless() -> void:
	game_over.visible = false
	hud.visible = true
	loop += 1
	boss_index = 0
	Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
	_set_world_active(true)
	player.repair(repair_fraction)
	_clear_slot()
	_begin_turn()


func _on_player_destroyed(reason: String) -> void:
	state = State.DYING
	_death_reason = reason
	_death_countdown = 1.6
	player.input_enabled = false
	hud.clear_warning()
	hud.show_banner("SYSTEM FAILURE", reason, 3.0)
	_shake = 18.0
	cockpit.flash(1.0)
	if boss != null and is_instance_valid(boss):
		boss.process_mode = Node.PROCESS_MODE_DISABLED


func _show_game_over() -> void:
	state = State.GAME_OVER
	_set_world_active(false)
	hud.visible = false
	stats.condition = player.condition()
	Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	game_over.show_results(stats, _round_number(), _death_reason)


# =================================================================== per frame
func _process(delta: float) -> void:
	_update_touch_controls()
	match state:
		State.TURNING:
			_process_turning(delta)
		State.FIGHTING:
			stats.time += delta
			_update_combo_timer(delta)
			_update_hud()
			_update_view(delta)
		State.CLEARING:
			stats.time += delta
			_clear_countdown -= delta
			_update_view(delta)
			if _clear_countdown <= 0.0:
				_after_clear()
		State.DYING:
			_death_countdown -= delta
			_update_view(delta)
			if _death_countdown <= 0.0:
				_show_game_over()


func _process_turning(delta: float) -> void:
	_turn_t += delta
	var p := clampf(_turn_t / turn_time, 0.0, 1.0)
	var ease_out := 1.0 - pow(1.0 - p, 3.0)
	boss.position.x = lerpf(TURN_OFFSET, 0.0, ease_out)
	arena.scroll_by(-sin(p * PI) * turn_scroll_speed * delta)
	lean_root.rotation = sin(p * PI) * -0.05 + sin(_turn_t * 9.0) * 0.004
	_shake = maxf(_shake, 2.5 * sin(p * PI))    # heavy footsteps while turning
	_update_view(delta)
	if p >= 1.0:
		_finish_turn()


## Lean (dodge) shifts the world; shake rattles the whole view; the cockpit frame stays put.
func _update_view(delta: float) -> void:
	lean_root.position = Vector2(640.0 - player.lean * 150.0, 360.0)
	if state != State.TURNING:
		lean_root.rotation = player.lean * 0.04
	if _shake > 0.0:
		shake_root.position = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
		_shake = move_toward(_shake, 0.0, 30.0 * delta)
	else:
		shake_root.position = Vector2.ZERO


func _update_hud() -> void:
	if boss != null and is_instance_valid(boss):
		hud.set_boss(boss.boss_name, boss.hp, boss.max_hp)
	hud.set_dodge(player.dodge_ready())
	hud.set_block(player.block_meter, player.blocking)


# =================================================================== combat events
func _combo_mult() -> float:
	return 1.0 + minf(float(_combo), 10.0) * 0.05


func _break_combo() -> void:
	_combo = 0
	hud.set_combo(0, 1.0)


func _update_combo_timer(delta: float) -> void:
	if _combo > 0:
		_combo_timer -= delta
		if _combo_timer <= 0.0:
			_break_combo()


## The player's arm slashed through the air: `path` is the track of the fist. The boss works out
## what the slash crossed (guard petals, the weak spot) and where it was hit.
func _on_slash(path: PackedVector2Array, power: float, _arm_side: int, _technique: int) -> void:
	if state != State.FIGHTING or boss == null or not is_instance_valid(boss) or not boss.can_be_hit():
		_break_combo()
		return
	var res: Dictionary = boss.receive_slash(path, power * _combo_mult())
	if not res["hit"]:
		_break_combo()                                  # the slash missed the boss entirely
		return
	var amount: float = res["damage"]
	stats.damage_dealt += amount
	TokenManager.add_score("minigame_5", amount)  # tokens advance construction and research
	var pos: Vector2 = res["position"]
	if res["guarded"]:
		_spawn_fx(pos, "BLOCKED", Color(0.7, 0.75, 0.8), 40.0, 26)
		_shake = maxf(_shake, 2.0)
		_break_combo()
		return
	_combo += 1
	_combo_timer = 2.5
	stats.best_combo = maxi(stats.best_combo, _combo)
	hud.set_combo(_combo, _combo_mult())
	var text := str(int(round(amount)))
	var color := Color(1, 1, 1)
	if res["weak"]:
		text += "  WEAK!"
		color = Color(1.0, 0.9, 0.3)
	elif res["counter"]:
		text += "  COUNTER!"
		color = Color(0.5, 0.9, 1.0)
	_spawn_fx(pos, text, color, 60.0 if res["weak"] else 45.0, 40 if res["weak"] else 34)
	_shake = maxf(_shake, 6.0 if res["weak"] else 4.0)


func _on_part_changed(part: int, hp: float, max_hp: float) -> void:
	hud.set_part(part, hp, max_hp)
	if part == MG5Player.Part.HEAD:
		cockpit.set_damage(hp / max_hp)


func _on_player_damaged(part: int, amount: float, outcome: String) -> void:
	if outcome == "blocked":
		stats.blocks += 1
		_shake = maxf(_shake, 5.0)
		cockpit.flash(0.2)
		_spawn_fx(Vector2(640, 520), "BLOCKED", Color(0.7, 0.85, 1.0), 70.0, 36)
		return
	_break_combo()
	_shake = maxf(_shake, 8.0 + amount * 0.5)
	cockpit.flash(0.9 if part == MG5Player.Part.HEAD else 0.5)


func _on_avoided(perfect: bool) -> void:
	if perfect:
		stats.perfects += 1
		_spawn_fx(Vector2(640, 520), "PERFECT!", Color(1.0, 0.9, 0.3), 80.0, 44)
	else:
		stats.dodges += 1
		_spawn_fx(Vector2(640, 520), "DODGE!", Color(0.6, 1.0, 0.7), 60.0, 38)


func _on_parried() -> void:
	stats.perfects += 1
	_shake = maxf(_shake, 3.0)
	cockpit.flash(0.15)
	_spawn_fx(Vector2(640, 520), "PARRY!", Color(0.5, 0.95, 1.0), 90.0, 46)


func _on_guard_broken() -> void:
	_shake = maxf(_shake, 12.0)
	cockpit.flash(0.7)
	_spawn_fx(Vector2(640, 520), "GUARD BROKEN", Color(1.0, 0.35, 0.3), 90.0, 40)


## Spawns hit feedback at a GLOBAL world position.
func _spawn_fx(global_pos: Vector2, text: String, color: Color, radius: float, font_size: int) -> void:
	if hit_fx_scene == null:
		return
	var fx := hit_fx_scene.instantiate() as MG5HitFx
	fx.text = text
	fx.color = color
	fx.radius = radius
	fx.font_size = font_size
	fx.position = effects.to_local(global_pos)
	effects.add_child(fx)